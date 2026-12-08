# SPDX-FileCopyrightText: 2026 Bart van de Lint
# SPDX-License-Identifier: AGPL-3.0-or-later

# The route view of the companion explorer in site/: the passages the wind angle step routes
# for the passage figure's ship, each with the state of its ship and rig at every point the
# router sailed. Included by paper.jl after paper_data.jl.

"the drive and length [m] of the ship the passage figure and the site show"
passage_ship = (drive=:ammonia, length=140.0)

"""
    passage_ship_design(rig, area)

The [`ShipDesign`](@ref) of the passage ship carrying `rig` of `area` [m²].
"""
passage_ship_design(rig, area) = ShipDesign(passage_ship.drive, passage_ship.length;
    rig_size(rig, area)...)

"the rigs the site draws"
site_rigs = ("none", "kite", "wings", "rotors")

"samples along the closed cycle of a recorded kite pattern, equal in time"
pattern_samples = 16

"spacing of the exported wind field [deg] and its time step [h]"
wind_field = (spacing=5.0, hours=12.0)

"wind the site draws at the router's nodes: every `spacing` [nmi] across the corridor,
within `reach` [nmi] of the passage at each stage"
node_wind = (spacing=45.0, reach=270.0)

"""
    node_excess(record)

Least objective of a passage through each node of the search of `record`, as it estimated
it, in percent above the objective of the path it found, stage × lateral; `NaN` where no
state was reached or none has an estimate onward.
"""
function node_excess(record)
    through = through_node(record)
    excess = 100 .* (through ./ record.found.objective .- 1)
    excess[.!isfinite.(through)] .= NaN
    return excess
end

"limit of a search in percent above the objective of the path it found"
limit_excess(record) = 100 * (record.limit / record.found.objective - 1)

"""
    node_map(record)

Whether the states of `record` at each node held none (0), only states the search pruned
(1) or a state it searched on (2), stage × lateral.
"""
function node_map(record)
    dims = (2, 3)
    kept = any(kept_states(record); dims)
    reached = any(isfinite.(record.cost); dims)
    return permutedims(dropdims(reached .+ kept; dims))
end

"digits of the two-character codes of [`search_code`](@ref)"
search_digits = ['A':'Z'; 'a':'z'; '0':'9'; '-'; '_']

"""
    search_code(level, excess)

Two [`search_digits`](@ref) of a number from 0 to 4095 telling a node's search: 0 not
reached, 1 pruned, 2 kept with no estimate onward, and from 3 kept with its
[`node_excess`](@ref) `excess` [%] in tenths of a percent above -20 %, the last code
standing for that or more.
"""
function search_code(level, excess)
    code = level < 2 ? level : isnan(excess) ? 2 :
           3 + clamp(round(Int, 10excess) + 200, 0, length(search_digits)^2 - 4)
    return string(search_digits[code ÷ 64 + 1], search_digits[code % 64 + 1])
end

"the nodes (stage, lateral) where `water` holds, stage after stage, lateral after lateral"
water_nodes(water) = [CartesianIndex(stage, lateral)
                      for stage in axes(water, 1) for lateral in axes(water, 2)
                      if water[stage, lateral]]

"""
    leg_search(record, corridor, leg, weather, departure, outbound)

What the router's search in `record` saw on `corridor`, routing `leg` in `weather` from
`departure` [h]: the [`search_code`](@ref) of each water node of the `outbound` corridor,
whose stages `corridor` holds in this or the reverse order, stage after stage and lateral
after lateral; the [`limit_excess`](@ref) [%] of the search, `nothing` for a search over all
states; and the [`node_winds`](@ref) the passage met.
"""
function leg_search(record, corridor, leg, weather, departure, outbound)
    oriented(matrix) = corridor === outbound ? matrix : reverse(matrix; dims=1)
    level, excess = oriented(node_map(record)), oriented(node_excess(record))
    limit = limit_excess(record)
    return (; search=join(search_code(level[node], excess[node])
                          for node in water_nodes(outbound.water)),
        limit_excess=isfinite(limit) ? round(limit; digits=1) : nothing,
        wind=node_winds(corridor, leg, weather, departure, outbound))
end

"""
    node_winds(corridor, leg, weather, departure, outbound)

The 10 m wind [0.1 m/s] of `weather` that `leg`, routed on `corridor` from `departure`
[h], met at the nodes of [`node_wind`](@ref), each stage at the hour the passage reached
it: the `rows` between two nodes, and for each stage of the `outbound` corridor the first
lateral counted from 0 and the east and north wind at it and every `rows` laterals onward.
"""
function node_winds(corridor, leg, weather, departure, outbound)
    stage_count, lateral_count = size(corridor.lat)
    length(leg.path) == stage_count || error("the passage does not stop at every stage")
    rows = max(1, round(Int, node_wind.spacing * NAUTICAL_MILE / corridor.lateral_spacing))
    band = round(Int, node_wind.reach * NAUTICAL_MILE / corridor.lateral_spacing)
    from, east, north = Int[], Vector{Int}[], Vector{Int}[]
    for outbound_stage in 1:stage_count
        stage = corridor === outbound ? outbound_stage : stage_count - outbound_stage + 1
        lat, lon, hour = leg.path[stage]
        centre = WindShipOpt.nearest_lateral(corridor, stage, lat, lon)
        laterals = (rows * cld(max(centre - band, 1) - 1, rows) + 1):rows:min(
            centre + band, lateral_count)
        winds = [wind(weather, corridor.lat[stage, lateral], corridor.lon[stage, lateral],
                     departure + hour) for lateral in laterals]
        push!(from, first(laterals) - 1)
        push!(east, round.(Int, 10 .* first.(winds)))
        push!(north, round.(Int, 10 .* last.(winds)))
    end
    return (; rows, from, east, north)
end

"""
    wind_side(east, north, course)

+1 where the wind comes from starboard of `course` [rad from north], -1 from port.
"""
wind_side(east, north, course) = sin(atan(-east, -north) - course) >= 0 ? 1 : -1

"[`wind_side`](@ref) at each sample of the [`LegTrace`](@ref) `trace`"
wind_sides(trace) = wind_side.(trace.wind_east, trace.wind_north, trace.course)

"""
    wing_incidence(rig, (lift, drag))

Angle [rad] between the chord and the apparent wind of a wing at the trim `(lift, drag)` of
[`trim_setting`](@ref): from the lift slope of its aspect ratio while attached, from the
force direction when stalled.
"""
function wing_incidence(rig::WindShipOpt.WingRig, (lift, drag))
    WindShipOpt.stalled(rig, (lift, drag)) &&
        return atan(drag - rig.profile_drag_coefficient, lift)
    ratio = rig.effective_aspect_ratio
    return lift * (ratio + 2) / (2π * ratio)
end

"""
    ship_frame(vector, apparent_angle, side)

`vector` in the wind frame of [`PatternStep`](@ref) (apparent downwind, crosswind, up) in
the ship's frame (ahead, starboard, up), for an apparent wind `apparent_angle` [rad] off the
bow on `side`.
"""
function ship_frame(vector, apparent_angle, side)
    downwind, crosswind, up = vector
    sine, cosine = sincos(apparent_angle)
    return (crosswind * sine - downwind * cosine,
        side * (-crosswind * cosine - downwind * sine), up)
end

"""
    ship_frame_position(radial, apparent_angle, side)

Azimuth [deg from the bow, positive to starboard] and elevation [deg] in the ship's frame of
the unit position `radial` of [`ship_frame`](@ref).
"""
function ship_frame_position(radial, apparent_angle, side)
    ahead, starboard, up = ship_frame(radial, apparent_angle, side)
    return atand(starboard, ahead), asind(clamp(up, -1.0, 1.0))
end

"""
    kite_chord(radial, apparent_wind, angle_of_attack)

Unit direction from the trailing edge to the nose of a kite at the unit position `radial`:
into its `apparent_wind`, pitched up by `angle_of_attack` [rad] towards the tether's
outward direction, which sets the kite's up.
"""
function kite_chord(radial, apparent_wind, angle_of_attack)
    into = .-apparent_wind ./ WindShipOpt.norm3(apparent_wind)
    outward = radial .- WindShipOpt.dot3(radial, into) .* into
    outward = outward ./ WindShipOpt.norm3(outward)
    return cos(angle_of_attack) .* into .+ sin(angle_of_attack) .* outward
end

"""
    chord_angles(radial, chord, apparent_angle, side)

The unit `chord` of [`kite_chord`](@ref) at the unit position `radial`, both of
[`ship_frame`](@ref), as two angles [deg] in the ship's frame: of its part along the tether
sphere, from the direction of rising elevation towards rising azimuth, and of its pitch out
of the sphere, positive away from the ship.
"""
function chord_angles(radial, chord, apparent_angle, side)
    azimuth, elevation = deg2rad.(ship_frame_position(radial, apparent_angle, side))
    nose = ship_frame(chord, apparent_angle, side)
    outward = ship_frame(radial, apparent_angle, side)
    rising_elevation = (-sin(elevation) * cos(azimuth), -sin(elevation) * sin(azimuth),
        cos(elevation))
    rising_azimuth = (-sin(azimuth), cos(azimuth), 0.0)
    return atand(WindShipOpt.dot3(nose, rising_azimuth),
        WindShipOpt.dot3(nose, rising_elevation)),
    asind(clamp(WindShipOpt.dot3(nose, outward), -1.0, 1.0))
end

"""
    resampled_cycle(path)

The closed cycle `path` of [`PatternStep`](@ref)s at [`pattern_samples`](@ref) equal
fractions of its duration: its unit positions `radials` and the [`kite_chord`](@ref)s
`chords` there, and its duration `period` [s]; a path of one step
is a still kite, its one sample repeated with no duration.
"""
function resampled_cycle(path)
    if isone(length(path))
        (; radial, apparent_wind, angle_of_attack) = only(path)
        chord = kite_chord(radial, apparent_wind, angle_of_attack)
        return (; radials=fill(radial, pattern_samples),
            chords=fill(chord, pattern_samples), period=0.0)
    end
    period = sum(step.time for step in path)
    times = cumsum(step.time for step in path) .- first(path).time
    closed = [path; path[1]]
    radials = Vector{NTuple{3, Float64}}(undef, pattern_samples)
    chords = Vector{NTuple{3, Float64}}(undef, pattern_samples)
    for k in 1:pattern_samples
        t = (k - 1) * period / pattern_samples
        i = clamp(searchsortedlast(times, t), 1, length(path))
        share = clamp((t - times[i]) / path[i].time, 0.0, 1.0)
        radials[k] = closed[i].radial .+ share .* (closed[i + 1].radial .- closed[i].radial)
        apparent_wind = closed[i].apparent_wind .+
                        share .* (closed[i + 1].apparent_wind .- closed[i].apparent_wind)
        angle = closed[i].angle_of_attack +
                share * (closed[i + 1].angle_of_attack - closed[i].angle_of_attack)
        chords[k] = kite_chord(radials[k], apparent_wind, angle)
    end
    return (; radials, chords, period)
end

"""
    pattern_grid(rig)

Wind speeds [m/s], courses [rad] and side weights the site draws the kite patterns of the
kite rig `rig` at: those of its table, or in a smoke run its middle wind speed and first
side weight alone.
"""
function pattern_grid(rig)
    paper_run.fidelity == :smoke &&
        return ([rig.wind_speeds[cld(end, 2)]], rig.courses, rig.side_weights[1:1])
    return (rig.wind_speeds, rig.courses, rig.side_weights)
end

"""
    kite_patterns(ship, model, grid=pattern_grid(ship.rig))

For the kite rig of `ship` flown as `model`: the [`resampled_cycle`](@ref) of each pattern
at the wind speeds, courses and side weights of `grid`, by index (wind speed, course, side
weight); `nothing` where the kite neither flies a pattern nor holds still.
"""
function kite_patterns(ship, model, grid=pattern_grid(ship.rig))
    rig = ship.rig
    wind_speeds, courses, side_weights = grid
    forces, states = WindShipOpt.solved_patterns(model, rig.max_force, assumptions,
        wind_speeds, courses, side_weights)
    return map(CartesianIndices(forces)) do index
        isfinite(forces[index].force[1]) || return nothing
        path = WindShipOpt.PatternStep[]
        WindShipOpt.PatternForce(model, states[index], wind_speeds[index[1]],
            rig.max_force; path)
        return isempty(path) ? nothing : resampled_cycle(path)
    end
end

"""
    recorded_pattern(case, trace, i)

Azimuths and elevations [0.1 deg] of the [`pattern_samples`](@ref) points of the table
pattern nearest the apparent wind, course and side weight of sample `i` of `trace`, the two
[`chord_angles`](@ref) [0.1 deg] at each, then its period [0.1 s]; `nothing` where the kite
is down.
"""
function recorded_pattern(case, trace, i)
    trace.flying[i] || return nothing
    wind_speeds, courses, side_weights = case.pattern_grid
    pattern = case.patterns[argmin(abs.(wind_speeds .- trace.apparent_wind[i])),
        argmin(abs.(courses .- (π - trace.apparent_angle[i]))),
        argmin(abs.(side_weights .- trace.trim[i]))]
    isnothing(pattern) && return nothing
    side = wind_side(trace.wind_east[i], trace.wind_north[i], trace.course[i])
    angle = trace.apparent_angle[i]
    positions = [ship_frame_position(radial, angle, side) for radial in pattern.radials]
    chords = chord_angles.(pattern.radials, pattern.chords, angle, side)
    tenths(values) = round.(Int, 10 .* values)
    return [tenths(first.(positions)); tenths(last.(positions)); tenths(first.(chords));
            tenths(last.(chords)); tenths(pattern.period)]
end

"""
    recorded_trim(case, trace)

The rig's recorded state along `trace` for the site: wing chords [deg from the bow,
positive to starboard] and lift coefficients ×100, rotor spin ratios ×100 positive
clockwise from above, or per sample the [`recorded_pattern`](@ref) of the kite.
"""
function recorded_trim(case, trace)
    rig = case.ship.rig
    count = length(trace.time)
    if rig isa WindShipOpt.WingRig
        sides = wind_sides(trace)
        incidences = [wing_incidence(rig, trim) for trim in trace.trim]
        return (; chord=round.(Int,
            rad2deg.(sides .* (trace.apparent_angle .- incidences))),
            lift=[round(Int, 100 * first(trim)) for trim in trace.trim])
    elseif rig isa WindShipOpt.RotorRig
        return (; spin=round.(Int, -100 .* wind_sides(trace) .* trace.trim))
    elseif rig isa WindShipOpt.KiteRig
        return (; pattern=[recorded_pattern(case, trace, i) for i in 1:count])
    end
    return (;)
end

"""
    recorded_leg(case, leg, trace, search, direction, departure, start)

The columns of one routed `leg` of `case` for the site, left at `start` [h] on the round
trip of departure number `departure`, with its fuel energy [GJ] and its [`leg_search`](@ref)
`search`; integers in the units of the site: hours and kilonewtons ×10, degrees ×100 for
positions, knots ×10, megawatts ×100, wind in m/s ×10, apparent angles in degrees, positive
to starboard; the apparent wind at the rig's height and on deck, at 10 m.
"""
function recorded_leg(case, leg, trace, search, direction, departure, start)
    sides = wind_sides(trace)
    deck = WindShipOpt.apparent_wind.(hypot.(trace.wind_east, trace.wind_north),
        trace.true_wind_angle, trace.speed)
    columns = (; t=round.(Int, trace.time .* 10), lat=round.(Int, trace.lat .* 100),
        lon=round.(Int, trace.lon .* 100),
        course=round.(Int, rad2deg.(trace.course)),
        east=round.(Int, trace.wind_east .* 10), north=round.(Int, trace.wind_north .* 10),
        speed=round.(Int, trace.speed ./ KNOT .* 10),
        thrust=round.(Int, trace.rig_thrust ./ 100),
        net_thrust=round.(Int, trace.rig_net_thrust ./ 100),
        power=round.(Int, trace.fuel_power ./ 1e4),
        apparent_wind=round.(Int, trace.apparent_wind .* 10),
        apparent_angle=round.(Int, rad2deg.(sides .* trace.apparent_angle)),
        deck_wind=round.(Int, first.(deck) .* 10),
        deck_angle=round.(Int, rad2deg.(sides .* last.(deck))),
        flying=Int.(trace.flying),
        event=[flight_event(trace, i) for i in eachindex(trace.time)],
        trim=recorded_trim(case, trace))
    return (; design=case.index, direction, departure, start, duration=leg.duration,
        fuel_energy=round(Int, leg.fuel_energy / 1e9), columns, search...)
end

"event code of sample `i` of a trace: 0 none, 1 launch, 2 landing, 3 forced landing"
function flight_event(trace, i)
    trace.launched[i] && return 1
    trace.forced[i] && return 3
    trace.landed[i] && return 2
    return 0
end

"""
    passage_case(index, rig, area)

The passage ship carrying `area` [m²] of `rig`, numbered `index` from zero, with its
[`Ship`](@ref) and, for a kite, its [`kite_patterns`](@ref) over their `pattern_grid`
([`pattern_grid`](@ref)).
"""
function passage_case(index, rig, area)
    design = passage_ship_design(rig, area)
    ship = Ship(design, assumptions)
    rig == "kite" || return (; index, rig, area, design, ship, patterns=nothing,
        pattern_grid=nothing)
    grid = pattern_grid(ship.rig)
    patterns = kite_patterns(ship, first(WindShipOpt.kite_model(area,
            assumptions[:kite_aspect_ratio], assumptions)), grid)
    return (; index, rig, area, design, ship, patterns, pattern_grid=grid)
end

"""
    recorded_round_trip(case, trip, k)

The recorded outbound and return legs of `case` on the traced round trip `trip` of
departure number `k` ([`angle_sums`](@ref)), and the times they span [h].
"""
recorded_round_trip(case, trip, k) = (;
    legs=[recorded_leg(case, trip.out, trip.out_trace, trip.out_search, "out", k - 1,
            trip.departure),
        recorded_leg(case, trip.back, trip.back_trace, trip.back_search, "back", k - 1,
            trip.back_departure)],
    span=(trip.departure, trip.back_departure + trip.back.duration))

"""
    wind_frames(legs, span)

The 10 m wind [0.1 m/s] on a grid around `legs` over `span` [h] for one departure: the
grid, and per frame the east and north components, row after row.
"""
function wind_frames(legs, span)
    lats = [lat / 100 for leg in legs for lat in leg.columns.lat]
    lons = [lon / 100 for leg in legs for lon in leg.columns.lon]
    lat_axis = floor(minimum(lats) - 5):(wind_field.spacing):ceil(maximum(lats) + 5)
    lon_axis = floor(minimum(lons) - 5):(wind_field.spacing):ceil(maximum(lons) + 5)
    east, north = Vector{Int}[], Vector{Int}[]
    for time in first(span):(wind_field.hours):last(span)
        winds = [wind(weather, lat, lon, time) for lat in lat_axis, lon in lon_axis]
        push!(east, vec(round.(Int, 10 .* first.(winds))))
        push!(north, vec(round.(Int, 10 .* last.(winds))))
    end
    return (; start=first(span), lat0=first(lat_axis), lon0=first(lon_axis),
        wind_field.spacing, nlat=length(lat_axis), nlon=length(lon_axis), wind_field.hours,
        east, north)
end

"""
    passage_design(case)

The geometry of the ship and rig of `case` the site draws.
"""
function passage_design(case)
    hull = case.ship.hull
    rig = case.ship.rig
    common = (; case.rig, case.area, length=hull.length, beam=hull.beam, draft=hull.draft,
        depth=assumptions[:depth_draft_ratio] * hull.draft)
    positions(unit) = first.(WindShipOpt.unit_positions(unit, hull, assumptions))
    offsets(unit) = last.(WindShipOpt.unit_positions(unit, hull, assumptions))
    if rig isa WindShipOpt.WingRig
        return (; common..., count=rig.count, height=rig.height,
            foot_height=rig.foot_height, width=rig.area / rig.height,
            positions=positions(rig), offsets=offsets(rig))
    elseif rig isa WindShipOpt.RotorRig
        return (; common..., count=rig.count, height=rig.height,
            foot_height=rig.foot_height, diameter=rig.diameter, positions=positions(rig),
            offsets=offsets(rig))
    elseif rig isa WindShipOpt.KiteRig
        aspect_ratio = assumptions[:kite_aspect_ratio]
        return (; common..., span=sqrt(aspect_ratio * rig.area),
            tether_length=rig.tether_length, attach_height=rig.attach_height,
            attach_position=rig.attach_position)
    end
    return common
end

"""
    departure_label(hours)

The date of a departure `hours` [h] after the origin of the weather.
"""
departure_label(hours) = hasproperty(weather, :origin) ?
    string(Date(weather.origin + Hour(round(Int, hours)))) : "day $(round(Int, hours / 24))"

"""
    write_passages(cases, traced)

Write the passages of the wind angle step's `cases`, (route, rig, area), whose rig the site
draws ([`site_rigs`](@ref)), from their round trips `traced` by departure number: one
passages-<route>.json each with its winds-<route>.json, and passages.json naming them.
"""
function write_passages(cases, traced)
    shown = filter(i -> cases[i][2] in site_rigs, eachindex(cases))
    designs = unique([cases[i][2:3] for i in shown])
    passage_cases = stored_results(passage_case,
        [(k - 1, designs[k]...) for k in eachindex(designs)], (; assumptions))
    departure_list = sampled_departures()
    for route in route_names
        routed = []
        for i in shown
            first(cases[i]) == route || continue
            case = passage_cases[findfirst(==(cases[i][2:3]), designs)]
            for (k, trip) in enumerate(traced[i])
                isnothing(trip) || push!(routed, (k, recorded_round_trip(case, trip, k)))
            end
        end
        write_route_files(route, departure_list, routed)
    end
    index = (; fidelity=string(paper_run.fidelity),
        git_commit=paper_run.record["git_commit"], weather=weather_name,
        drive=string(passage_ship.drive),
        routes=[(; name=string(name), label=route_label(name)) for name in route_names],
        departures=[(; label=departure_label(hours)) for hours in departure_list],
        designs=passage_design.(passage_cases), pattern_samples)
    write_named_json("passages.json", index)
end

"""
    write_route_files(route, departure_list, routed)

Write passages-<route>.json and winds-<route>.json from the recorded round trips `routed`
on `route`, each with its departure number.
"""
function write_route_files(route, departure_list, routed)
    legs = [leg for (_, result) in routed for leg in result.legs]
    write_named_json("passages-$route.json", (; legs))
    winds = [departure_winds(routed, index) for index in eachindex(departure_list)]
    write_named_json("winds-$route.json", (; winds))
    println("passages of ", route, ": ", length(legs), " legs, ",
        filesize(run_file("passages-$route.json")) ÷ 1000, " kB, winds ",
        filesize(run_file("winds-$route.json")) ÷ 1000, " kB")
end

"write `value` as JSON to the file `name` of this run"
write_named_json(name, value) = open(io -> write_json(io, value), run_file(name), "w")

"""
    departure_winds(routed, index)

The [`wind_frames`](@ref) around the legs of departure number `index` of `routed`, the
results of one route with their departure numbers; `nothing` where none was routed.
"""
function departure_winds(routed, index)
    trips = [result for (k, result) in routed if k == index]
    isempty(trips) && return nothing
    legs = [leg for trip in trips for leg in trip.legs]
    return wind_frames(legs, (minimum(first(trip.span) for trip in trips),
        maximum(last(trip.span) for trip in trips)))
end
