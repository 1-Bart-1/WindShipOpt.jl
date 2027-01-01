# SPDX-FileCopyrightText: 2026 Bart van de Lint
# SPDX-License-Identifier: AGPL-3.0-or-later

# Runs of the paper: each data-making call of `paper` keeps its data files and its record
# run.toml in output/runs/<start time>/, and every round trip it computes in the case store
# output/cases/ that all runs share, so that a run cut short resumes where it stopped and
# a rerun computes only the round trips a change touched. Included by paper.jl.
using Base.ScopedValues: ScopedValue, with
using Dates
using Serialization
using TOML
using YAML
using WindShipOpt: RouterSettings, inputs_read, tables_used, with_router_settings

include("step_code.jl")
include("case_jobs.jl")

"""
Settings of each fidelity of the paper: the step through `paper_departures` of the
departures sampled, that step in the sensitivity study, and the labels of the ships the
class study sails, nothing for all; a smoke run tries a cluster's path on every data step
at its smallest size ([`smoke_cut`](@ref)), on the first departure alone.
"""
fidelities = Dict(:draft => (departure_step=6, sensitivity_departure_step=2, ships=nothing),
    :final => (departure_step=1, sensitivity_departure_step=1, ships=nothing),
    :smoke => (departure_step=typemax(Int), sensitivity_departure_step=typemax(Int),
        ships=(class="general cargo coaster", drive=:ammonia, route=:bilbao)))

"""
Spread of a draft result about the final run's on the 140 m e-ammonia ship to Guadeloupe,
one standard deviation [percentage points]: of the kite's and the rotors' cost savings and
of the kite's lead over the rotors
"""
DRAFT_SPREAD = (kite=4.9, rotors=3.7, gap=2.8)

"text of the paper's draft marker: what a draft run leaves out and how far it may lie off"
function draft_marker()
    ratio = fidelities[:draft].departure_step ÷ fidelities[:final].departure_step
    kite, rotors, gap = round.(Int, values(DRAFT_SPREAD))
    illustrative_saving = 23
    return "\\tbd{These are draft results from a quick run on one in $ratio of the " *
           "final run's departures. On the 140\\,m e-ammonia ship to Guadeloupe, two " *
           "times in three a draft cost saving lies within $kite percentage points of " *
           "the final run's for the kite and $rotors for the rotors, as often above as " *
           "below, so a $illustrative_saving\\,\\% kite saving may read " *
           "$(illustrative_saving - kite) to $(illustrative_saving + kite)\\,\\%. The " *
           "kite's lead over the rotors lies within $gap percentage points of the final " *
           "run's lead, so a smaller lead between two rigs is not yet settled.}\n"
end

"""
    mark_fidelity(path, fidelity, steps, failed, figures)

Keep the paper's draft marker at `path` true of its `figures`: a draft call drawing any of
them sets it, a final call drawing them all clears it, and any other call of `steps`, those
`failed` ([`run_steps`](@ref)) not drawn, leaves it alone.
"""
function mark_fidelity(path, fidelity, steps, failed, figures)
    drawn = setdiff(intersect(steps, figures), first.(failed))
    if fidelity == :final
        issetequal(drawn, figures) && write(path, "")
    elseif !isempty(drawn)
        write(path, draft_marker())
    end
end

"""
    number_macro(name, text, draft)

LaTeX definition of the macro `\\Num<name>` that prints `text`, marked as a draft result
where `draft` is true.
"""
number_macro(name, text, draft) = string("\\newcommand{\\Num", name, "}{",
    draft ? "\\tbd{$text}" : text, "}\n")

"directory with one directory per run, named by the time the run started"
runs_directory = normpath(joinpath(root, "output", "runs"))

"directory of the round trips every run stores and reuses, one directory per case"
cases_directory = normpath(joinpath(root, "output", "cases"))

"""
    StepTally

What the step in progress computed and rests on, for its entry in run.toml.
"""
mutable struct StepTally
    "feasible round trips"
    trips::Int
    "cases kept from code older than the run's"
    older::Int
    "cases carrying the labels of the run's `only`"
    sliced::Int
    "each case's labels, store directory, commit, dirty tree, round-trip code and processor"
    made::Vector{NamedTuple}
    "names of the inputs its round trips read"
    inputs::Set{Symbol}
    "data files it read, each with its content hash and run"
    reads::Dict{String, Dict{String, String}}
    "content hash of each data file read, by name"
    file_hashes::Dict{String, String}
    "lock guarding the tally against the threads of a step"
    lock::ReentrantLock
end

StepTally() = StepTally(0, 0, 0, NamedTuple[], Set{Symbol}(),
    Dict{String, Dict{String, String}}(), Dict{String, String}(), ReentrantLock())

"""
    PaperRun

A call of `paper`, with the code it runs and the tally of the step in progress.
"""
mutable struct PaperRun
    "directory of the run; nothing when only figure and table steps run"
    directory::Union{Nothing, String}
    "fidelity of the run, a key of `fidelities`"
    fidelity::Symbol
    "contents of run.toml"
    record::Dict{String, Any}
    "labels a case must carry to be computed with the run's code, or nothing for every case"
    only::Union{Nothing, NamedTuple}
    "top-level definitions of the scripts ([`script_definitions`](@ref))"
    definitions::Dict{Symbol, Vector{Any}}
    "hash of the code a round trip runs ([`trip_model`](@ref))"
    trip_model::String
    "what the step in progress computed and read"
    tally::StepTally
    "directory of the run read before any other, or nothing"
    source::Union{Nothing, String}
end

"the run in `directory` with nothing read before it"
PaperRun(directory, fidelity, record, only, definitions, trip_model, tally) =
    PaperRun(directory, fidelity, record, only, definitions, trip_model, tally, nothing)

"""
    PaperRun(fidelity; source=nothing)

A run at `fidelity` with no directory, for figure and table steps alone, reading the run
named `source` first where one is given.
"""
function PaperRun(fidelity; source=nothing)
    directory = isnothing(source) ? nothing : joinpath(runs_directory, source)
    record = isnothing(directory) ? Dict{String, Any}() :
             TOML.parsefile(joinpath(directory, "run.toml"))
    return PaperRun(nothing, fidelity, record, nothing, Dict{Symbol, Vector{Any}}(), "",
        StepTally(), directory)
end

"the run in use, set by `paper`"
paper_run = nothing

"""
    run_settings()

Settings of [`fidelities`](@ref) at the fidelity of the run in use.
"""
run_settings() = fidelities[paper_run.fidelity]

"""
    sampled_departures(fidelity=paper_run.fidelity)

The departures the studies average over: every `departure_step`-th one of
`paper_departures` at `fidelity`, by default the run's.
"""
sampled_departures(fidelity=paper_run.fidelity) =
    paper_departures[1:fidelities[fidelity].departure_step:end]

"""
    smoke_cut(values)

The `values` a step loops over: all of them, or in a smoke run the first alone.
"""
smoke_cut(values) = paper_run.fidelity == :smoke ? first(values, 1) : values

"router settings of a smoke run: coarser time bins, weather samples and speeds"
smoke_router = RouterSettings(; time_step=6.0, edge_sample_hours=6.0,
    routing_speeds=13, search_speed_stride=4, final_time_step=1.0,
    weighed_final_time_step=1.0)

"""
    fidelity_routing(call, fidelity)

The result of `call()` with the router settings of a run at `fidelity` in force: a smoke
run's [`smoke_router`](@ref), else those in force already.
"""
fidelity_routing(call, fidelity) =
    fidelity == :smoke ? with_router_settings(call, smoke_router) : call()

"""
    sensitivity_departures()

The departures the sensitivity study averages over: every `sensitivity_departure_step`-th
one of `paper_departures` at the run's fidelity.
"""
sensitivity_departures() =
    paper_departures[1:run_settings().sensitivity_departure_step:end]

"""
    run_file(name)

Path in the directory of the run in use of the data file `name` a step writes; forgets the
content hash the step in progress found for it.
"""
function run_file(name)
    @lock paper_run.tally.lock delete!(paper_run.tally.file_hashes, name)
    return joinpath(paper_run.directory, name)
end

"the data files a round trip computing in this task has read, or nothing outside one"
files_read_scope = ScopedValue{Union{Nothing, Dict{String, String}}}(nothing)

"""
    data_file(name)

Path of the data file `name` a step reads: in the run in use, else in the latest finished
run of its fidelity that has it, this branch's before any other's, else in the latest
unfinished one. Records the file and its content hash as read by the step in progress and
by the round trip computing.
"""
function data_file(name)
    path = resolved_data_file(name)
    directory = dirname(path)
    directory == paper_run.directory || println("  ", name, " of run ", basename(directory))
    tally = paper_run.tally
    trip_files = files_read_scope[]
    @lock tally.lock begin
        tally.reads[name] = Dict("hash" => read_hash(name), "run" => basename(directory))
        isnothing(trip_files) || (trip_files[name] = read_hash(name))
    end
    return path
end

"""
    read_hash(name)

Content hash of the data file `name` as [`resolved_data_file`](@ref) finds it, found once
per step until it writes the file ([`run_file`](@ref)).
"""
read_hash(name) = @lock paper_run.tally.lock get!(paper_run.tally.file_hashes, name) do
    file_hash(resolved_data_file(name))
end

"""
    resolved_data_file(name)

Path [`data_file`](@ref) gives for `name`, without recording it.
"""
function resolved_data_file(name)
    for (directory, _) in reading_order()
        path = joinpath(directory, name)
        isfile(path) && return path
    end
    error("no $(paper_run.fidelity) run has $name")
end

"""
    reading_order()

Directories and records of the runs data are read from, in the order they are looked in:
the run in use or its source, then the finished runs of its fidelity, this branch's before
any other's, latest first, then the unfinished ones.
"""
function reading_order()
    branch = git_output("rev-parse", "--abbrev-ref", "HEAD")
    runs = sort(fidelity_runs(paper_run.fidelity);
        by=run -> get(last(run), "git_branch", "") != branch)
    directory = something(paper_run.directory, paper_run.source, missing)
    current = ismissing(directory) ? [] : [(directory, paper_run.record)]
    return [current; filter(is_finished ∘ last, runs);
            filter(!is_finished ∘ last, runs)]
end

"""
    latest_step(name)

Directory of the run and entry of step `name` whose data files are read, the first in
[`reading_order`](@ref) holding every file the step wrote, or nothing.
"""
function latest_step(name)
    for (directory, record) in reading_order()
        entry = step_entry(record, name)
        isnothing(entry) && continue
        all(isfile(joinpath(directory, file)) for file in entry["files"]) &&
            return directory, entry
    end
    return nothing
end

"""
    file_hash(path)

Hash in hex of the contents of the file at `path`.
"""
file_hash(path) = content_hash(read(path, String))

"record of the run each method study's tables and figures come from"
study_runs_path = joinpath(root, "paper", "study_runs.toml")

"""
    study_file(study, name)

Path of the data file `name` of method study `study` in the run recorded for it in
paper/study_runs.toml.
"""
study_file(study, name) =
    joinpath(runs_directory, TOML.parsefile(study_runs_path)[string(study)]["run"], name)

"whether the run recorded for method study `study` in paper/study_runs.toml is not final"
study_draft(study) = TOML.parsefile(study_runs_path)[string(study)]["fidelity"] != "final"

"""
    record_study(study)

Record the run in use, its fidelity and the commit of its step `study` as the run of
method study `study` in paper/study_runs.toml, and write [`study_sources`](@ref).
"""
function record_study(study)
    step = only(filter(step -> step["name"] == string(study), paper_run.record["steps"]))
    runs = TOML.parsefile(study_runs_path)
    runs[string(study)] = Dict("run" => basename(paper_run.directory),
        "fidelity" => string(paper_run.fidelity), "commit" => step["git_commit"])
    open(io -> TOML.print(io, runs; sorted=true), study_runs_path, "w")
    study_sources(runs)
end

"""
    study_sources(runs)

Write to paper/sections/study_runs.tex, for each method study in `runs`, the fidelity and
commit of the run it comes from, as the `\\studyrunis` definitions captions read.
"""
function study_sources(runs)
    open(joinpath(sections, "study_runs.tex"), "w") do io
        for (study, run) in sort(collect(runs); by=first)
            println(io, "\\studyrunis{", study, "}{",
                run_words(run["fidelity"], run["commit"]), "}")
        end
    end
end

"""
    run_words(fidelity, commit)

The run at `fidelity` of `commit` as the paper names it, the commit linked on GitHub.
"""
run_words(fidelity, commit) =
    string("the ", fidelity, " run at commit \\commit{", commit, "}")

"""
    step_run_words(step, name)

[`run_words`](@ref) of the run whose step `step` wrote the data file `name` the paper reads.
"""
function step_run_words(step, name)
    directory = dirname(resolved_data_file(name))
    record = TOML.parsefile(joinpath(directory, "run.toml"))
    commit = step_entry(record, step)["git_commit"]
    return run_words(record["fidelity"], commit)
end

"""
    fidelity_runs(fidelity)

Directories and records of the runs at `fidelity`, latest first.
"""
function fidelity_runs(fidelity)
    runs = Tuple{String, Dict{String, Any}}[]
    isdir(runs_directory) || return runs
    for name in sort(readdir(runs_directory); rev=true)
        path = joinpath(runs_directory, name, "run.toml")
        isfile(path) || continue
        record = TOML.parsefile(path)
        record["fidelity"] == string(fidelity) && push!(runs, (dirname(path), record))
    end
    return runs
end

"""
    is_finished(record)

Whether the run of `record` finished every step it was asked for.
"""
is_finished(record) = !isempty(record["finished"])

"""
    files_in(directories...)

Paths of the Julia and CSV files directly in `directories`.
"""
files_in(directories...) = [joinpath(directory, name) for directory in directories
                            for name in readdir(directory) if endswith(name, r"\.(jl|csv)")]

"""
    code_files()

Paths of the source in src/, the scripts, the data tables and the kite polars.
"""
code_files() = files_in(joinpath(root, "src"), @__DIR__, joinpath(root, "data"),
    joinpath(root, "data", "kite_polars"))

"""
    model_files()

Paths of what every step and round trip runs on: the source in src/, the data tables, the
kite polars, the weather and corridor setup and the package versions.
"""
model_files() = [files_in(joinpath(root, "src"), joinpath(root, "data"),
    joinpath(root, "data", "kite_polars")); joinpath(@__DIR__, "setup.jl");
    joinpath(root, "Manifest-v$(VERSION.major).$(VERSION.minor).toml.default");
    joinpath(@__DIR__, "Manifest-v$(VERSION.major).$(VERSION.minor).toml.default")]

"""
    file_contents(files)

The name of each of `files` with its contents.
"""
file_contents(files) = [basename(file) => read(file, String) for file in files]

"""
    code_hash()

Hash in hex of the contents of [`code_files`](@ref).
"""
code_hash() = content_hash(file_contents(code_files()))

"""
    model_hash()

Hash in hex of the contents of [`model_files`](@ref) and the Julia version.
"""
model_hash() = content_hash((file_contents(model_files()), VERSION))

"""
    script_files()

Paths of the Julia scripts, whose definitions steps reach.
"""
script_files() = filter(endswith(".jl"), readdir(@__DIR__; join=true))

"""
    step_code(definitions, step)

The code step function `step` runs: `"model"` with the [`model_hash`](@ref), and each
definition of `definitions` it reaches with the hash of its expressions.
"""
step_code(definitions, step) =
    merge(Dict("model" => model_hash()), code_hashes(definitions, [nameof(step)]))

"""
    stored_model(definitions, roots)

Hash in hex of the code of what the case store keeps: the [`model_hash`](@ref) and the
definitions of `definitions` that the names `roots` reach.
"""
stored_model(definitions, roots) =
    string(hash((model_hash(), sort(collect(code_hashes(definitions, roots))))); base=16)

"""
    trip_model(definitions)

Hash in hex of the code of a round trip: the [`stored_model`](@ref) of [`trip_case`](@ref)
and [`case_trip`](@ref).
"""
trip_model(definitions) = stored_model(definitions, [:trip_case, :case_trip])

"hash in hex of the code of a round trip in this checkout ([`trip_model`](@ref))"
checkout_trip_model() = trip_model(script_definitions(script_files()))

"""
    git_output(arguments...)

Output of git with `arguments` in the repository of the scripts.
"""
git_output(arguments...) = readchomp(`git -C $root $(collect(arguments))`)

"""
    changed_files()

Status lines of the files that differ from the commit, leaving out paper/, where the
figure and table steps write.
"""
changed_files() = split(git_output("status", "--porcelain", "--", ".", ":!paper"), '\n';
    keepempty=false)

"""
    check_final_commit()

Raise an error unless the tree is clean and its commit is on a remote branch.
"""
function check_final_commit()
    changed = changed_files()
    isempty(changed) || error("a final run needs a clean tree; these files differ from ",
        "the commit: ", join(strip.(changed), "; "))
    commit = git_output("rev-parse", "HEAD")
    isempty(git_output("branch", "--remotes", "--contains", commit)) &&
        error("a final run needs a pushed commit; $commit is on no remote branch")
end

"""
    run_steps(steps, outputs; fidelity, resume, only=nothing, source=nothing,
              assumptions_of=nothing)

Run `steps` at `fidelity` in a new or resumed run as [`paper`](@ref) does, or without a run,
reading `source` first, when all of them are among the figure and table steps `outputs`;
each on the assumptions `assumptions_of(name)` gives where that is a function. A step of
`outputs` that fails leaves the steps after it to run; return the name of each such step
with its error.
"""
function run_steps(steps, outputs; fidelity, resume, only=nothing, source=nothing,
                   assumptions_of=nothing)
    haskey(fidelities, fidelity) || throw(ArgumentError("no fidelity $fidelity"))
    outputs_only = all(in(outputs), first.(steps))
    outputs_only || isnothing(source) ||
        throw(ArgumentError("only figure and table steps read a source run"))
    global paper_run = outputs_only ? PaperRun(fidelity; source) :
                       open_run(fidelity, first.(steps), resume; only)
    failed = Pair{Symbol, String}[]
    for (name, step) in steps
        isnothing(assumptions_of) || (global assumptions = assumptions_of(name))
        if step_done(paper_run, name)
            println("step ", name, " already done")
        elseif name in outputs
            why = drawing_error(() -> run_step!(paper_run, name, step))
            isnothing(why) || push!(failed, name => why)
        else
            run_step!(paper_run, name, step)
        end
    end
    finish_run!(paper_run, outputs)
    return failed
end

"""
    drawing_error(draw)

Call `draw` and return the message of the error it raises, printed, or nothing; an
interrupt is raised on.
"""
function drawing_error(draw)
    try
        draw()
        return nothing
    catch exception
        exception isa InterruptException && rethrow()
        why = sprint(showerror, exception)
        println("  failed to draw: ", why)
        return why
    end
end

"""
    check_drawn(failed)

Raise an error listing each figure and table step of `failed` with why it failed to draw.
"""
function check_drawn(failed)
    isempty(failed) && return
    error("failed to draw, every other step done:\n",
        join(("  $name: $why" for (name, why) in failed), "\n"))
end

"""
    open_run(fidelity, names, resume; only=nothing)

The run to make steps `names` in: the latest of the [`resumable_runs`](@ref) at `fidelity`
if `resume` is true, or nothing and confirmed on stdin; otherwise, or without one, a new
run. A final run needs a clean tree on a pushed commit, computes every case and records the
processor of its round trips ([`final_processor`](@ref)); a draft
computes with its code only the cases whose labels match `only`, where given.
"""
function open_run(fidelity, names, resume; only=nothing)
    if fidelity == :final
        isnothing(only) || throw(ArgumentError("a final run computes every case"))
        check_final_commit()
    end
    runs = resumable_runs(fidelity)
    resumed = !isempty(runs) && resume != false &&
              (resume == true || confirm_resume(first(runs)...))
    code = code_hash()
    directory, record = resumed ? first(runs) : new_run(fidelity, code)
    record["code_hash"] = code
    record["julia"] = string(VERSION)
    record["git_commit"] = git_output("rev-parse", "HEAD")
    record["git_branch"] = git_output("rev-parse", "--abbrev-ref", "HEAD")
    record["git_dirty"] = !isempty(changed_files())
    record["requested"] = union(record["requested"], string.(names))
    fidelity == :final && (record["processor"] = final_processor(record))
    definitions = script_definitions(script_files())
    run = PaperRun(directory, fidelity, record, only, definitions,
        trip_model(definitions), StepTally())
    write_record(run)
    progress(resumed ? "resuming" : "new", " run ", directory)
    return run
end

"""
    resumable_runs(fidelity)

Directory and record of each unfinished run at `fidelity` on this git branch, latest first;
at the final fidelity only those of this commit.
"""
function resumable_runs(fidelity)
    branch = git_output("rev-parse", "--abbrev-ref", "HEAD")
    commit = git_output("rev-parse", "HEAD")
    return filter(fidelity_runs(fidelity)) do (_, record)
        !is_finished(record) && record["git_branch"] == branch &&
            (fidelity != :final || record["git_commit"] == commit)
    end
end

"""
    final_processor(record)

Processor whose round trips the final run of `record` takes: the one it records, else the
one its round trips or those of the latest other final run of its commit came from, else
this one.
"""
function final_processor(record)
    commit_runs = [earlier for (_, earlier) in fidelity_runs(:final)
                   if earlier["git_commit"] == record["git_commit"]]
    for run in [record; commit_runs]
        haskey(run, "processor") && return run["processor"]
        routed = reduce(union, (keys(get(step, "case_processors", Dict()))
                                for step in run["steps"]); init=Set{String}())
        isempty(routed) || return only(routed)
    end
    return processor()
end

"""
    confirm_resume(directory, record)

Whether the user answers yes on stdin to resuming the run in `directory`.
"""
function confirm_resume(directory, record)
    done = join([step["name"] for step in record["steps"]], ", ")
    print("Resume run ", basename(directory), " (", record["fidelity"], ", started ",
        record["started"], ", done: ", isempty(done) ? "none" : done, ")? [Y/n] ")
    return lowercase(strip(readline())) in ("", "y", "yes")
end

"""
    new_run(fidelity, code)

Directory and record of a new run at `fidelity` of code hash `code`, named by its start
time.
"""
function new_run(fidelity, code)
    started = floor(now(), Second)
    directory = joinpath(runs_directory, Dates.format(started, "yyyy-mm-ddTHHMM"))
    isdir(directory) && error("run $directory exists; start the next one a minute later")
    mkpath(directory)
    record = Dict{String, Any}("fidelity" => string(fidelity),
        "started" => string(started), "finished" => "", "code_hash" => code,
        "requested" => String[], "steps" => Dict{String, Any}[])
    return directory, record
end

"""
    write_record(run)

Write the record of `run` to run.toml in its directory, through a temporary file.
"""
function write_record(run)
    path = joinpath(run.directory, "run.toml")
    open(io -> TOML.print(io, run.record; sorted=true), path * ".tmp", "w")
    mv(path * ".tmp", path; force=true)
end

"""
    step_done(run, name)

Whether `run` has finished step `name` and still has every file it wrote.
"""
function step_done(run, name)
    isnothing(run.directory) && return false
    entry = step_entry(run.record, name)
    return !isnothing(entry) &&
           all(isfile(joinpath(run.directory, file)) for file in entry["files"])
end

"""
    step_entry(record, name)

The entry of step `name` in run record `record`, or nothing.
"""
function step_entry(record, name)
    index = findfirst(step -> step["name"] == string(name), get(record, "steps", []))
    return isnothing(index) ? nothing : record["steps"][index]
end

"""
    run_step!(run, name, step)

Run `step` and record in the record of `run` its name, start, duration, the files it wrote,
the commit, the Julia version and the code it ran ([`step_code`](@ref)), the base value of
every input it read and the data files it read; and, where it computed round trips, their
number, the feasible ones, the code of a round trip, the commits and processors that
computed them, how many are kept from older code and the list of them
([`write_cases`](@ref)); and add the pattern tables it used to the run's
([`note_tables`](@ref)). Raise an error where the run has an `only` that none of the step's
round trips carries.
"""
function run_step!(run, name, step)
    progress("step ", name)
    run.tally = StepTally()
    started, before = floor(now(), Second), file_times(run)
    elapsed = @elapsed ((_, names), tables) = tables_used(() -> inputs_read(step))
    seconds = round(elapsed; digits=1)
    println("  ", seconds, " s")
    isnothing(run.directory) && return
    note_tables(run, tables)
    tally = run.tally
    cases = length(tally.made)
    isnothing(run.only) || cases == 0 || tally.sliced > 0 ||
        throw(ArgumentError("no case of step $name carries the labels only=$(run.only)"))
    entry = Dict{String, Any}("name" => string(name), "started" => string(started),
        "seconds" => seconds, "files" => first.(setdiff(file_times(run), before)),
        "code_hash" => run.record["code_hash"], "git_commit" => run.record["git_commit"],
        "git_dirty" => run.record["git_dirty"], "julia" => string(VERSION),
        "code" => step_code(run.definitions, step),
        "inputs" => Dict(string(input) => assumptions[input]
                         for input in union(names, tally.inputs)),
        "reads" => tally.reads)
    cases > 0 && merge!(entry, Dict("cases" => cases, "trips" => tally.trips,
        "trip_model" => run.trip_model,
        "case_commits" => counts(commit_label(made.commit, made.dirty)
                                 for made in tally.made),
        "case_processors" => counts(made.processor for made in tally.made),
        "older_cases" => tally.older,
        "case_record" => write_cases(run, name, tally.made)))
    filter!(earlier -> earlier["name"] != string(name), run.record["steps"])
    push!(run.record["steps"], entry)
    write_record(run)
end

"""
    progress(parts...)

Print `parts` after the time and flush the output, so that a job's log holds every line
printed so far should the job be killed.
"""
function progress(parts...)
    println(floor(now(), Second), " ", parts...)
    flush(stdout)
end

"""
    file_times(run)

Each data file in the directory of `run` with its modification time; none without one.
"""
function file_times(run)
    isnothing(run.directory) && return Pair{String, Float64}[]
    paths = filter(isfile, readdir(run.directory; join=true))
    return [basename(path) => mtime(path) for path in paths
            if basename(path) != "run.toml"]
end

"""
    finish_run!(run, outputs)

Mark `run` finished at the current time in its record, once every step asked of it but the
figure and table steps `outputs` is done.
"""
function finish_run!(run, outputs)
    isnothing(run.directory) && return
    data = filter(name -> Symbol(name) ∉ outputs, run.record["requested"])
    all(name -> step_done(run, name), data) || return
    run.record["finished"] = string(floor(now(), Second))
    write_record(run)
end

"""
    case_directory(case, departures)

Directory in the case store of the round trips of `case` over `departures`, named by a hash
of the inputs of the trip other than its assumptions and the code, the tracks it sails where
it is [`resailing`](@ref) another's among them.
"""
case_directory(case, departures) = joinpath(cases_directory,
    # :none stood for the whole model, and keeps the names of the stored cases
    content_hash((case.design, case.route, case.scale, case.course, case.forecast,
        case.held_knots, :none, departures, weather_name,
        (hasproperty(case, :resails) ? (case.resails,) : ())...)))

"""
    departure_directory(directory, departure)

Directory of the departure at `departure` [h] of the round trip whose case-store directory
is `directory`.
"""
departure_directory(directory, departure) =
    joinpath(directory, "departures", string(departure))

"""
    own_entry(directory, case, model=paper_run.trip_model)

Entry of the case store `directory` for `case` that the run in use takes, as
[`stored_entry`](@ref) gives it but only of code `model`, or `missing`: what a departure, or
a step's own result ([`stored_results`](@ref)), is taken from.
"""
function own_entry(directory, case, model=paper_run.trip_model)
    entry = stored_entry(directory, case, model)
    return ismissing(entry) || entry.model != model ? missing : entry
end

"""
    in_slice(case, only)

Whether `case` carries every label of `only` at one of its given values, compared as text.
"""
in_slice(case, only) = isnothing(only) || all(pairs(only)) do (label, values)
    hasproperty(case, label) &&
        string(getproperty(case, label)) in string.(values isa Tuple ? values : (values,))
end

"""
    stored_entry(directory, case, model=paper_run.trip_model)

Entry of the case store `directory` the run in use takes for `case`, or `missing`: one code
`model` computed under the values of `case.assumptions` in every input it read and from the
data files it read as they are now, and in a final run of its commit, a clean tree and the
processor it records ([`final_processor`](@ref)). In a draft, a case outside its `only`
takes the latest such entry of any code where none is; only then are entries of other code
read.
"""
function stored_entry(directory, case, model=paper_run.trip_model)
    isdir(directory) || return missing
    own = written_by(directory, model)
    current = filter(entry -> reads_unchanged(entry, case), deserialize.(own))
    if paper_run.fidelity == :final
        filter!(entry -> entry.commit == paper_run.record["git_commit"] && !entry.dirty &&
                         entry.processor == paper_run.record["processor"], current)
    end
    isempty(current) || return first(current)
    (paper_run.fidelity == :final || in_slice(case, paper_run.only)) && return missing
    others = setdiff(filter(endswith(".bin"), readdir(directory; join=true)), own)
    older = filter(entry -> reads_unchanged(entry, case), deserialize.(others))
    isempty(older) && return missing
    return older[argmax([entry.made for entry in older])]
end

"""
    reads_unchanged(entry, case)

Whether every input the stored `entry` read is still an input of `case.assumptions` with
the same value, and every data file it read has the same contents now.
"""
reads_unchanged(entry, case) =
    all(haskey(case.assumptions, name) && case.assumptions[name] == value
        for (name, value) in entry.inputs) &&
    all(read_hash(name) == hash for (name, hash) in entry.files)

"""
    stored_trip(compute, directory, case; seconds=0.0, model=paper_run.trip_model)

Round trip `compute()` returns for `case`, stored in the case store `directory` through a
temporary file with the inputs and data files it read ([`with_reads`](@ref)), the seconds it
took plus `seconds` spent on the departures it combines, the code `model` that computed it,
its commit and processor. Raise an error in a final run that records another processor.
"""
function stored_trip(compute, directory, case; seconds=0.0, model=paper_run.trip_model)
    check_final_processor()
    elapsed = @elapsed (trip, reads) = with_reads(compute, case)
    record = paper_run.record
    entry = (; reads.inputs, reads.files, trip, seconds=elapsed + seconds, model,
        commit=record["git_commit"], dirty=record["git_dirty"], processor=processor(),
        made=now())
    mkpath(directory)
    temporary = tempname(directory; cleanup=false)
    serialize(temporary, entry)
    mv(temporary, entry_file(directory, entry); force=true)
    return entry
end

"""
    check_final_processor()

Raise an error where the run in use is a final run whose round trips come from a processor
other than this one, which would mix two processors' round trips in it.
"""
function check_final_processor()
    paper_run.fidelity == :final || return
    recorded = paper_run.record["processor"]
    recorded == processor() && return
    error("the final run of commit ", paper_run.record["git_commit"], " takes its round ",
        "trips from the processor ", recorded, " and found one missing; route it on that ",
        "processor, not on ", processor(), ", or move this commit's final runs out of ",
        runs_directory, " to start one here")
end

"""
    result_directory(compute, arguments)

Case-store directory of `compute(arguments...)` for the run in use, as
[`stored_results`](@ref) keeps it: by the name of `compute`, its arguments and the weather,
and apart in a smoke run, which routes coarsely ([`corridor_scale`](@ref)).
"""
function result_directory(compute, arguments)
    smoke = paper_run.fidelity == :smoke ? (:smoke,) : ()
    return joinpath(cases_directory,
        content_hash((nameof(compute), arguments, weather_name, smoke...)))
end

"""
    stored_results(compute, cases, reading)

`compute(arguments...)` for the `arguments` of each of `cases`, taken from the case store
where it keeps one for the run in use ([`own_entry`](@ref)), else computed on the threads of
this process and stored there under the name of `compute`, its arguments and the weather,
for the code `compute` reaches and the values in `reading.assumptions` of the inputs it
read, which the step in progress then reads.
"""
function stored_results(compute, cases, reading)
    model = stored_model(paper_run.definitions, [nameof(compute)])
    directories = [result_directory(compute, arguments) for arguments in cases]
    note_stores(paper_run, directories, model)
    entries = Any[own_entry(directory, reading, model) for directory in directories]
    computed = findall(ismissing, entries)
    Threads.@threads :greedy for k in computed
        entries[k] = stored_trip(() -> compute(cases[k]...), directories[k], reading;
            model)
    end
    foreach(entry -> replay_reads(entry, reading), entries)
    progress("  ", nameof(compute), ": ", length(cases), " results, ",
        length(cases) - length(computed), " stored")
    return [entry.trip for entry in entries]
end

"""
    with_reads(compute, case)

`compute()` and what it read: each input with its value in `case.assumptions` and each data
file with its content hash, as sorted pairs `inputs` and `files`.
"""
function with_reads(compute, case)
    files = Dict{String, String}()
    result, names = with(() -> inputs_read(compute), files_read_scope => files)
    return result, (; inputs=sort([name => case.assumptions[name] for name in names]),
        files=sort(collect(files)))
end

"""
    replay_reads(reads, case)

Read again, in the [`with_reads`](@ref) running, the inputs of `case.assumptions` and the
data files that `reads` lists, as a round trip resting on what made them read them.
"""
function replay_reads(reads, case)
    foreach(((name, _),) -> case.assumptions[name], reads.inputs)
    trip_files = files_read_scope[]
    isnothing(trip_files) ||
        @lock paper_run.tally.lock merge!(trip_files, Dict(reads.files))
end

"""
    entry_file(directory, entry)

File of the case store `directory` holding `entry`, named by its code and a hash of the
inputs and data files it read, its commit, dirty flag and processor.
"""
entry_file(directory, entry) = joinpath(directory, string(entry.model, "-",
    content_hash((entry.inputs, entry.files, entry.commit, entry.dirty, entry.processor)),
    ".bin"))

"""
    written_by(directory, model)

The files in `directory` that round-trip code `model` wrote and names itself by, as it does
the entries of a case store ([`entry_file`](@ref)) and batch files ([`write_batch`](@ref)):
the only ones code of that model can read.
"""
written_by(directory, model) = filter(readdir(directory; join=true)) do file
    startswith(basename(file), model * "-") && endswith(file, ".bin")
end

"model name of the processor this process runs on"
processor() = strip(Sys.cpu_info()[1].model)

"""
    tally_case!(case, directory, entry)

Count in the tally of the step in progress the stored round-trip `entry` it uses for `case`
from the case store `directory`, and list what made it.
"""
function tally_case!(case, directory, entry)
    tally = paper_run.tally
    made = (case=case_labels(case), store=basename(directory), entry.commit, entry.dirty,
        trip_model=entry.model, entry.processor)
    @lock tally.lock begin
        tally.trips += !isnothing(entry.trip)
        tally.older += entry.model != paper_run.trip_model
        tally.sliced += in_slice(case, paper_run.only)
        push!(tally.made, made)
        union!(tally.inputs, first.(entry.inputs))
    end
end

"""
    case_labels(case)

Each label of `case` with its value, as `label=value` separated by spaces: the fields of its
[`trip_case`](@ref) but the design, assumptions, corridor scale and corridors, and the store
of the case it sails the tracks of, where it does ([`resailing`](@ref)).
"""
case_labels(case) = join([string(label, "=", value) for (label, value) in pairs(case)
                          if label ∉ (:design, :assumptions, :scale, :corridors, :source)],
    " ")

"""
    commit_label(commit, dirty)

`commit`, with `-dirty` appended where `dirty`, the tree differing from it.
"""
commit_label(commit, dirty) = dirty ? commit * "-dirty" : commit

"""
    counts(values)

Each distinct one of `values` with how often it occurs.
"""
function counts(values)
    tally = Dict{String, Int}()
    for value in values
        tally[value] = get(tally, value, 0) + 1
    end
    return tally
end

"""
    csv_field(text)

`text` as a quoted CSV field.
"""
csv_field(text) = string('"', replace(text, '"' => "\"\""), '"')

"""
    write_cases(run, name, made)

Write to cases/`name`.csv in the directory of `run` a line for each round trip of `made`
([`StepTally`](@ref)) and return its path in the run.
"""
function write_cases(run, name, made)
    path = joinpath("cases", "$name.csv")
    mkpath(joinpath(run.directory, "cases"))
    open(joinpath(run.directory, path), "w") do io
        println(io, "case,store,commit,dirty,trip_model,processor")
        for row in sort(made; by=values)
            println(io, join(csv_field.(string.(values(row))), ","))
        end
    end
    return path
end

"""
    note_stores(run, directories, model=run.trip_model)

Add to cases/stores.csv in the directory of `run` the case stores `directories` its round
trips, or other entries of code `model`, are about to come from, so that a copy of the run
taken before the step ends ([`run_entries`](@ref)) holds the entries stored so far.
"""
function note_stores(run, directories, model=run.trip_model)
    isnothing(run.directory) && return
    path = joinpath(mkpath(joinpath(run.directory, "cases")), "stores.csv")
    @lock run.tally.lock open(path, "a") do io
        position(io) == 0 && println(io, "store,trip_model")
        for directory in unique(directories)
            println(io, csv_field(basename(directory)), ",", csv_field(model))
        end
    end
end

"""
    note_tables(run, paths)

Add the pattern tables' files at `paths` to those listed in cases/pattern_tables.txt in
the directory of `run` ([`run_tables`](@ref)).
"""
function note_tables(run, paths)
    isempty(paths) && return
    path = joinpath(mkpath(joinpath(run.directory, "cases")), "pattern_tables.txt")
    names = sort(union(run_tables(run.directory), basename.(paths)))
    write(path * ".tmp", join(names .* "\n"))
    mv(path * ".tmp", path; force=true)
end

"""
    run_tables(directory)

File names in output/pattern_tables/ of the pattern tables the run in `directory` used
([`note_tables`](@ref)).
"""
function run_tables(directory)
    path = joinpath(directory, "cases", "pattern_tables.txt")
    return isfile(path) ? readlines(path) : String[]
end

"""
    run_entries(directory)

Case stores the run in `directory` uses, each with the round-trip code of the entries it
takes, as its case records ([`write_cases`](@ref)) and stores in progress
([`note_stores`](@ref)) list them.
"""
function run_entries(directory)
    records = joinpath(directory, "cases")
    isdir(records) || return Set{Tuple{String, String}}()
    return Set((row["store"], row["trip_model"])
               for file in readdir(records; join=true) if endswith(file, ".csv")
               for row in csv_rows(file))
end

"""
    csv_rows(path)

Rows of the CSV file at `path` whose fields [`csv_field`](@ref) wrote, each a dictionary
from the names of its header to its fields.
"""
function csv_rows(path)
    header, lines... = readlines(path)
    return [Dict(zip(split(header, ','), quoted_fields(line))) for line in lines]
end

"""
    quoted_fields(line)

The fields of a CSV line whose fields [`csv_field`](@ref) wrote.
"""
quoted_fields(line) = [replace(field.captures[1], "\"\"" => "\"")
                       for field in eachmatch(r"\"((?:[^\"]|\"\")*)\"", line)]

"""
    step_reasons(entry, code)

Why the step of run-record `entry` is out of date against the code `code` it would run now
([`step_code`](@ref)): each a line naming the code, inputs or data files that changed since
it ran, or the round trips it kept from older code; none where it is current.
"""
function step_reasons(entry, code)
    haskey(entry, "code") || return ["made before runs recorded their code"]
    reasons = String[]
    changed = sort([name for name in union(keys(code), keys(entry["code"]))
                    if get(code, name, "") != get(entry["code"], name, "")])
    "model" in changed &&
        push!(reasons, "the model changed: src/, data/, setup.jl or the packages")
    others = setdiff(changed, ["model"])
    isempty(others) || push!(reasons, "its code changed: " * join(others, ", "))
    inputs = changed_inputs(entry, assumptions)
    isempty(inputs) || push!(reasons, "inputs changed: " * join(inputs, ", "))
    for (file, read) in sort(collect(entry["reads"]); by=first)
        now_read = try
            resolved_data_file(file)
        catch
            nothing
        end
        if isnothing(now_read)
            push!(reasons, "no run has $file, which it reads")
        elseif file_hash(now_read) != read["hash"]
            push!(reasons, "$file changed: run $(basename(dirname(now_read))) has another")
        end
    end
    older = get(entry, "older_cases", 0)
    older > 0 && push!(reasons, "$older round trips kept from older code")
    return reasons
end

"""
    changed_inputs(entry, inputs)

Names of the inputs the step of run-record `entry` read at another base value than
assumptions `inputs` give, or that are not among them.
"""
changed_inputs(entry, inputs) = sort([name for (name, value) in entry["inputs"]
                                      if !haskey(inputs.entries, Symbol(name)) ||
                                         inputs[Symbol(name)] != value])

"""
    moved_ranges(entry)

Names of the inputs the step of run-record `entry` read whose range the assumptions now
give differs from the one at the commit it ran on.
"""
function moved_ranges(entry)
    then = YAML.load(git_output("show", entry["git_commit"] * ":data/assumptions.yaml"))
    return sort([name for name in keys(entry["inputs"])
                 if haskey(then, name) && range_moved(then[name], Symbol(name))])
end

"whether input `name` now has another range than `written` in data/assumptions.yaml gave"
function range_moved(written, name)
    haskey(assumptions, name) || return false
    now, value = assumptions.entries[name], written["value"]
    return (get(written, "low", value), get(written, "high", value)) != (now.low, now.high)
end

"""
    data_step(name, step)

The entry of step `step` in the record of the run whose data file `name` is read.
"""
data_step(name, step) = step_entry(
    TOML.parsefile(joinpath(dirname(resolved_data_file(name)), "run.toml")), step)

"""
    step_location(name)

Directory of the run and run-record entry of the data the paper reads from step `name`: of
the run paper/study_runs.toml names for a method study, else [`latest_step`](@ref).
"""
function step_location(name)
    studies = TOML.parsefile(study_runs_path)
    haskey(studies, string(name)) || return latest_step(name)
    directory = joinpath(runs_directory, studies[string(name)]["run"])
    path = joinpath(directory, "run.toml")
    entry = isfile(path) ? step_entry(TOML.parsefile(path), name) : nothing
    return isnothing(entry) ? nothing : (directory, entry)
end

"""
    spread_staleness!(reasons, found, makers)

Add to `reasons` of each step that reads a data file whose maker in `makers` is out of date
a reason naming it, until no step changes.
"""
function spread_staleness!(reasons, found, makers)
    spreading = true
    while spreading
        spreading = false
        for (name, location) in found
            (isnothing(location) || !isempty(reasons[name])) && continue
            for file in keys(get(last(location), "reads", Dict()))
                maker = get(makers, file, name)
                (maker == name || isempty(reasons[maker])) && continue
                push!(reasons[name], "reads $file of $maker, which is out of date")
                spreading = true
            end
        end
    end
end

"""
    print_status(name, location, reasons, current_trips)

Print the line of step `name` of [`paper_status`](@ref): its run, commit and time, and its
`reasons` with whether its round trips recompute under the round-trip code `current_trips`.
"""
function print_status(name, location, reasons, current_trips)
    if isnothing(location)
        println(rpad(name, 22), "out of date: ", only(reasons))
        return
    end
    directory, entry = location
    hours = round(entry["seconds"] / 3600; digits=1)
    println(rpad(name, 22), isempty(reasons) ? "current" : "out of date", ", run ",
        basename(directory), " at ", first(entry["git_commit"], 7),
        get(entry, "git_dirty", false) ? " (dirty)" : "", ", ", hours, " h")
    foreach(reason -> println(" "^24, reason), reasons)
    isempty(reasons) || !haskey(entry, "trip_model") ||
        println(" "^24, entry["trip_model"] == current_trips ?
                        "its round trips are stored but for those reading what changed" :
                        "its $(entry["cases"]) round trips recompute")
end

"""
    part_commits(locations)

The commits that made the steps at `locations`, each a run directory and run-record entry,
and their round trips, with `-dirty` appended where the tree differed from the commit.
"""
function part_commits(locations)
    commits = Set{String}()
    for (_, entry) in locations
        push!(commits, commit_label(entry["git_commit"], get(entry, "git_dirty", false)))
        union!(commits, keys(get(entry, "case_commits", Dict())))
    end
    return sort(collect(commits))
end

"""
    print_commits(commits)

Print whether `commits` ([`part_commits`](@ref)) are one clean commit, or which they are.
"""
function print_commits(commits)
    if isempty(commits)
        println("no step has data at this fidelity")
    elseif length(commits) == 1 && !endswith(only(commits), "-dirty")
        println("every part comes from clean commit ", only(commits))
    else
        println("not one clean commit: parts come from ", join(commits, ", "))
    end
end
