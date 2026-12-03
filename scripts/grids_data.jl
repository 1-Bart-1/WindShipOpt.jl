# SPDX-FileCopyrightText: 2026 Bart van de Lint
# SPDX-License-Identifier: AGPL-3.0-or-later

# Site step of the companion website in site/: the outbound corridor the run routes on for
# every route, its nodes and the edges the router may take, which the passage page draws.
# Included by paper.jl after explorer_data.jl.

"""
    grid_edges(corridor)

Per node of `corridor`, stage after stage, the bits of the steps of its usable edges.
"""
function grid_edges(corridor)
    stage_count, lateral_count = size(corridor.lat)
    edges = zeros(Int, lateral_count, stage_count)
    for stage in 1:(stage_count - 1), lateral in 1:lateral_count
        for (step, course) in enumerate(view(corridor.edge_course, stage, lateral, :))
            isnan(course) || (edges[lateral, stage] |= 1 << (step - 1))
        end
    end
    return vec(edges)
end

"""
    grid_data(corridor)

The nodes of `corridor` for the site, stage after stage: positions [deg ×100], kinds (`w`
water, `x` unusable) and [`grid_edges`](@ref); its stage and row spacing [nmi].
"""
function grid_data(corridor)
    stage_count, lateral_count = size(corridor.lat)
    kind = [corridor.water[stage, lateral] ? 'w' : 'x'
            for lateral in 1:lateral_count, stage in 1:stage_count]
    return (; stages=stage_count, laterals=lateral_count, corridor.reach,
        stage_spacing=WindShipOpt.OCEAN_SPACING,
        lateral_spacing=corridor.lateral_spacing / NAUTICAL_MILE,
        lat=vec(round.(Int, 100 .* permutedims(corridor.lat))),
        lon=vec(round.(Int, 100 .* permutedims(corridor.lon))), kind=String(vec(kind)),
        edges=grid_edges(corridor))
end

"""
    grids_data()

Write grids.json: the [`grid_data`](@ref) of the outbound corridor of every route as the
run in use routes it.
"""
function grids_data()
    grids = Dict(string(name) => grid_data(first(corridors(name))) for name in route_names)
    document = (; fidelity=string(paper_run.fidelity),
        git_commit=paper_run.record["git_commit"], weather=weather_name,
        routes=[(; name=string(name), label=route_label(name)) for name in route_names],
        grids)
    write_named_json("grids.json", document)
    println("grids: ", filesize(run_file("grids.json")) ÷ 1000, " kB")
end
