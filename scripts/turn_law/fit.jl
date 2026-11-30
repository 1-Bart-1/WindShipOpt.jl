# SPDX-FileCopyrightText: 2026 Bart van de Lint
# SPDX-License-Identifier: AGPL-3.0-or-later

# Fits the lift loss of a soft kite in tight turns to the V3 kite's simulated circles of
# circles.jl: for each circle, the lift factor that makes the model's quasi-steady balance,
# with the aerodynamics of the widest circle, pull what the simulated kite pulls relative
# to circles wider than 3.5 spans, and the radius R_L of 1 - (R_L/R)^4 it gives. Writes
# paper/sections/turn_law_table.tex. Run in the scripts environment with circles.csv here.

using WindShipOpt, DelimitedFiles, Statistics, Printf

# wing area [m^2], flying mass of wing and control unit [kg], tether and bridle [m], wind [m/s]
const AREA, MASS, TETHER, WIND = 19.75, 32.6, 210.0, 8.6

data, header = readdlm(joinpath(@__DIR__, "circles.csv"), ','; header=true)
column(name) = Float64.(data[:, findfirst(==(name), vec(header))])
damping, steering, radius, spans = column("damping"), column("steering"),
    column("radius"), column("radius_spans")
lift, wing_drag, tension = column("lift"), column("wing_drag"), column("tension")
drag = wing_drag .+ column("tether_drag") .+ column("bridle_drag") .+ column("unit_drag")

"quasi-steady tension [N] of circle `i` with the drag of circle `reference` and its lift
times `factor`"
function balance_tension(i, reference, factor=1.0)
    kite = WindShipOpt.KiteAero(AREA, factor * lift[reference], drag[reference], MASS,
        1.225, 0.0)
    off_wind = asin(radius[i] / TETHER)
    inward = (sin(off_wind), -cos(off_wind), 0.0)
    curvature = sqrt(1 / radius[i]^2 - 1 / TETHER^2)
    point = WindShipOpt.steering_point(kite, (WIND, 0.0, 0.0),
        (cos(off_wind), sin(off_wind), 0.0), (0.0, 0.0, 1.0), curvature .* inward, TETHER)
    return point[2]
end

"lift factor that gives circle `i` the quasi-steady tension `target` [N]"
function lift_factor(i, reference, target)
    low, high = 0.5, 1.2
    for _ in 1:50
        middle = (low + high) / 2
        balance_tension(i, reference, middle) > target ? (high = middle) : (low = middle)
    end
    return (low + high) / 2
end

rows = String[]
fitted = Float64[]
for level in unique(damping)
    circles = sort(findall(i -> damping[i] == level && isfinite(radius[i]),
        eachindex(damping)); by=i -> -radius[i])
    reference = first(circles)
    ratio(i) = tension[i] / balance_tension(i, reference)
    plateau = mean(ratio(i) for i in circles if spans[i] > 3.5)
    for i in circles
        pull = ratio(i) / plateau
        factor = spans[i] > 3.5 ? 1.0 :
                 lift_factor(i, reference, pull * balance_tension(i, reference))
        loss_radius = spans[i] > 3.5 ? "" : @sprintf("%.2f", spans[i] * (1 - factor)^0.25)
        spans[i] > 3.5 || push!(fitted, spans[i] * (1 - factor)^0.25)
        push!(rows, @sprintf("%.0f & %.3f & %.2f & %.3f & %.4f & %.2f & %.3f & %.3f & %s \\\\",
            level, steering[i], spans[i], lift[i], wing_drag[i], lift[i] / wing_drag[i],
            pull, factor, loss_radius))
    end
end
open(joinpath(@__DIR__, "..", "..", "paper", "sections", "turn_law_table.tex"), "w") do io
    println(io, join(rows, "\n"))
end
@printf("R_L mean %.2f, range %.2f-%.2f spans\n", mean(fitted), extrema(fitted)...)
