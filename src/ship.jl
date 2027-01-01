# SPDX-FileCopyrightText: 2026 Bart van de Lint
# SPDX-License-Identifier: AGPL-3.0-or-later

"""
    Fuel

Fuel burned on board, with its price including the carbon charge on the share of its
emissions a carbon price covers.
"""
struct Fuel{T <: Real}
    "price including carbon charge [USD/J]"
    price::T
    "lower heating value [J/kg]"
    heating_value::Float64
    "tank-to-wake CO2 [kg/J]"
    carbon_intensity::Float64
    "share of the emissions the carbon price is paid on [-]"
    carbon_coverage::Float64
end

"""
    vlsfo(assumptions, carbon_coverage)

VLSFO with the carbon price paid on `carbon_coverage` of its emissions.
"""
function vlsfo(assumptions::Assumptions, carbon_coverage)
    intensity = assumptions[:vlsfo_carbon_intensity]
    carbon_charge = assumptions[:carbon_price] * carbon_coverage * intensity
    return Fuel((assumptions[:vlsfo_price] + carbon_charge) / 1e9,
        1e6assumptions[:vlsfo_heating_value], intensity * 1e3 / 1e9, carbon_coverage)
end

e_methanol(assumptions::Assumptions, carbon_coverage) =
    Fuel(assumptions[:e_methanol_price] / 1e9, 1e6assumptions[:methanol_heating_value], 0.0,
        carbon_coverage)

"""
    e_ammonia(assumptions, carbon_coverage)

E-ammonia burned with a share of VLSFO as pilot fuel, priced and charged for carbon by
energy share on `carbon_coverage` of the emissions; heating value of ammonia.
"""
function e_ammonia(assumptions::Assumptions, carbon_coverage)
    pilot = assumptions[:ammonia_pilot_share]
    oil = vlsfo(assumptions, carbon_coverage)
    return Fuel((1 - pilot) * assumptions[:e_ammonia_price] / 1e9 + pilot * oil.price,
        1e6assumptions[:ammonia_heating_value], pilot * oil.carbon_intensity,
        carbon_coverage)
end

"""
    FuelStore

Tank system of a fuel per kilogram of fuel it holds.
"""
Base.@kwdef struct FuelStore
    "tank system mass with its fuel per kilogram of fuel [-]"
    mass_ratio::Float64 = 1.0
    "space the tank system takes from the holds per kilogram of fuel [m^3/kg]"
    volume::Float64 = 0.0
    "price of the tank system per kilogram of fuel it holds [USD/kg]"
    price::Float64 = 0.0
end

"""
    Drive

Power source, fuel and fuel store of a drive: `:vlsfo` for a mechanical diesel on VLSFO,
`:methanol` for diesel-electric gensets on e-methanol, `:ammonia` for a mechanical
dual-fuel engine on e-ammonia with its tank. A mechanical engine is a geared four-stroke on
the reference coaster family and a [`two_stroke`](@ref) on a class that has one. Tanks
without a store sit in the hull and take no cargo space.
"""
Base.@kwdef struct Drive{F <: Fuel}
    fuel::F
    "efficiency from unit output to propeller shaft [-]"
    transmission_efficiency::Float64
    "number of identical engines or gensets"
    unit_count::Int
    "peak fuel-to-output efficiency of one unit [-]"
    peak_efficiency::Float64
    "efficiency loss coefficient at part load [-]"
    part_load_penalty::Float64
    "price of the power source and its transmission [USD/kW]"
    power_cost::Float64
    store::FuelStore = FuelStore()
end

"""
    Drive(name, assumptions; class=nothing, carbon_coverage=0)

[`Drive`](@ref) of `name` on a ship of `class`, or of the reference coaster family where
`class` is nothing, paying the carbon price on `carbon_coverage` of its emissions.
"""
Drive(name::Symbol, assumptions::Assumptions; class=nothing, carbon_coverage=0.0) =
    Drive(Val(name), assumptions, class, carbon_coverage)

Drive(::Val{:vlsfo}, assumptions, class, coverage) = Drive(;
    fuel=vlsfo(assumptions, coverage),
    transmission_efficiency=shaft_efficiency(class, assumptions),
    unit_count=1, peak_efficiency=engine_efficiency(class, assumptions),
    part_load_penalty=assumptions[:part_load_penalty],
    power_cost=assumptions[:mechanical_propulsion_cost])

Drive(::Val{:methanol}, assumptions, class, coverage) = Drive(;
    fuel=e_methanol(assumptions, coverage),
    transmission_efficiency=assumptions[:electric_chain_efficiency],
    unit_count=round(Int, assumptions[:genset_count]),
    peak_efficiency=assumptions[:four_stroke_engine_efficiency],
    part_load_penalty=assumptions[:part_load_penalty],
    power_cost=assumptions[:electric_propulsion_cost])

function Drive(::Val{:ammonia}, assumptions, class, coverage)
    store = FuelStore(; mass_ratio=1 / assumptions[:ammonia_tank_gravimetric_density],
        volume=1 / assumptions[:ammonia_tank_volumetric_density],
        price=assumptions[:ammonia_tank_cost])
    return Drive(; fuel=e_ammonia(assumptions, coverage),
        transmission_efficiency=shaft_efficiency(class, assumptions),
        unit_count=1, peak_efficiency=engine_efficiency(class, assumptions),
        part_load_penalty=assumptions[:part_load_penalty],
        power_cost=assumptions[:mechanical_propulsion_cost] +
                   assumptions[:ammonia_engine_premium],
        store)
end

"""
    ShipClass

A standard merchant ship size class with its kind, main dimensions, deadweight, service
speed and engine power, newbuild price, the value of its cargo, its capacity in cargo
units, its container tiers on deck and whether it runs a liner service.
"""
Base.@kwdef struct ShipClass
    name::String
    "kind of ship: general cargo, container, bulk carrier, tanker or vehicle carrier"
    type::String
    "length between perpendiculars [m]"
    length::Float64
    "moulded breadth [m]"
    beam::Float64
    "design draught, at which the source rates speed and power [m]"
    draft::Float64
    "block coefficient at the design draught [-]"
    block_coefficient::Float64
    "summer load-line draught, to which the structure is built [m]"
    scantling_draft::Float64
    "deadweight at the scantling draught [t]"
    deadweight::Float64
    "service speed of the source design [kn]"
    service_speed::Float64
    "rated power of the source design's main engine, NaN where the class is rated as the
    reference coaster family [kW]"
    power::Float64
    "whether the main engine is a direct-coupled two-stroke, not a geared four-stroke"
    two_stroke::Bool
    "fraction of `power` at which the source design makes `service_speed` at the design
    draught with its sea margin, NaN where its power is no design point [-]"
    source_load::Float64
    "longitudinal centre of buoyancy forward of midships [% of length]"
    centre_of_buoyancy::Float64
    "propeller diameter over design draught [-]"
    propeller_diameter_ratio::Float64
    "gross tonnage, NaN where the class is the reference coaster family [GT]"
    gross_tonnage::Float64
    "newbuild price [USD]"
    newbuild_price::Float64
    "value of the cargo [USD/t]"
    cargo_value::Float64
    "unit the cargo is counted in: `:teu`, `:ceu`, or `:tonne` for ships that fill
    their deadweight"
    cargo_unit::Symbol
    "slots or deck space in `cargo_unit`, Inf for ships that fill their deadweight"
    unit_capacity::Float64
    "container tiers on deck, zero for ships without deck cargo"
    deck_tiers::Float64
    "distance of the bridge front aft of the bow over the length, NaN where no rig stands
    ahead of it [-]"
    bridge_position::Float64
    "lowest bridge or canal clearance on common calls of the class [m]"
    air_draft_limit::Float64
    "share of port calls lost to a fixed rig above `air_draft_limit` [-]"
    restricted_call_share::Float64
    "extra time per port call that a fixed deck rig costs cargo handling, Inf where it
    prevents it [h]"
    fixed_rig_port_hours::Float64
    "whether the class runs a liner service to a fixed schedule rather than trading voyage
    by voyage"
    liner::Bool
end

"""
    csv_fields(line)

Fields of one CSV `line`, with commas inside double quotes kept and the quotes removed.
"""
csv_fields(line) = [strip(first(field), '"')
                    for field in eachmatch(r"(\"[^\"]*\"|[^,]*),", line * ",")]

"""
    ship_classes()

Standard ship classes by name, from `data/ship_classes.csv` with one class per row.
"""
function ship_classes()
    lines = readlines(joinpath(pkgdir(@__MODULE__), "data", "ship_classes.csv"))
    header = csv_fields(first(lines))
    classes = Dict{String, ShipClass}()
    for line in lines[2:end]
        row = Dict(zip(header, csv_fields(line)))
        values = Dict(Symbol(name) => parse(Float64, row[name]) for name in ("length",
            "beam", "draft", "scantling_draft", "block_coefficient", "deadweight",
            "service_speed", "power", "source_load", "centre_of_buoyancy",
            "propeller_diameter_ratio", "newbuild_price", "cargo_value", "deck_tiers",
            "bridge_position", "air_draft_limit", "restricted_call_share",
            "fixed_rig_port_hours", "unit_capacity", "gross_tonnage"))
        classes[row["name"]] = ShipClass(; name=row["name"], type=row["type"],
            cargo_unit=Symbol(lowercase(row["cargo_unit"])),
            two_stroke=Dict("two-stroke" => true, "four-stroke" => false)[row["engine"]],
            liner=(; liner=true, tramp=false)[Symbol(row["service"])], values...)
    end
    return classes
end

"""
    Hull(class, assumptions)

Hull of the main dimensions and centre of buoyancy of ship `class`, with the waterline
length `waterline_length_ratio` times its length, its calm-water resistance calibrated to
the source design by [`resistance_calibration`](@ref), its container tiers on deck and its
bridge.
"""
function Hull(class::ShipClass, assumptions::Assumptions)
    dimensions = (class.length, class.beam, class.draft, class.block_coefficient)
    form = (; class.centre_of_buoyancy,
        waterline_length=assumptions[:waterline_length_ratio] * class.length,
        deck_cargo_height=class.deck_tiers * assumptions[:container_tier_height],
        bridge_distance=isnan(class.bridge_position) ? Inf :
                        class.bridge_position * class.length)
    holtrop = Hull(dimensions..., assumptions; form...)
    return Hull(dimensions..., assumptions; form...,
        resistance_factor=resistance_calibration(class, holtrop, assumptions))
end

"whether the mechanical engine of a ship of `class` is a two-stroke; a geared four-stroke on
the reference coaster family (`class` nothing)"
two_stroke(class::ShipClass) = class.two_stroke
two_stroke(::Nothing) = false

"""
    shaft_efficiency(class, assumptions)

Efficiency of the shaft from the mechanical engine of a ship of `class` to the propeller:
direct-coupled for a [`two_stroke`](@ref), geared otherwise [-].
"""
shaft_efficiency(class, assumptions::Assumptions) =
    assumptions[two_stroke(class) ? :direct_shaft_efficiency : :shaft_efficiency]

"""
    engine_efficiency(class, assumptions)

Peak efficiency of the mechanical engine of a ship of `class`, a [`two_stroke`](@ref) or a
four-stroke [-].
"""
engine_efficiency(class, assumptions::Assumptions) =
    assumptions[two_stroke(class) ? :two_stroke_engine_efficiency :
                :four_stroke_engine_efficiency]

"""
    resistance_calibration(class, hull, assumptions)

Factor on the uncalibrated calm-water resistance of `hull` of ship `class` that makes the
power delivered to its propeller at the service speed that of the source design: its
`source_load` of the engine power through its [`shaft_efficiency`](@ref) without the
source sea margin; 1
where the class has no source design point.
"""
function resistance_calibration(class::ShipClass, hull::Hull, assumptions::Assumptions)
    isnan(class.source_load) && return 1.0
    env = Environment(assumptions)
    speed = class.service_speed * KNOT
    delivered = 1e3class.power * class.source_load * shaft_efficiency(class, assumptions) /
                (1 + assumptions[:source_sea_margin])
    propeller = Propeller(hull, class.propeller_diameter_ratio, assumptions)
    return delivered_thrust(propeller, env, speed, delivered) / resistance(hull, env, speed)
end

"""
    ShipDesign(drive, length; wing_area=0, kite_area=0, rotor_area=0, rigid_kite_area=0,
        suction_area=0, lei_kite_area=0, single_skin_kite_area=0)
    ShipDesign(drive, class::ShipClass; kwargs...)

Design point of the optimization. `drive` names a [`Drive`](@ref): `:vlsfo`, `:methanol`
or `:ammonia`. A positive `wing_area` adds rigid wings of that total area [m^2], a
positive `kite_area` a ram-air towing kite of that projected area at the projected aspect
ratio of the assumption `kite_aspect_ratio`, a positive `rigid_kite_area` a rigid VTOL
kite of that area, a positive `lei_kite_area` a leading-edge inflatable kite of that
projected area, a positive `single_skin_kite_area` a single-skin kite of that projected
area, a positive `rotor_area` Flettner rotors of that total height times diameter, a
positive `suction_area` suction sails of that total area.
The rigs of [`LONE_RIGS`](@ref) stand alone. A kite may fly over wings or rotors as a
[`CombinedRig`](@ref); wings and rotors exclude each other. A rig area that is not finite
is an `ArgumentError`. With a `class` the hull, engine power, price and cargo value are
those of the class, otherwise the reference coaster is scaled to `length`.
"""
Base.@kwdef struct ShipDesign
    drive::Symbol
    "length between perpendiculars [m]"
    length::Float64
    wing_area::Float64 = 0.0
    kite_area::Float64 = 0.0
    rotor_area::Float64 = 0.0
    rigid_kite_area::Float64 = 0.0
    suction_area::Float64 = 0.0
    lei_kite_area::Float64 = 0.0
    single_skin_kite_area::Float64 = 0.0
    class::Union{Nothing, ShipClass} = nothing
    function ShipDesign(drive, length, wing_area, kite_area, rotor_area, rigid_kite_area,
            suction_area, lei_kite_area, single_skin_kite_area, class)
        all(isfinite, (wing_area, kite_area, rotor_area, rigid_kite_area, suction_area,
            lei_kite_area, single_skin_kite_area)) ||
            throw(ArgumentError("a rig area must be finite"))
        return new(drive, length, wing_area, kite_area, rotor_area, rigid_kite_area,
            suction_area, lei_kite_area, single_skin_kite_area, class)
    end
end

"fields of [`ShipDesign`](@ref) holding the area of a rig that stands alone on a design"
const LONE_RIGS = (:suction_area, :rigid_kite_area, :lei_kite_area, :single_skin_kite_area)

"fields of [`ShipDesign`](@ref) holding the area of a rig"
const RIG_AREAS = (:wing_area, :kite_area, :rotor_area, LONE_RIGS...)

ShipDesign(drive::Symbol, length::Real; kwargs...) = ShipDesign(; drive, length, kwargs...)
ShipDesign(drive::Symbol, class::ShipClass; kwargs...) =
    ShipDesign(; drive, length=class.length, class, kwargs...)

"""
    Windage(class, assumptions)

[`Windage`](@ref) of a ship of `class` with its deck cargo.
"""
Windage(class::ShipClass, assumptions::Assumptions) =
    Windage(class.type, class.length, class.beam, class.deck_tiers, assumptions)

"""
    Windage(design, hull, assumptions)

[`Windage`](@ref) of the class of `design`, or of a general cargo ship the size of `hull`.
"""
Windage(design::ShipDesign, hull::Hull, assumptions::Assumptions) =
    isnothing(design.class) ?
    Windage("general cargo", hull.length, hull.beam, 0.0, assumptions) :
    Windage(design.class, assumptions)

"""
    Propeller(design, hull, assumptions)

Propeller behind `hull` of the diameter ratio of the class of `design`, or of the
reference coaster.
"""
Propeller(design::ShipDesign, hull::Hull, assumptions::Assumptions) =
    isnothing(design.class) ? Propeller(hull, assumptions) :
    Propeller(hull, design.class.propeller_diameter_ratio, assumptions)

"""
    Ship

A design turned into the models that the performance table and the cost model use.
"""
struct Ship{R}
    design::ShipDesign
    env::Environment
    hull::Hull
    "Holtrop wave-making coefficients of the calm-water resistance"
    wave_coefficients::WaveCoefficients
    seakeeping::SeakeepingHull
    propeller::Propeller
    powertrain::Powertrain
    rig::R
    fuel::Fuel{Float64}
    windage::Windage
    "righting moment per radian of heel [N m/rad]"
    righting_stiffness::Float64
    heel_limit::Float64
    leeway_limit::Float64
    "rudder area [m^2]"
    rudder_area::Float64
    "effective rudder aspect ratio including the hull mirror effect [-]"
    rudder_aspect_ratio::Float64
    "wake fraction of the flow reaching the rudder [-]"
    rudder_wake_fraction::Float64
    "highest rudder lift coefficient used to balance the rig [-]"
    rudder_max_lift::Float64
    "highest speed through the water [m/s]"
    max_speed::Float64
end

"""
    Ship(design, assumptions; route=nothing, courses=KITE_COURSES)

Ship for `design`, its wings, rotors or suction sails in their [`cheapest_layout`](@ref)
on `route` and its kite's pattern table over `courses` [rad], none for a kite built only
for its price and mass; `nothing` if its rig does not fit on the hull. Its engines or
gensets are rated for the [`rated_delivered_power`](@ref) and the hotel
load; its fuel pays the carbon price by its [`carbon_coverage`](@ref) on `route`.
"""
function Ship(design::ShipDesign, assumptions::Assumptions; route=nothing,
        courses=KITE_COURSES)
    env = Environment(assumptions)
    hull = isnothing(design.class) ? Hull(design.length, assumptions) :
           Hull(design.class, assumptions)
    drive = Drive(design.drive, assumptions; design.class,
        carbon_coverage=carbon_coverage(design.class, hull, route, assumptions))
    hotel_load = 1e3assumptions[:hotel_load]
    hull_parts = (design, env, hull, WaveCoefficients(hull),
        SeakeepingHull(hull, assumptions), Propeller(design, hull, assumptions))
    other_parts = (drive.fuel, Windage(design, hull, assumptions),
        righting_stiffness(hull, env, assumptions),
        deg2rad(assumptions[:heel_limit]), deg2rad(assumptions[:leeway_limit]),
        rudder_area(hull), assumptions[:rudder_aspect_ratio],
        assumptions[:rudder_wake_fraction], assumptions[:rudder_max_lift],
        assumptions[:max_froude_number] * sqrt(env.gravity * hull.length))
    unlimited = Powertrain(; installed_power=Inf, unit_count=1, peak_efficiency=1.0,
        part_load_penalty=0.0, drive.transmission_efficiency, hotel_load)
    bare = Ship(hull_parts..., unlimited, nothing, other_parts...)
    rig = cheapest_layout(bare, route, assumptions; courses)
    isnothing(rig) && has_rig(design) && return nothing
    delivered = rated_delivered_power(with_rig(bare, rig), assumptions)
    powertrain = Powertrain(;
        installed_power=delivered / drive.transmission_efficiency + hotel_load,
        drive.unit_count, drive.peak_efficiency, drive.part_load_penalty,
        drive.transmission_efficiency, hotel_load)
    return Ship(hull_parts..., powertrain, rig, other_parts...)
end

"""
    righting_stiffness(hull, env, assumptions)

Righting moment per radian of heel [N m/rad] of `hull`: its displacement at the metacentric
height `metacentric_height_ratio` times its beam.
"""
righting_stiffness(hull::Hull, env::Environment, assumptions::Assumptions) =
    displacement_mass(hull, env) * env.gravity * assumptions[:metacentric_height_ratio] *
    hull.beam

"""
    at_draft(ship, draft, assumptions)

`ship` floating at `draft` [m]: its [`Hull`](@ref) at that draught with the resistance,
seakeeping and righting moment that go with it, and its hull windage and rig raised by the
freeboard it gains; its propeller, rudder, engines and rig layout as built.
"""
function at_draft(ship::Ship, draft, assumptions::Assumptions)
    hull = Hull(ship.hull, draft)
    rise = ship.hull.draft - draft
    return with_changed(ship; hull, wave_coefficients=WaveCoefficients(hull),
        seakeeping=SeakeepingHull(hull, assumptions), rig=lifted(ship.rig, rise),
        windage=lifted(ship.windage, rise, hull.beam),
        righting_stiffness=righting_stiffness(hull, ship.env, assumptions))
end

"assumption giving the lightest draught of each kind of ship over its summer draught"
const LIGHT_DRAFTS = Dict("general cargo" => :general_cargo_light_draft,
    "bulk carrier" => :bulk_carrier_light_draft,
    "oil product tanker" => :tanker_light_draft, "crude oil tanker" => :tanker_light_draft,
    "container" => :container_light_draft,
    "vehicle carrier" => :vehicle_carrier_light_draft)

"""
    light_draft(class, draft, assumptions)

Lightest draught [m] a ship of `class` sails at, in ballast where it sails in ballast: its
kind's [`LIGHT_DRAFTS`](@ref) of its summer draught, which on the reference coaster family
(`class` `nothing`) is its design draught `draft` [m].
"""
light_draft(class::ShipClass, draft, assumptions::Assumptions) =
    assumptions[LIGHT_DRAFTS[class.type]] * class.scantling_draft
light_draft(::Nothing, draft, assumptions::Assumptions) =
    assumptions[LIGHT_DRAFTS["general cargo"]] * draft

"""
    return_draft(ship, assumptions)

Draught [m] of `ship` on the return leg: its design draught less what a wall-sided hull
rises when all but `backhaul_fraction` of its cargo is unloaded, but no lighter than its
[`light_draft`](@ref) and no deeper than its design draught.
"""
function return_draft(ship::Ship, assumptions::Assumptions)
    (; draft) = ship.hull
    unloaded = (1 - assumptions[:backhaul_fraction]) *
               cargo_mass(CargoHold(ship, assumptions))
    rise = 1e3unloaded / (ship.env.water_density * waterplane_area(ship.hull))
    return min(draft, max(draft - rise, light_draft(ship.design.class, draft, assumptions)))
end

"""
    return_ship(ship, assumptions)

`ship` as it sails its return leg: [`at_draft`](@ref) its [`return_draft`](@ref).
"""
return_ship(ship::Ship, assumptions::Assumptions) =
    at_draft(ship, return_draft(ship, assumptions), assumptions)

"""
    with_rig(ship, rig)

`ship` with its aerodynamics from `rig`, everything else as it was built.
"""
with_rig(ship::Ship, rig) = with_changed(ship; rig)

"""
    service_speed(ship, assumptions)

Service speed [m/s] of the class of `ship`, or of the reference coaster family.
"""
service_speed(ship::Ship, assumptions::Assumptions) = KNOT * (isnothing(ship.design.class) ?
    assumptions[:service_speed] : ship.design.class.service_speed)

"""
    rated_delivered_power(ship, assumptions)

Power [W] delivered to the propeller at the rating of the main engine of `ship`: the
engine power of its class's source design through its [`shaft_efficiency`](@ref), or for
the reference coaster family and a class without that power the calm-water power at the
service speed with any kite stowed and the sea and engine margins.
"""
function rated_delivered_power(ship::Ship, assumptions::Assumptions)
    (; class) = ship.design
    isnothing(class) || isnan(class.power) ||
        return 1e3class.power * shaft_efficiency(class, assumptions)
    speed = service_speed(ship, assumptions)
    calm = delivered_power(ship.propeller, ship.env, speed,
        best_trim(ship, standing_rig(ship.rig), speed, 0.0, 0.0).thrust)
    return calm * (1 + assumptions[:sea_margin]) / assumptions[:engine_rating_fraction]
end

has_rig(design::ShipDesign) = any(field -> getfield(design, field) > 0, RIG_AREAS)

"""
    design_rig(design, hull, assumptions; columns=1, in_column=1, courses=KITE_COURSES)

Rig of `design` on `hull`, its wings, rotors or suction sails `columns` times `in_column`
units and its kite's pattern table over `courses` [rad], or `nothing` where they do not
fit.
"""
function design_rig(design::ShipDesign, hull::Hull, assumptions::Assumptions; columns=1,
        in_column=1, courses=KITE_COURSES)
    layout = (; columns, in_column)
    for field in LONE_RIGS
        area = getfield(design, field)
        area > 0 || continue
        count(name -> getfield(design, name) > 0, RIG_AREAS) == 1 ||
            throw(ArgumentError("the rig of $field stands alone on a design"))
        return lone_rig(field, area, hull, assumptions; courses, layout...)
    end
    design.wing_area > 0 && design.rotor_area > 0 &&
        throw(ArgumentError("a design carries wings or rotors, not both"))
    standing_type, standing_area = design.wing_area > 0 ? (WingRig, design.wing_area) :
                                   (RotorRig, design.rotor_area)
    if design.kite_area > 0
        aspect_ratio = assumptions[:kite_aspect_ratio]
        standing_area > 0 && return CombinedRig(design.kite_area, aspect_ratio,
            standing_type, standing_area, hull, assumptions; courses, layout...)
        return KiteRig(design.kite_area, aspect_ratio, hull, assumptions; courses)
    end
    standing_area > 0 && return standing_type(standing_area, hull, assumptions; layout...)
    return nothing
end

"""
    lone_rig(field, area, hull, assumptions; courses, columns, in_column)

Rig of `area` [m^2] on `hull` that the [`LONE_RIGS`](@ref) `field` of a design names:
suction sails of `columns` times `in_column` units, or a VTOL kite, a leading-edge
inflatable kite or a single-skin kite with its pattern table over `courses` [rad].
"""
function lone_rig(field, area, hull::Hull, assumptions::Assumptions; courses, layout...)
    field == :suction_area &&
        return WingRig(area, hull, assumptions; unit=:suction, layout...)
    field == :rigid_kite_area && return rigid_kite_rig(area, hull, assumptions; courses)
    field == :lei_kite_area && return lei_kite_rig(area, hull, assumptions; courses)
    return KiteRig(area, assumptions[:kite_aspect_ratio], hull, assumptions; courses,
        frame=SingleSkin())
end

"""
    standing_unit(design)

Area [m^2] of the wings, rotors or suction sails of `design` and their unit, `:wing`,
`:rotor` or `:suction`; no area where it has none.
"""
function standing_unit(design::ShipDesign)
    design.suction_area > 0 && return design.suction_area, :suction
    design.rotor_area > 0 && return design.rotor_area, :rotor
    return design.wing_area, :wing
end

"""
    layout_counts(design, hull, assumptions)

[`layout_counts`](@ref) of the wings, rotors or suction sails of `design` on `hull`, behind
the launch mast of a kite flown over them; the one layout of a design without them.
"""
function layout_counts(design::ShipDesign, hull::Hull, assumptions::Assumptions)
    area, unit = standing_unit(design)
    area > 0 || return [(1, 1)]
    reserve = design.kite_area > 0 ? launch_mast_reserve(hull, assumptions) : 0.0
    return layout_counts(area, unit, hull, assumptions, reserve)
end

const KNOT = 1852 / 3600

"""
    HullBalance

Steady response of hull and rudder to a rig force: heel [rad], leeway [rad], rudder lift
coefficient [-], the side forces [N, to leeward] of the rudder at the stern and of the
hull at its lateral centre [m forward of midship], the drag [N] of leeway and of the rudder,
and the net forward force [N] the propeller makes.
"""
struct HullBalance
    heel::Float64
    leeway::Float64
    rudder_lift_coefficient::Float64
    rudder_side_force::Float64
    hull_side_force::Float64
    lateral_centre::Float64
    leeway_drag::Float64
    rudder_drag::Float64
    thrust::Float64
end

"""
    SideBalance

What a rig force does to hull and rudder whatever the hull's drag: the fields of
[`HullBalance`](@ref) of these names, with `leeway` signed, and the forward force of the
rig itself [N].
"""
struct SideBalance
    heel::Float64
    leeway::Float64
    rudder_side_force::Float64
    hull_side_force::Float64
    leeway_drag::Float64
    rig_thrust::Float64
end

"""
    SideBalance(ship, speed, force)

Balance of the rig `force` at `speed` [m/s]: the hull carries
[`side_force_coefficient`](@ref) at the leeway where it and the rudder at the stern cancel
side force and yaw moment together, its yaw moment N'_β β ½ρV²L²T with N'_β = 2T/L (Kijima
et al. 1990), and both act at half draft for the heel.
"""
function SideBalance(ship::Ship, speed, force::RigForce)
    (; hull, env) = ship
    load = 0.5env.water_density * speed^2 * hull.length * hull.draft
    moment_slope = yaw_moment_slope(hull)
    leeway = isfinite(hull.side_force_factor) ? side_force_leeway(hull,
        -(force.side + 2force.yaw_moment / hull.length) / load, 2moment_slope) : 0.0
    rudder_force = 2force.yaw_moment / hull.length + 2load * moment_slope * leeway
    hull_force = -(force.side + rudder_force)
    heel = abs(force.heeling_moment + force.side * hull.draft / 2) / ship.righting_stiffness
    return SideBalance(heel, leeway, rudder_force, hull_force,
        leeway_drag(hull, hull_force, leeway), force.thrust)
end

"""
    HullBalance(ship, speed, force, drag)

Balance of the rig `force`, or of its [`SideBalance`](@ref), at `speed` [m/s] with the
hull's `drag` [N] before leeway and rudder, the rudder working in its
[`rudder_inflow`](@ref).
"""
HullBalance(ship::Ship, speed, force::RigForce, drag) =
    HullBalance(ship, speed, SideBalance(ship, speed, force), drag)

function HullBalance(ship::Ship, speed, side::SideBalance, drag)
    rudder_force, induced = side.rudder_side_force, side.leeway_drag
    inflow = rudder_inflow(ship, speed, drag + induced - side.rig_thrust)
    rudder_load = 0.5ship.env.water_density * inflow^2 * ship.rudder_area
    rudder_drag = rudder_force^2 / (rudder_load * π * ship.rudder_aspect_ratio)
    return HullBalance(side.heel, abs(side.leeway), abs(rudder_force) / rudder_load,
        rudder_force, side.hull_side_force, lateral_centre(ship.hull, side.leeway), induced,
        rudder_drag, drag + induced + rudder_drag - side.rig_thrust)
end

"""
    rudder_inflow(ship, speed, thrust)

Inflow speed [m/s] at the rudder of `ship` at `speed` [m/s] while its propeller makes the
net forward force `thrust` [N]: the speed in the rudder's wake, raised over the share of
the rudder span behind the propeller as an actuator disk raises it at the disk (Kramer and
Steen 2022b with κ = 1/2).
"""
function rudder_inflow(ship::Ship, speed, thrust)
    (; propeller) = ship
    load = PropellerLoad(propeller, ship.env, speed)
    loading = max(thrust, 0.0) * load.thrust_factor * load.inverse_disk_load
    rudder_span = sqrt(ship.rudder_aspect_ratio * ship.rudder_area)
    behind = min(1.0, sqrt(4propeller.disk_area / π) / rudder_span)
    speedup = (1 + sqrt(1 + loading)) / 2
    return speed * (1 - ship.rudder_wake_fraction) * sqrt(behind * speedup^2 + 1 - behind)
end

"""
    TrimOutput(ship, rig, speed, wind_10m, true_angle, added_resistance)

Engine output of `ship` carrying `rig`, its own rig or a part of it, at `speed` [m/s] in a
10 m true wind of `wind_10m` [m/s] from `true_angle` [rad], with `added_resistance` [N] of
waves on top of the calm-water resistance; called on a trim setting of the rig, it returns
the [`trim_point`](@ref) there. It holds what no trim changes: the wind's force on the
ship's [`Windage`](@ref), the hull's drag before leeway and rudder [N], and the
balance of that wind alone, without and with that drag.
"""
struct TrimOutput{S, R, W}
    ship::S
    rig::R
    rig_wind::W
    speed::Float64
    windage::RigForce
    side_alone::SideBalance
    drag::Float64
    alone::HullBalance
end

TrimOutput(ship::Ship, rig, rig_wind, speed, windage::RigForce, side_alone::SideBalance,
    drag) = TrimOutput(ship, rig, rig_wind, speed, windage, side_alone, drag,
    HullBalance(ship, speed, side_alone, drag))

function TrimOutput(ship::Ship, rig, speed, wind_10m, true_angle, added_resistance)
    windage = wind_force(ship.windage, ship.env, wind_10m, true_angle, speed)
    drag = resistance(ship.hull, ship.env, speed; coefficients=ship.wave_coefficients) +
           added_resistance
    return TrimOutput(ship, rig, rig_wind(rig, ship.env, wind_10m, true_angle, speed),
        speed, windage, SideBalance(ship, speed, windage), drag)
end

"[`TrimOutput`](@ref) `output` with `more` [N] of hull drag before leeway and rudder"
with_drag(output::TrimOutput, more) = TrimOutput(output.ship, output.rig,
    output.rig_wind, output.speed, output.windage, output.side_alone, output.drag + more)

"""
    BalancedForce(output, force)

The rig `force` with its [`SideBalance`](@ref) together with the wind on the ship of
[`TrimOutput`](@ref) `output`; both hold at any drag of the hull.
"""
struct BalancedForce
    force::RigForce
    side::SideBalance
end

BalancedForce(output::TrimOutput, force::RigForce) =
    BalancedForce(force, SideBalance(output.ship, output.speed, force + output.windage))

"""
    required_thrust(output, force)
    required_thrust(ship, speed, wind_10m, true_angle, force, added_resistance=0)

Net propeller thrust [N] the ship of [`TrimOutput`](@ref) `output`, or `ship` at `speed`
in that wind and `added_resistance` [N] of waves, needs with the rig delivering `force`, or
`Inf` if the rig pushes the heel, leeway or rudder past its limit, or further past it than
the wind on the ship alone.
"""
required_thrust(output::TrimOutput, force::RigForce) =
    required_thrust(output, BalancedForce(output, force))

function required_thrust(output::TrimOutput, balanced::BalancedForce)
    (; ship, alone) = output
    balance = HullBalance(ship, output.speed, balanced.side, output.drag)
    balance.heel <= max(ship.heel_limit, alone.heel) &&
        balance.leeway <= max(ship.leeway_limit, alone.leeway) &&
        balance.rudder_lift_coefficient <=
        max(ship.rudder_max_lift, alone.rudder_lift_coefficient) || return Inf
    return balance.thrust
end

function required_thrust(ship::Ship, speed, wind_10m, true_angle, force::RigForce,
        added_resistance=0.0)
    output = TrimOutput(ship, nothing, speed, wind_10m, true_angle, added_resistance)
    return required_thrust(output, force)
end

"""
    trim_point(output, setting)
    trim_point(output, balanced)

Engine output, propeller and rig power together [W], required propeller thrust [N] and rig
force of [`TrimOutput`](@ref) `output` at the rig trim `setting`, or at the
[`BalancedForce`](@ref) `balanced`. Where the ship needs no output, that is minus the
towing power of the thrust the rig has to spare, so that of such trims the strongest is
least; output and thrust are `Inf` where the rig force exceeds the heel, leeway or rudder
limit.
"""
trim_point(output::TrimOutput, setting) =
    trim_point(output, balanced_force(output, setting))

"force of the rig of `output` at the trim `setting`"
rig_force(output::TrimOutput, setting) =
    rig_force(output.rig, output.ship.env, output.rig_wind, setting)

"[`BalancedForce`](@ref) of the rig of `output` at the trim `setting`"
balanced_force(output::TrimOutput, setting) =
    BalancedForce(output, rig_force(output, setting))

function trim_point(output::TrimOutput, balanced::BalancedForce)
    (; ship, speed) = output
    (; force) = balanced
    thrust = required_thrust(output, balanced)
    isfinite(thrust) || return (; output=Inf, thrust, force)
    engine = delivered_power(ship.propeller, ship.env, speed, thrust) /
             ship.powertrain.transmission_efficiency + force.power
    return (; output=engine > 0 ? engine : thrust * speed, thrust, force)
end

(output::TrimOutput)(setting) = trim_point(output, setting).output

"""
    RangeSetting(rig, trim_range)

Trim setting of `rig` on its [`TrimRange`](@ref) `trim_range`, called on the trim variable.
"""
struct RangeSetting{R}
    rig::R
    trim_range::TrimRange
end

(setting::RangeSetting)(value) = trim_setting(setting.rig, setting.trim_range, value)

"spacing of the scanned values of the trim variable of `trim_range`"
range_step(trim_range::TrimRange) =
    (trim_range.high - trim_range.low) / max(trim_range.points - 1, 1)

"""
    range_value(trim_range, position)

Trim variable `position` spacings of the scanned values above the low end of `trim_range`.
"""
range_value(trim_range::TrimRange, position) =
    trim_range.low + position * range_step(trim_range)

"tolerance on a trim variable, over the spacing of the values scanned on its range [-]"
const TRIM_TOLERANCE = 1e-5

"""
    best_on_range(objective, trim_range)

Value of the trim variable of `trim_range` that minimises `objective`, and the minimum: the
best of its scanned values, [`settled`](@ref) from there.
"""
function best_on_range(objective, trim_range::TrimRange)
    at((place,)) = on_range(trim_range, place) ?
                   objective(range_value(trim_range, place)) : Inf
    output, index = findmin(place -> at((place,)), 0:(trim_range.points - 1))
    (; position, output) = settled(TrimChoice(at, (index - 1.0,), output), 0.5)
    return range_value(trim_range, only(position)), output
end

"""
    best_trim(ship, rig, speed, wind_10m, true_angle, added_resistance=0.0)

Required propeller `thrust` [N], rig `force` and trim `setting` of `ship` carrying `rig`,
its own rig or a part of it, at the trim that needs the least engine output, propeller and
rig power together, solved over the continuous [`trim_ranges`](@ref) by
[`best_choices`](@ref); `Inf` thrust where no trim keeps the hull inside its limits, and
setting `nothing` without a rig. The thrust includes `added_resistance` [N] of waves, which
the trim works against as well: a rig that has more thrust to give than calm water asks for
keeps it for the waves.
"""
best_trim(ship::Ship, rig, speed, wind_10m, true_angle, added_resistance=0.0) =
    only(best_trims(ship, rig, speed, wind_10m, true_angle, (added_resistance,)))

"""
    best_trims(ship, rig, speed, wind_10m, true_angle, added_resistances)

[`best_trim`](@ref) at each of `added_resistances` [N], which share the forces of the rig at
the trims scanned.
"""
function best_trims(ship::Ship, ::Nothing, speed, wind_10m, true_angle, added_resistances)
    calm = TrimOutput(ship, nothing, speed, wind_10m, true_angle, 0.0)
    still = BalancedForce(calm, NO_RIG_FORCE)
    return map(added_resistances) do added
        thrust = required_thrust(with_drag(calm, added), still)
        return (; thrust, force=NO_RIG_FORCE, setting=nothing)
    end
end

function best_trims(ship::Ship, rig, speed, wind_10m, true_angle, added_resistances)
    calm = TrimOutput(ship, rig, speed, wind_10m, true_angle, 0.0)
    return best_trims(calm, trim_choices(rig, calm.rig_wind), added_resistances)
end

function best_trims(calm::TrimOutput, choices, added_resistances)
    forces = map(settings -> scanned_forces(calm, settings), choices)
    trims_at(added) = trim_settings(with_drag(calm, added), choices)
    found = best_choices(trims_at(first(added_resistances)), forces)
    results = [trim_result(found)]
    for added in Iterators.drop(added_resistances, 1)
        found = best_choices(trims_at(added), forces, found)
        push!(results, trim_result(found))
    end
    return results
end

"the [`SettingTrim`](@ref) of `output` on each of `choices`"
trim_settings(output::TrimOutput, choices) =
    map(settings -> SettingTrim(output, settings), choices)

"""
    trim_choices(rig, wind)

The [`RangeSetting`](@ref)s to choose the trim of `rig` from in its [`rig_wind`](@ref)
`wind`: one for each of its [`trim_ranges`](@ref), or one pair of the kite's and the
standing rig's for each range of the standing rig of a [`CombinedRig`](@ref).
"""
trim_choices(rig, wind) =
    map(trim_range -> (RangeSetting(rig, trim_range),), trim_ranges(rig, wind))

function trim_choices(rig::CombinedRig, (kite_wind, standing_wind))
    kite = RangeSetting(rig.kite, only(trim_ranges(rig.kite, kite_wind)))
    return map(trim_range -> (kite, RangeSetting(rig.standing, trim_range)),
        trim_ranges(rig.standing, standing_wind))
end

"""
[`BalancedForce`](@ref)s of the rig of `output` at the scanned values of its one or each
pair of `settings`.
"""
scanned_forces(output::TrimOutput, settings) =
    BalancedForce.(Ref(output), rig_forces(output.ship.env, output.rig_wind, settings))

"forces of the rig or rigs of `settings` in their apparent `wind` at the scanned values"
rig_forces(env::Environment, wind, (setting,)::Tuple{RangeSetting}) =
    [rig_force(setting.rig, env, wind, setting(range_value(setting.trim_range, position)))
     for position in 0:(setting.trim_range.points - 1)]

rig_forces(env::Environment, winds, (kite, standing)::Tuple{Any, Any}) =
    rig_forces(env, first(winds), (kite,)) .+
    permutedims(rig_forces(env, last(winds), (standing,)))

"""
    SettingTrim(output, settings)

[`TrimOutput`](@ref) `output` over the one [`RangeSetting`](@ref) of its rig, or the pair of
those of the kite and the standing rig of a [`CombinedRig`](@ref). Called on a position on
each range, in spacings of the scanned values above the low end, it returns the engine
output [W], `Inf` off the ranges.
"""
struct SettingTrim{O, S}
    output::O
    settings::S
end

(trim::SettingTrim)(position) =
    all(map((setting, place) -> on_range(setting.trim_range, place), trim.settings,
        Tuple(position))) ? trim.output(trim_setting(trim, position)) : Inf

"trim setting of the rig of `trim` at the `position` on each of its ranges"
function trim_setting(trim::SettingTrim, position)
    settings = map((setting, place) -> setting(range_value(setting.trim_range, place)),
        trim.settings, Tuple(position))
    return single_or_pair(settings)
end

"the one setting of a rig, or the pair of a kite's and a standing rig's"
single_or_pair((setting,)::Tuple{Any}) = setting
single_or_pair(settings::Tuple{Any, Any}) = settings

"""
    TrimChoice

The best trim found on the ranges of a [`SettingTrim`](@ref): the `position` on each and
the engine `output` [W] there.
"""
struct TrimChoice{T, N}
    trim::T
    position::NTuple{N, Float64}
    output::Float64
end

"[`TrimChoice`](@ref) of the least engine output among the scanned positions of `trim`"
function best_scanned(trim::SettingTrim, forces)
    output, index = findmin(balanced -> trim_point(trim.output, balanced).output, forces)
    return TrimChoice(trim, Float64.(Tuple(index) .- 1), output)
end

"""
    best_choices(trims, forces, near=map(Returns(nothing), trims))

[`TrimChoice`](@ref) of the least engine output on each of `trims`, given the rig's `forces`
at the scanned positions of each: the best scanned one [`refined`](@ref), or
[`settled`](@ref) from that of `near`, found at another resistance or `nothing`, where it
lies within one spacing and needs no more.
"""
function best_choices(trims, forces, near=map(Returns(nothing), trims))
    return map(refined, map(best_scanned, trims, forces), near)
end

"[`TrimChoice`](@ref) `scanned` refined, from `near` where that is the better start"
function refined(scanned::TrimChoice, near::TrimChoice)
    (; trim, position) = scanned
    all(abs.(near.position .- position) .<= 1) || return refined(scanned, nothing)
    output = trim(near.position)
    isfinite(output) && output <= scanned.output || return refined(scanned, nothing)
    choice = settled(TrimChoice(trim, near.position, output), NEAR_STEP)
    return held_by_limit(choice) ? refined(choice, nothing) : choice
end

refined(scanned::TrimChoice{<:Any, 1}, ::Nothing) = settled(scanned, 0.5)

function refined(scanned::TrimChoice{<:Any, 2}, ::Nothing)
    (; trim, position, output) = scanned
    isfinite(output) || return scanned
    steps = [start_step(trim, position, i) for i in eachindex(position)]
    result = Optim.optimize(trim, collect(position),
        Optim.NelderMead(; initial_simplex=StepSimplexer(steps)),
        Optim.Options(; iterations=JOINT_TRIM_ITERATIONS, g_tol=JOINT_TRIM_TOLERANCE))
    Optim.minimum(result) < output || return scanned
    return TrimChoice(trim, Tuple{Float64, Float64}(Optim.minimizer(result)),
        Optim.minimum(result))
end

"""
    held_by_limit(choice)

Whether the heel, leeway or rudder limit lies within `NEAR_STEP` of `choice` along one of
its pair of ranges, where a search of one range at a time can stop short; false on one range.
"""
held_by_limit(::TrimChoice{<:Any, 1}) = false

function held_by_limit((; trim, position)::TrimChoice{<:Any, 2})
    return any(Iterators.product(eachindex(position), (-NEAR_STEP, NEAR_STEP))) do (i, step)
        beside = shifted(position, step, i)
        on_range(trim.settings[i].trim_range, beside[i]) && !isfinite(trim(beside))
    end
end

"first step [spacings] of a [`settled`](@ref) search from the trim at another resistance"
const NEAR_STEP = 0.05

"difference in engine output that ends a [`settled`](@ref) search, over the output [-]"
const SETTLING_GAIN = 1e-5

"most rounds over its ranges of a [`settled`](@ref) search"
const SETTLING_ROUNDS = 200

"""
    settled(choice, step)

[`TrimChoice`](@ref) of least engine output near `choice`: [`settled_along`](@ref) each
range in turn from a first `step` [spacings], until a round gains less than `SETTLING_GAIN`.
"""
function settled(choice::TrimChoice, step)
    isfinite(choice.output) || return choice
    for _ in 1:SETTLING_ROUNDS
        before = choice.output
        for i in eachindex(choice.position)
            choice = settled_along(choice, step, i)
        end
        length(choice.position) > 1 &&
            before - choice.output > SETTLING_GAIN * abs(before) || break
    end
    return choice
end

"""
    settled_along(choice, step, i)

[`TrimChoice`](@ref) of least engine output near `choice` along range `i`: the best of the
trims a `step` [spacings] below and above and at the vertex of the parabola through the
three, again from there with an eighth of the step once neither side is better, until both
sides need less than `SETTLING_GAIN` more or the step is below `TRIM_TOLERANCE`.
"""
function settled_along(choice::TrimChoice, step, i)
    (; trim, position, output) = choice
    while step > TRIM_TOLERANCE
        lower, upper = shifted(position, -step, i), shifted(position, step, i)
        below, above = trim(lower), trim(upper)
        if min(below, above) < output
            position, output = below < above ? (lower, below) : (upper, above)
            continue
        end
        max(below, above) - output <= SETTLING_GAIN * abs(output) && break
        bend = below - 2output + above
        if isfinite(bend)
            vertex = shifted(position, step * (below - above) / 2bend, i)
            least = trim(vertex)
            least < output && ((position, output) = (vertex, least))
        end
        step /= 8
    end
    return TrimChoice(trim, position, output)
end

"`position` with its place on range `i` moved by `shift` [spacings]"
shifted(position, shift, i) = Base.setindex(position, position[i] + shift, i)

"whether `position` [spacings] lies on `trim_range`"
on_range(trim_range::TrimRange, position) = 0 <= position <= trim_range.points - 1

"""
    start_step(trim, start, i)

Step [spacings] of trim variable `i` from `start` to the first Nelder-Mead simplex of
[`SettingTrim`](@ref) `trim`: up or down, whichever gives the lower output, each one spacing
halved until the vertex is a trim the ship can sail.
"""
function start_step(trim::SettingTrim, start, i)
    output_at(step) = trim(shifted(start, step, i))
    up, down = sailable_step(output_at, 1.0), sailable_step(output_at, -1.0)
    return output_at(up) <= output_at(down) ? up : down
end

"`step` [spacings], halved until `output_at(step)` is finite or below the trim tolerance"
function sailable_step(output_at, step)
    while !isfinite(output_at(step)) && abs(step) > TRIM_TOLERANCE
        step /= 2
    end
    return step
end

"""
    StepSimplexer(steps)

First Nelder-Mead simplex of the start and, for each variable, the start moved by its
`steps`.
"""
struct StepSimplexer <: Optim.Simplexer
    steps::Vector{Float64}
end

Optim.simplexer(simplexer::StepSimplexer, start) =
    [[start]; [start .+ step .* (eachindex(start) .== i)
               for (i, step) in enumerate(simplexer.steps)]]

"most Nelder-Mead iterations of a joint trim of kite and standing rig"
const JOINT_TRIM_ITERATIONS = 200

"standard deviation of the engine output over the simplex that ends a joint trim [W]"
const JOINT_TRIM_TOLERANCE = 1.0

"""
Required thrust [N], rig force and setting of the least engine output among the
[`TrimChoice`](@ref)s `found`, as [`best_trim`](@ref) returns them.
"""
function trim_result(found)
    _, best = findmin(choice -> choice.output, found)
    (; trim, position) = found[best]
    setting = trim_setting(trim, position)
    point = trim_point(trim.output, setting)
    isfinite(point.output) || return (; thrust=Inf, force=NO_RIG_FORCE, setting)
    return (; point.thrust, point.force, setting)
end
