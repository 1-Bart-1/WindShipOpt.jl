# SPDX-FileCopyrightText: 2026 Bart van de Lint
# SPDX-License-Identifier: AGPL-3.0-or-later

# How the weather router found one passage: a data step routes it and saves the tracks and
# costs of its searches and the passage with its speeds and kite flights, and the figure
# follows the ship through the four steps of the search.

"""
    router_search_data()

The [`guadeloupe_passage`](@ref) from the first departure of the passage ship with its kite,
in the run's directory:

  - router_tracks.csv: per stage of the track of the first search from every guess and of
    the later ones from the guess that won, up to the search that found the passage: the
    `guess`, the `round`, latitude, longitude [°], hours after departure, whether the kite
    flies, latitude and longitude [°] of either edge of the sea searched, and what an hour
    was `assumed` worth and `measured` to be worth over the ship's cost of an hour [-];
  - router_costs.csv: the `guess` and `round` of every search and the cost of its passage
    above that of the cheapest [%], `NaN` where its track cannot be sailed;
  - router_trace.csv: hours after departure, speed held [m/s], 10 m wind east and north
    [m/s] and whether the kite flies, along the passage.

Errors where the router finds no passage.
"""
function router_search_data()
    departure = departures[1]
    area = Dict(reference_rigs)["kite"]
    passage = only(stored_results(guadeloupe_passage, [("kite", area, departure)],
        (; assumptions)))
    (isnothing(passage) || isempty(passage.rounds)) &&
        error("no passage to Guadeloupe searched from $departure h")
    (; leg, trace, rounds, hourly) = passage
    searches, won = sailed_searches(rounds, leg, departure)
    drawn = filter(search -> search.round == 0 ||
                             search.guess == won.guess && search.round <= won.round,
        searches)
    corridor = first(corridors(:caribbean, corridor_scale(false)))
    write_rows("router_tracks.csv",
        reduce(vcat, searched_stages(corridor, search, hourly) for search in drawn))
    excess(search) = 100 * (search.objective / won.objective - 1)
    write_table("router_costs.csv"; guess=getfield.(searches, :guess),
        round=getfield.(searches, :round),
        excess=[isfinite(excess(search)) ? excess(search) : NaN for search in searches])
    write_table("router_trace.csv"; hour=trace.time, trace.speed, trace.wind_east,
        trace.wind_north, trace.flying)
end

"write the named tuples `records` to the file `name` of the run, a column per name"
write_rows(name, records) = write_table(name;
    (key => getproperty.(records, key) for key in keys(first(records)))...)

"""
Rows of router_tracks.csv of the [`SearchRound`](@ref) `search` over `corridor` for a ship
whose hour costs `hourly` [USD/h].
"""
function searched_stages(corridor, search, hourly)
    (; track, searched) = search
    place(stage, row) = (corridor.lat[stage, row], corridor.lon[stage, row])
    return map(eachindex(track.rows)) do stage
        lat, lon = place(stage, track.rows[stage])
        left_lat, left_lon = place(stage, first(searched[stage]))
        right_lat, right_lon = place(stage, last(searched[stage]))
        return (; search.guess, search.round, lat, lon, hour=track.hours[stage],
            flying=stage > 1 && track.flying[stage - 1], left_lat, left_lon, right_lat,
            right_lon, assumed=1 + search.assumed[stage] / hourly,
            measured=1 + search.measured[stage] / hourly)
    end
end

"""
    router_case()

The passage of [`router_search_data`](@ref) as its files hold it: a named tuple of the
`first` search from each guess and the `later` ones from the guess that won, each of its
`guess` and its `stops` with the columns of router_tracks.csv; the `costs` of every search
by guess, in the order made; the `weather` the ship left in at `departure` [h]; and the
`trace`, of `time` [h], `speed` [m/s], `wind_east`, `wind_north` [m/s] and `flying`.
"""
function router_case()
    table = read_table(data_file("router_tracks.csv"))
    names = Tuple(Symbol.(keys(table)))
    stops = [NamedTuple{names}(Tuple(table[string(name)][row] for name in names))
             for row in eachindex(table["guess"])]
    searches = [(; key.guess, key.round,
                    stops=filter(stop -> (; stop.guess, stop.round) == key, stops))
                for key in unique((; stop.guess, stop.round) for stop in stops)]
    costs = read_table(data_file("router_costs.csv"))
    samples = read_table(data_file("router_trace.csv"))
    trace = (; time=samples["hour"], speed=samples["speed"],
        wind_east=samples["wind_east"], wind_north=samples["wind_north"],
        flying=samples["flying"] .== 1)
    return (; first=filter(search -> search.round == 0, searches),
        later=filter(search -> search.round > 0, searches),
        costs=[(; guess, excess=costs["excess"][costs["guess"] .== guess])
               for guess in unique(costs["guess"])],
        weather, departure=departures[1], trace)
end

"the first search of `case` from the guess that won"
won_first(case) =
    only(filter(search -> search.guess == first(case.later).guess, case.first))

"longitude and latitude [deg] of `stop`, as a point"
stop_point(stop) = Point2f(stop.lon, stop.lat)

"colour of the searches that start from `guess`, from a patient ship's to a hurried one's"
guess_colour(guess) = style_colour_map("guess")[guess_share(guess)]

"place of `guess` in the colours of the guesses, from 0 at a quarter to 1 at four"
guess_share(guess) = clamp((log2(guess) + 2) / 4, 0, 1)

"`guess` as a label: a fraction below one"
guess_label(guess) = guess < 1 ? "1/$(round(Int, 1 / guess))" : string(round(Int, guess))

"colour of the hours a kite flies along a passage"
flight_shade = (palette[1], 0.25)

"colour of the sea a later search covers"
band_shade = (style_colour("accent"), 0.3)

"""
    draw_track!(axis, stops)

The track of `stops`, twice as wide in the kite's colour where it flies.
"""
function draw_track!(axis, stops)
    track = stop_point.(stops)
    lines!(axis, track; color=:black, linewidth=line_width)
    for i in 2:length(track)
        stops[i].flying == 1 && lines!(axis, track[(i - 1):i]; color=palette[1],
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
        ylabel="latitude [°]", xticks=WilkinsonTicks(4), yticks=WilkinsonTicks(4))
    draw_land!(axis, mask; lons=limits[1]:0.25:limits[2], lats=limits[3]:0.25:limits[4])
    return axis
end

"""
    draw_guesses!(axis, case)

The track of the first search of `case` from each guess in its [`guess_colour`](@ref), that
of the guess that won twice as wide.
"""
function draw_guesses!(axis, case)
    won = won_first(case)
    for search in [filter(!=(won), case.first); won]
        lines!(axis, stop_point.(search.stops); color=guess_colour(search.guess),
            linewidth=search == won ? 2line_width : line_width)
    end
end

"""
    draw_lateness!(axis, case)

What an hour is worth over the ship's cost of an hour along the first track of the guess
that won, by days since departure: as guessed, as measured, and as the next search takes it.
"""
function draw_lateness!(axis, case)
    (; guess, stops) = won_first(case)
    days(stops) = getproperty.(stops, :hour) ./ 24
    lines!(axis, days(stops), getproperty.(stops, :assumed); color=guess_colour(guess),
        linewidth=2line_width)
    lines!(axis, days(stops), getproperty.(stops, :measured); color=:black,
        linewidth=line_width)
    lines!(axis, days(stops), getproperty.(first(case.later).stops, :assumed); color=:black,
        linewidth=line_width, linestyle=:dash)
    xlims!(axis, 0, last(days(stops)))
end

"""
    draw_next_search!(axis, case)

The sea the second search of the guess that won covers, the first track it lies around, the
passage found in the end and the wind it met, one arrow a degree apart at the hour the
passage came nearest.
"""
function draw_next_search!(axis, case)
    (; stops) = first(case.later)
    left = Point2f.(getproperty.(stops, :left_lon), getproperty.(stops, :left_lat))
    right = Point2f.(getproperty.(stops, :right_lon), getproperty.(stops, :right_lat))
    poly!(axis, [left; reverse(right)]; color=band_shade)
    draw_met_wind!(axis, case)
    won = won_first(case)
    lines!(axis, stop_point.(won.stops); color=guess_colour(won.guess),
        linewidth=2line_width)
    draw_track!(axis, last(case.later).stops)
end

"""
    draw_met_wind!(axis, case)

Arrows of the wind 10 m above the sea at every whole degree within the limits of `axis`,
each at the hour the passage of `case` came nearest and at the [`met_wind_scale`](@ref),
those whose tip stays within the limits.
"""
function draw_met_wind!(axis, (; later, weather, departure))
    west, east, south, north = axis.limits[]
    points = [Point2f(lon, lat) for lon in ceil(west):floor(east)
              for lat in ceil(south):floor(north) if !WindShipOpt.is_land(mask, lat, lon)]
    vectors = map(points) do (lon, lat)
        met = argmin(stop -> hypot(stop.lat - lat, stop.lon - lon), last(later).stops)
        return met_wind_scale * Vec2f(wind(weather, lat, lon, departure + met.hour)...)
    end
    inside = [within(axis.limits[], tip...) for tip in points .+ vectors]
    arrows2d!(axis, points[inside], vectors[inside]; wind_arrow_style...)
end

"scale [deg per m/s] of the wind arrows, a degree apart, by [`figure_style`](@ref)"
met_wind_scale = 1 / figure_style["router"]["arrow_wind"]

"""
    draw_costs!(axis, case)

Cost of the passage of every search of `case` above the cheapest [%] by its number, a line
for each guess in its [`guess_colour`](@ref), that of the guess that won twice as wide with
a ring at the passage found.
"""
function draw_costs!(axis, case)
    won = first(case.later).guess
    for (; guess, excess) in sort(case.costs; by=cost -> cost.guess == won)
        width = guess == won ? 2line_width : line_width
        scatterlines!(axis, eachindex(excess), excess; color=guess_colour(guess),
            linewidth=width, markersize=pt(guess == won ? 4 : 2.5))
        guess == won && scatter!(axis, [argmin(excess)], [minimum(excess)];
            color=:transparent, strokecolor=:black, strokewidth=line_width,
            markersize=pt(8))
    end
end

"""
    draw_passage!(speed_axis, wind_axis, case)

Speed held and 10 m wind speed along the passage of `case` by days since departure, with
the hours the kite flies shaded.
"""
function draw_passage!(speed_axis, wind_axis, (; trace))
    days = trace.time ./ 24
    for (axis, values) in ((speed_axis, trace.speed ./ KNOT),
            (wind_axis, hypot.(trace.wind_east, trace.wind_north)))
        draw_flights!(axis, days, trace.flying)
        stairs!(axis, days, values; step=:post, color=:black, linewidth=line_width)
        xlims!(axis, 0, last(days))
    end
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

"""
    track_limits(case)

Longitude and latitude limits (west, east, south, north) [deg] around every first track of
`case`, 2° wider on each side.
"""
function track_limits(case)
    points = [stop_point(stop) for search in case.first for stop in search.stops]
    lons, lats = extrema(first.(points)), extrema(last.(points))
    return (floor(lons[1]) - 2, ceil(lons[2]) + 2, floor(lats[1]) - 2, ceil(lats[2]) + 2)
end

"""
    window_around(stops, hours; width, height)

A window (west, east, south, north) [deg] of `width` by `height`, in whole degrees, around
the stop of `stops` nearest `hours` after departure.
"""
function window_around(stops, hours; width, height)
    stop = argmin(stop -> abs(stop.hour - hours), stops)
    west, south = round(Int, stop.lon - width / 2), round(Int, stop.lat - height / 2)
    return (west, west + width, south, south + height)
end

"whether longitude `lon` and latitude `lat` [deg] lie within `window` (west, east, south,
north) [deg]"
within(window, lon, lat) = window[1] <= lon <= window[2] && window[3] <= lat <= window[4]

"height over width of `limits` (west, east, south, north) [deg]"
map_height(limits) = (limits[4] - limits[3]) / (limits[2] - limits[1])

"legend entries and labels of the marks of [`router_figure`](@ref)"
function router_legend_entries(won)
    line(color; width=1, options...) = LineElement(; color, linewidth=width * line_width,
        options...)
    entries = [line(guess_colour(won); width=2), line(:black),
        line(:black; linestyle=:dash), PolyElement(color=band_shade),
        [PolyElement(color=flight_shade), line(palette[1]; width=2)],
        MarkerElement(marker='→', color=style_colour("wind"), markersize=pt(9))]
    return entries, style_label.(["first_track", "measured", "halfway", "searched",
        "flying", "met_wind"])
end

"""
    router_figure()

The passage of [`router_case`](@ref) through the four steps of its search: the
[`draw_guesses!`](@ref) over the ocean, [`draw_lateness!`](@ref), the
[`draw_next_search!`](@ref) in a window around where the passage stands after 7 days and
[`draw_costs!`](@ref); and beneath them the [`draw_passage!`](@ref) across the page.
"""
function router_figure()
    case = router_case()
    won = first(case.later).guess
    figure = Figure(size=(page_width, 575))
    limits = track_limits(case)
    guesses = map_axis(figure[1, 1], limits, "(a) guess, and search the whole ocean")
    draw_guesses!(guesses, case)
    Colorbar(figure[2, 1]; colormap=style_colour_map("guess"), limits=(-2, 2),
        vertical=false, flipaxis=false, label="guessed worth of an hour [× its cost]",
        ticks=(-2:2, guess_label.(2.0 .^ (-2:2))), height=pt(5))
    lateness = Axis(figure[1:2, 2]; title="(b) measure along the track found",
        xlabel="days since departure", ylabel="worth of an hour [× its cost]")
    draw_lateness!(lateness, case)
    window = window_around(last(case.later).stops, 7 * 24; width=14, height=8)
    near = map_axis(figure[3, 1], window, "(c) search again near that track")
    draw_next_search!(near, case)
    costs = Axis(figure[3, 2]; title="(d) repeat, and keep the cheapest",
        xlabel="search from each guess", ylabel="cost above the cheapest [%]",
        xticks=1:2:15)
    draw_costs!(costs, case)
    Legend(figure[4, 1:2], router_legend_entries(won)...; orientation=:horizontal,
        nbanks=2)
    speed_axis = Axis(figure[5, 1]; title="(e) the passage found: speed held",
        ylabel="speed [kn]", xlabel="days since departure", yticks=WilkinsonTicks(3))
    wind_axis = Axis(figure[5, 2]; title="(f) wind met at 10 m height",
        xlabel="days since departure", ylabel="wind [m/s]", yticks=WilkinsonTicks(3))
    draw_passage!(speed_axis, wind_axis, case)
    foreach(((row, limits),) -> rowsize!(figure.layout, row,
            Aspect(1, map_height(limits))), ((1, limits), (3, window)))
    rowsize!(figure.layout, 5, Fixed(62))
    save_figure("router", figure)
end
