# SPDX-FileCopyrightText: 2026 Bart van de Lint
# SPDX-License-Identifier: AGPL-3.0-or-later

# Hands the departures of a run's round trips to Slurm jobs that route them into the case
# store and combine each round trip whose departures are all in. The run waits for the
# store, launches a job again that ended with departures missing, takes over the jobs a
# stopped run left running, and stops naming the departures still missing once jobs store
# nothing more. Included by paper_runs.jl; cluster.jl starts
# the jobs.

"""
    SlurmJobs

Round trips computed by Slurm jobs, with the settings of cluster.toml ([`cluster_settings`]
(@ref)).
"""
struct SlurmJobs
    "settings read from cluster.toml"
    settings::Dict{String, Any}
end

"""
    LocalJobs

Round trips computed as Slurm jobs would, with the settings of cluster.toml, by tasks of
the run's own process: where `bin/local_slurm` stands in for Slurm, so that each job
neither starts Julia nor compiles the routing again.
"""
struct LocalJobs
    "settings read from cluster.toml"
    settings::Dict{String, Any}
end

"""
    case_jobs_of(settings)

Where a run job with the cluster.toml `settings` hands its round trips: nothing where its
`jobs` are one, the tasks of [`LocalJobs`](@ref) where the environment variable
`LOCAL_SLURM` names `bin/local_slurm`'s jobs, else [`SlurmJobs`](@ref).
"""
case_jobs_of(settings) = settings["jobs"] == 1 ? nothing :
                         haskey(ENV, "LOCAL_SLURM") ? LocalJobs(settings) :
                         SlurmJobs(settings)

"where the run in use hands the departures of its missing round trips, or nothing"
case_jobs = nothing

"Slurm job names of a paper run's own job and of the jobs computing its round trips"
job_names = (run="windship-run", cases="windship-cases")

cores(jobs::Union{SlurmJobs, LocalJobs}) = jobs.settings["cores"]
job_count(jobs::Union{SlurmJobs, LocalJobs}) = jobs.settings["jobs"]
retries(jobs::Union{SlurmJobs, LocalJobs}) = jobs.settings["retries"]
poll_seconds(::SlurmJobs) = 60.0
poll_seconds(::LocalJobs) = 1.0

"""
    cluster_settings(fidelity=:final)

The Slurm settings of a paper run at `fidelity` on a cluster, from scripts/cluster.toml:
those of its `innovation` table in place of the others where the environment variable
`CLUSTER_ACCOUNT` is `innovation`, and then those of its `smoke` table for a smoke run.
"""
function cluster_settings(fidelity=:final)
    settings = TOML.parsefile(joinpath(@__DIR__, "cluster.toml"))
    smoke, innovation = pop!(settings, "smoke"), pop!(settings, "innovation")
    get(ENV, "CLUSTER_ACCOUNT", "") == "innovation" && merge!(settings, innovation)
    return fidelity == :smoke ? merge(settings, smoke) : settings
end

"""
    handed_out(jobs, count)

Whether `count` departures go to `jobs`: there are jobs, and departures to route.
"""
handed_out(jobs, count) = !isnothing(jobs) && count > 0

"""
    shard_count(jobs, count)

Shards `count` departures are split into: one per `cores(jobs)` of them, at most one per
job of `job_count(jobs)` besides the run's own.
"""
shard_count(jobs, count) = clamp(cld(count, cores(jobs)), 1, job_count(jobs) - 1)

"""
    write_batch(cases, directories, departures)

Write the `cases` with their case-store `directories` over `departures`, and what a job
needs of the run in use to store their departures as it would, to a batch file in the run's
[`jobs_directory`](@ref) named by its round-trip code and a hash of the rest, unless a
stopped run wrote the same batch already; return its path.
"""
function write_batch(cases, directories, departures)
    run = paper_run
    record = filter(((key, _),) -> key in ("git_commit", "git_dirty", "processor"),
        run.record)
    inputs = [sort!([name => entry.value for (name, entry) in case.assumptions.entries];
                  by=first) for case in cases]
    path = joinpath(mkpath(jobs_directory(run.directory)), string(run.trip_model, "-",
        content_hash((directories, inputs, run.only, sort(collect(record); by=first))),
        ".bin"))
    isfile(path) && return path
    serialize(path, (; run.directory, run.fidelity, record, run.only, run.trip_model, cases,
        directories, departures))
    return path
end

"""
    jobs_directory(run_directory)

Directory of the batches and job logs of the run in `run_directory`, beside the runs.
"""
jobs_directory(run_directory) =
    joinpath(dirname(runs_directory), "jobs", basename(run_directory))

"""
    batch_run(batch)

The run a job routes the departures of `batch` ([`write_batch`](@ref)) in: the run that
wrote it, without its definitions.
"""
batch_run(batch) = PaperRun(batch.directory, batch.fidelity, batch.record, batch.only,
    Dict{Symbol, Vector{Any}}(), batch.trip_model, StepTally())

"""
    stored_count(path)

Number of the departures of the batch file `path` ([`write_batch`](@ref)) that the run
which wrote it no longer has to route.
"""
function stored_count(path)
    batch = deserialize(path)
    global paper_run = batch_run(batch)
    return departure_count(batch) - length(shard_missing(batch, 1, 1))
end

"number of departures of the round trips of `batch`, those of each case in turn"
departure_count(batch) = length(batch.cases) * length(batch.departures)

"index in `batch` of the case and of the departure of its `k`-th departure"
departure_case(batch, k) = divrem(k - 1, length(batch.departures)) .+ 1

"""
    shard_departures(batch, shard, shards)

The departures of `batch` in shard `shard` of `shards`: one run of them in turn, so that a
shard holds the departures of few cases.
"""
shard_departures(batch, shard, shards) =
    (div((shard - 1) * departure_count(batch), shards) + 1):div(
        shard * departure_count(batch), shards)

"""
    shard_missing(batch, shard, shards)

Those departures of `batch` in shard `shard` of `shards` that the run in use still has to
route: of a case whose round trip it does not find in the case store, with no entry of its
own there.
"""
shard_missing(batch, shard, shards) = filter(shard_departures(batch, shard, shards)) do k
    case, departure = departure_case(batch, k)
    directory = batch.directories[case]
    return ismissing(stored_entry(directory, batch.cases[case])) &&
           ismissing(own_entry(departure_directory(directory,
               batch.departures[departure]), batch.cases[case]))
end

"labels of the case of the `k`-th departure of `batch`, and the departure [h]"
function departure_labels(batch, k)
    case, departure = departure_case(batch, k)
    return string(case_labels(batch.cases[case]), " departure=",
        batch.departures[departure])
end

"""
    shard_trips(path, shard, shards)

Route into the case store, in the run in use, the missing departures of shard `shard` of
`shards` of the batch file `path`, those of each case on one routing, then combine and
store the round trip of each case of the shard whose departures are all stored.
"""
function shard_trips(path, shard, shards)
    batch = deserialize(path)
    todo = shard_missing(batch, shard, shards)
    progress(length(todo), " departures to route")
    by_case = Dict{Int, Vector{Float64}}()
    for k in todo
        case, departure = departure_case(batch, k)
        push!(get!(by_case, case, Float64[]), batch.departures[departure])
    end
    Threads.@threads :greedy for (case, picked) in collect(by_case)
        departure_entries(batch.cases[case], picked,
            departure_directory.(batch.directories[case], picked))
    end
    cases = unique(first(departure_case(batch, k))
                   for k in shard_departures(batch, shard, shards))
    complete = filter(case -> combinable(batch, case), cases)
    compute_trips(batch.cases[complete], batch.directories[complete], batch.departures)
end

"""
    combinable(batch, case)

Whether the case store lacks the round trip of the `case`-th case of `batch` and holds
every one of its departures, for the run in use.
"""
function combinable(batch, case)
    directory = batch.directories[case]
    return ismissing(stored_entry(directory, batch.cases[case])) &&
           all(!ismissing(own_entry(departure_directory(directory, departure),
               batch.cases[case])) for departure in batch.departures)
end

"""
    job_trips(jobs, cases, directories, departures)

Store the round trips of `cases` in `directories` over `departures` that the case store
lacks, routed and combined by `jobs` ([`shard_trips`](@ref)): one shard of the departures
per job, a run of them in turn each, a job that a stopped run left on a shard waited for
rather than launched again. A job that ends with departures of its shard missing is
launched again until `retries(jobs)` launches in a row stored none; then this throws an
error naming the departures still missing and how each job of their shards ended.
"""
function job_trips(jobs, cases, directories, departures)
    batch = write_batch(cases, directories, departures)
    handed = (; cases, directories, departures)
    shards = shard_count(jobs, departure_count(handed))
    todo = [shard_missing(handed, shard, shards) for shard in 1:shards]
    handles = Any[isempty(todo[shard]) ? nothing : take_over(jobs, batch, shard, shards)
                  for shard in 1:shards]
    fruitless = zeros(Int, shards)
    ended = [String[] for _ in 1:shards]
    progress("  ", sum(length, todo), " of ", departure_count(handed),
        " departures handed to ", count(!isnothing, handles), " jobs")
    lacking = Int[]
    while any(!isnothing, handles)
        sleep(poll_seconds(jobs))
        alive = running(jobs, filter(!isnothing, handles))
        for shard in 1:shards
            handle = handles[shard]
            (isnothing(handle) || handle in alive) && continue
            missed = shard_missing(handed, shard, shards)
            fruitless[shard] =
                length(missed) < length(todo[shard]) ? 0 : fruitless[shard] + 1
            todo[shard] = missed
            isempty(missed) || push!(ended[shard], how_ended(jobs, handle))
            progress("  job of shard ", shard, " ended, ", length(missed), " of its ",
                "departures missing", isempty(missed) ? "" : ": $(last(ended[shard]))")
            handles[shard] = isempty(missed) || fruitless[shard] > retries(jobs) ? nothing :
                             launch(jobs, batch, shard, shards)
            isnothing(handles[shard]) && append!(lacking, missed)
        end
    end
    isempty(lacking) || error("no entry in the case store for ", length(lacking),
        " departures of batch ", batch, ". Jobs that ended with departures missing:\n",
        join(("shard $shard: " * join(ended[shard], ", ") for shard in 1:shards
              if !isempty(todo[shard])), "\n"), "\nDepartures missing:\n",
        join(departure_labels.(Ref(handed), sort(lacking)), "\n"))
end

"""
    take_over(jobs, batch, shard, shards)

Handle of the job a stopped run left on shard `shard` of the batch file `batch`
([`left_running`](@ref)), else of one launched on it.
"""
function take_over(jobs, batch, shard, shards)
    handle = left_running(jobs, batch, shard)
    return isnothing(handle) ? launch(jobs, batch, shard, shards) : handle
end

"""
    job_command(cores, arguments...)

Command running cluster.jl with `arguments` on this Julia and the scripts environment with
`cores` threads.
"""
job_command(cores, arguments...) = `$(Base.julia_cmd()) --project=$(@__DIR__) -t $cores
    $(joinpath(@__DIR__, "cluster.jl")) $arguments`

"""
    launch(jobs, batch, shard, shards)

Submit a job routing the missing departures of shard `shard` of `shards` of the batch file
`batch`, its id written to its [`job_file`](@ref); return the id.
"""
function launch(jobs::SlurmJobs, batch, shard, shards)
    log = string(batch, "-", shard, "-%j.log")
    command = slurm_command(jobs.settings, :cases, log,
        job_command(cores(jobs), "shard", batch, shard, shards))
    id = strip(read(command, String))
    write(job_file(batch, shard), id)
    return id
end

"""
    launch(jobs::LocalJobs, batch, shard, shards)

Start a task routing the missing departures of shard `shard` of `shards` of the batch file
`batch` in the run in use; return it.
"""
launch(::LocalJobs, batch, shard, shards) =
    Threads.@spawn shard_trips(batch, shard, shards)

"file holding the id of the last job launched on shard `shard` of the batch file `batch`"
job_file(batch, shard) = string(batch, "-", shard, ".job")

"""
    left_running(jobs, batch, shard)

Id of the job last launched on shard `shard` of the batch file `batch` while it is queued or
running, else nothing.
"""
function left_running(jobs::SlurmJobs, batch, shard)
    isfile(job_file(batch, shard)) || return nothing
    id = read(job_file(batch, shard), String)
    return isempty(running(jobs, [id])) ? nothing : id
end

"no task of a stopped run outlives its process"
left_running(::LocalJobs, batch, shard) = nothing

"""
    running(jobs, handles)

Those of the job ids `handles` whose job is queued or running, every one while the queue
cannot be read.
"""
function running(::SlurmJobs, handles)
    queue = IOBuffer()
    success(pipeline(`squeue --me --noheader --format=%i`; stdout=queue)) &&
        return filter(in(split(String(take!(queue)))), handles)
    println("  squeue failed at ", floor(now(), Second), "; waiting for every job")
    return handles
end

"""
    running(jobs::LocalJobs, tasks)

Those of `tasks` not yet done; throws the error of one that failed.
"""
function running(::LocalJobs, tasks)
    foreach(wait, filter(istaskfailed, tasks))
    return filter(!istaskdone, tasks)
end

"""
    how_ended(jobs, id)

The Slurm job `id` with the state `sacct` gives it once ended, such as `OUT_OF_MEMORY` or
`TIMEOUT`.
"""
function how_ended(::SlurmJobs, id)
    state = IOBuffer()
    known = success(pipeline(`sacct --jobs=$id --allocations --noheader --parsable2
        --format=State`; stdout=state))
    return string("job ", id, " ", known ? strip(String(take!(state))) : "(state unknown)")
end

"a task of this process, which ends with departures missing only where it stops early"
how_ended(::LocalJobs, task) = "a task ended"

"""
    stalled_run_jobs(fidelity)

Run jobs in a row, the one calling this included, that found the run they resume at
`fidelity` ([`resumable_runs`](@ref)) with no more results kept ([`kept_results`](@ref))
than the run job before it did; 0 without one.
"""
function stalled_run_jobs(fidelity)
    runs = resumable_runs(fidelity)
    isempty(runs) && return 0
    directory, record = first(runs)
    progress = kept_results(directory, record)
    path = stall_file(directory)
    mkpath(dirname(path))
    before = isfile(path) ? TOML.parsefile(path) : Dict("progress" => -1, "stalled" => 0)
    stalled = progress > before["progress"] ? 0 : before["stalled"] + 1
    open(io -> TOML.print(io, Dict("progress" => progress, "stalled" => stalled)), path, "w")
    return stalled
end

"file counting the run jobs in a row that found the run in `run_directory` unmoved"
stall_file(run_directory) = joinpath(jobs_directory(run_directory), "run_jobs.toml")

"""
    forget_stall(fidelity)

Count the [`stalled_run_jobs`](@ref) of the run resumed at `fidelity` from zero again.
"""
forget_stall(fidelity) = foreach(
    ((directory, _),) -> rm(stall_file(directory); force=true), resumable_runs(fidelity))

"""
    kept_results(directory, record)

Number of results the run in `directory` with record `record` keeps: its steps done, the
entries of this checkout's round-trip code in the case stores it lists ([`run_entries`]
(@ref)), departures and combined round trips alike, and the bytes of the kite flight
patterns stored ([`pattern_bytes`](@ref)).
"""
function kept_results(directory, record)
    model = checkout_trip_model()
    entries = sum(store_entries(joinpath(cases_directory, store), model)
                  for (store, _) in run_entries(directory); init=0)
    return length(record["steps"]) + entries +
           pattern_bytes(joinpath(root, "output", "pattern_tables"))
end

"""
    pattern_bytes(directory)

Bytes of the kite flight-pattern tables in `directory` and of the columns kept of those
being computed, which a table holds once whole.
"""
function pattern_bytes(directory)
    isdir(directory) || return 0
    return sum(walkdir(directory); init=0) do (folder, _, files)
        sum(file -> filesize(joinpath(folder, file)), filter(endswith(".bin"), files);
            init=0)
    end
end

"""
    store_entries(directory, model)

Number of entries round-trip code `model` wrote to the case store `directory`, its round
trips and their departures.
"""
function store_entries(directory, model)
    isdir(directory) || return 0
    departures = joinpath(directory, "departures")
    stored = isdir(departures) ? readdir(departures; join=true) : String[]
    return length(written_by(directory, model)) +
           sum(departure -> length(written_by(departure, model)), stored; init=0)
end

"""
    slurm_command(settings, job, log, command; after=nothing)

The `sbatch` call submitting `command` as one task of the `job` of [`job_names`](@ref), on
the cores, memory per core (Slurm's `--mem-per-cpu`) and wall time `settings` give that job
(those starting `run_` for the run's own), with their account and partition, writing to
`log`, which prints its job id; with `after` a job id, the task starts once that job has
ended.
"""
function slurm_command(settings, job, log, command; after=nothing)
    for setting in ("account", "partition")
        isempty(settings[setting]) && error("set the $setting in scripts/cluster.toml")
    end
    own(setting) = settings[job == :run ? "run_$setting" : setting]
    dependency = isnothing(after) ? `` : `--dependency=afterany:$after`
    return `sbatch --parsable --job-name=$(job_names[job]) --account=$(settings["account"])
        --partition=$(settings["partition"]) --time=$(own("wall_time")) $dependency
        --ntasks=1 --cpus-per-task=$(own("cores")) --mem-per-cpu=$(own("memory_per_core"))
        --output=$log --wrap=$(Base.shell_escape(command.exec...))`
end
