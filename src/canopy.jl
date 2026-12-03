# SPDX-FileCopyrightText: 2026 Bart van de Lint
# SPDX-License-Identifier: AGPL-3.0-or-later

"""
    Canopy

Mass and price of a ram-air canopy sewn from polyester ripstop of one cloth weight, per
m^2 of projected kite area.
"""
struct Canopy{C <: Real}
    "canopy mass per projected area [kg/m^2]"
    mass_per_area::Float64
    "manufacturing cost per projected area [USD/m^2]"
    cost_per_area::C
end

"""
    force_rating(assumptions, force_per_area=assumptions[:kite_max_force_per_area])

Force limit `force_per_area` [kN/m^2] over the `canopy_cloth_reference_force` that the
canopy's mass overhead is stated at [-].
"""
force_rating(assumptions::Assumptions,
    force_per_area=assumptions[:kite_max_force_per_area]) =
    force_per_area / assumptions[:canopy_cloth_reference_force]

"""
    cloth_area_ratio(assumptions)

Cloth [m^2] per m^2 of projected area of a ram-air canopy: on each flat m^2 two skins, and
ribs and diagonals in proportion to `canopy_chord_cells`, its chord over its cell width.
"""
cloth_area_ratio(assumptions::Assumptions) = assumptions[:canopy_flat_area_ratio] *
    (assumptions[:canopy_skin_cloth_ratio] +
     assumptions[:canopy_rib_cloth_ratio] * assumptions[:canopy_chord_cells])

"""
    skin_tension(assumptions, cell_width, force_per_area)

Peak tension [N/m] of the top skin near the leading edge of cells `cell_width` [m] wide at
the force limit `force_per_area` [kN/m^2], by default `kite_max_force_per_area`: that
pressure times the radius it bulges to.
"""
skin_tension(assumptions::Assumptions, cell_width,
    force_per_area=assumptions[:kite_max_force_per_area]) =
    1e3force_per_area * assumptions[:canopy_leading_edge_pressure_ratio] *
    assumptions[:canopy_skin_radius_ratio] * cell_width

"""
    aged_strength(assumptions, weight)

Strength [N/m] of canopy cloth of `weight` [g/m^2] after the UV loss `canopy_cloth_uv_loss`.
"""
aged_strength(assumptions::Assumptions, weight) =
    (1 - assumptions[:canopy_cloth_uv_loss]) *
    assumptions[:canopy_cloth_specific_strength] * weight

"""
    cloth_weight(assumptions, chord)

Cloth weight [g/m^2] of a ram-air canopy of mean projected `chord` [m]:
`canopy_cloth_weight`, heavier where aged cloth would keep less than `canopy_cloth_margin`
times its [`skin_tension`](@ref) on cells of `chord` over `canopy_chord_cells`.
"""
function cloth_weight(assumptions::Assumptions, chord)
    tension = skin_tension(assumptions, chord / assumptions[:canopy_chord_cells])
    needed = assumptions[:canopy_cloth_margin] * tension / aged_strength(assumptions, 1.0)
    return max(assumptions[:canopy_cloth_weight], needed)
end

"flat over projected area at which `canopy_structure_cost` is stated"
const SURVEY_FLAT_AREA_RATIO = 25 / 18

"""
    cloth_price(assumptions, weight)

Price [USD] a series maker pays for a sewn m^2 of cloth of `weight` [g/m^2], offcuts
included: the retail price over weight times `canopy_cloth_series_ratio`.
"""
cloth_price(assumptions::Assumptions, weight) = assumptions[:canopy_cloth_series_ratio] *
    (assumptions[:canopy_cloth_base_price] +
     assumptions[:canopy_cloth_price_per_weight] * weight)

"""
    canopy_cost(assumptions, chord)

Cost [USD/m^2] per projected m^2 of the canopy of mean projected `chord` [m]: the surveyed
[`sewing_cost`](@ref) and its [`cloth_area_ratio`](@ref) of its [`cloth_weight`](@ref) at
its [`cloth_price`](@ref).
"""
canopy_cost(assumptions::Assumptions, chord) = sewing_cost(assumptions) +
    cloth_area_ratio(assumptions) *
    cloth_price(assumptions, cloth_weight(assumptions, chord))

"""
    sewing_cost(assumptions)

Cost [USD/m^2] per projected m^2 of a soft kite besides its cloth: the surveyed
`canopy_structure_cost` less the cloth of a ram-air kite in `canopy_cloth_weight`.
"""
function sewing_cost(assumptions::Assumptions)
    surveyed = assumptions[:usd_per_eur] * SURVEY_FLAT_AREA_RATIO *
               assumptions[:canopy_structure_cost]
    return surveyed - cloth_area_ratio(assumptions) *
                      cloth_price(assumptions, assumptions[:canopy_cloth_weight])
end

"""
    Canopy(assumptions, area, aspect_ratio)

[`Canopy`](@ref) of a kite of projected `area` [m^2] and projected `aspect_ratio`: its
[`cloth_area_ratio`](@ref) of its [`cloth_weight`](@ref) at its mean chord plus the mass
overhead of seams, tapes and reinforcements in proportion to the force limit, at its
[`canopy_cost`](@ref).
"""
function Canopy(assumptions::Assumptions, area, aspect_ratio)
    chord = sqrt(area / aspect_ratio)
    weight = cloth_weight(assumptions, chord)
    return Canopy(1e-3cloth_area_ratio(assumptions) * weight +
                  assumptions[:canopy_mass_overhead] * force_rating(assumptions),
        canopy_cost(assumptions, chord))
end

"""
    TubeFrame

The inflated leading-edge tube and struts that hold the shape of a leading-edge inflatable
kite, whose canopy is a single skin.
"""
struct TubeFrame end

"""
    tube_mass(assumptions, area)

Mass [kg/m^2] per projected m^2 of the tubes of a leading-edge inflatable kite of projected
`area` [m^2]: those of the reference kite, grown with the square root of the area and in
proportion to the force limit per area, as a kite of one shape needs a pressure in
proportion to its force per area and a tube wall in proportion to pressure times diameter.
"""
tube_mass(assumptions::Assumptions, area) = assumptions[:lei_tube_mass] *
    sqrt(area / assumptions[:lei_reference_area]) *
    assumptions[:lei_max_force_per_area] / assumptions[:lei_reference_force_per_area]

"""
    Canopy(assumptions, area, ::TubeFrame)

[`Canopy`](@ref) of a leading-edge inflatable kite of projected `area` [m^2]: one skin of
`canopy_cloth_weight` with the mass overhead of a ram-air canopy for its force limit, and
its [`tube_mass`](@ref) spread over `lei_tube_surface`, at the [`sewing_cost`](@ref) of a
soft kite and the [`cloth_price`](@ref) of each.
"""
function Canopy(assumptions::Assumptions, area, ::TubeFrame)
    rating = force_rating(assumptions, assumptions[:lei_max_force_per_area])
    skin, skin_weight = assumptions[:lei_flat_area_ratio], assumptions[:canopy_cloth_weight]
    tubes, surface = tube_mass(assumptions, area), assumptions[:lei_tube_surface]
    mass = 1e-3skin * skin_weight + assumptions[:canopy_mass_overhead] * rating + tubes
    return Canopy(mass,
        sewing_cost(assumptions) + skin * cloth_price(assumptions, skin_weight) +
        surface * cloth_price(assumptions, 1e3tubes / surface))
end

"""
    SingleSkin

The canopy of a single-skin kite: one layer of cloth with no ribs and no tubes, held in
shape by the air and by more bridle lines than a ram-air kite needs.
"""
struct SingleSkin end

"""
    Canopy(assumptions, area, ::SingleSkin)

[`Canopy`](@ref) of a single-skin kite: one skin of `canopy_cloth_weight` on each flat m^2,
the mass overhead of a ram-air canopy grown with its `single_skin_line_ratio` of bridle line,
at the [`sewing_cost`](@ref) of a soft kite and the skin's [`cloth_price`](@ref).
"""
function Canopy(assumptions::Assumptions, area, ::SingleSkin)
    skin, weight = assumptions[:canopy_flat_area_ratio], assumptions[:canopy_cloth_weight]
    overhead = assumptions[:single_skin_line_ratio] * assumptions[:canopy_mass_overhead] *
               force_rating(assumptions)
    return Canopy(1e-3skin * weight + overhead,
        sewing_cost(assumptions) + skin * cloth_price(assumptions, weight))
end
