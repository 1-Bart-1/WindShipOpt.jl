# SPDX-FileCopyrightText: 2026 Bart van de Lint
# SPDX-License-Identifier: AGPL-3.0-or-later

# How the weather router planned one routed passage: a data step routes it and saves the grid
# and path of each of its plans and the passage with its speeds and kite flights, and the
# figure draws them with the weather met.

"""
    router_plans_data()

The [`guadeloupe_passage`](@ref) from the first departure of the passage ship with a
3200 m^2 kite, in the run's directory:

  - router_nodes.csv: per open node of each plan, its plan (0 over the whole ocean, then by
    band), stage, lateral, latitude and longitude [°] and [`grid_edges`](@ref);
  - router_paths.csv: per plan the latitude, longitude [°], hours after departure, speed
    commanded to get there [m/s] and whether the kite flies at each stage of its path, that
    of the path alone as the ship sails it;
  - router_trace.csv: hours after departure, speed held [m/s], 10 m wind east and north
    [m/s] and whether the kite flies, along the passage.

Errors where the planner finds no passage.
"""
function router_plans_data()
    departure = departures[1]
    area = Dict(reference_rigs)["kite"]
    passage = only(stored_results(guadeloupe_passage, [("kite", area, departure)],
        (; assumptions)))
    (isnothing(passage) || isempty(passage.passes)) &&
        error("no planned passage to Guadeloupe from $departure h")
    (; leg, trace, passes) = passage
    planned = last_passes(passes)[1:(end - 1)]
    write_rows("router_nodes.csv", reduce(vcat, plan_nodes.(planned)))
    write_rows("router_paths.csv", [reduce(vcat, plan_stops.(planned));
        [(; plan=length(planned), lat, lon, hour, speed, flying=mode == WindShipOpt.FLYING)
         for (lat, lon, hour, speed, mode) in leg.path]])
    write_table("router_trace.csv"; hour=trace.time, trace.speed, trace.wind_east,
        trace.wind_north, trace.flying)
end

"write the named tuples `records` to the file `name` of the run, a column per name"
write_rows(name, records) = write_table(name;
    (key => getproperty.(records, key) for key in keys(first(records)))...)

"rows of router_nodes.csv of a [`PlanPass`](@ref)"
function plan_nodes((; band, grid)::PlanPass)
    edges = reshape(grid_edges(grid), size(grid.lat))
    return [(; plan=band, stage=node[2], lateral=node[1], lat=grid.lat[node],
                lon=grid.lon[node], edges=edges[node]) for node in findall(grid.open)]
end

"rows of router_paths.csv of a [`PlanPass`](@ref)"
plan_stops((; band, path)::PlanPass) =
    [(; plan=band, node.lat, node.lon, hour=node.time, node.speed, flying=node.aloft)
     for node in path]

"""
    router_case()

The passage of [`router_plans_data`](@ref) as its files hold it: a named tuple of `plans`,
each with its `nodes` by (stage, lateral), of `lat`, `lon` [°] and `edges`, and its `path`,
of `lat`, `lon` [°], `hour`, `speed` [m/s] and `flying`, the last without nodes; the
`weather` it left in at `departure` [h]; and the `trace`, of `time` [h], `speed` [m/s],
`wind_east`, `wind_north` [m/s] and `flying`.
"""
function router_case()
    nodes = read_table(data_file("router_nodes.csv"))
    stops = read_table(data_file("router_paths.csv"))
    plans = map(sort(unique(stops["plan"]))) do plan
        (; nodes=Dict((Int(nodes["stage"][row]), Int(nodes["lateral"][row])) =>
                (; lat=nodes["lat"][row], lon=nodes["lon"][row],
                    edges=Int(nodes["edges"][row])) for row in rows(nodes, "plan" => plan)),
            path=[(; lat=stops["lat"][row], lon=stops["lon"][row], hour=stops["hour"][row],
                      speed=stops["speed"][row], flying=stops["flying"][row] == 1)
                  for row in rows(stops, "plan" => plan)])
    end
    samples = read_table(data_file("router_trace.csv"))
    trace = (; time=samples["hour"], speed=samples["speed"],
        wind_east=samples["wind_east"], wind_north=samples["wind_north"],
        flying=samples["flying"] .== 1)
    return (; plans, weather, departure=departures[1], trace)
end

"longitude and latitude [deg] of `stop`, a node or a stop of a path, as a point"
stop_point(stop) = Point2f(stop.lon, stop.lat)

"[`stop_point`](@ref)s of the `nodes` of a plan within `limits`"
nodes_within(nodes, limits) =
    [stop_point(node) for node in values(nodes) if within(limits, node.lon, node.lat)]

"""
    draw_edge_fans!(axis, plan)

The edges the first of the [`router_case`](@ref)'s plans, `plan`, may take out of each node
of its path.
"""
function draw_edge_fans!(axis, (; nodes, path))
    segments = Point2f[]
    for (stage, stop) in enumerate(path[1:(end - 1)])
        lateral = argmin(lateral -> hypot(nodes[stage, lateral].lat - stop.lat,
                nodes[stage, lateral].lon - stop.lon),
            [lateral for (each, lateral) in keys(nodes) if each == stage])
        node = nodes[stage, lateral]
        for step in 1:(2WindShipOpt.PLAN_REACH + 1)
            node.edges >> (step - 1) & 1 == 1 || continue
            next = nodes[stage + 1, lateral + step - WindShipOpt.PLAN_REACH - 1]
            push!(segments, stop_point(node), stop_point(next))
        end
    end
    linesegments!(axis, segments; edge_style...)
end

"""
    draw_met_wind!(axis, case)

Arrows of the wind 10 m above the sea at every second row and stage of the nodes of the
first plan of `case`, each at the hour the passage came nearest its stage and at the
[`met_wind_scale`](@ref), those whose tip stays within the limits of `axis`.
"""
function draw_met_wind!(axis, (; plans, weather, departure))
    (; nodes, path) = first(plans)
    points, vectors = Point2f[], Vec2f[]
    for ((stage, lateral), node) in nodes
        iseven(stage) && iseven(lateral) || continue
        met = argmin(stop -> hypot(stop.lat - path[stage].lat, stop.lon - path[stage].lon),
            last(plans).path)
        push!(points, stop_point(node))
        push!(vectors, met_wind_scale * Vec2f(wind(weather, node.lat, node.lon,
            departure + met.hour)...))
    end
    inside = [within(axis.limits[], tip...) for tip in points .+ vectors]
    arrows2d!(axis, points[inside], vectors[inside]; wind_arrow_style...)
end

"""
scale [deg per m/s] of the wind arrows, which lie two rows of the first plan apart, by
[`figure_style`](@ref)
"""
met_wind_scale = 2 * WindShipOpt.PlannerSettings().ocean_row_spacing / 60 /
                 figure_style["router"]["arrow_wind"]

"""
    draw_passage!(speed_axis, wind_axis, case; window_days)

Speed held and 10 m wind speed along the passage of `case` by days since departure, and the
speed its first plan commands, with the hours the kite flies shaded and the first and last
of `window_days` marked.
"""
function draw_passage!(speed_axis, wind_axis, case; window_days)
    (; trace) = case
    days = trace.time ./ 24
    for axis in (speed_axis, wind_axis)
        draw_flights!(axis, days, trace.flying)
        vlines!(axis, collect(window_days); color=window_colour, linewidth=line_width)
        xlims!(axis, 0, last(days))
    end
    (; path) = first(case.plans)
    stairs!(speed_axis, getproperty.(path, :hour) ./ 24, getproperty.(path, :speed) ./ KNOT;
        step=:pre, color=plan_colours[1], linewidth=line_width)
    stairs!(speed_axis, days, trace.speed ./ KNOT; step=:post, color=:black)
    stairs!(wind_axis, days, hypot.(trace.wind_east, trace.wind_north); step=:post,
        color=:black)
end

"""
    draw_flights!(axis, days, flying)

Shade the spans of `days` in which `flying` holds, each sample standing until the next.
"""
function draw_flights!(axis, days, flying)
    starts, stops = Float64[], Float64[]
    for i in 1:(length(days) - 1)
        flying[i] || continue
        if i > 1 && flying[i - 1]
            stops[end] = days[i + 1]
        else
            push!(starts, days[i])
            push!(stops, days[i + 1])
        end
    end
    isempty(starts) || vspan!(axis, starts, stops; color=flight_shade)
end

"line style of the edges a plan may take"
edge_style = (; color=style_colour("guide"), linewidth=style_size("dimension"))

"names in the [`figure_style`](@ref) of the plans on a grid, in the order made"
plan_names = ["ocean_plan", "wide_band", "narrow_band"]

"colours of the nodes of the plans of [`plan_names`](@ref)"
plan_colours = style_colour.(plan_names)

"diameters [pt] of the nodes of the plans of [`plan_names`](@ref) on the zoomed map"
plan_dots = [3.2, 2.4, 1.6]

"colour of the hours a kite flies along a passage"
flight_shade = (palette[1], 0.25)

"colour of the frame of the zoomed window and of its days on the time axis"
window_colour = style_colour("accent")

"""
    draw_plans!(axis, case; dots=plan_dots)

The nodes of each plan of `case` within the limits of a longitude-latitude `axis` in its
colour, `dots` [pt] across, and over them the path of the first plan and the passage, in the
kite's colour where the kite flies.
"""
function draw_plans!(axis, (; plans); dots=plan_dots)
    for (plan, color, dot) in zip(plans, plan_colours, dots)
        scatter!(axis, nodes_within(plan.nodes, axis.limits[]); color, markersize=pt(dot))
    end
    lines!(axis, stop_point.(first(plans).path); color=first(plan_colours),
        linewidth=line_width)
    draw_track!(axis, last(plans).path)
end

"""
    draw_track!(axis, path)

The track of `path`, twice as wide in the kite's colour where it flies.
"""
function draw_track!(axis, path)
    track = stop_point.(path)
    lines!(axis, track; color=:black, linewidth=line_width)
    for i in 2:length(track)
        path[i].flying && lines!(axis, track[(i - 1):i]; color=palette[1],
            linewidth=2line_width)
    end
end

"""
    map_axis(position, limits, title)

A longitude-latitude axis at `position` within `limits` (west, east, south, north) [deg],
with land drawn.
"""
function map_axis(position, limits, title)
    axis = Axis(position; aspect=DataAspect(), limits, title, xlabel="longitude [°]",
        ylabel="latitude [°]")
    draw_land!(axis, mask; lons=limits[1]:0.25:limits[2], lats=limits[3]:0.25:limits[4])
    return axis
end

"""
    router_panels!(positions, case; window, titles)

Axes at the grid `positions` of a figure, a named tuple of `overview`, `zoom`, `speed` and
`wind`, with the `titles` named alike: the [`draw_plans!`](@ref) of `case` over the whole
ocean with the frame of `window` (west, east, south, north) [deg], and within `window` with
the edges of the first plan and the wind met; and its [`draw_passage!`](@ref) with the
[`window_days`](@ref) marked. Returns the zoomed axis.
"""
function router_panels!(positions, case; window, titles)
    overview = map_axis(positions.overview, ocean_limits(case), titles.overview)
    overview.xticks = WilkinsonTicks(4)
    draw_plans!(overview, case; dots=[1.1, 1.3, 0.9])
    west, east, south, north = window
    poly!(overview, Rect2f(west, south, east - west, north - south); color=:transparent,
        strokecolor=window_colour, strokewidth=line_width)
    zoom = map_axis(positions.zoom, window, titles.zoom)
    zoom.yticks = WilkinsonTicks(4; Q=[(1, 1.0), (2, 1.0), (5, 1.0)])
    zoom.leftspinecolor = zoom.rightspinecolor = zoom.topspinecolor =
        zoom.bottomspinecolor = window_colour
    draw_edge_fans!(zoom, first(case.plans))
    draw_plans!(zoom, case)
    draw_met_wind!(zoom, case)
    speed_axis = Axis(positions.speed; title=titles.speed, ylabel="speed [kn]",
        xticklabelsvisible=false, yticks=WilkinsonTicks(3))
    wind_axis = Axis(positions.wind; title=titles.wind, xlabel="days since departure",
        ylabel="wind [m/s]", yticks=WilkinsonTicks(3))
    linkxaxes!(speed_axis, wind_axis)
    draw_passage!(speed_axis, wind_axis, case;
        window_days=window_days(last(case.plans).path, window))
    return zoom
end

"""
    met_wind_key!(position, scale)

A borderless axis at the grid `position`, at its left, holding the [`wind_key!`](@ref)
of a 10 m/s wind at the `scale` [deg per m/s] of [`draw_met_wind!`](@ref), 0.5° high; its
width and height are yet to be set to its limits at the scale of the map it keys.
"""
function met_wind_key!(position, scale)
    speed, height = 10, 0.5
    key = Axis(position; tellwidth=false, halign=:left,
        limits=(-0.05, speed * scale + 2.8height + 0.05, -0.05, height + 0.05))
    hidedecorations!(key)
    hidespines!(key)
    wind_key!(key, Point2f(0, 0), speed, scale, height)
    return key
end

"legend entries and labels of the marks of [`router_panels!`](@ref)"
function router_legend_entries()
    entries = [[MarkerElement(; marker=:circle, color, markersize=pt(dot))
                for (color, dot) in zip(plan_colours, plan_dots)];
        LineElement(; edge_style...); LineElement(color=:black, linewidth=line_width);
        [[PolyElement(color=flight_shade),
            LineElement(color=palette[1], linewidth=2line_width)]];
        LineElement(color=plan_colours[1], linewidth=line_width);
        LineElement(color=window_colour, linewidth=line_width);
        MarkerElement(marker='→', color=style_colour("wind"), markersize=pt(9))]
    return entries, style_label.([plan_names; "edges"; "passage"; "flying"; "first_path";
        "window"; "met_wind"])
end

"""
    ocean_limits(case)

Longitude and latitude limits (west, east, south, north) [deg] around the nodes of the first
plan of `case`, 1° wider on each side.
"""
function ocean_limits((; plans))
    points = stop_point.(values(first(plans).nodes))
    lons, lats = extrema(first.(points)), extrema(last.(points))
    return (floor(lons[1]) - 1, ceil(lons[2]) + 1, floor(lats[1]) - 1, ceil(lats[2]) + 1)
end

"""
    window_around(path, hours; width, height)

A window (west, east, south, north) [deg] of `width` by `height`, in whole degrees, around
the stop of `path` nearest `hours` after departure.
"""
function window_around(path, hours; width, height)
    stop = argmin(stop -> abs(stop.hour - hours), path)
    west, south = round(Int, stop.lon - width / 2), round(Int, stop.lat - height / 2)
    return (west, west + width, south, south + height)
end

"""
    window_days(path, window)

First and last days since departure at which `path` stops within `window` (west, east,
south, north) [deg].
"""
function window_days(path, window)
    inside = filter(stop -> within(window, stop.lon, stop.lat), path)
    return extrema(stop.hour / 24 for stop in inside)
end

"whether longitude `lon` and latitude `lat` [deg] lie within `window` (west, east, south,
north) [deg]"
within(window, lon, lat) = window[1] <= lon <= window[2] && window[3] <= lat <= window[4]

"height over width of `limits` (west, east, south, north) [deg]"
map_height(limits) = (limits[4] - limits[3]) / (limits[2] - limits[1])

"""
    router_figure()

The [`router_panels!`](@ref) of the [`router_case`](@ref): the overview of its plans beside
the legend and the key of the wind arrows, the zoom into 13° by 5° around where the passage
stands after 8 days across the page, and speed and wind beneath them on one time axis.
"""
function router_figure()
    case = router_case()
    window = window_around(last(case.plans).path, 8 * 24; width=13, height=5)
    figure = Figure(size=(page_width, 625))
    top = GridLayout(figure[1, 1])
    zoom = router_panels!((; overview=top[1:2, 1], zoom=figure[2, 1], speed=figure[3, 1],
            wind=figure[4, 1]), case; window,
        titles=(; overview="(a) the three plans",
            zoom="(b) their nodes near the passage",
            speed="(c) speed held", wind="(d) wind met at 10 m height"))
    Legend(top[1, 2], router_legend_entries()...; valign=:top,
        halign=:left)
    key = met_wind_key!(top[2, 2], met_wind_scale)
    rowsize!(figure.layout, 1, Fixed(150))
    rowsize!(figure.layout, 2, Aspect(1, map_height(window)))
    foreach(row -> rowsize!(figure.layout, row, Fixed(42)), 3:4)
    Makie.colorbuffer(figure)
    map_scale = widths(zoom.scene.viewport[])[1] / widths(zoom.finallimits[])[1]
    west, east, south, north = key.limits[]
    key.width, key.height = (east - west, north - south) .* map_scale
    save_figure("router", figure)
end
