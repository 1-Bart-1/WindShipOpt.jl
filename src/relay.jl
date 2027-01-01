# SPDX-FileCopyrightText: 2026 Bart van de Lint
# SPDX-License-Identifier: AGPL-3.0-or-later

"speeds a [`BurnSweep`](@ref) prices at once"
const SWEEP_SPEEDS = 16

"knots of the added resistance of a [`PerformanceTable`](@ref) a [`BurnSweep`](@ref) keeps"
const SWEEP_LAYERS = (1, 5, 8)

"""
    BurnSweep

The thrust and rig power of a [`RouteTable`](@ref) in single precision, stored speed by
speed so that [`sweep_costs!`](@ref) prices `SWEEP_SPEEDS` speeds at one point together.
"""
struct BurnSweep
    "routing speeds [m/s], ascending"
    speeds::Vector{Float32}
    "added resistance of the layers of `trims` [N]"
    layers::NTuple{3, Float32}
    "(flown and stowed thrust [N], flown and stowed rig power [W]) at (speed, quantity,
    layer, wind knot, angle knot)"
    trims::Array{Float32, 5}
    "added resistance over H_s^2 [N/m^2] at (speed, period knot, heading knot)"
    wave_resistance::Array{Float32, 3}
    "[`PropellerLoad`](@ref) at each speed, field by field"
    thrust_factor::Vector{Float32}
    inverse_disk_load::Vector{Float32}
    ideal_power_factor::Vector{Float32}
end

function BurnSweep(speeds, slices, layer_knots)
    count = length(speeds)
    speed_indices = round.(Int, range(1, count, SWEEP_SPEEDS))
    chosen = view(slices, speed_indices)
    winds, angles, _ = size(first(slices).trims)
    trims = [Float32(chosen[i].trims[wind, angle, layer][quantity])
             for i in eachindex(chosen), quantity in 1:4, layer in SWEEP_LAYERS,
             wind in 1:winds, angle in 1:angles]
    periods, headings = size(first(slices).wave_resistance)
    wave_resistance = [Float32(chosen[i].wave_resistance[period, heading])
                       for i in eachindex(chosen), period in 1:periods,
                       heading in 1:headings]
    propellers = [slice.propeller for slice in chosen]
    return BurnSweep(speeds[speed_indices],
        Float32.(getindex.(Ref(layer_knots), SWEEP_LAYERS)), trims, wave_resistance,
        getfield.(propellers, :thrust_factor), getfield.(propellers, :inverse_disk_load),
        getfield.(propellers, :ideal_power_factor))
end

"""
    sweep_costs!(costs, loads, sweep, table, sample, state, time_price)

Fill `costs` with the cost per metre [USD/m] of sailing at each speed of the
[`BurnSweep`](@ref) `sweep` in the [`EdgeSample`](@ref) `sample`, an hour costing
`time_price` [USD/h], with the kite down (`state` 1) or aloft (`state` 2), and `loads` with
the output that takes over the installed power of the [`PerformanceTable`](@ref) `table`'s
ship; both `Inf32` where the kite cannot fly.
"""
function sweep_costs!(costs, loads, sweep::BurnSweep, table::PerformanceTable,
        sample::EdgeSample, state, time_price)
    (; speeds, layers, trims, wave_resistance, thrust_factor, inverse_disk_load,
        ideal_power_factor) = sweep
    (; wind, angle, wave_height, wave_period, wave_heading) = sample.condition
    (; powertrain, fuel) = table.ship
    aloft = state == 2
    thrusts, powers = aloft ? (1, 3) : (2, 4)
    period, heading = wave_period.index, wave_heading.index
    height = Float32(wave_height^2)
    sea = map(Float32, (wave_period.lower * wave_heading.lower,
        wave_period.upper * wave_heading.lower, wave_period.lower * wave_heading.upper,
        wave_period.upper * wave_heading.upper))
    row, column = wind.index, angle.index
    air = map(Float32, (wind.lower * angle.lower, wind.upper * angle.lower,
        wind.lower * angle.upper, wind.upper * angle.upper))
    low, middle, high = layers
    to_middle, to_high = 1 / (middle - low), 1 / (high - middle)
    transmission = Float32(powertrain.transmission_efficiency)
    hotel, installed = Float32(powertrain.hotel_load), Float32(powertrain.installed_power)
    units = Float32(powertrain.unit_count)
    peak = Float32(powertrain.peak_efficiency)
    penalty = Float32(powertrain.part_load_penalty)
    fuel_price = Float32(3600fuel.price)
    hourly = Float32(time_price + (aloft ? table.wear_cost : 0.0))
    headwind, crosswind = Float32(sample.headwind), Float32(sample.crosswind^2)
    calmest, strongest = kite_limits(kite_rig(table.ship.rig), aloft)
    @inbounds @simd ivdep for i in 1:SWEEP_SPEEDS
        waves = height * (sea[1] * wave_resistance[i, period, heading] +
                          sea[2] * wave_resistance[i, period + 1, heading] +
                          sea[3] * wave_resistance[i, period, heading + 1] +
                          sea[4] * wave_resistance[i, period + 1, heading + 1])
        first_share = clamp((waves - low) * to_middle, 0.0f0, 1.0f0)
        second_share = clamp((waves - middle) * to_high, 0.0f0, 1.0f0)
        shares = (1 - first_share, first_share - second_share, second_share)
        beyond = waves - clamp(waves, low, high)
        thrust = beyond +
                 sweep_value(trims, i, thrusts, row, column, air, shares)
        rig_power = sweep_value(trims, i, powers, row, column, air, shares)
        pushed = max(thrust, 0.0f0) * thrust_factor[i]
        delivered = pushed * ideal_power_factor[i] *
                    (1 + sqrt(1 + pushed * inverse_disk_load[i])) + rig_power * transmission
        output = delivered / transmission + hotel
        load = output * units / installed
        part = 1 - load / max(ceil(load), 1.0f0)
        burn = output / (peak * (1 - penalty * part^2))
        apparent = (headwind + speeds[i])^2 + crosswind
        flies = (calmest <= apparent) & (apparent <= strongest)
        cost = (burn * fuel_price + hourly) / (3600 * speeds[i])
        costs[i] = ifelse(flies, cost, Inf32)
        loads[i] = ifelse(flies, output / installed, Inf32)
    end
    return costs
end

"""
Value `quantity` of the `trims` of a [`BurnSweep`](@ref) at its speed `i`, bilinear between
the wind and angle knots at `row` and `column` by the weights `air`, weighing the layers by
`shares`.
"""
@inline Base.@propagate_inbounds function sweep_value(trims, i, quantity, row, column, air,
        shares)
    total = 0.0f0
    Base.Cartesian.@nexprs 3 layer -> begin
        total += shares[layer] * (air[1] * trims[i, quantity, layer, row, column] +
                                  air[2] * trims[i, quantity, layer, row + 1, column] +
                                  air[3] * trims[i, quantity, layer, row, column + 1] +
                                  air[4] * trims[i, quantity, layer, row + 1, column + 1])
    end
    return total
end

"squares of the apparent winds between which `rig` flies, any where it is not `aloft`"
kite_limits(rig, aloft) = (0.0f0, Inf32)
kite_limits(rig::KiteRig, aloft) = aloft ?
    (Float32(rig.min_flight_wind^2), Float32(rig.max_wind^2)) : (0.0f0, Inf32)

"""
    cheapest_speed(costs, loads, sweep, hour_shift)

Speed [m/s] of least cost the engines hold by `loads`, an hour costing `hour_shift` [USD/h]
more than in `costs`, and its entry of `costs` [USD/m]: one of the [`BurnSweep`](@ref)
`sweep`, or, where they do not hold a cheaper next speed, the [`held_share`](@ref) of the
way to it.
"""
function cheapest_speed(costs, loads, sweep::BurnSweep, hour_shift)
    (; speeds) = sweep
    shift = Float32(hour_shift / 3600)
    best, least = 0, Inf32
    @inbounds for i in 1:SWEEP_SPEEDS
        cost = costs[i] + shift / speeds[i]
        cost < least && loads[i] <= 1 && ((best, least) = (i, cost))
    end
    best == 0 && return 0.0, Inf
    above = best < SWEEP_SPEEDS ? costs[best + 1] + shift / speeds[best + 1] : Inf32
    above < least || return Float64(speeds[best]), Float64(costs[best])
    share = held_share(loads, best)
    speed = speeds[best] + share * (speeds[best + 1] - speeds[best])
    return Float64(speed), Float64(least - share * (least - above) - shift / speed)
end

"Share of the way from speed number `i`, which the engines hold by `loads`, to the next."
function held_share(loads, i)
    i < length(loads) && isfinite(loads[i + 1]) || return 0.0f0
    loads[i + 1] <= 1 && return 1.0f0
    return (1 - loads[i]) / (loads[i + 1] - loads[i])
end

"""
    Baton

The one passage a [`relay!`](@ref) keeps to a node in one kite state: its objective [USD],
the hours since departure it gets there, the speeds [m/s] it left the node before and
arrived at, and the row and kite state (1 down, 2 aloft) it came from. Row 0 marks a kite
launched or landed at the node itself.
"""
struct Baton
    objective::Float64
    hours::Float64
    left::Float64
    arrived::Float64
    row::Int
    state::Int
end

const NO_BATON = Baton(Inf, 0.0, 0.0, 0.0, 0, 1)

"""
    Lanes

The part of a [`Corridor`](@ref) one [`relay!`](@ref) runs over: the numbers of its stages,
at each the rows `rows[k]`, for each hop from one of them to the next the rows it may shift
by, `shifts[k]`, and on how many slopes to either side of straight on hops run, `slopes`.
"""
struct Lanes
    stages::Vector{Int}
    rows::Vector{StepRange{Int, Int}}
    shifts::Vector{StepRange{Int, Int}}
    slopes::Int
end

"stages a hop of the [`wide_lanes`](@ref) spans"
const WIDE_HOP = 2

"longest hop of the [`wide_lanes`](@ref) [m], a tenth of a weather system"
const LONGEST_WIDE_HOP = 120 * NAUTICAL_MILE

"""
    wide_lanes(corridor)

[`Lanes`](@ref) over the whole `corridor`, with hops of `WIDE_HOP` stages that keep every
stage of its fixed coastal track, on every row a whole number of its reach from the centre;
[`whole_lanes`](@ref) where such hops would exceed `LONGEST_WIDE_HOP`.
"""
function wide_lanes(corridor::Corridor)
    (; reach) = corridor
    stage_count = size(corridor.lat, 1)
    WIDE_HOP * maximum(diff(corridor.along_centre)) <= LONGEST_WIDE_HOP ||
        return whole_lanes(corridor)
    fixed = [count(view(corridor.water, stage, :)) == 1 for stage in 1:stage_count]
    stages = [1]
    while last(stages) < stage_count
        coast = something(findnext(fixed, last(stages) + 1), stage_count)
        push!(stages, min(last(stages) + WIDE_HOP, coast))
    end
    centre = centre_index(corridor)
    side = (centre - 1) ÷ reach * reach
    rows = fill((centre - side):reach:(centre + side), length(stages))
    shifts = [(-reach * hop):reach:(reach * hop) for hop in diff(stages)]
    return Lanes(stages, rows, shifts, WIDE_HOP)
end

"""
    narrow_lanes(corridor, track_rows)

[`Lanes`](@ref) over every stage of `corridor` and the rows up to `BAND_WIDTH` from its row
in `track_rows`, or up to its reach where that is more, with hops that shift up to
`NARROW_FAN` rows more or less than the track.
"""
function narrow_lanes(corridor::Corridor, track_rows)
    (; reach, lateral_spacing) = corridor
    row_count = size(corridor.lat, 2)
    band = max(round(Int, min(BAND_WIDTH / lateral_spacing, row_count)), reach)
    rows = [max(row - band, 1):1:min(row + band, row_count)
            for row in track_rows]
    shifts = [max(shift - NARROW_FAN, -reach):1:min(shift + NARROW_FAN, reach)
              for shift in diff(track_rows)]
    return Lanes(collect(eachindex(track_rows)), rows, shifts, reach)
end

"[`Lanes`](@ref) over every stage, row and edge of `corridor`"
function whole_lanes(corridor::Corridor)
    (; reach) = corridor
    stage_count, row_count = size(corridor.lat)
    return Lanes(collect(1:stage_count), fill(1:1:row_count, stage_count),
        fill((-reach):1:reach, stage_count - 1), reach)
end

"""
Rows hop `k` of `lanes` shifts by on `slope` on a corridor of `reach`, `nothing` where it
does not run on that slope.
"""
function slope_shift(lanes::Lanes, k, slope, reach)
    1 <= k <= length(lanes.shifts) || return nothing
    hop_stages = lanes.stages[k + 1] - lanes.stages[k]
    shift, rest = divrem(slope * reach * hop_stages, lanes.slopes)
    return rest == 0 && shift in lanes.shifts[k] ? shift : nothing
end

"distance to either side of a track its [`narrow_lanes`](@ref) take in [m]"
const BAND_WIDTH = 34 * NAUTICAL_MILE

"rows a hop of the [`narrow_lanes`](@ref) may shift beyond the shift of their track"
const NARROW_FAN = 2

"""
    hop(corridor, stage, next_stage, row, shift)

Length [m] of the way over the edges of `corridor` from `row` of `stage` to the row `shift`
further on `next_stage`, shifting evenly, and its first and last course [rad]; length 0
where an edge is missing.
"""
function hop(corridor::Corridor, stage, next_stage, row, shift)
    (; edge_length, edge_course, reach) = corridor
    count = next_stage - stage
    total, first_course, course = 0.0, NaN, NaN
    shifted = 0
    for i in 1:count
        after = round(Int, i * shift / count)
        step = after - shifted + reach + 1
        here = row + shifted
        1 <= here <= size(edge_length, 2) && 1 <= step <= size(edge_length, 3) ||
            return 0.0, NaN, NaN
        course = edge_course[stage + i - 1, here, step]
        isnan(course) && return 0.0, NaN, NaN
        total += edge_length[stage + i - 1, here, step]
        i == 1 && (first_course = course)
        shifted = after
    end
    return total, first_course, course
end

"""
    RelayRace

What every [`relay!`](@ref) of one passage shares: the [`Corridor`](@ref), the
[`RouteTable`](@ref) with its [`BurnSweep`](@ref), the `weather`, the `departure` [h] and
`time_cost` [USD/h], and the room to run in.
"""
struct RelayRace{C <: Corridor, T <: RouteTable, W}
    corridor::C
    table::T
    sweep::BurnSweep
    weather::W
    departure::Float64
    time_cost::Float64
    "[`Baton`](@ref) at (kite state, row, stage)"
    batons::Array{Baton, 3}
    "cost per metre [USD/m] and speed [m/s] at (kite state, slope, row) of the stage left
    and of the stage reached"
    leaving::Array{NTuple{2, Float64}, 3}
    reaching::Array{NTuple{2, Float64}, 3}
    "cost per metre [USD/m] and engine load [-] at each speed of the sweep"
    costs::Vector{Float32}
    loads::Vector{Float32}
end

function RelayRace(corridor::Corridor, table::RouteTable, weather, departure, time_cost)
    stages, rows = size(corridor.lat)
    slopes = 2max(WIDE_HOP, corridor.reach) + 1
    return RelayRace(corridor, table,
        BurnSweep(table.speeds, table.slices, table.table.flown_thrust.knots[4]), weather,
        Float64(departure), Float64(time_cost), fill(NO_BATON, 2, rows, stages),
        fill((Inf, 0.0), 2, slopes, rows), fill((Inf, 0.0), 2, slopes, rows),
        zeros(Float32, SWEEP_SPEEDS), zeros(Float32, SWEEP_SPEEDS))
end

"kite states of the ship of `race`"
kite_states(race::RelayRace) = has_kite(race.table) ? (1:2) : (1:1)

"""
    price_node!(node_costs, race, lanes, k, row, hours, hourly)

Set `node_costs` at `row` of stage number `k` of `lanes` to the cost per metre and the speed
that make each course through it cheapest at `hours` [h] since departure, an hour being
worth `hourly` [USD/h]. Returns the cost of a launch there [USD], `Inf` where none is
possible, and whether a kite can land.
"""
function price_node!(node_costs, race::RelayRace, lanes::Lanes, k, row, hours, hourly)
    (; corridor, table, sweep, weather, costs, loads, time_cost) = race
    ship_table = table.table
    stage = lanes.stages[k]
    lat, lon = corridor.lat[stage, row], corridor.lon[stage, row]
    time = race.departure + hours
    wind_10m, sea = wind(weather, lat, lon, time), waves(weather, lat, lon, time)
    aloft_wind = kite_wind(weather, ship_table, lat, lon, time, wind_10m)
    launch, landable = Inf, false
    least = Inf
    for slope in (-lanes.slopes):lanes.slopes
        step = slope + lanes.slopes + 1
        node_costs[1, step, row] = node_costs[2, step, row] = (Inf, 0.0)
        course = node_course(corridor, lanes, k, row, slope)
        isnan(course) && continue
        sample = EdgeSample(ship_table, wind_10m, sea, course; kite_wind=aloft_wind)
        for state in kite_states(race)
            sweep_costs!(costs, loads, sweep, ship_table, sample, state, time_cost)
            speed, cost = cheapest_speed(costs, loads, sweep, hourly - time_cost)
            node_costs[state, step, row] = (cost, speed)
        end
        has_kite(table) || continue
        (stowed, stowed_speed), (flown, speed) = node_costs[1, step, row],
        node_costs[2, step, row]
        (; headwind, crosswind) = sample
        landable |= isfinite(stowed) &&
                    kite_landable(ship_table, stowed_speed, headwind, crosswind, sea[1])
        flown < least && kite_launchable(ship_table, speed, headwind, crosswind, sea[1]) ||
            continue
        least = flown
        handling = isfinite(stowed) ? max(stowed - flown, 0.0) * 3600speed : 0.0
        launch = ship_table.cycle_cost + ship_table.handling_hours * handling
    end
    return launch, landable
end

"""
Course [rad] through `row` of stage number `k` of `lanes` on `slope`: that of the hop
leaving it, or of the hop reaching it where none leaves; `NaN` without either.
"""
function node_course(corridor, lanes::Lanes, k, row, slope)
    (; stages) = lanes
    shift = slope_shift(lanes, k, slope, corridor.reach)
    if !isnothing(shift)
        _, course, _ = hop(corridor, stages[k], stages[k + 1], row, shift)
        isnan(course) || return course
    end
    shift = slope_shift(lanes, k - 1, slope, corridor.reach)
    isnothing(shift) && return NaN
    return last(hop(corridor, stages[k - 1], stages[k], row - shift, shift))
end

"""
    relay!(race, lanes, delay)

The passage a relay over `lanes` finds. Each stage hands its [`Baton`](@ref)s on to the
next: a node keeps, for each kite state, the one passage that is cheapest there once every
hour it took is charged `delay` [USD/h] of its stage on top of its cost, and sails on from
the time that passage arrived. Weather is read once per node, at that time, and each hop
costs the mean of the cheapest costs per metre at its ends. Returns the row, hours since
departure and speed [m/s] at every stage and whether the kite flies there, or `nothing`.
"""
function relay!(race::RelayRace, lanes::Lanes, delay)
    (; corridor, batons, leaving, reaching, time_cost) = race
    (; stages, rows) = lanes
    centre = centre_index(corridor)
    batons[:, :, 1] .= Ref(NO_BATON)
    batons[1, centre, 1] = Baton(0.0, 0.0, 0.0, 0.0, 0, 1)
    change = price_node!(leaving, race, lanes, 1, centre, 0.0, time_cost + delay[1])
    change_kite!(race, 1, centre, change...)
    for k in 2:length(stages)
        for row in rows[k]
            reach_node!(race, lanes, delay, k, row, leaving, reaching)
        end
        leaving, reaching = reaching, leaving
    end
    isfinite(batons[1, centre, end].objective) || return nothing
    return run_track(race, lanes)
end

"The hops of the [`relay!`](@ref) `race` that reach `row` of stage number `k` of `lanes`."
function reach_node!(race::RelayRace, lanes::Lanes, delay, k, row, leaving, reaching)
    (; corridor, batons, time_cost) = race
    (; stages, rows, shifts, slopes) = lanes
    from_stage, stage = stages[k - 1], stages[k]
    batons[1, row, stage] = batons[2, row, stage] = NO_BATON
    corridor.water[stage, row] || return nothing
    late = delay[stage]
    hop_scale = corridor.reach * (stage - from_stage)
    reached = Inf
    hours = 0.0
    for shift in shifts[k - 1]
        from = row - shift
        from in rows[k - 1] || continue
        step = shift * slopes ÷ hop_scale + slopes + 1
        for state in kite_states(race)
            baton = batons[state, from, from_stage]
            cost, speed = leaving[state, step, from]
            isfinite(baton.objective) && isfinite(cost) || continue
            distance, _ = hop(corridor, from_stage, stage, from, shift)
            distance > 0 || continue
            arrival = baton.hours + distance / 3600speed
            total = baton.objective + distance * cost + late * arrival
            total < reached && ((reached, hours) = (total, arrival))
        end
    end
    isfinite(reached) || return nothing
    change = price_node!(reaching, race, lanes, k, row, hours, time_cost + late)
    for shift in shifts[k - 1]
        from = row - shift
        from in rows[k - 1] || continue
        step = shift * slopes ÷ hop_scale + slopes + 1
        for state in kite_states(race)
            baton = batons[state, from, from_stage]
            cost, speed = leaving[state, step, from]
            end_cost, end_speed = reaching[state, step, row]
            isfinite(baton.objective) && isfinite(cost) && isfinite(end_cost) || continue
            distance, _ = hop(corridor, from_stage, stage, from, shift)
            distance > 0 || continue
            arrival = Baton(baton.objective + distance * (cost + end_cost) / 2,
                baton.hours + distance * (1 / speed + 1 / end_speed) / 7200, speed,
                end_speed, from, state)
            handed_total(arrival, late) < handed_total(batons[state, row, stage], late) &&
                (batons[state, row, stage] = arrival)
        end
    end
    change_kite!(race, stage, row, change...)
    return nothing
end

"objective of `baton` [USD] with each of its hours charged `late` [USD/h] more"
handed_total(baton::Baton, late) = baton.objective + late * baton.hours

"""
Launch the kite at `row` of `stage` at the cost `launch` [USD] where that beats arriving
with it aloft, or land it where it is `landable` and that beats arriving with it down.
"""
function change_kite!(race::RelayRace, stage, row, launch, landable)
    (; batons) = race
    down, up = batons[1, row, stage], batons[2, row, stage]
    if down.objective + launch < up.objective
        batons[2, row, stage] = Baton(down.objective + launch, down.hours, 0.0, 0.0, 0, 1)
    elseif landable && up.objective < down.objective
        batons[1, row, stage] = Baton(up.objective, up.hours, 0.0, 0.0, 0, 2)
    end
    return nothing
end

"""
Row and hours since departure at each stage of a corridor, and the speed [m/s] and whether
the kite flies on the edge after each but the last.
"""
const Track = @NamedTuple begin
    rows::Vector{Int}
    hours::Vector{Float64}
    speeds::Vector{Float64}
    flying::Vector{Bool}
end

"The [`Track`](@ref) of the passage that won the [`relay!`](@ref) `race` over `lanes`."
function run_track(race::RelayRace, lanes::Lanes)
    (; corridor, batons) = race
    (; stages) = lanes
    stage_count = size(corridor.lat, 1)
    rows, hours = zeros(Int, stage_count), zeros(stage_count)
    speeds, flying = zeros(stage_count - 1), fill(false, stage_count - 1)
    row, state = centre_index(corridor), 1
    rows[end], hours[end] = row, batons[1, row, end].hours
    for k in length(stages):-1:2
        baton = batons[state, row, stages[k]]
        if baton.row == 0
            state = baton.state
            baton = batons[state, row, stages[k]]
        end
        from_stage, stage = stages[k - 1], stages[k]
        shift = row - baton.row
        start = batons[baton.state, baton.row, from_stage].hours
        for stage_between in from_stage:(stage - 1)
            share = (stage_between - from_stage) / (stage - from_stage)
            rows[stage_between] = baton.row + round(Int, share * shift)
            hours[stage_between] = start + share * (baton.hours - start)
            speeds[stage_between] = share < 0.5 && stage - from_stage > 1 ? baton.left :
                                    stage - from_stage > 1 ? baton.arrived :
                                    (baton.left + baton.arrived) / 2
            flying[stage_between] = baton.state == 2
        end
        row, state = baton.row, baton.state
    end
    return (; rows, hours, speeds, flying)
end

"hours a track is sailed earlier and later to measure the [`lateness_costs`](@ref) on it"
const DELAY_PROBE_HOURS = 8.0

"""
    lateness_costs(race, track)

What arriving one hour later at each stage of `track` adds to the cost still to come
[USD/h], the hour itself left out: the rate at which the cost of the edges ahead, sailed at
the track's speeds and kite states, changes between `DELAY_PROBE_HOURS` earlier and later.
Never so far below zero that an hour saved would cost money.
"""
function lateness_costs(race::RelayRace, track)
    costs = zeros(length(track.rows))
    ahead = 0.0
    for stage in (length(costs) - 1):-1:1
        middle = (track.hours[stage] + track.hours[stage + 1]) / 2
        change = (edge_cost(race, track, stage, middle + DELAY_PROBE_HOURS) -
                  edge_cost(race, track, stage, middle - DELAY_PROBE_HOURS)) /
                 2DELAY_PROBE_HOURS
        isfinite(change) && (ahead += change)
        costs[stage] = max(ahead, -race.time_cost)
    end
    return costs
end

"""
Cost [USD] of the edge of `track` that leaves `stage`, met `hours` after departure at the
track's speed or the highest one below it the ship can hold; `Inf` where it holds none.
"""
function edge_cost(race::RelayRace, track, stage, hours)
    (; corridor, table, sweep, weather, costs, loads, time_cost) = race
    row, next = track.rows[stage], track.rows[stage + 1]
    lat, lon = edge_point(corridor, stage, row, next, 0.5)
    distance, course, _ = hop(corridor, stage, stage + 1, row, next - row)
    sample = EdgeSample(table.table, weather, lat, lon, race.departure + hours, course)
    sweep_costs!(costs, loads, sweep, table.table, sample, 1 + track.flying[stage],
        time_cost)
    (; index, upper) = KnotWeight(sweep.speeds, track.speeds[stage])
    held = findlast(<=(1), view(loads, 1:index))
    isnothing(held) && return Inf
    share = min(held == index ? upper : 1.0, held_share(loads, held))
    share == 0 && return distance * Float64(costs[held])
    return distance * Float64((1 - share) * costs[held] + share * costs[held + 1])
end

"""
    SailedLeg

A track sailed as far as one stage: its cost [USD] and tallies so far, the hours since
departure, the time slot and the kite state (1 down, 2 aloft) the stage before was left in,
the speed number commanded from there, the kite's [`summary_mode`](@ref) since, and the
total [USD] it is chosen by.
"""
struct SailedLeg
    tally::EdgeTally
    hours::Float64
    slot::Int
    state::Int
    speed_index::Int
    mode::Int
    total::Float64
end

const UNREACHED = SailedLeg(NO_TALLY, 0.0, 0, 0, 0, STOWED, Inf)
const IN_PORT = SailedLeg(EdgeTally(0.0, 0.0, 0.0, 0, 0), 0.0, 0, 0, 0, STOWED, 0.0)

"steps, in routing speeds, the search for the cheapest commanded speed of an edge moves by"
const SAIL_SPEED_STEPS = (8, 3, 1)

"hours before and after a track's own in which [`sail_track`](@ref) keeps an arrival each"
const SAIL_SLOTS = 3

"""
    Sailing

One [`sail_track`](@ref) of a `track` under way: its [`SailedLeg`](@ref)s at (slot, kite
state, stage), the [`SailedPoint`](@ref)s of the edge in hand, and for each speed number the
hours and cost [USD] of that edge, `NaN` where not yet tried.
"""
struct Sailing{R <: RelayRace, T}
    race::R
    track::T
    delay::Vector{Float64}
    arrivals::Array{SailedLeg, 3}
    points::Vector{SailedPoint}
    hours::Vector{Float64}
    costs::Vector{Float64}
end

function Sailing(race::RelayRace, track, delay)
    speed_count = length(race.table.speeds)
    arrivals = fill(UNREACHED, 2SAIL_SLOTS + 1, 2, length(track.rows))
    arrivals[SAIL_SLOTS + 1, 1, 1] = IN_PORT
    return Sailing(race, track, delay, arrivals, SailedPoint[], fill(NaN, speed_count),
        fill(NaN, speed_count))
end

"""
    sail_track(race, track, delay)

The cheapest [`Leg`](@ref) found of sailing the rows of `track` by [`sail_edge!`](@ref) and
[`kite_passage`](@ref). To each stage and kite state it keeps the cheapest arrival in each
of the hours up to `SAIL_SLOTS` before and after the track's own, the outermost taking all
beyond, each chosen by its cost with its hours charged the `delay` [USD/h] of its stage on
top of the time cost; `nothing` where an edge cannot be sailed.
"""
function sail_track(race::RelayRace, track, delay)
    sailing = Sailing(race, track, delay)
    (; arrivals) = sailing
    for stage in 1:(length(track.rows) - 1), state in kite_states(race),
        slot in axes(arrivals, 1)

        isfinite(arrivals[slot, state, stage].total) &&
            sail_on!(sailing, stage, state, slot)
    end
    return sailed_leg(sailing)
end

"The [`Leg`](@ref) of the cheapest arrival in port of a `sailing`, `nothing` without one."
function sailed_leg(sailing::Sailing)
    (; race, track, arrivals) = sailing
    (; corridor, time_cost) = race
    stage_count = length(track.rows)
    slot = argmin(slot -> arrivals[slot, 1, end].total, axes(arrivals, 1))
    (; tally, hours, total) = arrivals[slot, 1, end]
    isfinite(total) || return nothing
    path = Vector{NTuple{5, Float64}}(undef, stage_count)
    aloft = fill(false, stage_count)
    state = 1
    for stage in stage_count:-1:1
        row, arrival = track.rows[stage], arrivals[slot, state, stage]
        speed = stage == 1 ? 0.0 : race.table.speeds[arrival.speed_index]
        path[stage] = (corridor.lat[stage, row], corridor.lon[stage, row], arrival.hours,
            speed, arrival.mode)
        aloft[stage] = state == 2
        (; slot, state) = arrival
    end
    return Leg(tally.energy, tally.flight_hours, tally.launches, tally.forced_landings,
        hours, edge_objective(tally.cost, hours, (; time=time_cost)), path, aloft,
        zeros(stage_count))
end

"""
    sail_on!(sailing, stage, state, slot)

Sail the edge that leaves `stage` from the arrival of `sailing` in `slot` and kite `state`,
searching the cheapest commanded speed by `SAIL_SPEED_STEPS` from the two either side of the
one that arrives at the track's hour, every speed tried handing on its arrivals.
"""
function sail_on!(sailing::Sailing, stage, state, slot)
    (; race, track, delay, arrivals, hours, costs) = sailing
    (; corridor, table, weather, departure, time_cost) = race
    row = track.rows[stage]
    step = lateral_step(corridor, row, track.rows[stage + 1])
    left = track.hours[stage + 1] - arrivals[slot, state, stage].hours
    start = EdgeSample(table.table, weather, corridor, stage, row, step, 0.0,
        departure + arrivals[slot, state, stage].hours)
    fill!(costs, NaN)
    sail(speed_index) = isnan(costs[speed_index]) &&
                        sail_at!(sailing, start, stage, state, slot, step, speed_index)
    speed = corridor.edge_length[stage, row, step] / 3600max(left, eps())
    on_time = clamp(searchsortedfirst(table.speeds, speed), 2, length(costs))
    sail(on_time - 1)
    hourly = time_cost + delay[stage + 1]
    cheapest_command(length(costs), on_time) do speed_index
        sail(speed_index)
        costs[speed_index] + hourly * hours[speed_index]
    end
    return nothing
end

"""
Speed number of least `total(speed_index)` of `count`, searched from number `best` by
`SAIL_SPEED_STEPS`; of equal totals the lowest, as a speed the engines cannot hold is sailed
as the one below it.
"""
function cheapest_command(total, count, best)
    least = total(best)
    while !isfinite(least) && best > 1
        best = max(best - first(SAIL_SPEED_STEPS), 1)
        least = total(best)
    end
    for step_size in SAIL_SPEED_STEPS, move in (-step_size, step_size)
        while 1 <= best + move <= count
            trial = total(best + move)
            trial < least || trial == least && move < 0 || break
            best, least = best + move, trial
        end
    end
    return best
end

"""
Sail the edge `step` that leaves `stage` from the arrival of `sailing` in `slot` and kite
`state` at commanded speed number `speed_index`: note its hours and its cost [USD] in the
cheaper kite state at its end, and keep each arrival that beats the one in its slot.
"""
function sail_at!(sailing::Sailing, start, stage, state, slot, step, speed_index)
    (; race, track, delay, arrivals, points) = sailing
    (; corridor, table, weather, departure, time_cost) = race
    before = arrivals[slot, state, stage]
    aloft = state == 2
    hours = sail_edge!(points, start, table, weather, corridor, stage, track.rows[stage],
        step, departure + before.hours, speed_index, aloft)
    sailing.hours[speed_index] = hours
    sailing.costs[speed_index] = Inf
    isfinite(hours) || return nothing
    prices = (; fuel=table.table.ship.fuel.price, time=time_cost)
    elapsed = before.hours + hours
    end_slot = SAIL_SLOTS + 1 + round(Int, clamp(elapsed - track.hours[stage + 1],
        -SAIL_SLOTS, SAIL_SLOTS))
    for (end_state, edge) in enumerate(kite_passage(table, points, aloft, prices))
        isfinite(edge.cost) || continue
        sailing.costs[speed_index] = min(sailing.costs[speed_index], edge.cost)
        tally = joined(before.tally, edge)
        total = edge_objective(tally.cost, elapsed, prices) + delay[stage + 1] * elapsed
        total < arrivals[end_slot, end_state, stage + 1].total || continue
        arrivals[end_slot, end_state, stage + 1] = SailedLeg(tally, elapsed, slot, state,
            speed_index, summary_mode(edge, hours), total)
    end
    return nothing
end

"tallies of two stretches sailed one after the other"
joined(first::EdgeTally, second::EdgeTally) = EdgeTally(first.cost + second.cost,
    first.energy + second.energy, first.flight_hours + second.flight_hours,
    first.launches + second.launches, first.forced_landings + second.forced_landings)

"""
Track of `leg` along the rows of `track`, at the leg's own hours, speeds and kite states.
"""
sailed_track(leg::Leg, track) = (; track.rows, hours=[point[3] for point in leg.path],
    speeds=[point[4] for point in leg.path[2:end]], flying=leg.aloft[2:end])

"""
guesses of what an hour is worth over the ship's time cost [-] that [`relay_route`](@ref)
starts from: a hurried ship and a patient one meet other weather
"""
const HOUR_GUESSES = Tuple(2.0 .^ (-2:0.5:2))

"guesses [-] added where a storm stops one of `HOUR_GUESSES`: a ship may outrun it"
const OUTRUNNING_GUESSES = Tuple(2.0 .^ (2.5:0.5:3))

"""
guesses [-] halfway between those, added at the departure a ship chooses in a storm, where
passages that differ little at first end far apart
"""
const CLOSER_GUESSES = Tuple(2.0 .^ (-1.75:0.5:2.75))

"rounds in a row without a cheaper passage after which a route has settled"
const IDLE_ROUNDS = 2

"most rounds a route is given to settle"
const MOST_ROUNDS = 12

"""
    SearchRound

One search of a [`relay_route`](@ref), as [`forecast_route`](@ref) records it. Its place at
a stage is a row of the corridor searched, `(lat[stage, row], lon[stage, row])`. The round
of least `objective` found the passage returned, unless the ship waited in port or keeps a
schedule.
"""
struct SearchRound
    "departure searched from [h]"
    departure::Float64
    "what an hour was worth over the time cost in the first search from this guess [-]"
    guess::Float64
    "0 for the first search from a guess, over the whole corridor, then counting up"
    round::Int
    "rows searched at each stage"
    searched::Vector{StepRange{Int, Int}}
    "what arriving an hour later was taken to cost at each stage, beyond the hour [USD/h]"
    assumed::Vector{Float64}
    "the [`Track`](@ref) found, as sailed where `objective` is finite"
    track::Track
    "[`lateness_costs`](@ref) along `track` [USD/h]"
    measured::Vector{Float64}
    "objective of `track` as sailed [USD], `Inf` where it cannot be sailed"
    objective::Float64
end

"""
A passage as sailed, `nothing` where its track cannot be, the [`Track`](@ref) then, as
sailed where it was, and the costs of lateness [USD/h] it was found and sailed with.
"""
const Passage = @NamedTuple begin
    leg::Union{Leg, Nothing}
    track::Track
    delay::Vector{Float64}
end

"objective of a `Passage` [USD], `Inf` without one or where it cannot be sailed"
passage_cost(::Nothing) = Inf
passage_cost(passage::Passage) = isnothing(passage.leg) ? Inf : passage.leg.objective

"The `Passage` of sailing `track` by [`sail_track`](@ref) at the costs of lateness `delay`."
function sailed_passage(race::RelayRace, track, delay)
    leg = sail_track(race, track, delay)
    return Passage((leg, isnothing(leg) ? track : sailed_track(leg, track), delay))
end

"""
    relay_route(corridor, table, weather, departure; time_cost, arrival_by=Inf,
                rounds=nothing, guesses=HOUR_GUESSES, if_stopped=OUTRUNNING_GUESSES)

Cheapest passage of the [`RouteTable`](@ref) `table`'s ship through `corridor` on the known
`weather` from `departure` [h], as a [`Leg`](@ref): the cheapest of the
[`guessed_passages`](@ref) from `guesses`, and from the guesses `if_stopped` where the
weather stopped a first search of those, `nothing` where none leaves port at `departure`;
and whether it stopped any. With a finite `arrival_by` [h] the hour is worth what brings the
ship in by then, or as early as it can. A vector `rounds` receives a [`SearchRound`](@ref)
per search from the guesses.
"""
function relay_route(corridor::Corridor, table::RouteTable, weather, departure; time_cost,
        arrival_by=Inf, rounds=nothing, guesses=HOUR_GUESSES,
        if_stopped=OUTRUNNING_GUESSES)
    race = RelayRace(corridor, table, weather, departure, time_cost)
    best, stopped = nothing, false
    for guess in (guesses..., if_stopped...)
        guess in if_stopped && !stopped && break
        first, settled = guessed_passages(race, guess, rounds)
        stopped |= !isfinite(passage_cost(first))
        best = argmin(passage_cost, (best, first, settled))
    end
    isfinite(passage_cost(best)) || return nothing, true
    return isinf(arrival_by) ? best.leg : on_schedule(race, best, arrival_by), stopped
end

"""
    guessed_passages(race, guess, rounds=nothing)

The `Passage` on the track of the [`relay!`](@ref) over the whole corridor with an hour
worth `guess` times its cost, and the one [`settled_passage`](@ref) makes of it, each
`nothing` where there is none.
"""
function guessed_passages(race::RelayRace, guess, rounds=nothing)
    (; corridor) = race
    delay = evenly_priced(race, guess)
    track = relay!(race, wide_lanes(corridor), delay)
    isnothing(track) && return nothing, nothing
    first = sailed_passage(race, track, delay)
    record!(rounds, race, guess, 0, whole_lanes(corridor).rows, first)
    return first, settled_passage(race, first.track, delay; guess, rounds)
end

"""
    settled_passage(race, track, delay; guess=1.0, rounds=nothing)

The cheapest `Passage` of rounds that start from `track`, found with lateness costing
`delay` [USD/h] at each stage. Each round measures the [`lateness_costs`](@ref) along the
last track, moves `delay` halfway to them, searches the [`narrow_lanes`](@ref) around that
track by [`relay!`](@ref) and sails the track it finds by [`sail_track`](@ref), or the last
one again where the search gets stuck before any was sailed. The route has settled after
`IDLE_ROUNDS` that find nothing cheaper. Returns `nothing` where no round reaches port.
"""
function settled_passage(race::RelayRace, track::Track, delay; guess=1.0, rounds=nothing)
    best, idle = nothing, 0
    for round in 1:MOST_ROUNDS
        delay = (delay .+ lateness_costs(race, track)) ./ 2
        lanes = narrow_lanes(race.corridor, track.rows)
        found = relay!(race, lanes, delay)
        isnothing(found) && !isnothing(best) && break
        passage = sailed_passage(race, something(found, track), delay)
        (; track) = passage
        record!(rounds, race, guess, round, lanes.rows, passage)
        cheaper = passage_cost(passage) < passage_cost(best)
        cheaper && (best = passage)
        idle = cheaper ? 0 : idle + 1
        idle == IDLE_ROUNDS && break
    end
    return best
end

"Push the [`SearchRound`](@ref) that found `passage` to `rounds`, if there is any."
record!(::Nothing, race, guess, round, searched, passage) = nothing
function record!(rounds, race, guess, round, searched, passage)
    (; track, delay) = passage
    push!(rounds, SearchRound(race.departure, guess, round, searched, delay, track,
        lateness_costs(race, track), passage_cost(passage)))
    return nothing
end

"cost of lateness [USD/h] at every stage that makes an hour worth `guess` times its cost"
evenly_priced(race::RelayRace, guess) =
    fill((guess - 1) * race.time_cost, size(race.corridor.lat, 1))

"""
[`route_corridors`](@ref) `scale` of the paper's passages on known weather. A
[`relay!`](@ref) launches, lands and changes speed at stages alone, which costs a kite more
than the other rigs; stages closer together still gain nothing.
"""
const KNOWN_WEATHER_SCALE = 0.25

"""
    known_route(corridor, table, weather, departure; time_cost, arrival_by=Inf,
                rounds=nothing)

The [`Leg`](@ref) of [`relay_route`](@ref). While the weather stops a search, the ship may
also wait in port, kite down on its hotel load, `FORECAST_INTERVAL` at a time up to
`LONGEST_HOLD`, and the best of these departures is relayed again from `CLOSER_GUESSES`.
Where none gets through it waits on for the first that does, `nothing` where none leaves
within `MAX_LEG_HOURS`. A vector `rounds` receives the [`SearchRound`](@ref)s of the relays.
"""
function known_route(corridor::Corridor, table::RouteTable, weather, departure; time_cost,
        arrival_by=Inf, rounds=nothing)
    best, storm = nothing, false
    for held in 0.0:FORECAST_INTERVAL:MAX_LEG_HOURS
        held > LONGEST_HOLD && !isnothing(best) && break
        leg, stopped = relay_route(corridor, table, weather, departure + held; time_cost,
            arrival_by=arrival_by - held, rounds)
        best = better_departure(best, leg, held, table, arrival_by, time_cost)
        stopped || break
        storm = true
    end
    storm && !isnothing(best) || return best
    held = first(best.held)
    leg, _ = relay_route(corridor, table, weather, departure + held; time_cost,
        arrival_by=arrival_by - held, rounds, guesses=CLOSER_GUESSES, if_stopped=())
    return better_departure(best, leg, held, table, arrival_by, time_cost)
end

"""
    resailed_leg(leg, corridor, table, weather, departure; time_cost, arrival_by=Inf)

The [`Leg`](@ref) of the [`settled_passage`](@ref) that starts from the track of `leg`,
another ship's through `corridor` from `departure` [h], after the same wait in port;
`nothing` where none reaches port.
"""
function resailed_leg(leg::Leg, corridor::Corridor, table::RouteTable, weather, departure;
        time_cost, arrival_by=Inf)
    held = first(leg.held)
    race = RelayRace(corridor, table, weather, departure + held, time_cost)
    passage = settled_passage(race, leg_track(leg, corridor, held),
        evenly_priced(race, 1.0))
    isfinite(passage_cost(passage)) || return nothing
    sailed = isinf(arrival_by) ? passage.leg :
             on_schedule(race, passage, arrival_by - held)
    return after_hold(sailed, held, table, time_cost)
end

"the [`Track`](@ref) of `leg` along all of `corridor`, which waited `held` hours in port"
function leg_track(leg::Leg, corridor::Corridor, held)
    rows = [nearest_lateral(corridor, stage, point[1], point[2])
            for (stage, point) in enumerate(leg.path)]
    track = sailed_track(leg, (; rows))
    track.hours[2:end] .-= held
    return track
end

"""
The [`punctual`](@ref) one of the passages `best` and `leg` after `held` hours in port,
either of them `nothing` where there is none.
"""
better_departure(best, ::Nothing, held, table, arrival_by, time_cost) = best
function better_departure(best, leg::Leg, held, table, arrival_by, time_cost)
    waited = after_hold(leg, held, table, time_cost)
    return isnothing(best) ? waited : punctual(best, waited, arrival_by, time_cost)
end

"`leg` after `held` hours in port on the hotel load of the ship of `table`"
function after_hold(leg::Leg, held, table::RouteTable, time_cost)
    held == 0 && return leg
    (; ship) = table.table
    energy = 3600held * fuel_power(ship.powertrain, 0.0)
    path = [(lat, lon, i == 1 ? 0.0 : hours + held, speed, mode)
            for (i, (lat, lon, hours, speed, mode)) in enumerate(leg.path)]
    objective = leg.objective + edge_objective(energy * ship.fuel.price, held,
        (; time=time_cost))
    return with_changed(leg; fuel_energy=leg.fuel_energy + energy, objective, path,
        duration=leg.duration + held, held=[held; leg.held[2:end]])
end

"searches for the worth of an hour that brings a ship in on time"
const SCHEDULE_TRIALS = 8

"least and most an hour is worth to a ship on a schedule over its time cost [-]"
const SCHEDULE_LIMITS = (0.01, 30.0)

"""
    on_schedule(race, passage, arrival_by)

The [`Leg`](@ref) of least fuel and rig cost among those that arrive by `arrival_by` [h], or
the earliest where none does, that `passage` settles to as the worth of an hour is halved
in on the arrival; its objective charges the hours it takes at the ship's time cost.
"""
function on_schedule(race::RelayRace, passage, arrival_by)
    least, most = log.(SCHEDULE_LIMITS)
    worth, best, near = 0.0, passage.leg, passage
    for _ in 1:SCHEDULE_TRIALS
        arrival_by - SCHEDULE_SLACK < best.duration <= arrival_by && break
        near.leg.duration > arrival_by ? (least = worth) : (most = worth)
        worth = (least + most) / 2
        hurried = with_changed(race; time_cost=exp(worth) * race.time_cost)
        found = settled_passage(hurried, near.track, near.delay)
        isnothing(found) && break
        near = found
        best = punctual(best, retimed(near.leg, race.time_cost, hurried.time_cost),
            arrival_by, race.time_cost)
    end
    return best
end

"how long before its schedule a ship may arrive without a search for a slower passage [h]"
const SCHEDULE_SLACK = 1.0

"`leg` with its objective charging its hours at `time_cost` rather than `charged` [USD/h]"
retimed(leg::Leg, time_cost, charged) =
    with_changed(leg; objective=leg.objective + (time_cost - charged) * leg.duration)

"""
Of two [`Leg`](@ref)s the one arriving by `arrival_by` [h], of both the one of less fuel and
rig cost, of neither the earlier; with an infinite `arrival_by` the one of least objective.
"""
function punctual(first::Leg, second::Leg, arrival_by, time_cost)
    late = (first.duration > arrival_by, second.duration > arrival_by)
    late == (true, true) && return second.duration < first.duration ? second : first
    late[1] != late[2] && return late[1] ? second : first
    paid_hour = isinf(arrival_by) ? 0.0 : time_cost
    cost(leg) = leg.objective - paid_hour * leg.duration
    return cost(second) < cost(first) ? second : first
end
