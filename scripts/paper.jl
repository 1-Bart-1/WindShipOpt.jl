# SPDX-FileCopyrightText: 2026 Bart van de Lint
# SPDX-License-Identifier: AGPL-3.0-or-later

# Regenerates the data, figures and tables of the paper. In a REPL in the scripts
# environment:
#
#     include("paper.jl")
#     paper(; fidelity=:final)                 # every step: data, figures and tables, site
#     paper(; fidelity=:draft)                 # the same, faster and marked as a draft
#     paper(:designs, :routes; fidelity=:draft)  # only these steps
#     paper(:figures; fidelity=:final)         # all figures from the latest final data
#     paper(; fidelity=:draft, resume=true)    # continue this branch's unfinished run
#     paper(:routing_value; fidelity=:draft)   # a method study, its run and its tables
#
# A paper run computes the results. Method studies, which choose or check a method, run
# only by name: paper/study_runs.toml records the run each comes from, which its figures
# read and the paper names with its commit, and its tables are written only then. Every
# draft and final run goes to its commit's GitHub release while it runs and once it ends,
# from outside a cluster by bin/runs keep.
# Data steps write CSV files to a run directory output/runs/<start time>/ with the record
# run.toml and the finished round trips, so that a run cut short resumes; without `resume`
# paper() asks whether to continue an unfinished run. A final run needs a clean tree on a
# pushed commit; run.toml records the commit. Figure steps write PDFs to paper/figures/
# and table steps LaTeX to paper/sections/; draft results are marked in the paper. A figure
# or table that fails to draw stops no other step: paper() ends by naming each with why, and
# once fixed `paper(:<its step>; fidelity)` draws it from the run's data. Site steps then
# pack the run's results into the companion website's data in the run directory, routing
# nothing of their own. The LaTeX build is separate.
using CairoMakie
using Downloads

include("trips.jl")
include("map_plotting.jl")

sections = mkpath(joinpath(root, "paper", "sections"))

include("explorer_data.jl")
include("passages_data.jl")
include("grids_data.jl")
include("cargo_groups.jl")
include("paper_figures.jl")
include("paper_drawings.jl")
include("hull_drawing.jl")
include("router_figures.jl")
include("paper_tables.jl")
include("run_releases.jl")
include("github_releases.jl")

"data steps of the results in the order they run, each writing one or two data files"
data_steps = [:force_limit => force_limit_data, :patterns => patterns_data, :designs => designs_data,
    :routes => routes_data, :classes => classes_data, :today => today_data,
    :forecast => forecast_data,
    :forecast_result => forecast_result_data, :sensitivity => sensitivity_data,
    :goal_size_data => goal_size_data,
    :availability_data => availability_data,
    :canopy_life_data => canopy_life_data, :canopy_price_data => canopy_price_data,
    :situations_data => situations_data, :fuels_data => fuels_data,
    :wind_angle_data => wind_angle_data, :route_tracks => route_tracks_data,
    :passage_data => passage_data, :router_search => router_search_data,
    :canopy_tension => canopy_tension_data,
    :abatement_data => abatement_data,
    :combination_data => combination_data,
    :flight => flight_data, :speed_choice => speed_choice_data,
    :recosting_bias => recosting_bias_data]

"""
method studies, which choose or check a method or setting, run only by name: each records
its run for its figures and writes its tables
"""
study_steps = [:base_kite => base_kite_data,
    :published_terms => published_terms_data,
    :router_decisions => router_decisions_data,
    :routing_value => routing_value_data, :today_routing => today_routing_data,
    :fuel_method => fuel_method_data, :measured_savings => measured_savings_data]

"table steps of each method study, written when it runs or by name from its recorded run"
study_tables = Dict(:published_terms => [:published_table => published_table],
    :routing_value => [:routing_value_numbers => routing_value_numbers_file],
    :today_routing => [:today_routing_numbers => today_routing_numbers_file],
    :fuel_method => [:fuel_method_numbers => fuel_method_numbers],
    :measured_savings => [:measured_table => measured_table,
        :measured_numbers => measured_numbers_file],
    :wind_height => [:wind_height_numbers => wind_height_numbers_file])

"every table step of the method studies"
study_table_steps() = unique(reduce(vcat, values(study_tables)))

"steps packing the run's results into the companion website's data, after the others"
site_steps = [:explorer => explorer_data, :grids => grids_data]

"steps of a smoke run: the class study on its one ship, then the site steps"
smoke_steps = [:classes => classes_data; site_steps]

"figure and table steps, each reading the data files and writing one output"
output_steps = [:kite => kite_figure, :wind_load => wind_load_figure,
    :capital => capital_figure, :patterns_figure => pattern_figure,
    :canopy_tension_figure => canopy_tension_figure,
    :rig_polar => rig_polar_figure, :routes_figure => route_figure,
    :passage => passage_figure,
    :premium => premium_figure, :breakdown => breakdown_figure,
    :rig_comparison => rig_comparison_figure,
    :season_figure => season_figure,
    :class_comparison => class_comparison_figure, :class_sizes => class_size_figure,
    :winner_map => winner_map_figure,
    :situations_figure => situations_figure,
    :fuels => fuel_figure,
    :wind_angle_figure => wind_angle_figure,
    :sensitivity_figure => sensitivity_figure,
    :forecast_figure => forecast_figure, :known_errors => known_errors_figure,
    :model_limits => model_limits_figure, :input_tables => input_tables,
    :rotor_prices_table => rotor_prices_table,
    :development_table => development_table,
    :class_table => class_dimension_table,
    :validation_numbers => validation_numbers_file,
    :validation_table => validation_table, :evidence => evidence_figure,
    :split_table => split_table,
    :payback_table => payback_table, :market_table => market_table,
    :goals_table => goals_table,
    :missed_goals_table => missed_goals_table,
    :rig_margin_table => rig_margin_table,
    :abatement => abatement_figure,
    :flight_table => flight_table, :flight_numbers => flight_numbers_file,
    :force_limit_table => force_limit_table,
    :force_limit_numbers => force_limit_numbers_file,
    :speed_choice_figure => speed_choice_figure,
    :min_wind => min_wind_figure,
    :force_balance => force_balance_figure, :ship_classes => ship_classes_figure,
    :kite_frames => kite_frames_figure, :router => router_figure,
    :missed_goals => missed_goals_figure, :cargo_cost => cargo_cost_figure,
    :large_rigs => large_rigs_figure, :kite_mass => kite_mass_figure,
    :deck_mass => deck_mass_figure,
    :validation_ship => validation_ship_figure,
    :validation_sea => validation_sea_figure,
    :canopy_cells => canopy_cells_figure, :rig_variants => rig_variant_figure,
    :input_sources => input_sources_figure,
    :fleet_share => fleet_share_figure, :fleet_margin => fleet_margin_figure,
    :numbers => numbers_file,
    :today_numbers => today_numbers_file,
    :recosting_numbers => recosting_numbers_file,
    :figure_style => figure_style_file, :ship_pictures => ship_pictures_file,
    :site_ship => site_ship_files]

"""
    paper(names...; fidelity, resume=nothing, only=nothing, source=nothing)

Run the named steps, or every data step of the results, every figure and table step and
then every site step when no name is given, at `fidelity` (:draft, :final, or :smoke,
whose steps are [`smoke_steps`](@ref)); `:data`,
`:figures` and `:site` run all steps of that kind. Any step but figures and tables alone
runs in a new or resumed run: `resume` true takes the latest unfinished run at `fidelity` on
this git branch, false none, and nothing asks on stdin. Every step but the force limit step
runs on the kite force limit that step chose ([`step_assumptions`](@ref)).
Steps that run has done are skipped, and it counts as finished once every data and site
step asked of it is done. A figure or table step that fails leaves the others to run, and
the call ends with an error naming each that failed and why. Round trips the case store
holds for the code and inputs are reused. A draft with `only`, labels and their values such
as `(class="handysize", route=:caribbean)`, computes only the cases carrying them and keeps
the latest stored round trip of the others, of any code. A final run errors on a dirty tree
or unpushed commit. Figure and table steps alone read the run named `source`, such as
"2026-11-20T2000", before any other. A draft or final run outside a Slurm job goes to its
commit's GitHub release every hour while it runs and once it ends ([`keep_paper_run`]
(@ref)).
"""
function paper(names::Symbol...; fidelity, resume=nothing, only=nothing, source=nothing)
    steps = isempty(names) ? fidelity == :smoke ? smoke_steps :
                             [data_steps; output_steps; site_steps] :
            [step for name in names for step in selected_steps(name)]
    # a cluster's jobs reach no internet; bin/runs keep pushes their runs from outside
    kept = fidelity in kept_fidelities && !haskey(ENV, "SLURM_JOB_ID")
    hourly = Timer(_ -> kept && keep_paper_run(), 3600; interval=3600)
    base = assumptions
    failed = try
        run_steps(steps, first.([output_steps; study_table_steps()]); fidelity, resume,
            only, source, assumptions_of=step_assumptions)
    finally
        close(hourly)
        global assumptions = base
    end
    mark_fidelity(joinpath(sections, "fidelity.tex"), fidelity, first.(steps),
        first.(output_steps))
    kept && keep_paper_run()
    check_drawn(failed)
end

"push the run in use, where it has a directory, to its GitHub release ([`keep_run`](@ref))"
keep_paper_run() = isnothing(paper_run.directory) ||
                   keep_run(paper_releases, basename(paper_run.directory))

"""
    selected_steps(name)

The steps `name` stands for: all data steps for `:data`, all figure and table steps for
`:figures`, all site steps for `:site`, for a method study the study, its record and its
tables, otherwise the one step of that name.
"""
function selected_steps(name)
    name == :data && return data_steps
    name == :figures && return output_steps
    name == :site && return site_steps
    for (study, step) in study_steps
        study == name && return [study => step;
                                 Symbol(study, :_record) => () -> record_study(study);
                                 get(study_tables, study, [])]
    end
    steps = [data_steps; study_table_steps(); output_steps; site_steps]
    matches = filter(step -> first(step) == name, steps)
    isempty(matches) && throw(ArgumentError("no paper step $name"))
    return matches
end

"""
    paper_status(; fidelity)

Print for each data step and method study at `fidelity` whether the data the paper reads
from it are current and, where not, why and whether its round trips recompute; return the
names of those out of date in the order they run, for [`paper`](@ref). A step is out of
date where [`step_reasons`](@ref) gives a reason or it reads a data file of a step that is.
At `:final`, also print whether all of them come from one clean commit.
"""
function paper_status(; fidelity)
    previous, previous_assumptions = paper_run, assumptions
    global paper_run = PaperRun(fidelity)
    try
        definitions = script_definitions(script_files())
        current_trips = trip_model(definitions)
        steps = [data_steps; study_steps]
        found = Dict(name => step_location(name) for (name, _) in steps)
        reasons = Dict(name => isnothing(found[name]) ?
                               ["never ran at $fidelity fidelity"] :
                               step_status_reasons(name, last(found[name]),
                                   step_code(definitions, step))
                       for (name, step) in steps)
        makers = Dict(file => name for (name, location) in found if !isnothing(location)
                      for file in last(location)["files"])
        spread_staleness!(reasons, found, makers)
        for (name, _) in steps
            print_status(name, found[name], reasons[name], current_trips)
        end
        fidelity == :final &&
            print_commits(part_commits(filter(!isnothing, collect(values(found)))))
        return [name for (name, _) in steps if !isempty(reasons[name])]
    finally
        global paper_run, assumptions = previous, previous_assumptions
    end
end

"""
    step_status_reasons(name, entry, code)

[`step_reasons`](@ref) of step `name` from its run-record `entry` and its `code`, judged
against the assumptions the step runs on ([`step_assumptions`](@ref)).
"""
function step_status_reasons(name, entry, code)
    global assumptions = step_assumptions(name)
    return step_reasons(entry, code)
end
