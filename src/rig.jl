# SPDX-FileCopyrightText: 2026 Bart van de Lint
# SPDX-License-Identifier: AGPL-3.0-or-later

"""
    wind_at_height(env, wind_10m, height)

Power-law wind speed [m/s] at `height` [m] from the 10 m wind speed.
"""
wind_at_height(env::Environment, wind_10m, height) =
    wind_10m * (height / 10)^env.shear_exponent

"""
    apparent_wind(true_speed, true_angle, ship_speed)

Apparent wind speed [m/s] and angle off the bow [rad, 0..π] for a true wind of
`true_speed` [m/s] coming from `true_angle` [rad] off the bow.
"""
function apparent_wind(true_speed, true_angle, ship_speed)
    ahead = true_speed * cos(true_angle) + ship_speed
    abeam = true_speed * sin(true_angle)
    return hypot(ahead, abeam), atan(abeam, ahead)
end

"""
    RigForce

Rig force on the ship in the ship frame: forward thrust [N], side force [N], heeling
moment about the waterline [N m], yaw moment about midship [N m], positive when the side
force acts forward of midship, and the power the rig draws from the engines [W].
"""
struct RigForce
    thrust::Float64
    side::Float64
    heeling_moment::Float64
    yaw_moment::Float64
    power::Float64
end

RigForce(thrust, side, heeling_moment, yaw_moment) =
    RigForce(thrust, side, heeling_moment, yaw_moment, 0.0)

const NO_RIG_FORCE = RigForce(0.0, 0.0, 0.0, 0.0)

"force of a setting the rig cannot hold, which no trim search keeps"
const UNREACHABLE_RIG_FORCE = RigForce(-Inf, 0.0, 0.0, 0.0)

"sum of two rig forces acting on one ship, field by field"
Base.:+(a::RigForce, b::RigForce) = RigForce(a.thrust + b.thrust, a.side + b.side,
    a.heeling_moment + b.heeling_moment, a.yaw_moment + b.yaw_moment, a.power + b.power)

"rig force scaled by a share [-], field by field"
Base.:*(share::Real, force::RigForce) = RigForce(share * force.thrust, share * force.side,
    share * force.heeling_moment, share * force.yaw_moment, share * force.power)

"""
    TrimRange

Interval from `low` to `high` of one continuous trim variable of a rig, of the family of
settings numbered `branch`, scanned at `points` evenly spaced values before its best value
is refined.
"""
struct TrimRange
    low::Float64
    high::Float64
    points::Int
    branch::Int
end

"""
    RigWind

Apparent wind on a rig: its speed [m/s], its angle off the bow [rad, 0..π] and the sine and
cosine of that angle.
"""
struct RigWind
    speed::Float64
    angle::Float64
    sine::Float64
    cosine::Float64
end

"""
    rig_wind(rig, env, wind_10m, true_angle, ship_speed)

[`RigWind`](@ref) at the [`rig_height`](@ref) of `rig` in a 10 m true wind of `wind_10m`
[m/s] from `true_angle` [rad] at `ship_speed` [m/s]; that of the kite and of the standing
rig of a [`CombinedRig`](@ref), and `nothing` without a rig.
"""
function rig_wind(rig, env::Environment, wind_10m, true_angle, ship_speed)
    wind = wind_at_height(env, wind_10m, rig_height(rig))
    speed, angle = apparent_wind(wind, true_angle, ship_speed)
    return RigWind(speed, angle, sincos(angle)...)
end

rig_wind(::Nothing, env::Environment, wind_10m, true_angle, ship_speed) = nothing

"""
    rig_force(rig, env, wind_10m, true_angle, ship_speed, setting)
    rig_force(rig, env, wind, setting)

[`RigForce`](@ref) of `rig` at the trim `setting` in a 10 m true wind of `wind_10m` [m/s]
from `true_angle` [rad] at `ship_speed` [m/s], or in its [`rig_wind`](@ref) `wind`.
"""
rig_force(rig, env::Environment, wind_10m, true_angle, ship_speed, setting) =
    rig_force(rig, env, rig_wind(rig, env, wind_10m, true_angle, ship_speed), setting)

"""
    array_factor(count, spacing, amplitude, decay)

Thrust of `count` units in a row over `count` times that of one unit alone, for units
`spacing` sizes apart (diameters or chords): 1 - (1 - 1/count) amplitude exp(-spacing /
decay), fitted to CFD and wind-tunnel data averaged over wind angles.
"""
array_factor(count, spacing, amplitude, decay) =
    1 - (1 - 1 / count) * amplitude * exp(-spacing / decay)

"""
    WingRig

Set of identical rigid wing sails on deck: plain wing sails, or suction sails whose fan
holds the flow attached to a higher lift.
"""
Base.@kwdef struct WingRig
    "`:wing` for wing sails, `:suction` for suction sails, naming their assumptions"
    unit::Symbol = :wing
    "number of wings"
    count::Int
    "columns the wings stand in, one on the centreline or two abreast [-]"
    columns::Int
    "planform area of one wing [m^2]"
    area::Float64
    "height of one wing [m]"
    height::Float64
    "height of the wing foot above the waterline [m]"
    foot_height::Float64
    "centre of effort forward of midship [m]"
    centre_position::Float64
    "distance of each column from the centreline [m]"
    column_offset::Float64
    "effective aspect ratio including the deck mirror effect [-]"
    effective_aspect_ratio::Float64
    max_lift_coefficient::Float64
    profile_drag_coefficient::Float64
    "drag coefficient per lift coefficient squared, above the profile drag [-]"
    lift_drag_factor::Float64
    "normal-force coefficient of the stalled wing across the flow [-]"
    stalled_drag_coefficient::Float64
    interference_factor::Float64
    "full fan power per m^2 of wing, drawn from the fan's rated wind up [W/m^2]"
    fan_power_per_area::Float64 = 0.0
    "apparent wind from which the fans draw their full power [m/s]"
    fan_rated_wind::Float64 = Inf
    "highest apparent wind the wings work in, above which they lie down [m/s]"
    max_wind::Float64 = Inf
    "height of the supports the wings stand on above the deck, zero on deck [m]"
    pedestal_height::Float64 = 0.0
    "wings watched by a camera system for the view they hide from the bridge [-]"
    camera_units::Int = 0
end

"""
    deck_layout(total_area, unit, hull, assumptions, forward_reserve, columns, in_column)

Layout of `columns` times `in_column` identical `unit`s, `:wing`, `:suction` or `:rotor`, of
`total_area` [m^2] on `hull`: [`column_layout`](@ref) where no containers stand on its deck,
there `in_column` pairs above the stacks, [`raised_layout`](@ref).
"""
function deck_layout(total_area, unit, hull::Hull, assumptions::Assumptions,
        forward_reserve, columns, in_column)
    hull.deck_cargo_height > 0 || return column_layout(columns, in_column, total_area, unit,
        hull, assumptions, forward_reserve)
    return raised_layout(in_column, total_area, unit, hull, assumptions, forward_reserve)
end

"""
    unit_size(total_area, count, unit, assumptions)

Height [m] and width [m] of each of `count` identical `unit`s of `total_area` [m^2] in all,
at the unit's aspect ratio.
"""
function unit_size(total_area, count, unit, assumptions::Assumptions)
    aspect_ratio = assumptions[Symbol(unit, :_aspect_ratio)]
    height = sqrt(aspect_ratio * total_area / count)
    return height, height / aspect_ratio
end

"deck mount height [m] above the waterline of a deck rig on `hull`"
foot_height(hull::Hull, assumptions::Assumptions) =
    assumptions[:deck_mount_height] * hull.length / assumptions[:reference_length]

"""
    raised_layout(in_column, total_area, unit, hull, assumptions, forward_reserve)

`in_column` pairs of `unit`s of `total_area` [m^2] in all on `hull`, abreast and spread
along the deck as in [`column_layout`](@ref), each on a column whose top stands
`pedestal_clearance` above the stacks, in their free wind. A camera system watches the view
each unit that [`camera_units`](@ref) counts hides.
"""
function raised_layout(in_column, total_area, unit, hull::Hull, assumptions::Assumptions,
        forward_reserve)
    layout = column_layout(2, in_column, total_area, unit, hull, assumptions,
        forward_reserve)
    isnothing(layout) && return nothing
    pedestal_height = hull.deck_cargo_height + assumptions[:pedestal_clearance]
    width = last(unit_size(total_area, layout.count, unit, assumptions))
    return (; layout..., foot_height=layout.foot_height + pedestal_height, pedestal_height,
        camera_units=camera_units(unit_positions(layout, hull, assumptions), width, hull,
            assumptions))
end

"""
    camera_units(positions, width, hull, assumptions)

Number of units of `width` [m] at `positions`, [m] forward of midship and off the
centreline, that stand forward of the bridge of `hull` and hide more than
`blind_sector_limit` [deg] of its view, each watched by a camera system.
"""
function camera_units(positions, width, hull::Hull, assumptions::Assumptions)
    bridge = hull.length / 2 - hull.bridge_distance
    limit = deg2rad(assumptions[:blind_sector_limit])
    return count(positions) do (along, across)
        along > bridge && 2atan(width / 2, hypot(along - bridge, across)) > limit
    end
end

"unit whose spacing and interference `unit` takes: suction sails those of wing sails"
arrangement_unit(unit) = unit == :suction ? :wing : unit

"deck length [m] for rigs on `hull`, less `forward_reserve` [m] at its forward end"
rig_deck_length(hull::Hull, assumptions::Assumptions, forward_reserve) =
    assumptions[:deck_length_fraction] * hull.length - forward_reserve

"""
    most_in_column(columns, total_area, unit, hull, assumptions, forward_reserve)

Most identical `unit`s of `total_area` [m^2] in all, in each of `columns` columns, that
stand the closest spacing apart along the [`rig_deck_length`](@ref): `in_column` units of
width w = sqrt(A / (AR columns in_column)) fit while in_column spacing w <= deck length.
"""
function most_in_column(columns, total_area, unit, hull::Hull, assumptions::Assumptions,
        forward_reserve)
    spacing = assumptions[Symbol(arrangement_unit(unit), :_spacing)]
    deck_length = rig_deck_length(hull, assumptions, forward_reserve)
    deck_length > 0 || return 0
    return floor(Int, deck_length^2 * assumptions[Symbol(unit, :_aspect_ratio)] * columns /
                      (spacing^2 * total_area))
end

"""
    layout_counts(total_area, unit, hull, assumptions, forward_reserve)

Columns and units per column of every layout [`deck_layout`](@ref) may give `unit`s of
`total_area` [m^2] on `hull`, fewest units first for each count of columns: up to
[`most_in_column`](@ref) in one row or two columns, only two where containers stand on its
deck.
"""
function layout_counts(total_area, unit, hull::Hull, assumptions::Assumptions,
        forward_reserve)
    on_deck(columns) = [(columns, in_column)
                        for in_column in 1:most_in_column(columns, total_area, unit, hull,
                            assumptions, forward_reserve)]
    hull.deck_cargo_height > 0 && return on_deck(2)
    return [on_deck(1); on_deck(2)]
end

"""
    column_layout(columns, in_column, total_area, unit, hull, assumptions, forward_reserve)

Layout of `columns` times `in_column` identical `unit`s of `total_area` [m^2] of height
times width on `hull`, in one row on the centreline or two columns abreast with half the
closest spacing clear of the deck edges, each column spread over the deck length for rigs
less `forward_reserve` [m] at its forward end. Returns the count, unit height [m], foot
height above the waterline [m], centre of effort forward of midship [m] (units abreast of
each other alone stand at the hull's lateral centre, or as far forward as the deck lets
them), column offset from the centreline [m], interference factor, [`array_factor`](@ref)
in line times that of a pair abreast, which loses the unit's abreast loss times as much.
`nothing` where units stand closer than the closest spacing. Suction sails stand and
interfere as wing sails do.
"""
function column_layout(columns, in_column, total_area, unit, hull::Hull,
        assumptions::Assumptions, forward_reserve)
    in_column <= most_in_column(columns, total_area, unit, hull, assumptions,
        forward_reserve) || return nothing
    arrangement(name) = assumptions[Symbol(arrangement_unit(unit), name)]
    deck_length = rig_deck_length(hull, assumptions, forward_reserve)
    count = columns * in_column
    height, width = unit_size(total_area, count, unit, assumptions)
    clearance = arrangement(:_spacing) * width
    column_offset = columns == 1 ? 0.0 : (hull.beam - clearance) / 2
    columns == 1 || 2column_offset >= clearance || return nothing
    amplitude = arrangement(:_interference_amplitude)
    decay = arrangement(:_interference_decay)
    interference_factor =
        array_factor(in_column, deck_length / in_column / width, amplitude, decay) *
        array_factor(columns, 2column_offset / width,
            arrangement(:_abreast_loss) * amplitude, decay)
    forward_slot = (deck_length - clearance - forward_reserve) / 2
    centre_position = in_column == 1 ? min(lateral_centre(hull), forward_slot) :
                      -forward_reserve / 2
    return (; count, columns, height, foot_height=foot_height(hull, assumptions),
        centre_position, column_offset, interference_factor, pedestal_height=0.0,
        camera_units=0)
end

"""
    unit_positions(rig, hull, assumptions)

Positions [m] of the units of the wing or rotor `rig` on `hull`, forward of midship and to
starboard of the centreline, spread evenly over each column as [`deck_layout`](@ref) lays
them out.
"""
function unit_positions(rig, hull::Hull, assumptions::Assumptions)
    in_column = rig.count ÷ rig.columns
    pitch = (assumptions[:deck_length_fraction] * hull.length + 2rig.centre_position) /
            in_column
    across = rig.columns == 1 ? (0.0,) : (-rig.column_offset, rig.column_offset)
    return [(rig.centre_position + (i - (in_column + 1) / 2) * pitch, offset)
            for i in 1:in_column for offset in across]
end

"""
    WingRig(total_area, hull, assumptions; forward_reserve=0, unit=:wing, columns=1,
            in_column=1)

Wing sails, or suction sails for `unit` `:suction`, of `total_area` [m^2] on `hull`,
`columns` times `in_column` of them laid out by [`deck_layout`](@ref), or `nothing` if they
do not fit. A suction sail's drag rises with the square of its lift to its drag at its
highest lift.
"""
function WingRig(total_area::Real, hull::Hull, assumptions::Assumptions;
        forward_reserve=0.0, unit=:wing, columns=1, in_column=1)
    layout = deck_layout(total_area, unit, hull, assumptions, forward_reserve, columns,
        in_column)
    isnothing(layout) && return nothing
    profile = assumptions[:wing_profile_drag_coefficient]
    effective_aspect_ratio =
        assumptions[:wing_endplate_factor] * assumptions[Symbol(unit, :_aspect_ratio)]
    max_lift_coefficient = assumptions[Symbol(unit, :_max_lift_coefficient)]
    suction = unit == :suction
    lift_drag_factor = suction ?
        (assumptions[:suction_drag_coefficient] - profile) / max_lift_coefficient^2 :
        assumptions[:wing_separation_drag_factor] +
        1 / (π * effective_aspect_ratio * assumptions[:wing_span_efficiency])
    return WingRig(; unit, layout.count, layout.columns, area=total_area / layout.count,
        layout.height, layout.foot_height, layout.centre_position, layout.column_offset,
        effective_aspect_ratio, max_lift_coefficient, profile_drag_coefficient=profile,
        lift_drag_factor,
        stalled_drag_coefficient=assumptions[:wing_stalled_drag_coefficient],
        layout.interference_factor,
        fan_power_per_area=suction ? assumptions[:suction_fan_power_per_area] : 0.0,
        fan_rated_wind=suction ? assumptions[:suction_fan_rated_wind] : Inf,
        max_wind=suction ? assumptions[:suction_max_wind] : Inf, layout.pedestal_height,
        layout.camera_units)
end

total_area(rig::WingRig) = rig.count * rig.area

drag_coefficient(rig::WingRig, lift_coefficient) =
    rig.profile_drag_coefficient + rig.lift_drag_factor * lift_coefficient^2

"""
    stalled(rig::WingRig, (lift, drag))

Whether the trim `(lift, drag)` of [`trim_setting`](@ref) is stalled, not attached.
"""
stalled(rig::WingRig, (lift, drag)) = drag > drag_coefficient(rig, lift) + 1e-9

"""
    fan_power(rig::WingRig, setting, speed)

Power [W] the fans of suction sails draw at the trim `setting` in apparent wind `speed`
[m/s]: their full power from their rated wind up, falling with the cube of the wind below
it, while the flow is attached and lifts; none for wing sails.
"""
function fan_power(rig::WingRig, setting, speed)
    first(setting) > 0 && !stalled(rig, setting) || return 0.0
    return rig.fan_power_per_area * total_area(rig) * min(speed / rig.fan_rated_wind, 1.0)^3
end

"""
    rig_force(rig::WingRig, env, wind, setting)

Wing force in the apparent wind `wind` at the trim `setting`, a lift and drag coefficient
pair from [`trim_setting`](@ref), and the [`fan_power`](@ref) of suction sails.
"""
function rig_force(rig::WingRig, env::Environment, wind::RigWind, setting)
    lift, drag = setting
    (; speed, sine, cosine) = wind
    load = 0.5env.air_density * speed^2 * total_area(rig)
    thrust = load * rig.interference_factor * (lift * sine - drag * cosine)
    side = load * (lift * cosine + drag * sine)
    return RigForce(thrust, side, side * rig_height(rig), side * rig.centre_position,
        fan_power(rig, setting, speed))
end

"""
    trim_ranges(rig, env, wind_10m, true_angle, ship_speed)

[`TrimRange`](@ref)s of the trims `rig` can take in that wind at `ship_speed` [m/s]: for
wings the lift coefficient in attached flow and the angle of attack [deg] stalled, for
suction sails no lift with the fans off as well, or only no lift where the apparent wind
exceeds their highest, for rotors the spin ratio, for a kite the position among the side
weights of its pattern table, one scanned value at each.
"""
function trim_ranges(rig::WingRig, env, wind_10m, true_angle, ship_speed)
    (; speed) = rig_wind(rig, env, wind_10m, true_angle, ship_speed)
    no_lift, stalled = TrimRange(0.0, 0.0, 1, 1), TrimRange(25.0, 90.0, 5, 2)
    speed > rig.max_wind && return (no_lift,)
    fans = rig.fan_power_per_area > 0
    attached = TrimRange(fans ? nextfloat(0.0) : 0.0, rig.max_lift_coefficient, 9, 1)
    return fans ? (attached, stalled, no_lift) : (attached, stalled)
end

"""
    trim_setting(rig, trim_range, value)

Setting [`rig_force`](@ref) takes for `value` of the trim variable of `trim_range`: for
wings the lift and drag coefficient pair, attached or stalled with the force normal to the
wing, for a kite the side weight, read linearly between those of its table.
"""
function trim_setting(rig::WingRig, trim_range::TrimRange, value)
    trim_range.branch == 1 && return (value, drag_coefficient(rig, value))
    normal = rig.stalled_drag_coefficient
    return (normal * sind(value) * cosd(value),
        rig.profile_drag_coefficient + normal * sind(value)^2)
end

"""
    RotorRig

Set of identical Flettner rotors on deck.
"""
Base.@kwdef struct RotorRig
    "number of rotors"
    count::Int
    "columns the rotors stand in, one on the centreline or two abreast [-]"
    columns::Int
    "rotor height [m]"
    height::Float64
    "rotor diameter [m]"
    diameter::Float64
    "height of the rotor foot above the waterline [m]"
    foot_height::Float64
    "centre of effort forward of midship [m]"
    centre_position::Float64
    "distance of each column from the centreline [m]"
    column_offset::Float64
    "apparent wind above which the rotors stop spinning [m/s]"
    max_wind::Float64
    "highest rotor surface speed [m/s]"
    max_surface_speed::Float64
    "factor on the lift of the ShipCLEAN rotor fit [-]"
    lift_factor::Float64
    "thrust of the set over the sum of single rotors [-]"
    interference_factor::Float64
    "height of the pedestals the rotors stand on above the deck, zero on deck [m]"
    pedestal_height::Float64 = 0.0
    "rotors watched by a camera system for the view they hide from the bridge [-]"
    camera_units::Int = 0
end

"""
    RotorRig(total_area, hull, assumptions; forward_reserve=0, columns=1, in_column=1)

Rotors of `total_area` [m^2] of height times diameter on `hull`, `columns` times
`in_column` of them laid out by [`deck_layout`](@ref), or `nothing` if they do not fit.
"""
function RotorRig(total_area::Real, hull::Hull, assumptions::Assumptions;
        forward_reserve=0.0, columns=1, in_column=1)
    layout = deck_layout(total_area, :rotor, hull, assumptions, forward_reserve, columns,
        in_column)
    isnothing(layout) && return nothing
    return RotorRig(; layout.count, layout.columns, layout.height,
        diameter=layout.height / assumptions[:rotor_aspect_ratio], layout.foot_height,
        layout.centre_position, layout.column_offset,
        max_wind=assumptions[:rotor_max_wind],
        max_surface_speed=assumptions[:rotor_max_surface_speed],
        lift_factor=assumptions[:rotor_lift_factor], layout.interference_factor,
        layout.pedestal_height, layout.camera_units)
end

"width [m] of each unit of `rig`: a wing's mean chord, a rotor's diameter"
unit_width(rig::WingRig) = rig.area / rig.height
unit_width(rig::RotorRig) = rig.diameter

total_area(rig::RotorRig) = rig.count * rig.height * rig.diameter

"""
    rotor_coefficients(spin_ratio)

Lift, drag and spin power coefficient of a Flettner rotor of aspect ratio 6 with end
discs of twice its diameter, on height times diameter, over the ratio of surface speed to
apparent wind speed: the ShipCLEAN fit to CFD corrected with full-scale measurements
(Tillig and Ringsberg 2020, Ocean Engineering 211).
"""
function rotor_coefficients(spin_ratio)
    x = spin_ratio
    lift = -0.0046x^5 + 0.1145x^4 - 0.9817x^3 + 3.1309x^2 - 0.1039x
    drag = -0.0017x^5 + 0.0464x^4 - 0.4424x^3 + 1.7243x^2 - 1.641x + 0.6375
    power = 0.0001x^5 - 0.0004x^4 + 0.0143x^3 - 0.0168x^2 + 0.0234x
    return lift, drag, power
end

"""
    rig_force(rig::RotorRig, env, wind, spin_ratio)

Rotor force in the apparent wind `wind` at `spin_ratio`;
[`UNREACHABLE_RIG_FORCE`](@ref) where the rotors cannot spin that fast.
"""
function rig_force(rig::RotorRig, env::Environment, wind::RigWind, spin_ratio)
    (; speed, sine, cosine) = wind
    spin_ratio <= max_spin_ratio(rig, speed) || return UNREACHABLE_RIG_FORCE
    load = 0.5env.air_density * speed^2 * total_area(rig)
    fitted_lift, drag, power = rotor_coefficients(spin_ratio)
    lift = rig.lift_factor * fitted_lift
    thrust = load * rig.interference_factor * (lift * sine - drag * cosine)
    side = load * (lift * cosine + drag * sine)
    return RigForce(thrust, side, side * rig_height(rig), side * rig.centre_position,
        load * speed * power)
end

"highest spin ratio of the rotor fit [-]"
const MAX_SPIN_RATIO = 4.0

"""
    max_spin_ratio(rig, speed)

Highest spin ratio [-] of the rotors of `rig` in an apparent wind of `speed` [m/s]: that of
the fit or of their surface speed limit, zero above the wind they stop in.
"""
max_spin_ratio(rig::RotorRig, speed) =
    speed > rig.max_wind ? 0.0 : min(MAX_SPIN_RATIO, rig.max_surface_speed / speed)

function trim_ranges(rig::RotorRig, env, wind_10m, true_angle, ship_speed)
    (; speed) = rig_wind(rig, env, wind_10m, true_angle, ship_speed)
    return (TrimRange(0.0, max_spin_ratio(rig, speed), 17, 1),)
end

trim_setting(::RotorRig, ::TrimRange, value) = value

"""
    rotor_peak_pressure(rig, air_density)

Highest force [N/m^2] on each m^2 of height times diameter of the rotors of `rig` while
they spin, lift and drag together, in apparent winds up to the one they stop in, each at
the highest spin ratio it allows.
"""
rotor_peak_pressure(rig::RotorRig, air_density) =
    maximum(range(0.1, rig.max_wind, 200)) do speed
        lift, drag, _ = rotor_coefficients(max_spin_ratio(rig, speed))
        return 0.5air_density * speed^2 * hypot(rig.lift_factor * lift, drag)
    end

"""
    peak_force(rig, assumptions)

Highest force [N] on each unit of `rig` while it works: a rotor's
[`rotor_peak_pressure`](@ref) on its height times diameter; a wing's lift and drag at its
highest lift in the apparent wind it lies down in, at most `wing_design_wind`.
"""
peak_force(rig::RotorRig, assumptions) =
    rig.height * rig.diameter * rotor_peak_pressure(rig, assumptions[:air_density])

function peak_force(rig::WingRig, assumptions)
    speed = min(rig.max_wind, assumptions[:wing_design_wind])
    lift = rig.max_lift_coefficient
    return 0.5assumptions[:air_density] * speed^2 * rig.area *
           hypot(lift, drag_coefficient(rig, lift))
end

"""
    KiteRig

Towing kite on a fixed-length tether from a mast on the bow, with the force of its best
flight pattern tabulated over apparent wind speed, course off the apparent downwind
direction and the weight given to side force, its trim. `airframe` is a
[`RigidAirframe`](@ref) for rigid VTOL kites, a [`TubeFrame`](@ref) for leading-edge
inflatable kites, a [`SingleSkin`](@ref) for single-skin kites and `nothing` for a ram-air
kite.
"""
Base.@kwdef struct KiteRig{A}
    "projected area of one kite [m^2]"
    area::Float64
    "projected aspect ratio of one kite [-]"
    aspect_ratio::Float64
    "tether diameter [m]"
    tether_diameter::Float64
    tether_length::Float64
    "height at which the apparent wind of the table is taken [m]"
    reference_height::Float64
    "highest apparent wind at kite altitude in which the kite stays up [m/s]"
    max_wind::Float64
    "lowest apparent wind at kite altitude in which the kite stays up [m/s]"
    min_flight_wind::Float64
    "lowest apparent wind in which the kite is launched [m/s]"
    launch_min_wind::Float64
    "highest apparent wind in which the kite is launched [m/s]"
    launch_max_wind::Float64
    "highest significant wave height in which the kite is launched [m]; `Inf` where only the
    launch wind limits it"
    launch_max_wave_height::Float64
    "apparent wind a launch needs beyond `launch_min_wind` in a rough sea [m/s]"
    rough_sea_launch_wind::Float64
    "highest apparent wind in which the kite lands without a forced landing [m/s]"
    landing_max_wind::Float64
    "highest significant wave height in which the kite lands without a forced landing [m];
    `Inf` where only the landing wind limits it"
    landing_max_wave_height::Float64
    "depower limit on tether force [N]"
    max_force::Float64
    "tether attachment height above the waterline [m]"
    attach_height::Float64
    "tether attachment distance forward of midship [m]"
    attach_position::Float64
    "apparent wind speeds of the pattern table [m/s]"
    wind_speeds::Vector{Float64}
    "courses of the pattern table, azimuth off apparent downwind [rad]"
    courses::Vector{Float64}
    "weights of side force against thrust of the pattern table"
    side_weights::Vector{Float64}
    "best pattern force over dynamic pressure and area per speed, course and weight"
    forces::Array{PatternForce, 3}
    airframe::A = nothing
end

"""
    RigidAirframe

What a rigid VTOL kite adds to a tether and a pattern table.
"""
struct RigidAirframe
    "mass of the kite with its propellers and drives, without the tether [kg]"
    mass::Float64
    "electric power of the kite in hover [W]"
    hover_power::Float64
end

"""
    rope_mass(diameter, rope_length, assumptions)

Mass [kg] of `rope_length` [m] of tether rope of `diameter` [m].
"""
rope_mass(diameter, rope_length, assumptions) =
    assumptions[:tether_rope_density] * π * diameter^2 / 4 * rope_length

"tether force limit per projected area [kN/m^2] of a soft kite of `frame`"
force_per_area(assumptions::Assumptions, ::Union{Nothing, SingleSkin}) =
    assumptions[:kite_max_force_per_area]
force_per_area(assumptions::Assumptions, ::TubeFrame) =
    assumptions[:lei_max_force_per_area]

"drag coefficient [-] a soft kite of `frame` has in flight beyond its polar and tether"
flight_drag(assumptions::Assumptions, ::Union{Nothing, SingleSkin}) =
    assumptions[:kite_flight_drag]
flight_drag(assumptions::Assumptions, ::TubeFrame) = assumptions[:lei_flight_drag]

"""
    kite_polar(aspect_ratio, frame, assumptions)

[`KitePolar`](@ref) of a ram-air kite of projected `aspect_ratio` where `frame` is
`nothing`; for a [`TubeFrame`](@ref), the measured polar of a leading-edge inflatable kite
in `data/kite_polars/lei_v3.csv`; for a [`SingleSkin`](@ref), the ram-air polar with its
drag over `single_skin_glide_factor`.
"""
kite_polar(aspect_ratio, ::Nothing, assumptions) = KitePolar(aspect_ratio)
kite_polar(aspect_ratio, ::TubeFrame, assumptions) = polar_file("lei_v3.csv")
function kite_polar(aspect_ratio, ::SingleSkin, assumptions)
    (; angle_of_attack, lift, drag) = KitePolar(aspect_ratio)
    return KitePolar(angle_of_attack, lift, drag / assumptions[:single_skin_glide_factor])
end

"""
    soft_kite_mass(area, aspect_ratio, max_force, assumptions, frame=nothing)

Mass [kg] of a soft kite of projected `area` [m^2] and `aspect_ratio` without its tether:
its [`Canopy`](@ref) with the bridle and its control unit, sized for `max_force` [N].
"""
soft_kite_mass(area, aspect_ratio, max_force, assumptions::Assumptions, frame=nothing) =
    Canopy(assumptions, area, aspect_ratio, frame).mass_per_area * area +
    1e-3assumptions[:control_unit_mass_per_force] * max_force

"""
    kite_model(area, aspect_ratio, assumptions, frame=nothing)

[`KiteModel`](@ref) of a soft kite of projected `area` [m^2], `aspect_ratio` and `frame`,
its tether force limit [N] and tether diameter [m], with the tether sized for that limit.
"""
function kite_model(area, aspect_ratio, assumptions::Assumptions, frame=nothing)
    env = Environment(assumptions)
    max_force = 1e3force_per_area(assumptions, frame) * area
    tether_diameter = sqrt(4max_force / (π * assumptions[:tether_stress]))
    span = sqrt(area * aspect_ratio)
    tether_length = assumptions[:tether_length_ratio] * span
    tether_drag = assumptions[:tether_drag_coefficient] * tether_diameter * tether_length /
                  (4area)
    tether_mass = rope_mass(tether_diameter, tether_length, assumptions)
    mass = soft_kite_mass(area, aspect_ratio, max_force, assumptions, frame) +
           tether_mass / 2
    polar = kite_polar(aspect_ratio, frame, assumptions)
    stall = argmax(polar.lift)
    lift_loss_radius = assumptions[:kite_turn_loss_radius] * span
    model = KiteModel(area, mass, tether_length, env.air_density, env.gravity, polar,
        flight_drag(assumptions, frame) + tether_drag,
        lift_angle(polar, 0.05),
        polar.angle_of_attack[stall] - deg2rad(assumptions[:kite_stall_margin]),
        lift_loss_radius, lift_loss_radius, false)
    return model, max_force, tether_diameter
end

"""
    lift_angle(polar, lift)

Lowest angle of attack [rad] at which `polar` reaches the lift coefficient `lift`.
"""
function lift_angle(polar::KitePolar, lift)
    i = findfirst(>=(lift), polar.lift)
    i == 1 && return first(polar.angle_of_attack)
    fraction = (lift - polar.lift[i - 1]) / (polar.lift[i] - polar.lift[i - 1])
    return polar.angle_of_attack[i - 1] +
           fraction * (polar.angle_of_attack[i] - polar.angle_of_attack[i - 1])
end

"""
    total_drag_at_lift(aspect_ratio, lift, assumptions)

Drag coefficient of a kite of `aspect_ratio` with its tether and flight drag, at the
lowest angle of attack reaching the lift coefficient `lift`. It does not depend on the area.
"""
function total_drag_at_lift(aspect_ratio, lift, assumptions::Assumptions)
    model, = kite_model(1.0, aspect_ratio, assumptions)
    polar = model.polar
    return polar_value(polar, polar.drag, lift_angle(polar, lift)) + model.extra_drag
end

"""
    recalibrated_flight_drag(aspect_ratio, base_aspect_ratio, assumptions)

Flight drag coefficient giving a kite of `aspect_ratio` the glide ratio at lift coefficient
0.8 that the kite of `base_aspect_ratio` has at the flight drag of `assumptions`.
"""
function recalibrated_flight_drag(aspect_ratio, base_aspect_ratio, assumptions::Assumptions)
    lift = 0.8
    return assumptions[:kite_flight_drag] +
           total_drag_at_lift(base_aspect_ratio, lift, assumptions) -
           total_drag_at_lift(aspect_ratio, lift, assumptions)
end

"""
    best_over_angles(coefficient, model)

Highest `coefficient(lift, drag)` of `model` over its flying angles of attack.
"""
function best_over_angles(coefficient, model::KiteModel)
    angles = TrimRange(model.lowest_angle, model.stall_angle, 9, 1)
    objective = Base.Fix1(Base.Fix1(negative_coefficient, coefficient), model)
    _, lowest = best_on_range(objective, angles)
    return -lowest
end

"minus `coefficient(lift, drag)` of `model` at angle of attack `angle` [rad]"
function negative_coefficient(coefficient, model::KiteModel, angle)
    (; lift, drag) = KiteAero(model, angle)
    return -coefficient(lift, drag)
end

"""
    crosswind_min_wind(model, elevation)

Lowest apparent wind [m/s] in which `model` sweeps level across the wind at `elevation`
[rad], rolled so that its lift carries its weight and its glide ratio sets its airspeed.
"""
function crosswind_min_wind(model::KiteModel, elevation)
    power = best_over_angles(model) do lift, drag
        glide = lift / drag
        return lift * (1 + glide^2)^1.5 / glide
    end
    return sqrt(3sqrt(3) * model.mass * model.gravity /
                (model.air_density * model.area * cos(elevation) * power))
end

"""
    climbing_min_wind(model, elevation)

Lowest apparent wind [m/s] in which `model` holds a steady climb straight up the wind window
at `elevation` [rad], the airspeed that makes most force along its path.
"""
function climbing_min_wind(model::KiteModel, elevation)
    pull = best_over_angles(model) do lift, drag
        glide = lift / drag
        speed = glide^2 > 8 ? (glide + sqrt(glide^2 - 8)) / 4 : 0.0
        return max(lift, sqrt(1 + speed^2) * (lift - drag * speed))
    end
    return sqrt(2model.mass * model.gravity /
                (model.air_density * model.area * cos(elevation) * pull))
end

"""
    min_flight_wind(model, assumptions)

Lowest apparent wind [m/s] in which the kite of `model` flies a pattern of steady points:
[`climbing_min_wind`](@ref) at the lowest elevation.
"""
min_flight_wind(model::KiteModel, assumptions::Assumptions) =
    climbing_min_wind(model, deg2rad(assumptions[:kite_min_elevation]))

"""
    launch_min_wind(model, assumptions)

Lowest apparent wind [m/s] in a calm sea in which the kite of `model` is launched: the
reported launch wind, or the [`min_flight_wind`](@ref) where that is higher.
"""
launch_min_wind(model::KiteModel, assumptions::Assumptions) =
    max(min_flight_wind(model, assumptions), assumptions[:kite_launch_min_wind])

"""
    rigid_polar(assumptions)

Polar of a rigid wing against angle of attack from zero lift: lift-curve slope of a finite
wing up to the highest lift coefficient, a drag coefficient that holds all but the induced
drag plus the induced drag of an elliptic wing.
"""
function rigid_polar(assumptions::Assumptions)
    aspect_ratio = assumptions[:rigid_aspect_ratio]
    slope = 2π / (1 + 2 / aspect_ratio)
    highest = assumptions[:rigid_max_lift]
    angles = collect(range(0.0, highest / slope + deg2rad(2); length=25))
    lift = min.(slope .* angles, highest)
    drag = assumptions[:rigid_drag] .+ lift .^ 2 ./ (π * aspect_ratio)
    return KitePolar(angles, lift, drag)
end

"""
    rigid_kite_mass(area, assumptions)

Mass [kg] of a rigid VTOL kite of `area` [m^2] with its propellers and drives, without the
tether: that of MX2, grown with the span to the power of the mass exponent at a fixed aspect
ratio.
"""
rigid_kite_mass(area, assumptions::Assumptions) = assumptions[:rigid_mass] *
    (area / assumptions[:rigid_reference_area])^(assumptions[:rigid_mass_exponent] / 2)

"mass [kg] of a VTOL kite's electrified tether of `max_force` [N] and `length` [m]"
rigid_tether_mass(max_force, length, assumptions::Assumptions) =
    assumptions[:rigid_tether_mass_per_force_length] * max_force * length / 1e6

"span [m] of a rigid VTOL kite of `area` [m^2]"
rigid_span(area, assumptions::Assumptions) = sqrt(area * assumptions[:rigid_aspect_ratio])

"""
    rigid_kite_model(area, assumptions)

[`KiteModel`](@ref) of a rigid VTOL kite of `area` [m^2], its tether force limit [N],
tether diameter [m] at the working stress of the soft kite's rope and its
[`RigidAirframe`](@ref).
"""
function rigid_kite_model(area, assumptions::Assumptions)
    env = Environment(assumptions)
    max_force = 1e3assumptions[:rigid_max_force_per_area] * area
    tether_diameter = sqrt(4max_force / (π * assumptions[:tether_stress]))
    span = rigid_span(area, assumptions)
    tether_length = assumptions[:rigid_tether_length_ratio] * span
    mass = rigid_kite_mass(area, assumptions)
    polar = rigid_polar(assumptions)
    model = KiteModel(area,
        mass + rigid_tether_mass(max_force, tether_length, assumptions) / 2, tether_length,
        env.air_density, env.gravity, polar, 0.0, lift_angle(polar, 0.05),
        polar.angle_of_attack[argmax(polar.lift)] -
        deg2rad(assumptions[:kite_stall_margin]),
        assumptions[:rigid_min_turn_radius] * span, 0.0, true)
    airframe = RigidAirframe(mass, assumptions[:rigid_hover_power_per_mass] * mass)
    return model, max_force, tether_diameter, airframe
end

"weights of side force against thrust [-] of a kite's pattern table"
const SIDE_WEIGHTS = [0.0, 0.05, 0.1, 0.2, 0.5, 3.0]

"courses [rad] of a kite's full pattern table"
const KITE_COURSES = deg2rad.(0.0:15.0:180.0)

"apparent wind speeds [m/s] of a rigid kite's pattern table"
const RIGID_WIND_SPEEDS = [4.0:1.0:10.0; 12.0; 14.0; 17.0; 20.0; 25.0; 30.0]

"""
    lowest_flying_wind(wind_speeds, forces)

Lowest of `wind_speeds` [m/s] at which the pattern table `forces` flies on any course.
"""
function lowest_flying_wind(wind_speeds, forces)
    flying = findfirst(i -> any(force -> isfinite(force.peak_tension),
            view(forces, i, :, :)), eachindex(wind_speeds))
    return isnothing(flying) ? Inf : wind_speeds[flying]
end

"apparent wind [m/s] to within which a kite's pattern table resolves its lowest flying wind"
const FLYING_WIND_TOLERANCE = 0.05

"""
    flying_pattern_table(model, max_force, assumptions, wind_speeds, courses, side_weights)

Wind speeds [m/s] and [`pattern_table`](@ref) of `wind_speeds` with a row added at the
lowest wind at which the kite flies on any course, bisected to within
`FLYING_WIND_TOLERANCE` below the lowest of `wind_speeds` at which it flies. A table
without a course or side weight is empty and kept nowhere.
"""
function flying_pattern_table(model::KiteModel, max_force, assumptions::Assumptions,
        wind_speeds, courses, side_weights)
    if isempty(courses) || isempty(side_weights)
        return wind_speeds, fill(NO_PATTERN, length.((wind_speeds, courses, side_weights)))
    end
    forces = pattern_table(model, max_force, assumptions, wind_speeds, courses, side_weights)
    first_flying = findfirst(==(lowest_flying_wind(wind_speeds, forces)), wind_speeds)
    something(first_flying, 1) == 1 && return wind_speeds, forces
    low, high = wind_speeds[first_flying - 1], wind_speeds[first_flying]
    lowest = nothing
    while high - low > FLYING_WIND_TOLERANCE
        middle = (low + high) / 2
        row = pattern_table(model, max_force, assumptions, [middle], courses, side_weights)
        if isfinite(lowest_flying_wind([middle], row))
            high, lowest = middle, row
        else
            low = middle
        end
    end
    isnothing(lowest) && return wind_speeds, forces
    return insert!(copy(wind_speeds), first_flying, high),
    cat(view(forces, 1:(first_flying - 1), :, :), lowest,
        view(forces, first_flying:lastindex(wind_speeds), :, :); dims=1)
end

"""
    rigid_wind_limits(lowest_wind, assumptions)

Keywords of [`KiteRig`](@ref) for a rigid kite that flies from `lowest_wind` [m/s]: it can
launch there too, since its propellers lift it from rest, and hovers in launch and landing up
to the soft kite's launch wind and its own wave height.
"""
function rigid_wind_limits(lowest_wind, assumptions::Assumptions)
    hover_wind = assumptions[:kite_launch_max_wind]
    hover_waves = assumptions[:rigid_hover_max_wave_height]
    return (; max_wind=assumptions[:kite_max_wind], min_flight_wind=lowest_wind,
        launch_min_wind=lowest_wind, launch_max_wind=hover_wind,
        launch_max_wave_height=hover_waves, rough_sea_launch_wind=0.0,
        landing_max_wind=hover_wind, landing_max_wave_height=hover_waves)
end

"""
    largest_rigid_kite_area(hull, assumptions)

Area [m^2] of the largest rigid VTOL kite whose perch fits on `hull`: its span the deck
length the rig may use, or the beam where containers stand on its deck and the perch lies
across the forecastle.
"""
function largest_rigid_kite_area(hull::Hull, assumptions::Assumptions)
    span = hull.deck_cargo_height > 0 ? hull.beam :
           assumptions[:deck_length_fraction] * hull.length
    return span^2 / assumptions[:rigid_aspect_ratio]
end

"""
    rigid_kite_rig(area, hull, assumptions; courses=KITE_COURSES)

Rigid VTOL kite of `area` [m^2] on `hull` with its pattern table over `courses` [rad],
towing from the hull's lateral centre, or from the launch mast where the centre lies ahead
of it or containers stand on its deck; `nothing` where it is larger than
[`largest_rigid_kite_area`](@ref).
"""
function rigid_kite_rig(area, hull::Hull, assumptions::Assumptions; courses=KITE_COURSES)
    area <= largest_rigid_kite_area(hull, assumptions) || return nothing
    model, max_force, tether_diameter, airframe = rigid_kite_model(area, assumptions)
    wind_speeds, forces = flying_pattern_table(model, max_force, assumptions,
        RIGID_WIND_SPEEDS, courses, SIDE_WEIGHTS)
    lowest_wind = max(lowest_flying_wind(wind_speeds, forces),
        crosswind_min_wind(model, deg2rad(assumptions[:kite_min_elevation])))
    return KiteRig(; area, aspect_ratio=assumptions[:rigid_aspect_ratio], tether_diameter,
        model.tether_length, reference_height=model.tether_length * sin(deg2rad(25)),
        rigid_wind_limits(lowest_wind, assumptions)..., max_force,
        attach_height=assumptions[:kite_attach_height] * hull.length /
                      assumptions[:reference_length],
        attach_position=min(launch_mast_position(hull, assumptions),
            hull.deck_cargo_height > 0 ? Inf : lateral_centre(hull)),
        wind_speeds, courses, side_weights=SIDE_WEIGHTS, forces, airframe)
end

"""
    largest_lei_kite_area(assumptions)

Projected area [m^2] of the largest leading-edge inflatable kite that can be launched: the
one whose launch wind, which its [`tube_mass`](@ref) raises with its size, reaches the
highest launch wind `kite_launch_max_wind`.
"""
function largest_lei_kite_area(assumptions::Assumptions)
    low, high = 1.0, 1e6
    for _ in 1:40
        middle = sqrt(low * high)
        lei_kite_launchable(middle, assumptions) ? (low = middle) : (high = middle)
    end
    return low
end

"whether a leading-edge inflatable kite of projected `area` [m^2] can be launched"
function lei_kite_launchable(area, assumptions::Assumptions)
    model, = kite_model(area, assumptions[:lei_aspect_ratio], assumptions, TubeFrame())
    return launch_min_wind(model, assumptions) <= assumptions[:kite_launch_max_wind]
end

"""
    lei_kite_rig(area, hull, assumptions; courses=KITE_COURSES)

Leading-edge inflatable kite of projected `area` [m^2] on `hull` with its pattern table over
`courses` [rad], launched, flown and towing as the ram-air kite; `nothing` where it is
larger than [`largest_lei_kite_area`](@ref).
"""
function lei_kite_rig(area, hull::Hull, assumptions::Assumptions; courses=KITE_COURSES)
    area <= largest_lei_kite_area(assumptions) || return nothing
    return KiteRig(area, assumptions[:lei_aspect_ratio], hull, assumptions; courses,
        frame=TubeFrame())
end

"""
    KiteRig(area, aspect_ratio, hull, assumptions;
            attach_position=launch_mast_position(hull, assumptions), courses=KITE_COURSES,
            frame=nothing)

Soft kite of projected `area` [m^2], `aspect_ratio` and `frame` with its pattern table over
`courses` [rad], towing from `attach_position` [m] forward of midship.
"""
function KiteRig(area::Real, aspect_ratio::Real, hull::Hull, assumptions::Assumptions;
        attach_position=launch_mast_position(hull, assumptions), courses=KITE_COURSES,
        frame=nothing)
    scale = hull.length / assumptions[:reference_length]
    model, max_force, tether_diameter = kite_model(area, aspect_ratio, assumptions, frame)
    tether_length = model.tether_length
    wind_speeds, forces = flying_pattern_table(model, max_force, assumptions,
        [3.0:1.0:9.0; 10.5; 12.0:3.0:30.0], courses, SIDE_WEIGHTS)
    return KiteRig(; area, aspect_ratio, tether_diameter, tether_length,
        reference_height=tether_length * sin(deg2rad(25)),
        max_wind=assumptions[:kite_max_wind],
        min_flight_wind=max(min_flight_wind(model, assumptions),
            lowest_flying_wind(wind_speeds, forces)),
        launch_min_wind=launch_min_wind(model, assumptions),
        launch_max_wind=assumptions[:kite_launch_max_wind], launch_max_wave_height=Inf,
        rough_sea_launch_wind=assumptions[:kite_launch_sea_wind],
        landing_max_wind=assumptions[:kite_landing_max_wind],
        landing_max_wave_height=Inf, max_force,
        attach_height=assumptions[:kite_attach_height] * scale,
        attach_position, wind_speeds, courses, side_weights=SIDE_WEIGHTS, forces,
        airframe=frame)
end

"""
    rig_force(rig::KiteRig, env, wind, side_weight)

Force in the apparent wind `wind` of the best pattern for `side_weight`, interpolated in
newtons over apparent wind speed, course and side weight and held to the tether limit; no
force where the kite cannot fly or the wind is below the table.
"""
function rig_force(rig::KiteRig, env::Environment, wind::RigWind, side_weight)
    (; speed, angle, sine, cosine) = wind
    max(rig.min_flight_wind, first(rig.wind_speeds)) <= speed <= rig.max_wind ||
        return NO_RIG_FORCE
    rows = KnotWeight(rig.wind_speeds, speed)
    columns = KnotWeight(rig.courses, π - angle)
    layers = KnotWeight(rig.side_weights, side_weight)
    downwind, crosswind = 0.0, 0.0
    for (row, row_weight) in knot_ends(rows), (column, column_weight) in knot_ends(columns),
        (layer, layer_weight) in knot_ends(layers)

        weight = row_weight * column_weight * layer_weight
        iszero(weight) && continue
        force = rig.forces[row, column, layer].force
        isfinite(force[1]) || return NO_RIG_FORCE
        load = 0.5env.air_density * rig.wind_speeds[row]^2 * rig.area
        downwind += weight * load * force[1]
        crosswind += weight * load * force[2]
    end
    limit = min(1.0, rig.max_force / hypot(downwind, crosswind))
    thrust = limit * (crosswind * sine - downwind * cosine)
    side = limit * (crosswind * cosine + downwind * sine)
    return RigForce(thrust, side, side * rig.attach_height, side * rig.attach_position)
end

trim_ranges(rig::KiteRig, env, wind_10m, true_angle, ship_speed) =
    (TrimRange(1.0, length(rig.side_weights), length(rig.side_weights), 1),)

trim_setting(rig::KiteRig, ::TrimRange, value) =
    line_value(rig.side_weights, KnotWeight(eachindex(rig.side_weights), value))

"""
    CombinedRig{K, S}

Towing kite of type `K` flown over a standing rig of wings or rotors, of type `S`; the
standing rig works whether or not the kite flies.
"""
struct CombinedRig{K <: KiteRig, S}
    kite::K
    standing::S
end

"""
    launch_mast_reserve(hull, assumptions)

Deck length [m] the kite's launch mast takes at the forward end of the deck for rigs on
`hull`: none on a hull with containers on deck, whose mast stands at its bow.
"""
launch_mast_reserve(hull::Hull, assumptions::Assumptions) = hull.deck_cargo_height > 0 ?
    0.0 : assumptions[:launch_mast_width] + assumptions[:deck_rig_clearance]

"""
    launch_mast_position(hull, assumptions)

Distance [m] forward of midship of the launch mast: `bow_mast_position` times the length
aft of the bow on a hull with containers on deck, else at the middle of its
[`launch_mast_reserve`](@ref) at the forward end of the deck for rigs.
"""
function launch_mast_position(hull::Hull, assumptions::Assumptions)
    hull.deck_cargo_height > 0 &&
        return (0.5 - assumptions[:bow_mast_position]) * hull.length
    deck_length = rig_deck_length(hull, assumptions, 0.0)
    return (deck_length - launch_mast_reserve(hull, assumptions)) / 2
end

"""
    CombinedRig(kite_area, kite_aspect_ratio, standing_type, standing_area, hull,
                assumptions; courses=KITE_COURSES, layout...)

Kite of projected `kite_area` [m^2] and `kite_aspect_ratio` with its pattern table over
`courses` [rad], towing from its [`launch_mast_position`](@ref), over `standing_area`
[m^2] of `standing_type` (`WingRig` or `RotorRig`) behind the
[`launch_mast_reserve`](@ref) in the `layout` of its keywords `columns` and `in_column`, or
`nothing` if those do not fit.
"""
function CombinedRig(kite_area, kite_aspect_ratio, standing_type, standing_area,
        hull::Hull, assumptions::Assumptions; courses=KITE_COURSES, layout...)
    standing = standing_type(standing_area, hull, assumptions;
        forward_reserve=launch_mast_reserve(hull, assumptions), layout...)
    isnothing(standing) && return nothing
    kite = KiteRig(kite_area, kite_aspect_ratio, hull, assumptions; courses,
        attach_position=launch_mast_position(hull, assumptions))
    return CombinedRig(kite, standing)
end

"""
    rig_force(rig::CombinedRig, env, winds, trim)

Kite and standing rig force together at the `trim`, a pair of kite trim and standing rig
trim, in the pair of their apparent `winds`.
"""
rig_force(rig::CombinedRig, env::Environment, winds::NTuple{2, RigWind}, trim) =
    rig_force(rig.kite, env, first(winds), first(trim)) +
    rig_force(rig.standing, env, last(winds), last(trim))

rig_wind(rig::CombinedRig, env::Environment, wind_10m, true_angle, ship_speed) =
    (rig_wind(rig.kite, env, wind_10m, true_angle, ship_speed),
        rig_wind(rig.standing, env, wind_10m, true_angle, ship_speed))

"""
    standing_rig(rig)

The part of `rig` that stands and works with any kite down: wings and rotors
themselves, the standing rig of a [`CombinedRig`](@ref), `nothing` for a kite alone or
no rig.
"""
standing_rig(rig::Union{WingRig, RotorRig}) = rig
standing_rig(rig::CombinedRig) = rig.standing
standing_rig(::Union{KiteRig, Nothing}) = nothing

"the kite of `rig`: a kite itself, the kite of a [`CombinedRig`](@ref), else `nothing`"
kite_rig(rig) = nothing
kite_rig(rig::KiteRig) = rig
kite_rig(rig::CombinedRig) = rig.kite

"""
    DownRig

Wings or rotors with only the share `working_share` of their units in service, the rest
still on deck: wings feathered at no lift, rotors stopped. The array keeps the interference
of all its units.
"""
struct DownRig{R}
    rig::R
    working_share::Float64
end

stopped_setting(rig::WingRig) = (0.0, drag_coefficient(rig, 0.0))
stopped_setting(::RotorRig) = 0.0

trim_ranges(down::DownRig, env, wind_10m, true_angle, ship_speed) =
    trim_ranges(down.rig, env, wind_10m, true_angle, ship_speed)

trim_setting(down::DownRig, trim_range::TrimRange, value) =
    trim_setting(down.rig, trim_range, value)

rig_wind(down::DownRig, env::Environment, wind_10m, true_angle, ship_speed) =
    rig_wind(down.rig, env, wind_10m, true_angle, ship_speed)

function rig_force(down::DownRig, env::Environment, wind::RigWind, setting)
    working = rig_force(down.rig, env, wind, setting)
    stopped = rig_force(down.rig, env, wind, stopped_setting(down.rig))
    return down.working_share * working + (1 - down.working_share) * stopped
end

standing_rig(down::DownRig) = down

"""
    lifted(rig, rise)

`rig` standing `rise` [m] higher above the water: the feet of wings and rotors and the
tether attachment of a kite.
"""
lifted(rig::Union{WingRig, RotorRig}, rise) =
    with_changed(rig; foot_height=rig.foot_height + rise)
lifted(rig::KiteRig, rise) = with_changed(rig; attach_height=rig.attach_height + rise)
lifted(rig::CombinedRig, rise) = CombinedRig(lifted(rig.kite, rise),
    lifted(rig.standing, rise))
lifted(down::DownRig, rise) = with_changed(down; rig=lifted(down.rig, rise))
lifted(::Nothing, rise) = nothing

"""
    rig_height(rig)

Height [m] at which `rig` takes its apparent wind, 10 m without a rig.
"""
rig_height(rig::Union{WingRig, RotorRig}) = rig.foot_height + rig.height / 2
rig_height(rig::KiteRig) = rig.reference_height
rig_height(rig::CombinedRig) = rig_height(rig.kite)
rig_height(down::DownRig) = rig_height(down.rig)
rig_height(::Nothing) = 10.0
