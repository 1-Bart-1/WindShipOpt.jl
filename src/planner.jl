# SPDX-FileCopyrightText: 2026 Bart van de Lint
# SPDX-License-Identifier: AGPL-3.0-or-later

# The planner of a passage on known weather: a backward programme over the whole ocean on a
# coarse grid, then over narrower and finer bands around the path found, then along it.

"rows an edge of a [`PlanGrid`](@ref) may shift by, on each side"
const PLAN_REACH = 2

"""
    PlanGrid

Nodes a passage is planned on, lateral × stage, with edges to those up to `PLAN_REACH` rows
away in the next stage.
"""
struct PlanGrid
    "node latitude and longitude [deg]"
    lat::Matrix{Float64}
    lon::Matrix{Float64}
    "whether a passage may use the node"
    open::BitMatrix
    "edge length [m], step × lateral × stage"
    edge_length::Array{Float64, 3}
    "edge course [rad from north], step × lateral × stage; NaN for unusable edges"
    edge_course::Array{Float64, 3}
    "stages of a fixed path"
    fixed::BitVector
    "weather samples along each edge between its ends"
    samples::Int
end

PlanGrid(lat, lon, open, fixed, samples) = PlanGrid(lat, lon, open,
    zeros(2PLAN_REACH + 1, size(lat)...), fill(NaN, 2PLAN_REACH + 1, size(lat)...), fixed,
    samples)

"index of the centre lateral node of `grid`"
centre_index(grid::PlanGrid) = (size(grid.lat, 1) + 1) ÷ 2

"the steps of the usable edges leaving node `lateral` of `stage`, with where each leads"
open_edges(grid::PlanGrid, lateral, stage) =
    ((step, next_lateral(lateral, step, PLAN_REACH)) for step in axes(grid.edge_course, 1)
     if !isnan(grid.edge_course[step, lateral, stage]))

"""
    connect!(grid, mask, longest_detour=Inf)

Open the edges of `grid` clear of the land of `mask`, `nothing` where none is near, and
close the nodes no passage of at most `longest_detour` times the shortest reaches. Returns
the least distance [m] from departure to each node, `Inf` for closed ones.
"""
function connect!(grid::PlanGrid, mask, longest_detour=Inf)
    (; lat, lon, open, edge_length, edge_course) = grid
    laterals, stages = size(lat)
    for stage in 1:(stages - 1), lateral in 1:laterals, step in axes(edge_course, 1)
        next = next_lateral(lateral, step, PLAN_REACH)
        open[lateral, stage] && checkbounds(Bool, open, next, stage + 1) &&
            open[next, stage + 1] || continue
        from = (lat[lateral, stage], lon[lateral, stage])
        to = (lat[next, stage + 1], lon[next, stage + 1])
        !isnothing(mask) && crosses_land(mask, from, to) && continue
        edge_length[step, lateral, stage] = distance(from..., to...)
        edge_course[step, lateral, stage] = bearing(from..., to...)
    end
    travelled, ahead = fill(Inf, laterals, stages), fill(Inf, laterals, stages)
    travelled[centre_index(grid), 1] = ahead[centre_index(grid), stages] = 0.0
    for stage in 1:(stages - 1), lateral in 1:laterals
        for (step, next) in open_edges(grid, lateral, stage)
            travelled[next, stage + 1] = min(travelled[next, stage + 1],
                travelled[lateral, stage] + edge_length[step, lateral, stage])
        end
    end
    for stage in (stages - 1):-1:1, lateral in 1:laterals
        for (step, next) in open_edges(grid, lateral, stage)
            ahead[lateral, stage] = min(ahead[lateral, stage],
                ahead[next, stage + 1] + edge_length[step, lateral, stage])
        end
    end
    longest = longest_detour * travelled[centre_index(grid), stages]
    @. open &= travelled + ahead <= longest && isfinite(travelled + ahead)
    travelled[.!open] .= Inf
    for stage in 1:(stages - 1), lateral in 1:laterals
        for (step, next) in open_edges(grid, lateral, stage)
            open[lateral, stage] && open[next, stage + 1] ||
                (edge_course[step, lateral, stage] = NaN)
        end
    end
    return travelled
end

"""
    ocean_grid(corridor, settings)

[`PlanGrid`](@ref) of the nodes of `corridor` at the ocean spacings of the
[`PlannerSettings`](@ref) `settings`, and the least distance [m] to each. Every stage of a
fixed path stays.
"""
function ocean_grid(corridor::Corridor, settings)
    (; water, along_centre) = corridor
    stage_count = length(along_centre)
    fixed = [count(view(water, stage, :)) == 1 for stage in 1:stage_count]
    fixed[1] = fixed[end] = true
    stages = [1]
    while last(stages) < stage_count
        stage = last(stages)
        spacing = settings.ocean_stage_spacing * NAUTICAL_MILE
        spaced = searchsortedfirst(along_centre, along_centre[stage] + spacing - 1.0)
        coast = something(findnext(fixed, stage + 1), stage_count)
        next = fixed[stage] && fixed[stage + 1] ? stage + 1 : min(spaced, coast - 1)
        push!(stages, clamp(next, stage + 1, stage_count))
    end
    stride = max(1, round(Int, settings.ocean_row_spacing * NAUTICAL_MILE /
                               max(corridor.lateral_spacing, 1.0)))
    centre = centre_index(corridor)
    half_width = (centre - 1) ÷ stride
    rows = centre .+ stride .* (-half_width:half_width)
    grid = PlanGrid(permutedims(corridor.lat[stages, rows]),
        permutedims(corridor.lon[stages, rows]), permutedims(water[stages, rows]),
        fixed[stages], 0)
    return grid, connect!(grid, corridor.mask, settings.longest_detour)
end

"""
    PlanNode

A stop of a planned passage: its place [deg], its time after departure [h], the speed
commanded to get there [m/s], whether the kite arrives aloft and whether the place is fixed.
"""
struct PlanNode
    lat::Float64
    lon::Float64
    time::Float64
    speed::Float64
    aloft::Bool
    fixed::Bool
end

"length [m] of the edge between two [`PlanNode`](@ref)s"
distance(from::PlanNode, to::PlanNode) = distance(from.lat, from.lon, to.lat, to.lon)

"""
    respaced(path, spacing)

The [`PlanNode`](@ref)s of `path` with its open-sea nodes spread evenly over each crossing
between fixed ones, about `spacing` [nmi] apart, and fixed ones added along fixed edges.
"""
function respaced(path, spacing)
    nodes = [first(path)]
    fixed = findall(node -> node.fixed, path)
    for (from, to) in zip(fixed[1:(end - 1)], fixed[2:end])
        along = cumsum([0.0; [distance(path[i], path[i + 1]) for i in from:(to - 1)]])
        edges = max(1, round(Int, last(along) / (spacing * NAUTICAL_MILE)))
        for edge in 1:(edges - 1)
            target = edge / edges * last(along)
            i = searchsortedlast(along, target)
            share = (target - along[i]) / (along[i + 1] - along[i])
            push!(nodes, between(path[from + i - 1], path[from + i], share))
        end
        push!(nodes, path[to])
    end
    return nodes
end

"[`PlanNode`](@ref) at `share` of the way between two others, fixed between fixed ones"
between(from::PlanNode, to::PlanNode, share) = PlanNode(
    from.lat + share * (to.lat - from.lat), from.lon + share * (to.lon - from.lon),
    from.time + share * (to.time - from.time), to.speed, to.aloft,
    from.fixed && to.fixed)

"""
    band_grid(path, mask, band)

[`PlanGrid`](@ref) of the rows of the [`BandSettings`](@ref) `band` on each side of the
[`PlanNode`](@ref)s of `path`, kept from land as the nodes of a [`Corridor`](@ref) are.
"""
function band_grid(path, mask, (; row_spacing, half_rows, samples))
    laterals, stages = 2half_rows + 1, length(path)
    fixed = BitVector([node.fixed for node in path])
    ends = [(path[i].lat, path[i].lon) for i in 1:stages
            if fixed[i] && !(fixed[max(i - 1, 1)] && fixed[min(i + 1, stages)])]
    lat, lon = zeros(laterals, stages), zeros(laterals, stages)
    open = falses(laterals, stages)
    half_width = half_rows * row_spacing * NAUTICAL_MILE
    for (stage, node) in enumerate(path)
        before, after = path[max(stage - 1, 1)], path[min(stage + 1, stages)]
        across = bearing(before.lat, before.lon, after.lat, after.lon) + π / 2
        far_from_land = !node.fixed &&
                        !near_land(mask, node.lat, node.lon, COASTAL_CLEARANCE + half_width)
        for lateral in 1:laterals
            row = lateral - half_rows - 1
            point = row == 0 ? (node.lat, node.lon) :
                    destination(node.lat, node.lon, across,
                row * row_spacing * NAUTICAL_MILE)
            lat[lateral, stage], lon[lateral, stage] = point
            open[lateral, stage] = row == 0 || !node.fixed &&
                abs(first(point)) <= SAILABLE_LATITUDE &&
                (far_from_land || !is_land(mask, point...) && (approached(point, ends) ||
                  !near_land(mask, point..., COASTAL_CLEARANCE)))
        end
    end
    grid = PlanGrid(lat, lon, open, fixed, samples)
    connect!(grid, mask)
    return grid
end

"""
    PlanClock

Times the values of a [`PlanGrid`](@ref) are known at: at knot `k` of a stage, `k - 1` steps
of `step` [h] after its `origin` [h after departure], at each node from its `first_knot`
to its `last_knot`.
"""
struct PlanClock
    origin::Vector{Float64}
    step::Float64
    first_knot::Matrix{Int}
    last_knot::Matrix{Int}
end

"hours after departure of `knot` of `stage`"
knot_time(clock::PlanClock, knot, stage) = clock.origin[stage] + (knot - 1) * clock.step

"""
    ocean_clock(travelled, table, prices, arrival_by, settings)

[`PlanClock`](@ref) of the hours in which a ship can be at each node a least distance
`travelled` [m] away, up to those at `settings.slowest_share` of the slower of its cheapest
speed in calm water and the one that arrives `arrival_by` [h], and `settings.spare_hours`
more.
"""
function ocean_clock(travelled, table::RouteTable, prices, arrival_by, settings)
    way_there = minimum(view(travelled, :, size(travelled, 2)))
    in_time = isfinite(arrival_by) ? way_there / 3600arrival_by : Inf
    slowest = settings.slowest_share * min(calm_speed(table, prices), in_time)
    step = settings.ocean_time_step
    latest = floor(Int, MAX_LEG_HOURS / step) + 1
    knot(way, speed) = isfinite(way) ? min(way / speed / 3600 / step, latest - 1.0) : 0.0
    return PlanClock(zeros(size(travelled, 2)), step,
        [floor(Int, knot(way, last(table.speeds))) + 1 for way in travelled],
        [min(ceil(Int, knot(way, slowest) + settings.spare_hours / step) + 2, latest)
         for way in travelled])
end

"speed of `table` of least cost per distance in calm water without wind [m/s]"
function calm_speed(table::RouteTable, prices)
    calm = EdgeSample(table.table, (0.0, 0.0), (0.0, 0.0, 0.0), 0.0; kite_wind=0.0)
    cost(i) = (prices.time + 3600prices.fuel * last(edge_fuels(table, i, calm.condition))) /
              table.speeds[i]
    return table.speeds[argmin(cost, eachindex(table.speeds))]
end

"[`PlanClock`](@ref) of `half_steps` steps of `step` [h] around the times of `path`"
band_clock(path, laterals, step, half_steps) = PlanClock(
    [node.time - half_steps * step for node in path], step,
    ones(Int, laterals, length(path)), fill(2half_steps + 1, laterals, length(path)))

"""
    PlanProblem(table, weather, departure, time_cost, arrival_by)

What a passage is planned for: the [`RouteTable`](@ref) `table`, the `weather`, the
`departure` [h], the `prices` of fuel [USD/J] and time [USD/h], and the hours after
departure to arrive by, `arrival_by`.
"""
struct PlanProblem{T <: RouteTable, W}
    table::T
    weather::W
    departure::Float64
    prices::@NamedTuple{fuel::Float64, time::Float64}
    arrival_by::Float64
    "price of an hour no passage should spend [USD]"
    forbidding::Float64
end

function PlanProblem(table::RouteTable, weather, departure, time_cost, arrival_by)
    (; powertrain, fuel) = table.table.ship
    full_power = output_fuel(powertrain, powertrain.installed_power)
    return PlanProblem(table, weather, Float64(departure),
        (; fuel=fuel.price, time=Float64(time_cost)), Float64(arrival_by),
        FORBIDDING_FACTOR * (time_cost + 3600fuel.price * full_power))
end

"price of an hour no passage should spend, over that of an hour at full power [-]"
const FORBIDDING_FACTOR = 20.0

"""
    NodeRates

What sailing costs at the nodes of one stage, at (knot, speed, step, lateral): with the kite
down and aloft [USD/h] and to launch it [USD], `Inf` where the kite cannot.
"""
struct NodeRates
    down::Array{Float64, 4}
    aloft::Array{Float64, 4}
    launch::Array{Float64, 4}
end

NodeRates(dimensions...) = NodeRates((fill(Inf, dimensions...) for _ in 1:3)...)

"""
    LegRates

What sailing costs at the weather samples between the ends of one edge, at (knot, speed,
sample): as [`NodeRates`](@ref).
"""
struct LegRates
    down::Array{Float64, 3}
    aloft::Array{Float64, 3}
    launch::Array{Float64, 3}
end

LegRates(dimensions::Vararg{Int, 3}) = LegRates((fill(Inf, dimensions...) for _ in 1:3)...)

"cost per distance of a speed the ship cannot hold over that of the one it holds [-]"
const SLOWED_FACTOR = 4.0

"""
    SpeedRates(count)

The rates of [`NodeRates`](@ref) at `count` speeds in one [`EdgeSample`](@ref), with the
fuel power [W] with the rig flown and with any kite stowed.
"""
struct SpeedRates
    down::Vector{Float64}
    aloft::Vector{Float64}
    launch::Vector{Float64}
    flown::Vector{Float64}
    stowed::Vector{Float64}
end

SpeedRates(count) = SpeedRates((zeros(count) for _ in 1:5)...)

"""
    fill_rates!(rates, problem, numbers, sample)

Fill the [`SpeedRates`](@ref) `rates` at the ascending routing speeds `numbers` in the
[`EdgeSample`](@ref) `sample`. A speed the ship cannot hold costs, per distance,
`SLOWED_FACTOR` times what the fastest below it that it can hold does, or the forbidding
price at the slowest speed where there is none.
"""
function fill_rates!(rates::SpeedRates, (; table, prices, forbidding)::PlanProblem, numbers,
        sample::EdgeSample)
    (; down, aloft, launch, flown, stowed) = rates
    (; headwind, crosswind) = sample
    (; wear_cost, cycle_cost, handling_hours) = table.table
    kite = has_kite(table)
    held_down, held_aloft = forbidding / first(table.speeds), Inf
    speed_fuels!(flown, stowed, table, numbers, sample.condition)
    for (i, number) in enumerate(numbers)
        speed = table.speeds[number]
        down[i] = prices.time + 3600prices.fuel * stowed[i]
        aloft[i] = launch[i] = Inf
        handling = 0.0
        if isfinite(down[i])
            held_down = SLOWED_FACTOR * down[i] / speed
            handling = handling_hours * down[i]
        else
            down[i] = held_down * speed
        end
        kite && kite_aloft(table.table, speed, headwind, crosswind) || continue
        aloft[i] = prices.time + 3600prices.fuel * flown[i] + wear_cost
        if isfinite(aloft[i])
            held_aloft = SLOWED_FACTOR * aloft[i] / speed
        else
            aloft[i] = held_aloft * speed
        end
        kite_launchable(table.table, speed, headwind, crosswind,
            sample.condition.wave_height) &&
            (launch[i] = cycle_cost + max(handling - handling_hours * aloft[i], 0.0))
    end
end

"weather at (`lat`, `lon`) after `hours`: 10 m wind, waves and the kite's wind"
@inline function weather_at((; table, weather, departure)::PlanProblem, lat, lon, hours)
    wind_10m = wind(weather, lat, lon, departure + hours)
    return wind_10m, waves(weather, lat, lon, departure + hours),
        kite_wind(weather, table.table, lat, lon, departure + hours, wind_10m)
end

"[`EdgeSample`](@ref) on `course` [rad] of the `met` weather of [`weather_at`](@ref)"
@inline on_course((; table)::PlanProblem, (wind_10m, sea, aloft), course) =
    EdgeSample(table.table, wind_10m, sea, course; kite_wind=aloft)

"""
    arrival_cost(problem, hours)

Cost [USD] of arriving `hours` [h] after departure: none, or with a time to arrive by, the
time waited until then or the forbidding price of each hour after.
"""
function arrival_cost((; prices, arrival_by, forbidding)::PlanProblem, hours)
    isfinite(arrival_by) || return 0.0
    return hours <= arrival_by ? prices.time * (arrival_by - hours) :
           forbidding * (hours - arrival_by)
end

"""
    SpeedChoice(table, stride, stages)
    SpeedChoice(table, stride, path, spread)

Routing speeds a plan weighs from each stage: every `stride`-th of `table`, or of those only
the ones within `spread` of what `path` commands or makes good there.
"""
struct SpeedChoice
    "routing speed numbers"
    numbers::StepRange{Int, Int}
    "of `numbers`, those weighed from each stage"
    tried::Vector{UnitRange{Int}}
end

function SpeedChoice(table::RouteTable, stride, stages::Int)
    numbers = commanded_speeds(length(table.speeds), stride)
    return SpeedChoice(numbers, fill(1:length(numbers), stages))
end

function SpeedChoice(table::RouteTable, stride, path, spread)
    numbers = commanded_speeds(length(table.speeds), stride)
    nearest(speed) = argmin(i -> abs(table.speeds[numbers[i]] - speed), eachindex(numbers))
    tried = map(eachindex(path)) do i
        slowest, fastest = held_speeds(path, i)
        return max(1, nearest(slowest) - spread):min(length(numbers),
            nearest(fastest) + spread)
    end
    return SpeedChoice(numbers, tried)
end

"slower and faster of the speeds [m/s] `path` commands and makes good from its node `i`"
function held_speeds(path, i)
    i == length(path) && return path[i].speed, path[i].speed
    hours = max(path[i + 1].time - path[i].time, 1e-3)
    return minmax(distance(path[i], path[i + 1]) / 3600hours, path[i + 1].speed)
end

"the speeds of `choice` weighed on the edges to or from `stage`"
function met_speeds((; tried)::SpeedChoice, stage)
    arriving = tried[max(stage - 1, 1)]
    return min(first(arriving), first(tried[stage])):max(last(arriving), last(tried[stage]))
end

"""
    backward_values(grid, clock, choice, problem)

Least cost [USD] from each node of `grid` to the arrival of the [`PlanProblem`](@ref)
`problem`, at (knot, kite down 1 or aloft 2, lateral, stage): each edge costs the mean of
its rates along it, the ends counting half, each at the hour the ship passes it. The values
between two knots are linear.
"""
function backward_values(grid::PlanGrid, clock::PlanClock, choice::SpeedChoice, problem)
    laterals, stages = size(grid.lat)
    knots = maximum(clock.last_knot)
    values = fill(Inf, knots, 2, laterals, stages)
    most_speeds = maximum(length(met_speeds(choice, stage)) for stage in 1:stages)
    rates = SpeedRates(most_speeds)
    here, ahead = (NodeRates(knots, most_speeds, 2PLAN_REACH + 1, laterals) for _ in 1:2)
    between = LegRates(knots, most_speeds, grid.samples)
    for knot in 1:knots, lateral in 1:laterals
        grid.open[lateral, stages] || continue
        values[knot, 1, lateral, stages] = arrival_cost(problem,
            knot_time(clock, knot, stages))
    end
    for stage in stages:-1:1
        for lateral in 1:laterals
            grid.open[lateral, stage] || continue
            fill_rates!(here, rates, grid, clock, choice, problem, lateral, stage)
            stage == stages && continue
            for (step, next) in open_edges(grid, lateral, stage)
                edge = (; lateral, stage, step, next)
                fill_rates!(between, rates, grid, clock, choice, problem, edge)
                for speed in choice.tried[stage]
                    relax_edge!(values, here, between, ahead, grid, clock, choice, problem,
                        edge, speed)
                end
            end
        end
        here, ahead = ahead, here
    end
    return values
end

"""
    fill_rates!(here, rates, grid, clock, choice, problem, lateral, stage)

Fill the [`NodeRates`](@ref) `here` at node (`lateral`, `stage`) of `grid` and its knots,
each step on the course of the edge leaving the node or else of the one arriving, with
[`SpeedRates`](@ref) `rates` to work in.
"""
function fill_rates!(here::NodeRates, rates::SpeedRates, grid::PlanGrid, clock, choice,
        problem, lateral, stage)
    numbers = choice.numbers[met_speeds(choice, stage)]
    for knot in clock.first_knot[lateral, stage]:clock.last_knot[lateral, stage]
        met = weather_at(problem, grid.lat[lateral, stage], grid.lon[lateral, stage],
            knot_time(clock, knot, stage))
        for step in axes(grid.edge_course, 1)
            course = met_course(grid, lateral, stage, step)
            isnan(course) && continue
            fill_rates!(rates, problem, numbers, on_course(problem, met, course))
            for i in eachindex(numbers)
                here.down[knot, i, step, lateral] = rates.down[i]
                here.aloft[knot, i, step, lateral] = rates.aloft[i]
                here.launch[knot, i, step, lateral] = rates.launch[i]
            end
        end
    end
end

"course [rad] of edge `step` leaving node (`lateral`, `stage`), else of that arriving there"
function met_course(grid::PlanGrid, lateral, stage, step)
    leaving = grid.edge_course[step, lateral, stage]
    from = lateral - (step - PLAN_REACH - 1)
    isnan(leaving) && stage > 1 && from in axes(grid.lat, 1) || return leaving
    return grid.edge_course[step, from, stage - 1]
end

"""
    before_point((landed, kept_up), hours, down, aloft, launch)

Least costs [USD] from a point of an edge on, reached with the kite down and aloft, given
those from there on once it is `landed` and `kept_up`: the point stands for `hours` [h] at
the rates `down` and `aloft` [USD/h], and the kite can be launched there for `launch` [USD].
"""
@inline function before_point((landed, kept_up), hours, down, aloft, launch)
    stowed = landed + hours * down
    flown = min(landed, kept_up) + hours * aloft
    return min(stowed, flown + launch), min(stowed, flown)
end

"share of an edge that lies before `sample` of the `samples` between its ends"
sample_share(sample, samples) = sample / (samples + 1)

"hours after departure of the first knot at `share` of an edge leaving `stage`"
sample_origin((; origin)::PlanClock, stage, share) =
    origin[stage] + share * (origin[stage + 1] - origin[stage])

"place [deg] at `share` of the edge from node (`lateral`, `stage`) to `next`"
@inline edge_point((; lat, lon)::PlanGrid, lateral, stage, next, share) =
    (lat[lateral, stage] + share * (lat[next, stage + 1] - lat[lateral, stage]),
        lon[lateral, stage] + share * (lon[next, stage + 1] - lon[lateral, stage]))

"""
    fill_rates!(between, rates, grid, clock, choice, problem, edge)

Fill the [`LegRates`](@ref) `between` at the weather samples of `edge` of `grid`, at each
speed weighed on it and each knot from the first of its start to the last of its end, with
[`SpeedRates`](@ref) `rates` to work in.
"""
function fill_rates!(between::LegRates, rates::SpeedRates, grid::PlanGrid, clock, choice,
        problem, (; lateral, stage, step, next))
    numbers = choice.numbers[choice.tried[stage]]
    course = grid.edge_course[step, lateral, stage]
    for sample in 1:grid.samples
        share = sample_share(sample, grid.samples)
        point = edge_point(grid, lateral, stage, next, share)
        origin = sample_origin(clock, stage, share)
        for knot in clock.first_knot[lateral, stage]:clock.last_knot[next, stage + 1]
            met = weather_at(problem, point..., origin + (knot - 1) * clock.step)
            fill_rates!(rates, problem, numbers, on_course(problem, met, course))
            for i in eachindex(numbers)
                between.down[knot, i, sample] = rates.down[i]
                between.aloft[knot, i, sample] = rates.aloft[i]
                between.launch[knot, i, sample] = rates.launch[i]
            end
        end
    end
end

"""
    relax_edge!(values, here, between, ahead, grid, clock, choice, problem, edge, speed)

Lower the `values` of [`backward_values`](@ref) at the node `edge` leaves to those of
sailing it at `speed`, `here` and `ahead` being the [`NodeRates`](@ref) of its two stages
and `between` its [`LegRates`](@ref).
"""
function relax_edge!(values, here::NodeRates, between::LegRates, ahead::NodeRates, grid,
        clock, choice, (; table, prices)::PlanProblem, (; lateral, stage, step, next),
        speed)
    hours = grid.edge_length[step, lateral, stage] /
            table.speeds[choice.numbers[speed]] / 3600
    shift = (hours + clock.origin[stage] - clock.origin[stage + 1]) / clock.step
    start_knot = clock.first_knot[lateral, stage]
    first_knot = clock.first_knot[next, stage + 1]
    last_knot = clock.last_knot[next, stage + 1]
    here_speed = speed - first(met_speeds(choice, stage)) + 1
    next_speed = speed - first(met_speeds(choice, stage + 1)) + 1
    leg_speed = speed - first(choice.tried[stage]) + 1
    sample_hours = hours / (grid.samples + 1)
    for knot in start_knot:clock.last_knot[lateral, stage]
        around = knots_around(knot + shift, first_knot, last_knot)
        outside = clock.step * prices.time *
                  max(knot + shift - last_knot, first_knot - knot - shift, 0.0)
        costs = outside .+ (between_knots(values, around, 1, next, stage + 1),
            between_knots(values, around, 2, next, stage + 1)) .+
                sample_hours / 2 .* (
            between_knots(ahead.down, around, next_speed, step, next),
            between_knots(ahead.aloft, around, next_speed, step, next))
        for sample in grid.samples:-1:1
            share = sample_share(sample, grid.samples)
            passed = knot + (share * hours + clock.origin[stage] -
                             sample_origin(clock, stage, share)) / clock.step
            around = knots_around(passed, start_knot, last_knot)
            costs = before_point(costs, sample_hours,
                between_knots(between.down, around, leg_speed, sample),
                between_knots(between.aloft, around, leg_speed, sample),
                between_knots(between.launch, around, leg_speed, sample))
        end
        down, up = before_point(costs, sample_hours / 2,
            here.down[knot, here_speed, step, lateral],
            here.aloft[knot, here_speed, step, lateral],
            here.launch[knot, here_speed, step, lateral])
        values[knot, 1, lateral, stage] = min(values[knot, 1, lateral, stage], down)
        values[knot, 2, lateral, stage] = min(values[knot, 2, lateral, stage], up)
    end
end

"the knots on each side of `place`, held from `first_knot` to `last_knot`, and the share of
the later"
@inline function knots_around(place, first_knot, last_knot)
    held = clamp(place, first_knot, last_knot)
    low = floor(Int, held)
    return low, min(low + 1, last_knot), held - low
end

"`values` at `indices` between the two knots of [`knots_around`](@ref), `Inf` only where one
that counts is"
@inline function between_knots(values, (low, high, late), indices...)
    before = values[low, indices...]
    return late <= 0 ? before : (1 - late) * before + late * values[high, indices...]
end

"""
    value_at(values, clock, problem, lateral, aloft, stage, hours)

The `values` of [`backward_values`](@ref) at `hours` [h] after departure, an hour outside
the knots of `clock` priced as time.
"""
function value_at(values, clock::PlanClock, problem, lateral, aloft, stage, hours)
    first_knot = clock.first_knot[lateral, stage]
    last_knot = clock.last_knot[lateral, stage]
    place = (hours - clock.origin[stage]) / clock.step + 1
    return between_knots(values, knots_around(place, first_knot, last_knot), aloft + 1,
               lateral, stage) +
           max(place - last_knot, first_knot - place, 0.0) * clock.step *
           problem.prices.time
end

"""
    followed_path(grid, clock, choice, problem, values)

The [`PlanNode`](@ref)s of the cheapest passage by the `values` of
[`backward_values`](@ref) from the centre of the first stage, and its cost [USD], or
`nothing` where no edges lead to the last.
"""
function followed_path(grid::PlanGrid, clock, choice, problem::PlanProblem, values)
    (; table) = problem
    lateral, hours, aloft, total = centre_index(grid), 0.0, false, Inf
    path = [PlanNode(grid.lat[lateral, 1], grid.lon[lateral, 1], hours, 0.0, aloft, true)]
    for stage in 1:(size(grid.lat, 2) - 1)
        cost, edge = cheapest_edge(grid, clock, choice, problem, values,
            (; lateral, stage, hours, aloft))
        isfinite(cost) || return nothing
        stage == 1 && (total = cost)
        lateral, hours, aloft = edge.next, hours + edge.hours, edge.aloft
        push!(path, PlanNode(grid.lat[lateral, stage + 1], grid.lon[lateral, stage + 1],
            hours, table.speeds[edge.number], aloft, grid.fixed[stage + 1]))
    end
    return path, total
end

"""
cheapest edge and speed from the state (`lateral`, `stage`, `hours`, `aloft`) by `values`:
its cost [USD], and the node it leads to, its speed number, whether the kite ends aloft and
its hours
"""
function cheapest_edge(grid, clock, choice, problem, values,
        (; lateral, stage, hours, aloft))
    (; speeds) = problem.table
    numbers = choice.numbers[choice.tried[stage]]
    here, along = SpeedRates(length(numbers)), SpeedRates(length(numbers))
    met = weather_at(problem, grid.lat[lateral, stage], grid.lon[lateral, stage], hours)
    least, best = Inf, (; next=0, number=0, aloft=false, hours=0.0)
    for (step, next) in open_edges(grid, lateral, stage)
        course = grid.edge_course[step, lateral, stage]
        fill_rates!(here, problem, numbers, on_course(problem, met, course))
        for (i, number) in enumerate(numbers)
            edge_hours = grid.edge_length[step, lateral, stage] / speeds[number] / 3600
            sample_hours = edge_hours / (grid.samples + 1)
            arrival = hours + edge_hours
            fill_rates!(along, problem, numbers, on_course(problem,
                weather_at(problem, grid.lat[next, stage + 1], grid.lon[next, stage + 1],
                    arrival), course))
            landed = sample_hours / 2 * along.down[i] +
                     value_at(values, clock, problem, next, false, stage + 1, arrival)
            kept_up = sample_hours / 2 * along.aloft[i] +
                      value_at(values, clock, problem, next, true, stage + 1, arrival)
            costs, landed_costs = (landed, kept_up), (landed, Inf)
            for sample in grid.samples:-1:1
                share = sample_share(sample, grid.samples)
                point = edge_point(grid, lateral, stage, next, share)
                fill_rates!(along, problem, numbers, on_course(problem,
                    weather_at(problem, point..., hours + share * edge_hours), course))
                rates = (along.down[i], along.aloft[i], along.launch[i])
                costs = before_point(costs, sample_hours, rates...)
                landed_costs = before_point(landed_costs, sample_hours, rates...)
            end
            rates = (here.down[i], here.aloft[i], here.launch[i])
            cost = before_point(costs, sample_hours / 2, rates...)[aloft + 1]
            cost < least || continue
            least = cost
            landed_cost = before_point(landed_costs, sample_hours / 2, rates...)[aloft + 1]
            best = (; next, number, aloft=cost < landed_cost, hours=edge_hours)
        end
    end
    return least, best
end

"[`followed_path`](@ref) by the [`backward_values`](@ref) of the same arguments"
cheapest_path(grid, clock, choice, problem) = followed_path(grid, clock, choice, problem,
    backward_values(grid, clock, choice, problem))

"the plan `path` of [`PlanNode`](@ref)s as a [`Leg`](@ref) of unknown fuel and cost"
Leg(path::Vector{PlanNode}) = Leg(NaN, NaN, 0, 0, last(path).time, NaN,
    [(node.lat, node.lon, node.time, node.speed, 0.0) for node in path],
    [node.aloft for node in path], zeros(length(path)))

"""
    sailed(path, problem)

The [`Leg`](@ref) of the ship that commands the speeds of `path` by
[`sail_planned_edge!`](@ref), holding `FORECAST_INTERVAL` at a time where the weather stops
it, or `nothing` where it would hold past `LONGEST_HOLD` at sea or `MAX_LEG_HOURS` in port.
"""
function sailed(path, (; table, weather, departure, prices)::PlanProblem)
    plan = Leg(path)
    corridor = leg_corridor(plan)
    stopped = LONGEST_HOLD * (hold_tally(table, prices).cost / FORECAST_INTERVAL +
               prices.time)
    values = plan_values(plan, corridor, table, weather, departure, 1, prices; stopped)
    points, total, time, aloft = SailedPoint[], EdgeTally(0.0, 0.0, 0.0, 0, 0), 0.0, false
    stops, aloft_path = [(first(path).lat, first(path).lon, 0.0, 0.0, 0.0)], [false]
    held = zeros(length(path))
    i = 2
    while i <= length(path)
        hours, tally, ends_aloft, speed = sail_planned_edge!(points, table, weather,
            corridor, i - 1, 1, STRAIGHT_ON, departure + time, path[i].speed, aloft,
            (values[i, 1], values[i, 2]), prices)
        if isfinite(hours)
            time, aloft = time + hours, ends_aloft
            push!(stops, (path[i].lat, path[i].lon, time, speed,
                summary_mode(tally, hours)))
            push!(aloft_path, aloft)
            i += 1
        else
            held[i - 1] >= (i == 2 ? MAX_LEG_HOURS : LONGEST_HOLD) && return nothing
            time, aloft, tally = time + FORECAST_INTERVAL, false, hold_tally(table, prices)
            held[i - 1] += FORECAST_INTERVAL
        end
        total = total + tally
    end
    return Leg(total.energy, total.flight_hours, total.launches, total.forced_landings,
        time, edge_objective(total.cost, time, prices), stops, aloft_path, held)
end

"""
`path` with the times and speeds `leg` made good along it, or as it is where `leg` failed or
held for the weather, which the next plan is to avoid
"""
retimed(path, ::Nothing) = path
function retimed(path, leg::Leg)
    all(iszero, leg.held) || return path
    return [PlanNode(node.lat, node.lon, time, speed, node.aloft, node.fixed)
            for (node, (_, _, time, speed, _)) in zip(path, leg.path)]
end

"cost [USD] of `leg` with its [`arrival_cost`](@ref), `Inf` where it failed"
passage_cost(problem, ::Nothing) = Inf
passage_cost(problem, leg::Leg) = leg.objective + arrival_cost(problem, leg.duration)

"""
    band_path(path, mask, problem, band)

[`cheapest_path`](@ref) of `problem` in the band of the [`BandSettings`](@ref) `band` around
`path`, as the ship really sails that.
"""
function band_path(path, mask, problem::PlanProblem, band)
    path = respaced(path, band.stage_spacing)
    path = retimed(path, sailed(path, problem))
    grid = band_grid(path, mask, band)
    clock = band_clock(path, size(grid.lat, 1), band.time_step, band.half_steps)
    choice = SpeedChoice(problem.table, band.speed_stride, path, band.speed_spread)
    return cheapest_path(grid, clock, choice, problem)
end

"""
    delayed(leg, hours, problem)

The passage of a ship of `problem` that holds `hours` [h] in port and then sails `leg`, or
`nothing` where there is none.
"""
delayed(::Nothing, hours, problem) = nothing
function delayed(leg::Leg, hours, (; table, prices)::PlanProblem)
    holds, tally = hours / FORECAST_INTERVAL, hold_tally(table, prices)
    path = [first(leg.path); [(lat, lon, time + hours, speed, mode)
                              for (lat, lon, time, speed, mode) in leg.path[2:end]]]
    return Leg(leg.fuel_energy + holds * tally.energy, leg.flight_hours, leg.launches,
        leg.forced_landings, leg.duration + hours,
        leg.objective + edge_objective(holds * tally.cost, hours, prices), path, leg.aloft,
        [hours + first(leg.held); leg.held[2:end]])
end

"""
    planned_passage(corridor, table, weather, departure; time_cost, arrival_by=Inf,
                    settings=ROUTER_SETTINGS[].planner)

The cheapest [`Leg`](@ref) found through `corridor` on the known `weather` from `departure`
[h]: the [`cheapest_path`](@ref) over the [`ocean_grid`](@ref), then the
[`band_path`](@ref) around it in each band, planned again up to `settings.band_rounds`
times in all while that makes the passage cheaper to sail or sailing it costs more than
planned. A ship the weather keeps in port plans once it can leave. Options as for
[`route`](@ref); `nothing` where the ship can sail none.
"""
function planned_passage(corridor::Corridor, table::RouteTable, weather, departure;
        time_cost, arrival_by=Inf, settings=ROUTER_SETTINGS[].planner)
    problem = PlanProblem(table, weather, departure, time_cost, arrival_by)
    grid, travelled = ocean_grid(corridor, settings)
    clock = ocean_clock(travelled, table, problem.prices, problem.arrival_by, settings)
    found = cheapest_path(grid, clock,
        SpeedChoice(table, settings.ocean_speed_stride, size(grid.lat, 2)), problem)
    isnothing(found) && return nothing
    path = first(found)
    best = sailed(path, problem)
    wait = isnothing(best) ? 0.0 : first(best.held)
    wait > 0 && return delayed(planned_passage(corridor, table, weather, departure + wait;
            time_cost, arrival_by=arrival_by - wait, settings), wait, problem)
    for band in settings.bands
        for _ in 1:settings.band_rounds
            found = band_path(path, corridor.mask, problem, band)
            isnothing(found) && break
            path, planned_cost = found
            leg = sailed(path, problem)
            path = retimed(path, leg)
            cost, least_cost = passage_cost(problem, leg), passage_cost(problem, best)
            cost < least_cost && (best = leg)
            cost >= (1 - settings.worthwhile_gain) * least_cost &&
                cost <= (1 + settings.sailed_margin) * planned_cost && break
        end
    end
    return best
end
