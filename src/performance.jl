# SPDX-FileCopyrightText: 2026 Bart van de Lint
# SPDX-License-Identifier: AGPL-3.0-or-later

"""
    KnotWeight

Interval of a knot vector that holds a value: the index of its lower knot and the
linear interpolation weights of the lower and the upper knot.
"""
struct KnotWeight
    index::Int
    lower::Float64
    upper::Float64
end

"""
    Knots(values)

Ascending knot vector with what [`KnotWeight`](@ref) needs to place a value without a
search: the reciprocal width of each interval, and the interval holding the start of each
step of the narrowest width from the first knot.
"""
struct Knots <: AbstractVector{Float64}
    values::Vector{Float64}
    "reciprocal of the width of each interval"
    inverse_widths::Vector{Float64}
    "reciprocal of the narrowest interval's width"
    inverse_step::Float64
    "interval holding the start of each step of the narrowest width from the first knot"
    step_intervals::Vector{Int}
end

function Knots(values::AbstractVector)
    values = collect(Float64, values)
    widths = diff(values)
    step = minimum(widths)
    starts = first(values) .+ step .* (0:floor(Int, (last(values) - first(values)) / step))
    return Knots(values, inv.(widths), inv(step),
        [min(searchsortedlast(values, start), length(widths)) for start in starts])
end

Base.size(knots::Knots) = size(knots.values)
Base.@propagate_inbounds Base.getindex(knots::Knots, i::Int) = knots.values[i]

"""
    KnotWeight(knots, value)

Weights of `value` in the sorted `knots`, held at the end knot beyond the grid; a value
on an interior knot lies at the top of the interval below it, and all weight lies on the
one knot of a grid of one.
"""
function KnotWeight(knots::AbstractVector, value)
    isone(length(knots)) && return KnotWeight(1, 1.0, 0.0)
    value = clamp(value, first(knots), last(knots))
    i = clamp(searchsortedfirst(knots, value) - 1, 1, length(knots) - 1)
    fraction = (value - knots[i]) / (knots[i + 1] - knots[i])
    return KnotWeight(i, 1 - fraction, fraction)
end

function KnotWeight(knots::Knots, value)
    (; values, step_intervals) = knots
    value = min(max(first(values), value), last(values))
    step = clamp(unsafe_trunc(Int, (value - first(values)) * knots.inverse_step) + 1, 1,
        length(step_intervals))
    i = interval_index(values, value, step_intervals[step])
    fraction = (value - values[i]) * knots.inverse_widths[i]
    return KnotWeight(i, 1 - fraction, fraction)
end

"""
    interval_index(knots, value, i)

Number of `knots` below `value`, clamped to the intervals of `knots`: the index
`searchsortedfirst(knots, value) - 1` would give, searched from interval `i`.
"""
function interval_index(knots::Vector{Float64}, value, i)
    last_interval = length(knots) - 1
    while i < last_interval && knots[i + 1] < value
        i += 1
    end
    while i > 1 && knots[i] >= value
        i -= 1
    end
    return i
end

"""
    LinearTable

Values on a grid of three or four knot vectors, interpolated linearly in each dimension and
held flat beyond the grid.
"""
struct LinearTable{N}
    knots::NTuple{N, Knots}
    values::Array{Float64, N}
end

LinearTable(knots::NTuple{N, AbstractVector}, values::Array{Float64, N}) where {N} =
    LinearTable(map(Knots, knots), values)

"""
    knot_ends(weight)

The lower and the upper knot of the [`KnotWeight`](@ref) `weight`, each as its index and
weight.
"""
knot_ends(weight::KnotWeight) =
    ((weight.index, weight.lower), (weight.index + 1, weight.upper))

"""
    line_value(values, weight)

Linear interpolation of the vector `values` at the [`KnotWeight`](@ref) `weight`.
"""
line_value(values, weight::KnotWeight) =
    weight.lower * values[weight.index] + weight.upper * values[weight.index + 1]

"""
    layer_value(values, y, z, layer)

Trilinear interpolation of the three-dimensional array `values` at the
[`KnotWeight`](@ref)s `y`, `z` and `layer` of its dimensions, by [`plane_value`](@ref) on
the two layers around `layer`; its entries are numbers or tuples of numbers.
"""
layer_value(values, y::KnotWeight, z::KnotWeight, layer::KnotWeight) =
    map((upper, lower) -> layer.upper * upper + layer.lower * lower,
        plane_value(values, y, z, layer.index + 1), plane_value(values, y, z, layer.index))

"""
    plane_value(values, y, z, layer...)

Bilinear interpolation of the matrix `values`, or of its `layer` along a third dimension,
at the [`KnotWeight`](@ref)s `y` and `z` of its rows and columns; its entries are numbers
or tuples of numbers.
"""
function plane_value(values, y::KnotWeight, z::KnotWeight, layer...)
    j, k = y.index, z.index
    corners = @inbounds (values[j + 1, k + 1, layer...], values[j + 1, k, layer...],
        values[j, k + 1, layer...], values[j, k, layer...])
    return map((upper_upper, upper_lower, lower_upper, lower_lower) ->
            y.upper * (z.upper * upper_upper + z.lower * upper_lower) +
            y.lower * (z.upper * lower_upper + z.lower * lower_lower), corners...)
end

"""
    PerformanceTable

Propeller thrust a ship needs, tabulated for fast lookup during routing: over (speed
through the water, 10 m true wind, true wind angle, added resistance of waves) with the rig
flown at its best trim and with any kite stowed, the [`standing_rig`](@ref) then at its
best trim, and the added resistance in waves per unit significant wave height squared over
(speed, peak period, wave heading). The trim works against the added resistance as well
as the calm-water one, so a rig with thrust to spare puts it against the waves; waves do
not change the rig forces themselves.
"""
struct PerformanceTable{S}
    ship::S
    "required thrust with the rig flown [N] at (speed [m/s], wind [m/s], angle [rad],
    added resistance [N])"
    flown_thrust::LinearTable{4}
    "required thrust with the kite stowed [N], same grid"
    stowed_thrust::LinearTable{4}
    "power the flown rig draws from the engines [W], same grid"
    rig_power::LinearTable{4}
    "power the rig draws from the engines with the kite stowed [W], same grid"
    stowed_power::LinearTable{4}
    "added resistance over H_s^2 [N/m^2] at (speed [m/s], peak period [s], heading [rad])"
    wave_resistance::LinearTable{3}
    "wear cost of flying the rig [USD/h]"
    wear_cost::Float64
    "cost of one launch and landing of a kite [USD]"
    cycle_cost::Float64
    "time one launch and landing of a kite gives no force on the ship [h]"
    handling_hours::Float64
    speeds::Vector{Float64}
    max_wind::Float64
    "true wind at a kite's reference height per unit of 10 m wind on the profile the table
    is built on [-]; zero without a kite"
    kite_wind_factor::Float64
    "reference height of a kite [m]; zero without a kite"
    kite_height::Float64
end

"lowest speed of a [`PerformanceTable`](@ref) [m/s]"
const LOWEST_TABLE_SPEED = 1.5

"thrust stored for infeasible conditions, far above what any engine delivers [N]"
const INFEASIBLE_THRUST = 1e12

"""
added resistance of waves at the knots of the trim tables of a [`PerformanceTable`](@ref),
over the calm-water resistance at the ship's top speed [-]; outside them, as the negative
added resistance of following seas, the trim of the nearest knot holds and the propeller
takes up the rest
"""
const ADDED_RESISTANCE_SHARES = [0.0; 2.0 .^ (-6:0)]

"lowest routing speed of any ship [kn]"
const LOWEST_ROUTING_KNOTS = 4.0

"""
    table_speeds(max_speed, routing_speeds)

Speeds [m/s] of a [`PerformanceTable`](@ref): the last `routing_speeds` are equally spaced
from `LOWEST_ROUTING_KNOTS` to `max_speed`, and the same step continues down towards
`LOWEST_TABLE_SPEED`.
"""
function table_speeds(max_speed, routing_speeds)
    lowest = LOWEST_ROUTING_KNOTS * KNOT
    speed_step = (max_speed - lowest) / (routing_speeds - 1)
    below = floor(Int, (lowest - LOWEST_TABLE_SPEED) / speed_step)
    return collect(range(lowest - below * speed_step, max_speed;
        length=routing_speeds + below))
end

"""
    PerformanceTable(ship, assumptions)

Tabulate the thrust of `ship`, at its [`table_speeds`](@ref).
"""
function PerformanceTable(ship::Ship, assumptions::Assumptions)
    speeds = table_speeds(ship.max_speed, ROUTER_SETTINGS[].routing_speeds)
    winds = collect(Float64, 0:1.0:30)
    angles = deg2rad.(collect(Float64, 0:7.5:180))
    periods = collect(Float64, 3:1.0:18)
    headings = deg2rad.(collect(Float64, 0:15:180))
    top_resistance = resistance(ship.hull, ship.env, ship.max_speed;
        coefficients=ship.wave_coefficients)
    trim_grid = (speeds, winds, angles, top_resistance .* ADDED_RESISTANCE_SHARES)
    flown_thrust, rig_power = trim_tables(ship, ship.rig, trim_grid)
    standing = standing_rig(ship.rig)
    stowed_thrust, stowed_power = standing === ship.rig ? (flown_thrust, rig_power) :
                                  trim_tables(ship, standing, trim_grid)
    waves = added_resistance(ship.seakeeping, ship.env, speeds, periods, headings)
    kite = kite_rig(ship.rig)
    height = isnothing(kite) ? 0.0 : rig_height(kite)
    return PerformanceTable(ship, flown_thrust, stowed_thrust, rig_power, stowed_power,
        LinearTable((speeds, periods, headings), waves), wear_cost(ship.rig, assumptions),
        cycle_cost(ship.rig, assumptions), handling_hours(kite, assumptions), speeds,
        last(winds), wind_at_height(ship.env, 1.0, height), height)
end

"""
    trim_tables(ship, rig, trim_grid)

Required thrust [N] and rig power [W] of `ship` carrying `rig` at its
[`best_trim`](@ref) over `trim_grid`, the (speed, wind, angle, added resistance) knots.
"""
function trim_tables(ship::Ship, rig, trim_grid)
    speeds, winds, angles, added_resistances = trim_grid
    thrust, power = (zeros(length.(trim_grid)) for _ in 1:2)
    Threads.@threads for point in CartesianIndices(length.((speeds, winds, angles)))
        i, j, k = Tuple(point)
        trims = best_trims(ship, rig, speeds[i], winds[j], angles[k], added_resistances)
        for (layer, trim) in enumerate(trims)
            thrust[point, layer] = min(trim.thrust, INFEASIBLE_THRUST)
            power[point, layer] = trim.force.power
        end
    end
    return LinearTable(trim_grid, thrust), LinearTable(trim_grid, power)
end

"""
    handling_hours(rig, assumptions)

Time [h] one launch and one landing of a soft kite give no force on the ship; zero for
other rigs and for a VTOL kite, whose hover takes a few minutes.
"""
handling_hours(rig, assumptions) = 0.0
handling_hours(::KiteRig, assumptions) =
    (assumptions[:kite_launch_minutes] + assumptions[:kite_landing_minutes]) / 60
handling_hours(::KiteRig{RigidAirframe}, assumptions) = 0.0

"""
    SeaCondition(table, wind, angle, wave_height, wave_period, wave_heading)

Wind and waves on one course as [`KnotWeight`](@ref)s on the grids of the
[`PerformanceTable`](@ref) `table`: 10 m true wind [m/s], true wind angle [rad],
significant wave height [m], peak period [s] and wave heading [rad].
"""
struct SeaCondition
    wind::KnotWeight
    angle::KnotWeight
    wave_height::Float64
    wave_period::KnotWeight
    wave_heading::KnotWeight
end

function SeaCondition(table::PerformanceTable, wind, angle, wave_height, wave_period,
        wave_heading)
    _, _, angles = table.flown_thrust.knots
    _, periods, headings = table.wave_resistance.knots
    return SeaCondition(wind_weight(table, wind), KnotWeight(angles, angle), wave_height,
        KnotWeight(periods, wave_period), KnotWeight(headings, wave_heading))
end

"""
    with_wind(table, condition, wind)

The [`SeaCondition`](@ref) `condition` in a 10 m true wind of `wind` [m/s] from the same
angle.
"""
with_wind(table::PerformanceTable, condition::SeaCondition, wind) = SeaCondition(
    wind_weight(table, wind), condition.angle, condition.wave_height,
    condition.wave_period, condition.wave_heading)

"weight of a 10 m true wind of `wind` [m/s] among the winds of `table`, held at its highest"
wind_weight(table::PerformanceTable, wind) =
    KnotWeight(table.flown_thrust.knots[2], min(wind, table.max_wind))

"lowest significant wave height of a rough sea, sea state 5 of the WMO sea state code [m]"
const ROUGH_SEA_HEIGHT = 2.5

"""
    extra_launch_wind(rig, wave_height)

Apparent wind [m/s] a launch of the kite `rig` needs beyond its calm-sea launch wind in
waves of significant height `wave_height` [m]: its rough-sea launch wind from
`ROUGH_SEA_HEIGHT` up, else none.
"""
extra_launch_wind(rig::KiteRig, wave_height) =
    wave_height >= ROUGH_SEA_HEIGHT ? rig.rough_sea_launch_wind : 0.0

"""
    SpeedSlice

A [`PerformanceTable`](@ref) at one speed, interpolated linearly over the knots of its
other dimensions.
"""
struct SpeedSlice
    "(flown and stowed thrust [N], flown and stowed rig power [W]) at (wind knot, angle
    knot, added resistance knot)"
    trims::Array{NTuple{4, Float64}, 3}
    "added resistance over H_s^2 [N/m^2] at (period knot, heading knot)"
    wave_resistance::Matrix{Float64}
    "the ship's propeller at this speed"
    propeller::PropellerLoad
end

"""
    SpeedSlice(table, speed)

[`SpeedSlice`](@ref) of `table` at `speed` [m/s].
"""
function SpeedSlice(table::PerformanceTable, speed)
    speed_weight = KnotWeight(table.flown_thrust.knots[1], speed)
    return SpeedSlice(
        tuple.(speed_plane(table.flown_thrust, speed_weight),
            speed_plane(table.stowed_thrust, speed_weight),
            speed_plane(table.rig_power, speed_weight),
            speed_plane(table.stowed_power, speed_weight)),
        speed_plane(table.wave_resistance, speed_weight),
        PropellerLoad(table.ship.propeller, table.ship.env, speed))
end

"""
    speed_plane(table, speed_weight)

Values of `table` at the speed of `speed_weight` on the knots of its other two
dimensions.
"""
speed_plane(table::LinearTable, speed_weight::KnotWeight) =
    speed_weight.upper .* selectdim(table.values, 1, speed_weight.index + 1) .+
    speed_weight.lower .* selectdim(table.values, 1, speed_weight.index)

"""
    edge_fuels(table, slice, condition)

Fuel power [W] with the rig flown and with any kite stowed at the speed of the
[`SpeedSlice`](@ref) `slice`; the same value for a rig without a kite, which always
stands.
"""
edge_fuels(table::PerformanceTable, slice::SpeedSlice, condition::SeaCondition) =
    edge_fuels(table, slice, condition, sea_layer(table, slice, condition)...)

"""
    edge_fuels(table, slice, condition, waves, layer)

[`edge_fuels`](@ref) where `waves` [N] is the added resistance of `condition` and `layer`
its [`KnotWeight`](@ref) on the added-resistance knots of `table`.
"""
function edge_fuels(table::PerformanceTable, slice::SpeedSlice, condition::SeaCondition,
        waves, layer::KnotWeight)
    (; wind, angle, wave_height) = condition
    outside = waves - trim_resistance(table, waves)
    flown_thrust, stowed_thrust, rig_power, stowed_power = layer_value(slice.trims, wind,
        angle, layer)
    flown = fuel_power(table, slice.propeller, flown_thrust + outside, rig_power)
    table.stowed_thrust === table.flown_thrust && return flown, flown
    stowed = fuel_power(table, slice.propeller, stowed_thrust + outside, stowed_power)
    return flown, stowed
end

"""
    sea_resistance(slice, condition)

Added resistance [N] of the waves of the [`SeaCondition`](@ref) `condition` at the speed of
the [`SpeedSlice`](@ref) `slice`.
"""
sea_resistance(slice::SpeedSlice, condition::SeaCondition) =
    condition.wave_height > 0 ?
    condition.wave_height^2 *
    plane_value(slice.wave_resistance, condition.wave_period, condition.wave_heading) : 0.0

"""
    sea_layer(table, slice, condition)

Added resistance [N] of the [`SeaCondition`](@ref) `condition` at the speed of the
[`SpeedSlice`](@ref) `slice`, and its [`KnotWeight`](@ref) on the added-resistance knots of
`table`.
"""
function sea_layer(table::PerformanceTable, slice::SpeedSlice, condition::SeaCondition)
    waves = sea_resistance(slice, condition)
    return waves, KnotWeight(table.flown_thrust.knots[4], waves)
end

"""
    trim_resistance(table, waves)

Added resistance [N] of the trim `table` holds for waves adding `waves` [N]: `waves` held
to the range of the table's added-resistance knots.
"""
function trim_resistance(table::PerformanceTable, waves)
    knots = table.flown_thrust.knots[4]
    return clamp(waves, first(knots), last(knots))
end

"speed [m/s] of a wind of two perpendicular components"
wind_strength(along, across) = sqrt(along^2 + across^2)

"""
    kite_aloft(table, speed, headwind, crosswind)

Whether a kite can stay up at ship `speed` [m/s] in `headwind` and `crosswind` [m/s]: the
apparent wind is inside its flight limits.
"""
kite_aloft(table::PerformanceTable, speed, headwind, crosswind) =
    kite_aloft(kite_rig(table.ship.rig), speed, headwind, crosswind)
kite_aloft(rig, speed, headwind, crosswind) = false
kite_aloft(rig::KiteRig, speed, headwind, crosswind) =
    rig.min_flight_wind <= wind_strength(headwind + speed, crosswind) <= rig.max_wind

"""
    kite_launchable(table, speed, headwind, crosswind, wave_height)

Whether a kite can be launched on the ship's course under the arguments of
[`kite_aloft`](@ref), in waves of significant height `wave_height` [m]: it can stay up
there, and the apparent wind clears the calm-sea launch wind plus the
[`extra_launch_wind`](@ref) and is inside the launch limits.
"""
kite_launchable(table::PerformanceTable, speed, headwind, crosswind, wave_height) =
    kite_launchable(kite_rig(table.ship.rig), speed, headwind, crosswind, wave_height)
kite_launchable(rig, speed, headwind, crosswind, wave_height) = false

function kite_launchable(rig::KiteRig, speed, headwind, crosswind, wave_height)
    apparent = wind_strength(headwind + speed, crosswind)
    return kite_aloft(rig, speed, headwind, crosswind) &&
           wave_height <= rig.launch_max_wave_height &&
           rig.launch_min_wind + extra_launch_wind(rig, wave_height) <= apparent <=
           rig.launch_max_wind
end

"""
    kite_landable(table, speed, headwind, crosswind, wave_height)

Whether a kite can land inside the landing limits under the arguments of
[`kite_launchable`](@ref): the apparent wind is within them and the launch wind the sea
calls for has not risen past them.
"""
kite_landable(table::PerformanceTable, speed, headwind, crosswind, wave_height) =
    kite_landable(kite_rig(table.ship.rig), speed, headwind, crosswind, wave_height)
kite_landable(rig, speed, headwind, crosswind, wave_height) = true
kite_landable(rig::KiteRig, speed, headwind, crosswind, wave_height) =
    wave_height <= rig.landing_max_wave_height &&
    rig.launch_min_wind + extra_launch_wind(rig, wave_height) <= rig.landing_max_wind &&
    wind_strength(headwind + speed, crosswind) <= rig.landing_max_wind

"""
    fuel_power(table, propeller, thrust, rig_power)

Fuel power [W] of the ship of `table` making a net forward force `thrust` [N] with its
[`PropellerLoad`](@ref) `propeller` while its rig draws `rig_power` [W].
"""
function fuel_power(table::PerformanceTable, propeller::PropellerLoad, thrust, rig_power)
    (; powertrain) = table.ship
    return fuel_power(powertrain, delivered_power(propeller, thrust) +
                                  rig_power * powertrain.transmission_efficiency)
end

"""
    UnpoweredCells

Where the engines of a [`PerformanceTable`](@ref) power no point of a table cell at one
speed, flown or stowed, with the added resistance within the table's knots.
"""
struct UnpoweredCells
    "whether each cell (wind, angle, added resistance) is unpowered"
    cells::Array{Bool, 3}
    "whether each (wind, angle) cell is unpowered at every added resistance"
    planes::Matrix{Bool}
    "whether each (wind, angle) cell is unpowered with any kite stowed at every added
    resistance"
    stowed_planes::Matrix{Bool}
    "whether waves of any height add resistance anywhere in each (period, heading) cell"
    resisting_waves::Matrix{Bool}
end

"""
    EngineOutputs

What the engines of a [`PerformanceTable`](@ref) must make at the speeds of a
[`RouteTable`](@ref), stored so that neighbouring speeds are read together.
"""
struct EngineOutputs
    "output [W] with the rig flown and with any kite stowed at (added resistance knot,
    speed, wind knot, angle knot)"
    outputs::Array{NTuple{2, Float32}, 4}
    "added resistance over H_s^2 [N/m^2] at (speed, period knot, heading knot)"
    wave_resistance::Array{Float32, 3}
end

function EngineOutputs(table::PerformanceTable, slices)
    winds, angles, layers = size(first(slices).trims)
    outputs = [signed_output.(Ref(table), Ref(slices[speed].propeller),
                   slices[speed].trims[wind, angle, layer][1:2],
                   slices[speed].trims[wind, angle, layer][3:4])
               for layer in 1:layers, speed in eachindex(slices), wind in 1:winds,
                   angle in 1:angles]
    wave_resistance = [slice.wave_resistance[period, heading]
                       for slice in slices,
                           period in axes(first(slices).wave_resistance, 1),
                           heading in axes(first(slices).wave_resistance, 2)]
    return EngineOutputs(outputs, wave_resistance)
end

"""
    signed_output(table, propeller, thrust, rig_power)

Engine output [W] of [`fuel_power`](@ref), at most `OUTPUT_CAP` times the installed power;
where the rig alone is enough it runs on below that of an idle propeller, along the tangent
at zero `thrust`, so that it interpolates between knots on either side.
"""
function signed_output(table::PerformanceTable, propeller::PropellerLoad, thrust, rig_power)
    (; powertrain) = table.ship
    delivered = thrust > 0 ? delivered_power(propeller, thrust) :
                2thrust * propeller.thrust_factor * propeller.ideal_power_factor
    output = delivered / powertrain.transmission_efficiency + rig_power +
             powertrain.hotel_load
    return min(output, OUTPUT_CAP * powertrain.installed_power)
end

"largest engine output kept in [`EngineOutputs`](@ref) over the installed power [-]"
const OUTPUT_CAP = 50

"""
    RouteTable

A [`PerformanceTable`](@ref) at the speeds the router tries, with the
[`SpeedSlice`](@ref) at each.
"""
struct RouteTable{T <: PerformanceTable}
    table::T
    "routing speeds [m/s], ascending"
    speeds::Vector{Float64}
    slices::Vector{SpeedSlice}
    "where the engines power nothing, per speed"
    unpowered::Vector{UnpoweredCells}
    outputs::EngineOutputs
end

"Whether the ship of `table` can fly a kite"
has_kite(table::RouteTable) = table.table.stowed_thrust !== table.table.flown_thrust

"""
    RouteTable(table, speeds=routing_speeds(table))

[`RouteTable`](@ref) of `table` at `speeds` [m/s], ascending.
"""
function RouteTable(table::PerformanceTable, speeds=routing_speeds(table))
    slices = [SpeedSlice(table, speed) for speed in speeds]
    return RouteTable(table, speeds, slices, UnpoweredCells.(Ref(table), slices),
        EngineOutputs(table, slices))
end

"""
    UnpoweredCells(table, slice)

[`UnpoweredCells`](@ref) of the [`SpeedSlice`](@ref) `slice`: thrust and rig power
interpolate between a cell's corners, and fuel power is finite only below a limit that both
raise.
"""
function UnpoweredCells(table::PerformanceTable, slice::SpeedSlice)
    cells = Base.OneTo.(size(slice.trims) .- 1)
    flown = Array{Bool, 3}(undef, length.(cells))
    stowed = similar(flown)
    for cell in CartesianIndices(cells)
        corners = view(slice.trims, CartesianIndices(UnitRange.(Tuple(cell),
            Tuple(cell) .+ 1)))
        lowest = reduce((least, corner) -> min.(least, corner), corners)
        flown[cell] = !isfinite(lowered_fuel(table, slice.propeller, lowest[1], lowest[3]))
        stowed[cell] = table.stowed_thrust === table.flown_thrust ? flown[cell] :
            !isfinite(lowered_fuel(table, slice.propeller, lowest[2], lowest[4]))
    end
    unpowered = flown .& stowed
    periods, headings = Base.OneTo.(size(slice.wave_resistance) .- 1)
    resisting_waves = [all(>=(0), view(slice.wave_resistance, i:(i + 1), j:(j + 1)))
                       for i in periods, j in headings]
    return UnpoweredCells(unpowered, dropdims(all(unpowered; dims=3); dims=3),
        dropdims(all(stowed; dims=3); dims=3), resisting_waves)
end

"Fuel power [W] at `thrust` and `rig_power` less a rounding margin of interpolation"
function lowered_fuel(table::PerformanceTable, propeller::PropellerLoad, thrust, rig_power)
    return fuel_power(table, propeller, thrust - abs(thrust) * 1e-12,
        rig_power - abs(rig_power) * 1e-12)
end

"The speeds of `table` from `LOWEST_ROUTING_KNOTS` up [m/s]"
function routing_speeds(table::PerformanceTable)
    half_step = (table.speeds[end] - table.speeds[end - 1]) / 2
    return filter(>(LOWEST_ROUTING_KNOTS * KNOT - half_step), table.speeds)
end

"""
    held_speed_table(table, knots)

[`RouteTable`](@ref) of `table` for a ship holding `knots` [kn] wherever it can, and the
highest of its [`routing_speeds`](@ref) below that where it cannot, routed with time at
[`HELD_SPEED_TIME_FACTOR`](@ref) times its cost.
"""
function held_speed_table(table::PerformanceTable, knots)
    held = knots * KNOT
    below = filter(speed -> speed < held && !(speed ≈ held), routing_speeds(table))
    return RouteTable(table, [below; held])
end

"factor on the cost of time that makes the router take the fastest speed it is offered [-]"
const HELD_SPEED_TIME_FACTOR = 20

"""
    screened_out(table, speed_index, condition; stowed=false)

Whether the engines of the [`RouteTable`](@ref) `table` provably power nothing at routing
speed number `speed_index` in `condition`, whatever added resistance its waves bring: with
the rig flown or stowed, or with `stowed` with any kite stowed.
"""
function screened_out(table::RouteTable, speed_index, condition::SeaCondition;
        stowed=false)
    unpowered = table.unpowered[speed_index]
    planes = stowed ? unpowered.stowed_planes : unpowered.planes
    @inbounds return planes[condition.wind.index, condition.angle.index] &&
        unpowered.resisting_waves[condition.wave_period.index,
            condition.wave_heading.index]
end

"""
    screened_out(table, speed_index, condition, waves, layer)

Whether the engines of the [`RouteTable`](@ref) `table` provably power nothing at routing
speed number `speed_index` in `condition`, `waves` [N] and `layer` being its added
resistance and the [`KnotWeight`](@ref) of that on the table's added-resistance knots.
"""
function screened_out(table::RouteTable, speed_index, condition::SeaCondition, waves,
        layer::KnotWeight)
    # below the first knot the propeller thrust falls under anything a cell holds
    waves < first(table.table.flown_thrust.knots[4]) && return false
    @inbounds return table.unpowered[speed_index].cells[condition.wind.index,
        condition.angle.index, layer.index]
end

"""
    edge_fuels(table::RouteTable, speed_index, condition, sea=nothing)

[`edge_fuels`](@ref) at routing speed number `speed_index` of `table`, given the
[`sea_layer`](@ref) `sea` of `condition`, which is computed where it is `nothing`.
"""
function edge_fuels(table::RouteTable, speed_index, condition::SeaCondition, sea=nothing)
    screened_out(table, speed_index, condition) && return Inf, Inf
    waves, layer = isnothing(sea) ? sea_layer(table, speed_index, condition) : sea
    screened_out(table, speed_index, condition, waves, layer) && return Inf, Inf
    return edge_fuels(table.table, table.slices[speed_index], condition, waves, layer)
end

"[`sea_layer`](@ref) at routing speed number `speed_index` of the [`RouteTable`](@ref) `table`"
sea_layer(table::RouteTable, speed_index, condition::SeaCondition) =
    sea_layer(table.table, table.slices[speed_index], condition)

"""
    speed_fuels!(flown, stowed, table, speed_indices, condition)

Fill `flown` and `stowed` with the [`edge_fuels`](@ref) [W] of the [`RouteTable`](@ref)
`table` at each of `speed_indices` in the [`SeaCondition`](@ref) `condition`, interpolating
its [`EngineOutputs`](@ref) instead of thrust.
"""
function speed_fuels!(flown, stowed, table::RouteTable, speed_indices,
        condition::SeaCondition)
    (; wind, angle, wave_height, wave_period, wave_heading) = condition
    (; outputs, wave_resistance) = table.outputs
    (; powertrain) = table.table.ship
    layers, kite = table.table.flown_thrust.knots[4], has_kite(table)
    sea_shares = Float32.(wave_height^2 .* corner_shares(wave_period, wave_heading))
    wind_shares = Float32.(corner_shares(wind, angle))
    @inbounds for (i, speed) in enumerate(speed_indices)
        waves = corner_sum(sea_shares, wave_period, wave_heading,
            (period, heading) -> wave_resistance[speed, period, heading])
        layer = KnotWeight(layers, Float64(waves))
        below, above = layer.index, layer.index + 1
        ends = corner_sum(wind_shares, wind, angle,
            (wind_knot, angle_knot) -> (outputs[below, speed, wind_knot, angle_knot]...,
                outputs[above, speed, wind_knot, angle_knot]...))
        output = max.(powertrain.hotel_load,
            layer.lower .* ends[1:2] .+ layer.upper .* ends[3:4])
        flown[i] = output_fuel(powertrain, first(output))
        stowed[i] = kite ? output_fuel(powertrain, last(output)) : flown[i]
    end
end

"shares of the four corners of a table cell, the first index fastest"
corner_shares(first::KnotWeight, second::KnotWeight) =
    (first.lower * second.lower, first.upper * second.lower, first.lower * second.upper,
        first.upper * second.upper)

"sum over the corners of a cell of their `shares` of `value` at their two knots"
@inline function corner_sum(shares, first::KnotWeight, second::KnotWeight, value)
    i, j = first.index, second.index
    @inbounds return shares[1] .* value(i, j) .+ shares[2] .* value(i + 1, j) .+
           shares[3] .* value(i, j + 1) .+ shares[4] .* value(i + 1, j + 1)
end
