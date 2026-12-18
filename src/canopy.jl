# SPDX-FileCopyrightText: 2026 Bart van de Lint
# SPDX-License-Identifier: AGPL-3.0-or-later

"""
    Canopy

Mass and price of the canopy of a soft kite, ram-air, single-skin or leading-edge
inflatable with its tubes, per m^2 of projected kite area.
"""
struct Canopy{C <: Real}
    "canopy mass per projected area [kg/m^2]"
    mass_per_area::Float64
    "manufacturing cost per projected area [USD/m^2]"
    cost_per_area::C
end

"""
    load_path_mass(assumptions, area, aspect_ratio, force_per_area)

Mass [kg/m^2] per projected m^2 of what carries the load from the cloth of a soft kite of
projected `area` [m^2] and projected `aspect_ratio` to its tether at the force limit
`force_per_area` [kN/m^2]: bridle lines, line attachments, load tapes and reinforcements,
`canopy_load_path_mass` per kN/m^2 and per m of projected span.
"""
load_path_mass(assumptions::Assumptions, area, aspect_ratio, force_per_area) =
    assumptions[:canopy_load_path_mass] * force_per_area * sqrt(area * aspect_ratio)

"""
    cloth_area_ratio(assumptions)

Cloth [m^2] per m^2 of projected area of a ram-air canopy: on each flat m^2 two skins, and
ribs and diagonals in proportion to `canopy_chord_cells`, its chord over its cell width.
"""
cloth_area_ratio(assumptions::Assumptions) = assumptions[:canopy_flat_area_ratio] *
    (assumptions[:canopy_skin_cloth_ratio] +
     assumptions[:canopy_rib_cloth_ratio] * assumptions[:canopy_chord_cells])

"""
    skin_tension(assumptions, cell_width)

Peak tension [N/m] of the top skin near the leading edge of cells `cell_width` [m] wide at
the force limit `kite_max_force_per_area`: that pressure times the radius it bulges to.
"""
skin_tension(assumptions::Assumptions, cell_width) =
    1e3assumptions[:kite_max_force_per_area] *
    assumptions[:canopy_leading_edge_pressure_ratio] *
    assumptions[:canopy_skin_radius_ratio] * cell_width

"""
    aged_strength(assumptions, weight)

Strength [N/m] of canopy cloth of `weight` [g/m^2] after the UV loss `canopy_cloth_uv_loss`.
"""
aged_strength(assumptions::Assumptions, weight) =
    (1 - assumptions[:canopy_cloth_uv_loss]) *
    assumptions[:canopy_cloth_specific_strength] * weight

"mean projected chord [m] of a kite of projected `area` [m^2] and `aspect_ratio`"
mean_chord(area, aspect_ratio) = sqrt(area / aspect_ratio)

"""
    light_cloth_chord(assumptions)

Mean projected chord [m] of a ram-air canopy up to which its aged cloth of
`canopy_cloth_weight` keeps `canopy_cloth_margin` times its [`skin_tension`](@ref) on cells
of that chord over `canopy_chord_cells`.
"""
light_cloth_chord(assumptions::Assumptions) = assumptions[:canopy_chord_cells] *
    aged_strength(assumptions, assumptions[:canopy_cloth_weight]) /
    (assumptions[:canopy_cloth_margin] * skin_tension(assumptions, 1.0))

"""
    cloth_weight(assumptions, chord)

Cloth weight [g/m^2] of a ram-air canopy of mean projected `chord` [m]:
`canopy_cloth_weight` up to its [`light_cloth_chord`](@ref), heavier in proportion to the
chord beyond it.
"""
cloth_weight(assumptions::Assumptions, chord) =
    assumptions[:canopy_cloth_weight] * max(1, chord / light_cloth_chord(assumptions))

"flat over projected area at which `canopy_fabric_cost` is stated"
const SURVEY_FLAT_AREA_RATIO = 25 / 18

"""
    cloth_price(assumptions, weight)

Price [USD] a series maker pays for a sewn m^2 of cloth of `weight` [g/m^2], offcuts
included: the retail price of weightless cloth times `canopy_cloth_series_ratio`, plus
`canopy_cloth_price_per_weight` per g/m^2.
"""
cloth_price(assumptions::Assumptions, weight) =
    assumptions[:canopy_cloth_series_ratio] * assumptions[:canopy_cloth_base_price] +
    assumptions[:canopy_cloth_price_per_weight] * weight

"""
    sewing_cost(assumptions, area)

Cost [USD/m^2] per projected m^2 of the sewing and reinforcements of a soft kite of
projected `area` [m^2]: the surveyed `canopy_fabric_cost` less the cloth of a ram-air kite
in `canopy_cloth_weight`, falling with the seam per m^2 as the square root of
`canopy_survey_area` over `area` for kites larger than the surveyed one, sewn at
`canopy_sewing_wage_ratio` of the surveyed wage and brought to the `production_unit`-th
unit by its [`production_factor`](@ref) from `survey_series_units`.
"""
function sewing_cost(assumptions::Assumptions, area)
    surveyed = assumptions[:usd_per_eur] * SURVEY_FLAT_AREA_RATIO *
               assumptions[:canopy_fabric_cost]
    sewing = surveyed - cloth_area_ratio(assumptions) *
                        cloth_price(assumptions, assumptions[:canopy_cloth_weight])
    return sewing * min(1, sqrt(assumptions[:canopy_survey_area] / area)) *
           assumptions[:canopy_sewing_wage_ratio] *
           production_factor(assumptions, assumptions[:survey_series_units])
end

"""
    load_path_costs(assumptions, mass)

Cost [USD/m^2] per projected m^2 of the lines and the tapes of a load path of `mass`
[kg/m^2]: its `canopy_line_share` of Dyneema line at `tether_price` and the rest polyester
tape at `webbing_price`.
"""
function load_path_costs(assumptions::Assumptions, mass)
    share = assumptions[:canopy_line_share]
    return (lines=mass * share * assumptions[:tether_price],
        tapes=mass * (1 - share) * assumptions[:webbing_price])
end

"""
    soft_canopy_costs(assumptions, area, cloth, load_path)

Cost [USD/m^2] per projected m^2 of each part of the canopy of a soft kite of projected
`area` [m^2] whose cloth costs `cloth` [USD/m^2] and whose load path weighs `load_path`
[kg/m^2]: that cloth, its [`sewing_cost`](@ref) and its [`load_path_costs`](@ref).
"""
soft_canopy_costs(assumptions::Assumptions, area, cloth, load_path) = (cloth=cloth,
    sewing=sewing_cost(assumptions, area), load_path_costs(assumptions, load_path)...)

"""
    canopy_cost_parts(assumptions, area, aspect_ratio)

[`soft_canopy_costs`](@ref) of the ram-air canopy of a kite of projected `area` [m^2] and
projected `aspect_ratio`: its [`cloth_area_ratio`](@ref) of its [`cloth_weight`](@ref) at
its [`mean_chord`](@ref) at its [`cloth_price`](@ref), and its [`load_path_mass`](@ref) at
`kite_max_force_per_area`.
"""
function canopy_cost_parts(assumptions::Assumptions, area, aspect_ratio)
    weight = cloth_weight(assumptions, mean_chord(area, aspect_ratio))
    load_path = load_path_mass(assumptions, area, aspect_ratio,
        assumptions[:kite_max_force_per_area])
    return soft_canopy_costs(assumptions, area,
        cloth_area_ratio(assumptions) * cloth_price(assumptions, weight), load_path)
end

"""
    Canopy(assumptions, area, aspect_ratio, frame=nothing)

[`Canopy`](@ref) of a ram-air kite, with no `frame`, of projected `area` [m^2] and
projected `aspect_ratio`: its [`cloth_area_ratio`](@ref) of its [`cloth_weight`](@ref) at
its mean chord and its [`load_path_mass`](@ref) at `kite_max_force_per_area`, at the sum of
its [`canopy_cost_parts`](@ref).
"""
function Canopy(assumptions::Assumptions, area, aspect_ratio, ::Nothing=nothing)
    weight = cloth_weight(assumptions, mean_chord(area, aspect_ratio))
    load_path = load_path_mass(assumptions, area, aspect_ratio,
        assumptions[:kite_max_force_per_area])
    return Canopy(1e-3cloth_area_ratio(assumptions) * weight + load_path,
        sum(canopy_cost_parts(assumptions, area, aspect_ratio)))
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
    Canopy(assumptions, area, aspect_ratio, ::TubeFrame)

[`Canopy`](@ref) of a leading-edge inflatable kite of projected `area` [m^2] and
`aspect_ratio`: one skin of `canopy_cloth_weight` with its [`load_path_mass`](@ref) at
`lei_max_force_per_area`, and its [`tube_mass`](@ref) spread over `lei_tube_surface`, at the
[`soft_canopy_costs`](@ref) of the [`cloth_price`](@ref) of each.
"""
function Canopy(assumptions::Assumptions, area, aspect_ratio, ::TubeFrame)
    load_path = load_path_mass(assumptions, area, aspect_ratio,
        assumptions[:lei_max_force_per_area])
    skin, skin_weight = assumptions[:lei_flat_area_ratio], assumptions[:canopy_cloth_weight]
    tubes, surface = tube_mass(assumptions, area), assumptions[:lei_tube_surface]
    mass = 1e-3skin * skin_weight + load_path + tubes
    cloth = skin * cloth_price(assumptions, skin_weight) +
            surface * cloth_price(assumptions, 1e3tubes / surface)
    return Canopy(mass, sum(soft_canopy_costs(assumptions, area, cloth, load_path)))
end

"""
    SingleSkin

The canopy of a single-skin kite: one layer of cloth with no ribs and no tubes, held in
shape by the air and by more bridle lines than a ram-air kite needs.
"""
struct SingleSkin end

"""
    Canopy(assumptions, area, aspect_ratio, ::SingleSkin)

[`Canopy`](@ref) of a single-skin kite of projected `area` [m^2] and `aspect_ratio`: one
skin of `canopy_cloth_weight` on each flat m^2 and the [`load_path_mass`](@ref) of a
ram-air canopy grown with its `single_skin_line_ratio` of bridle line, at the
[`soft_canopy_costs`](@ref) of the skin's [`cloth_price`](@ref).
"""
function Canopy(assumptions::Assumptions, area, aspect_ratio, ::SingleSkin)
    skin, weight = assumptions[:canopy_flat_area_ratio], assumptions[:canopy_cloth_weight]
    load_path = assumptions[:single_skin_line_ratio] * load_path_mass(assumptions, area,
        aspect_ratio, assumptions[:kite_max_force_per_area])
    return Canopy(1e-3skin * weight + load_path, sum(soft_canopy_costs(assumptions, area,
        skin * cloth_price(assumptions, weight), load_path)))
end
