# SPDX-FileCopyrightText: 2026 Bart van de Lint
# SPDX-License-Identifier: AGPL-3.0-or-later

# Checks of the code that runs per edge and per leg of a route: `dynamic_calls` for type
# stability and `allocations` for what a call allocates.
using Test, WindShipOpt

"""
    dynamic_calls(call, argument_types)

Signatures of the methods holding a call the compiler left to run-time dispatch or a field
read from a value of no concrete type, in the optimised code of `call` on `argument_types`
and of everything it calls, leaving out the paths that only throw.
"""
function dynamic_calls(call, argument_types)
    found = Set{String}()
    seen = Set{Any}()
    pending = Any[Base.signature_type(call, argument_types)]
    while !isempty(pending)
        signature = pop!(pending)
        signature in seen && continue
        push!(seen, signature)
        for (code, returned) in Base.code_typed_by_type(signature; optimize=true)
            returned === Union{} && continue
            scan_code!(found, pending, code, signature)
        end
    end
    return sort!(collect(found))
end

"""
    scan_code!(found, pending, code, signature)

Add the signature of the method `code` to `found` if it dispatches at run time or reads a
field of a value of no concrete type, and the signatures it calls to `pending`, leaving out
the statements of [`throwing_statements`](@ref).
"""
function scan_code!(found, pending, code, signature)
    throwing = throwing_statements(code)
    for (index, statement) in enumerate(code.code)
        statement isa Expr && !(index in throwing) || continue
        if statement.head === :invoke
            target = statement.args[1]
            instance = target isa Core.CodeInstance ? target.def : target
            push!(pending, instance.specTypes)
        elseif statement.head === :call && (is_dynamic(code, statement.args[1]) ||
                reads_unknown_type(code, statement))
            push!(found, string(signature))
        end
    end
end

"""
    throwing_statements(code)

Indices of the statements of `code` from which every path ends in a throw.
"""
function throwing_statements(code)
    blocks = Core.Compiler.compute_basic_blocks(code.code).blocks
    throws = [is_unreachable(code.code[last(block.stmts)]) for block in blocks]
    while true
        found = findall(i -> !throws[i] && !isempty(blocks[i].succs) &&
                             all(throws[blocks[i].succs]), eachindex(blocks))
        isempty(found) && break
        throws[found] .= true
    end
    return Set(index for i in findall(throws) for index in blocks[i].stmts)
end

"whether `statement` is the end of a path that threw"
is_unreachable(statement) = statement isa Core.ReturnNode && !isdefined(statement, :val)

"""
    callee_value(code, callee)

The function the callee of a `:call` statement of `code` stands for, or its type.
"""
function callee_value(code, callee)
    callee isa Core.SSAValue && (callee = code.ssavaluetypes[callee.id])
    callee isa Core.Const && (callee = callee.val)
    callee isa GlobalRef && (callee = isdefined(callee.mod, callee.name) ?
                                      getglobal(callee.mod, callee.name) : Any)
    return callee
end

"""
    is_dynamic(code, callee)

Whether the callee of a `:call` statement of `code` is anything but a builtin, or is the
builtin applying a splatted call: what the optimiser leaves of a call it could not resolve.
"""
function is_dynamic(code, callee)
    callee = callee_value(code, callee)
    callee === Core._apply_iterate && return true
    return !(callee isa Core.Builtin || callee isa Core.IntrinsicFunction)
end

"""
    reads_unknown_type(code, statement)

Whether the `:call` `statement` of `code` reads a field of a value whose concrete type the
compiler does not know, which boxes what it reads.
"""
function reads_unknown_type(code, statement)
    callee_value(code, statement.args[1]) === Core.getfield || return false
    object = statement.args[2]
    type = object isa Core.SSAValue ? code.ssavaluetypes[object.id] :
           object isa Core.Argument ? code.slottypes[object.n] : typeof(object)
    return !isconcretetype(Core.Compiler.widenconst(type))
end

"""
    allocations(call)

Allocations of `call()` once compiled, the fewest of three tries during which no other
thread allocated. Throws where other threads keep allocating through a minute of tries.
"""
function allocations(call)
    call()
    counts, deadline = Int[], time() + 60
    while length(counts) < 3 && time() < deadline
        quiet = !others_allocating()
        counted = @allocations call()
        quiet && !others_allocating() ? push!(counts, counted) : sleep(0.5)
    end
    length(counts) == 3 || error("other threads allocated through a minute of tries")
    return minimum(counts)
end

"whether another thread allocates while this one waits 10 ms"
others_allocating() = @allocations(Libc.systemsleep(0.01)) > 0

"""
    gridded_weather(directory)

[`ERA5Weather`](@ref) of constant sea state and wind, aloft too, on a small grid written to
`directory`.
"""
function gridded_weather(directory)
    lats, lons = collect(0.0:1.5:75.0), collect(-90.0:1.5:15.0)
    for (group, step_hours, names) in (("wind", 6, ["u10", "v10"]),
        ("aloft", 6, ["speed_100", "speed_1000"]),
        ("waves", 1, ["height", "period", "direction"]))
        write_fields(joinpath(directory, group),
            (name, step) -> fill(5.0f0, length(lons), length(lats)), 8,
            Dict("lats" => lats, "lons" => lons, "step_hours" => step_hours,
                "heights" => [100, 1000], "first_time" => "2017-01-01T00:00:00",
                "variables" => names))
    end
    return ERA5Weather(directory)
end

"""
    edge_allocations(table, weather, corridor)

[`allocations`](@ref) of each thing done per edge on the [`RouteTable`](@ref) `table`, by
name.
"""
function edge_allocations(table, weather, corridor)
    stage, lateral = 2, centre_index(corridor)
    step = WindShipOpt.MAX_LATERAL_STEP + 1
    start = WindShipOpt.EdgeSample(table.table, weather, corridor, stage, lateral, step,
        0.0, 100.0)
    points = WindShipOpt.SailedPoint[]
    prices = (; fuel=table.table.ship.fuel.price, time=100.0)
    return (; wind=allocations(() -> wind(weather, 50.0, -10.0, 100.0)),
        waves=allocations(() -> waves(weather, 50.0, -10.0, 100.0)),
        sample=allocations(() -> WindShipOpt.EdgeSample(table.table, weather, corridor,
            stage, lateral, step, 0.5, 100.0)),
        held_speed=allocations(() -> WindShipOpt.held_speed(table, 3, start, false)),
        sail_edge=allocations(() -> WindShipOpt.sail_edge!(points, start, table, weather,
            corridor, stage, lateral, step, 100.0, 3, false)),
        kite_passage=allocations(() -> WindShipOpt.kite_passage(table, points, false,
            prices)),
        plan_rates=plan_rate_allocations(table, weather))
end

"""
    plan_rate_allocations(table, weather)

[`allocations`](@ref) of the rates of one node, time and course of a planned passage on the
[`RouteTable`](@ref) `table`.
"""
function plan_rate_allocations(table, weather)
    problem = WindShipOpt.PlanProblem(table, weather, 24.0, 100.0, Inf)
    numbers = WindShipOpt.commanded_speeds(length(table.speeds), 4)
    rates = WindShipOpt.SpeedRates(length(numbers))
    return allocations() do
        met = WindShipOpt.weather_at(problem, 50.0, -10.0, 100.0)
        WindShipOpt.fill_rates!(rates, problem, numbers,
            WindShipOpt.on_course(problem, met, 4.0))
    end
end

"""
    value_allocations(table, weather, corridor, time_step)

[`allocations`](@ref) of the values of a passage planned through `corridor` on the
[`RouteTable`](@ref) `table` with knots `time_step` [h] apart.
"""
function value_allocations(table, weather, corridor, time_step)
    settings = WindShipOpt.PlannerSettings(ocean_time_step=time_step)
    problem = WindShipOpt.PlanProblem(table, weather, 24.0, 100.0, Inf)
    grid, travelled = WindShipOpt.ocean_grid(corridor, settings)
    clock = WindShipOpt.ocean_clock(travelled, table, problem.prices, Inf, settings)
    choice = WindShipOpt.SpeedChoice(table, 4, size(grid.lat, 2))
    return allocations(() -> WindShipOpt.backward_values(grid, clock, choice, problem))
end

"""
    leg_allocations(table, weather, corridor)

[`allocations`](@ref) of a route along `corridor` on the [`RouteTable`](@ref) `table`.
"""
leg_allocations(table, weather, corridor) =
    allocations(() -> route(corridor, table, weather, 24.0; time_cost=100.0))

"a table of the 85 m methanol ship with the rig of each of the `sizes` keywords"
rig_table(; sizes...) = shared_route_table(ShipDesign(:methanol, 85.0; sizes...))

rig_tables = (bare=rig_table(), wings=rig_table(wing_area=400.0),
    rotors=rig_table(rotor_area=200.0), kite=rig_table(kite_area=800.0),
    kite_and_wings=rig_table(kite_area=800.0, wing_area=400.0))
gridded = gridded_weather(mktempdir())
coarse_corridor = first(corridors)

@testset "the dispatch check finds run-time dispatch and only that" begin
    unstable(box) = box[] + 1
    @noinline hidden(box) = box[] + 1
    calls_unstable(box) = 2 * hidden(box)
    @noinline barrier(x) = x + 1
    stable(x) = 2 * barrier(x)
    splatted(values) = barrier(values...)
    reads_first(box) = box[].first + 1
    checked(box, n) = n < 0 ? throw(ArgumentError(string("negative ", box[]))) : n + 1
    @test !isempty(dynamic_calls(unstable, (Base.RefValue{Any},)))
    @test !isempty(dynamic_calls(reads_first, (Base.RefValue{Pair{Int}},)))
    @test isempty(dynamic_calls(reads_first, (Base.RefValue{Pair{Int, Int}},)))
    @test !isempty(dynamic_calls(calls_unstable, (Base.RefValue{Any},)))
    @test !isempty(dynamic_calls(splatted, (Vector{Int},)))
    @test isempty(dynamic_calls(stable, (Int,)))
    @test isempty(dynamic_calls(splatted, (Tuple{Int},)))
    @test isempty(dynamic_calls(checked, (Base.RefValue{Any}, Int)))
end

@testset "the allocation check counts allocations and not the compiling of the call" begin
    @test allocations(() -> rand(3)) >= 1
    @test allocations(() -> sum((1, 2, 3))) == 0
end

@testset "the allocation check leaves out a burst of another thread's allocations" begin
    started, sink = Base.Event(), Ref{Any}()
    burst = Threads.@spawn begin
        notify(started)
        ending = time() + 2.0
        while time() < ending
            sink[] = rand(4)
            yield()
        end
    end
    wait(started)
    @test allocations(() -> Libc.systemsleep(0.01)) == 0
    wait(burst)
end

@testset "what runs per edge and per leg of a route dispatches nothing at run time" begin
    prices = @NamedTuple{fuel::Float64, time::Float64}
    points = Vector{WindShipOpt.SailedPoint}
    for table in rig_tables, weather in (SyntheticWeather(), gridded)
        kinds = typeof.((table, weather))
        @test isempty(dynamic_calls(WindShipOpt.sail_edge!, (points, WindShipOpt.EdgeSample,
            kinds[1], kinds[2], typeof(coarse_corridor), Int, Int, Int, Float64, Int,
            Bool)))
        @test isempty(dynamic_calls(WindShipOpt.kite_passage,
            (kinds[1], points, Bool, prices)))
        for options in (@NamedTuple{time_cost::Float64},
            @NamedTuple{time_cost::Float64, arrival_by::Float64})

            @test isempty(dynamic_calls(Core.kwcall, (options, typeof(route),
                typeof(coarse_corridor), kinds[1], kinds[2], Float64)))
        end
        problem = WindShipOpt.PlanProblem{kinds...}
        planning = (WindShipOpt.PlanGrid, WindShipOpt.PlanClock, WindShipOpt.SpeedChoice,
            problem)
        @test isempty(dynamic_calls(WindShipOpt.backward_values, planning))
        @test isempty(dynamic_calls(WindShipOpt.followed_path,
            (planning..., Array{Float64, 4})))
        @test isempty(dynamic_calls(WindShipOpt.sailed,
            (Vector{WindShipOpt.PlanNode}, problem)))
    end
end

@testset "what runs per edge of a route does not allocate" begin
    readings = [(rig, nameof(typeof(weather))) => edge_allocations(table, weather,
                    coarse_corridor)
                for (rig, table) in pairs(rig_tables)
                for weather in (SyntheticWeather(), gridded)]
    @test isempty(filter(reading -> !all(iszero, last(reading)), readings))
end

@testset "a weather grid's land check reads the nearest cell and allocates nothing" begin
    lats, lons = collect(0.0:1.5:30.0), collect(-40.0:1.5:-10.0)
    land = falses(length(lons), length(lats))
    land[findfirst(==(-25.0), lons), findfirst(==(15.0), lats)] = true
    mask = GridMask(lats, lons, land, WindShipOpt.Island[])
    @test WindShipOpt.is_land(mask, 15.7, -25.7)
    @test WindShipOpt.is_land(mask, 15.75, -24.25)
    @test !WindShipOpt.is_land(mask, 15.76, -25.0)
    @test allocations(() -> WindShipOpt.is_land(mask, 15.7, -25.7)) == 0
end

@testset "a routed leg makes the same few allocations at any corridor scale" begin
    leg_counts = [leg_allocations(table, gridded, coarse_corridor) for table in rig_tables]
    @test all(<=(43), leg_counts)
    finer_corridor = first(route_corridors(:caribbean, north_atlantic_mask();
        ocean_spacing=720.0, lateral_spacing=480.0))
    @test leg_allocations(rig_tables.bare, gridded, finer_corridor) == first(leg_counts)
end

@testset "a planned passage makes the same few allocations at any time step" begin
    counts = [value_allocations(rig_tables.kite, gridded, coarse_corridor, time_step)
              for time_step in (6.0, 3.0)]
    @test first(counts) == last(counts) <= 40
end

@testset "the search for a rig's best trim allocates nothing per trim tried" begin
    for name in (:wings, :rotors, :kite)
        (; ship) = rig_tables[name].table
        wind, angle, speed = 10.0, π / 2, 5.0
        output = WindShipOpt.TrimOutput(ship, ship.rig, speed, wind, angle, 0.0)
        settings = first(WindShipOpt.trim_choices(ship.rig, ship.env, wind, angle, speed))
        trim = WindShipOpt.SettingTrim(output, settings)
        start = WindShipOpt.TrimChoice(trim, (1.0,), trim((1.0,)))
        @test isfinite(start.output)
        @test allocations(() -> WindShipOpt.settled(start, 0.5)) == 0
    end
end
