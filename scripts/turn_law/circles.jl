# SPDX-FileCopyrightText: 2026 Bart van de Lint
# SPDX-License-Identifier: AGPL-3.0-or-later

# Steady circles of the TU Delft V3 kite without gravity at stepped steering, in V3Kite.jl
# at commit fd73944 (https://github.com/OpenSourceAWE/V3Kite.jl), one row per run in
# circles.csv: the circle's radius, the wing's lift and drag coefficients, the drag of the
# tether, bridle and control unit, the apparent wind and the tether force over the last
# 40 s of 120 s. Run in V3Kite.jl's examples environment with `V3KITE` its checkout.

V3KITE = ENV["V3KITE"]
definitions = read(joinpath(V3KITE, "examples", "batch_run_circles.jl"), String)
definitions = replace(definitions[1:first(findfirst("# Batch sweep 1", definitions)) - 1],
    "using GLMakie" => "")
cd(V3KITE)
include_string(Main, definitions, "batch_run_circles.jl")
using Statistics, LinearAlgebra

VSM_INTERVAL = 1
PROJECT = "system_psm.yaml"
AERO_MODE = ContinuousAero()
"projected span of the simulated wing, tip to tip [m]"
SPAN = 8.22
WINDOW = 40.0

"radius [m] of the circle fitted to the rows of `points` in their best-fit plane"
function circle_radius(points)
    centred = points .- mean(points; dims=1)
    plane = svd(centred).V
    x, y = centred * plane[:, 1], centred * plane[:, 2]
    fit = [x y ones(length(x))] \ (x .^ 2 .+ y .^ 2)
    return sqrt(fit[3] + (fit[1] / 2)^2 + (fit[2] / 2)^2)
end

"the last `WINDOW` seconds of the run log `log` reduced to one row"
function circle_row(log)
    last_part = log.time .>= log.time[end] - WINDOW
    points = reduce(vcat, [[log.X[k][1] log.Y[k][1] log.Z[k][1]] for k in findall(last_part)])
    course = copy(log.course)
    V3Kite.unwrap_inplace!(course)
    turns = abs(course[findlast(last_part)] - course[findfirst(last_part)]) / 2π
    radius = turns >= 1 ? circle_radius(points) : NaN
    return (; radius, radius_spans=radius / SPAN, turns,
        lift=mean(log.var_02[last_part]), wing_drag=mean(log.var_01[last_part]),
        tether_drag=mean(log.var_09[last_part]), bridle_drag=mean(log.var_10[last_part]),
        unit_drag=mean(log.var_11[last_part]), airspeed=mean(log.v_app[last_part]),
        tension=mean(norm.(log.winch_force[last_part])))
end

open("circles.csv", "w") do io
    println(io, "damping,steering,radius,radius_spans,turns,lift,wing_drag,tether_drag,",
        "bridle_drag,unit_drag,airspeed,tension")
    for damping in (20.0, 40.0),
        steering in (0.05, 0.075, 0.1, 0.125, 0.15, 0.175, 0.2, 0.225, 0.25, 0.275, 0.3)

        row = try
            log, _ = run_circles(; v_wind=8.6, v_wind_base=8.6, up=0.33, tether_length=200.0,
                elevation=70.0, g_earth=0.0, kcu_mass=22.0,
                body_sim_damping=[0.0, 0.0, damping], sim_time_circles=120.0,
                fps_circles=20, ramp_time_us=2.0, us=steering, early_stop=false)
            circle_row(log.syslog)
        catch
            continue
        end
        println(io, join((damping, steering, values(row)...), ","))
    end
end
