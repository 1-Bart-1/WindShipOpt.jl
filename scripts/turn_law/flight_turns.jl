# SPDX-FileCopyrightText: 2026 Bart van de Lint
# SPDX-License-Identifier: AGPL-3.0-or-later

# Turn radii of the V3 kite in its flights of 2019-10-08 and 2025-10-09, from the curvature
# of its path on the tether sphere during reel-out in the state estimates V3Kite.jl ships
# as its flight_data artifact: the tightest point of each turn with more than 10 % steering,
# and every steered instant, in projected spans. Run in V3Kite.jl's examples environment
# with the estimate files' paths in `FILES`.

using V3Kite, Statistics, LinearAlgebra
"projected span of the TU Delft V3 kite [m]"
const SPAN_V3 = 8.32

"radius [spans] of the path of the kite at instant `i` of the flight data `flight`"
function path_radius(flight, i)
    position = [flight.kite_position_x[i], flight.kite_position_y[i],
        flight.kite_position_z[i]]
    velocity = [flight.kite_velocity_x[i], flight.kite_velocity_y[i],
        flight.kite_velocity_z[i]]
    acceleration = [flight.kite_acceleration_x[i], flight.kite_acceleration_y[i],
        flight.kite_acceleration_z[i]]
    radial = position / norm(position)
    tangential(vector) = vector - dot(vector, radial) * radial
    along = tangential(velocity)
    curvature = abs(dot(cross(along, tangential(acceleration)), radial)) / norm(along)^3
    return 1 / curvature / SPAN_V3
end

"tightest radius [spans] of each steered turn of `flight` and the radius at every steered
instant, during reel-out"
function turn_radii(flight; min_steering=10.0)
    steering = flight.kcu_actual_steering
    radius = [path_radius(flight, i) for i in eachindex(steering)]
    reeling_out = flight.tether_reelout_speed .> 0.5
    tightest = Float64[]
    start = 1
    for i in 2:length(steering)
        sign(steering[i]) == sign(steering[i - 1]) && continue
        turn = start:(i - 1)
        start = i
        all(reeling_out[turn]) && maximum(abs.(steering[turn])) > min_steering || continue
        push!(tightest, minimum(radius[turn]))
    end
    steered = reeling_out .& (abs.(steering) .> min_steering) .& isfinite.(radius)
    return tightest, radius[steered]
end

for file in FILES
    tightest, steered = turn_radii(V3Kite.load_flight_data(file))
    quartiles(values) = round.(quantile(filter(isfinite, values), [0.25, 0.5, 0.75]);
        digits=2)
    println(basename(file), ": ", length(tightest), " turns, tightest ",
        quartiles(tightest), " spans, steered ", quartiles(steered), " spans")
end
