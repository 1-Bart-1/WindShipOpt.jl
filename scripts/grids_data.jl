# SPDX-FileCopyrightText: 2026 Bart van de Lint
# SPDX-License-Identifier: AGPL-3.0-or-later

# Site step of the companion website in site/: the grid of the router's first plan, over the
# whole ocean, on every route, its nodes and the edges the plan may take, which the passage
# page draws. Included by paper.jl after explorer_data.jl.

"""
    grid_edges(grid)

Per node of the [`PlanGrid`](@ref) `grid`, stage after stage, the bits of the steps of its
usable edges.
"""
grid_edges(grid) = [sum(1 << (step - 1) for step in axes(grid.edge_course, 1)
                        if !isnan(grid.edge_course[step, node]); init=0)
                    for node in vec(CartesianIndices(grid.lat))]

"widest spacing of the rows of the [`PlanGrid`](@ref) `grid` over its stages [nmi]"
row_spacing(grid) = maximum(WindShipOpt.distance(grid.lat[1, stage], grid.lon[1, stage],
    grid.lat[2, stage], grid.lon[2, stage]) for stage in axes(grid.lat, 2)) / NAUTICAL_MILE

"""
    grid_data(grid)

The nodes of the [`PlanGrid`](@ref) `grid` for the site, stage after stage: positions
[deg ×100], kinds (`w` water, `x` unusable) and [`grid_edges`](@ref);
its [`row_spacing`](@ref).
"""
function grid_data(grid)
    laterals, stages = size(grid.lat)
    return (; stages, laterals, reach=WindShipOpt.PLAN_REACH,
        lateral_spacing=row_spacing(grid), lat=vec(round.(Int, 100 .* grid.lat)),
        lon=vec(round.(Int, 100 .* grid.lon)),
        kind=String([open ? 'w' : 'x' for open in vec(grid.open)]), edges=grid_edges(grid))
end

"grid of the first plan of a passage through `corridor` by the router settings in force"
ocean_grid(corridor) =
    first(WindShipOpt.ocean_grid(corridor, WindShipOpt.ROUTER_SETTINGS[].planner))

"""
    grids_data()

Write grids.json: the [`grid_data`](@ref) of the [`ocean_grid`](@ref) of every route as the
run in use routes it, `out` and `back`.
"""
function grids_data()
    grids = Dict(map(smoke_cut(route_names)) do name
        out, back = grid_data.(ocean_grid.(corridors(name, corridor_scale())))
        return string(name) => (; out, back)
    end)
    write_named_json("grids.json", (; grids))
    println("grids: ", filesize(run_file("grids.json")) ÷ 1000, " kB")
end
