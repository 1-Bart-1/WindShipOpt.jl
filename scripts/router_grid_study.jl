# SPDX-FileCopyrightText: 2026 Bart van de Lint
# SPDX-License-Identifier: AGPL-3.0-or-later

# Error and run time of the planner per fidelity, on the gate's development cases:
#
#   julia +1.13 --project=. -t auto scripts/router_grid_study.jl <out_dir> <cases> [entry...]
#   julia +1.13 --project=. -t auto scripts/router_grid_study.jl --table <out_dir> <entry>
#   julia +1.13 --project=. scripts/router_grid_study.jl --draft <out_dir> <final> <today> \
#       <entry...>
#
# Routes each named entry of `STUDY`, or all of them, on the cases `STUDY_CASES` names
# <cases> into <out_dir>/<entry>, skipping cases already there; each set of cases needs an
# <out_dir> of its own. `--table` prints, per entry, the CPU time per case and each rig's
# saving against the entry named <entry>, and whether it meets the standard against it.
# `--draft` prints, per entry and number of departures, the run time against <today> and the
# bias and spread of the savings and gap against <final>.
include(joinpath(@__DIR__, "router_gate.jl"))

"default fidelity with `changes` made to the [`PlannerSettings`](@ref)"
function changed(; changes...)
    settings = WindShipOpt.RouterSettings()
    planner = WindShipOpt.with_changed(settings.planner; changes...)
    return (; planner_fidelity()..., settings=WindShipOpt.with_changed(settings; planner))
end

"""
The study's entries by name: the planner by default and with every spacing and step doubled,
halved and quartered; the search that re-plans daily on the same weather; and the planner
with only its plan over the whole ocean or only its bands changed.
"""
STUDY = Dict("base" => planner_fidelity(), "steps_double" => planner_fidelity(0.5),
    "steps_half" => planner_fidelity(2), "steps_quarter" => planner_fidelity(4),
    "search" => planner_fidelity(; forecast=ReplannedForecast(nothing)),
    "ocean_grid_30" => changed(; ocean_stage_spacing=30.0, ocean_row_spacing=30.0),
    "ocean_rows_30" => changed(; ocean_row_spacing=30.0),
    "ocean_stages_120" => changed(; ocean_stage_spacing=120.0),
    "ocean_step_3" => changed(; ocean_time_step=3.0),
    "ocean_speeds_8" => changed(; ocean_speed_stride=8),
    "ocean_spare_0" => changed(; spare_hours=0.0),
    "bands_half" => changed(; bands=finer_bands(2)),
    "bands_2" => changed(; bands=WindShipOpt.PlannerSettings().bands[1:2]))

"the cases the study routes, by name"
STUDY_CASES = Dict("guadeloupe" => development_cases(),
    "vlsfo" => development_cases(:vlsfo), "houston" => development_cases(:ammonia, :houston))

"""
    run_study(out_dir, cases, names=keys(STUDY))

Route the `STUDY_CASES` named `cases` by each entry of `STUDY` in `names` into
`out_dir`/<name>.
"""
function run_study(out_dir, cases, names=keys(STUDY))
    for name in names
        gate_trips(joinpath(out_dir, name), STUDY_CASES[cases], STUDY[name])
        empty!(WindShipOpt.FREE_WORKSPACES)
        GC.gc()
        println(name, " done")
    end
end

"""
    cpu_per_case(directory)

CPU time per case of the gate run in `directory` [s], over all its runs.
"""
function cpu_per_case(directory)
    rows = split.(readlines(joinpath(directory, "times.csv"))[2:end], ",")
    return sum(parse(Float64, row[3]) for row in rows) /
           sum(parse(Int, row[1]) for row in rows)
end

"""
    study_table(out_dir, reference)

Print, for each finished entry in `out_dir`, its CPU time per case and each rig's saving
against the entry `reference`, and whether it meets the standard against it.
"""
function study_table(out_dir, reference)
    target = read_gate(joinpath(out_dir, reference, "gate.csv"))
    for name in sort!(filter(name -> isdir(joinpath(out_dir, name)), readdir(out_dir)))
        @printf("== %s: %.0f CPU-s per case\n", name, cpu_per_case(joinpath(out_dir, name)))
        passed = standard_passes(read_gate(joinpath(out_dir, name, "gate.csv")), target)
        println(passed ? "meets the standard" : "fails the standard")
    end
end

"""
    draft_error(draft, final, kept)

Bias and spread [points] of a draft run's savings, and of the kite's gap to the rotors, on
the development case: the draft routed as the gate rows `draft` but on `kept` of the
departures of the final run's rows `final`. The bias is the mean change over all of them,
the spread the standard deviation of the draft's mean over `kept` departures drawn from
them.
"""
function draft_error(draft, final, kept)
    key(rig) = ("140m", rig, "caribbean")
    draft_savings, final_savings = departure_savings(draft), departure_savings(final)
    departures = sort!(collect(keys(final_savings[key("kite")])))
    count = length(departures)
    rig_series(savings, rig) = [savings[key(rig)][departure] for departure in departures]
    series(savings, name) = name == "gap" ?
        rig_series(savings, "kite") .- rig_series(savings, "rotors") :
        rig_series(savings, name)
    sampling = sqrt((count - kept) / (kept * (count - 1)))
    return Dict(name => (
        bias=mean(series(draft_savings, name)) - mean(series(final_savings, name)),
        spread=std(series(draft_savings, name); corrected=false) * sampling)
                for name in ("kite", "rotors", "gap"))
end

"""
    draft_table(out_dir, final, today, entries)

Print, for each of `entries` in `out_dir` on 6, 4, 3 and 2 of the paper's 72 departures,
its run time against the entry `today` on 6, and the [`draft_error`](@ref) of its savings
and gap against the entry `final`.
"""
function draft_table(out_dir, final, today, entries)
    gate(name) = read_gate(joinpath(out_dir, name, "gate.csv"))
    budget = 6cpu_per_case(joinpath(out_dir, today))
    for name in entries, kept in (6, 4, 3, 2)
        time = kept * cpu_per_case(joinpath(out_dir, name)) / budget
        @printf("%-12s %d departures, %.2f of today's time:", name, kept, time)
        for (measure, error) in sort!(collect(draft_error(gate(name), gate(final), kept)))
            @printf("  %s %+.2f ± %.2f", measure, error.bias, error.spread)
        end
        println()
    end
end

if abspath(PROGRAM_FILE) == @__FILE__
    first(ARGS) == "--table" ? study_table(ARGS[2:end]...) :
    first(ARGS) == "--draft" ? draft_table(ARGS[2:4]..., ARGS[5:end]) :
    run_study(ARGS[1:2]..., length(ARGS) > 2 ? ARGS[3:end] : keys(STUDY))
end
