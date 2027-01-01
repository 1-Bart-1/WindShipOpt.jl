# SPDX-FileCopyrightText: 2026 Bart van de Lint
# SPDX-License-Identifier: AGPL-3.0-or-later

# Hands the departures of a run's round trips to Slurm jobs that route them into the case
# store and combine each round trip whose departures are all in. Every round trip the run
# waits for, from however many of its tasks, is handed out as its departures, packed into
# jobs as jobs end, and answered once its own departures are stored. The run launches a
# job again that ended with departures missing, takes over the jobs a stopped run left
# running, and stops naming the departures still missing once jobs store nothing more.
# Included by paper_runs.jl; cluster.jl starts the jobs.

"""
    Request

Round trips the run waits for from its jobs.
"""
struct Request
    "what the jobs are handed of them ([`handed_trips`](@ref))"
    handed::NamedTuple
    "its departures not yet in a job, as indices of [`departure_case`](@ref)"
    units::Vector{Int}
    "labels of its departures that jobs gave up on ([`departure_labels`](@ref))"
    lacking::Vector{String}
    "how each launch of the jobs that gave them up ended, by job"
    ended::Vector{String}
    "takes nothing once every job holding its departures has ended, else the error"
    answer::Channel{Any}
end

"""
    BatchJob

A job routing the departures of a batch file ([`write_batch`](@ref)), launched by the run
or left running by a stopped run.
"""
mutable struct BatchJob
    "path of the batch file"
    batch::String
    "what the batch file holds"
    handed::NamedTuple
    "job id, or task of [`LocalJobs`](@ref)"
    handle::Any
    "departures of the batch missing when it was last launched"
    todo::Vector{Int}
    "launches in a row that stored none of them"
    fruitless::Int
    "how each launch that left departures missing ended ([`how_ended`](@ref))"
    ended::Vector{String}
    "requests waiting for its departures"
    requests::Vector{Request}
end

"""
    HandOut

The requests a run waits for and the jobs routing their departures, and whether a task
hands them out.
"""
mutable struct HandOut
    "guards every field"
    lock::ReentrantLock
    "requests not yet answered"
    requests::Vector{Request}
    "jobs routing departures"
    jobs::Vector{BatchJob}
    "whether a task hands out departures"
    running::Bool
end

HandOut() = HandOut(ReentrantLock(), Request[], BatchJob[], false)

"""
    SlurmJobs

Round trips computed by Slurm jobs, with the settings of cluster.toml ([`cluster_settings`]
(@ref)).
"""
struct SlurmJobs
    "settings read from cluster.toml"
    settings::Dict{String, Any}
    "requests waiting for these jobs, and the jobs running"
    handout::HandOut
end

SlurmJobs(settings) = SlurmJobs(settings, HandOut())

"""
    LocalJobs

Round trips computed as Slurm jobs would, with the settings of cluster.toml, by tasks of
the run's own process: where `bin/local_slurm` stands in for Slurm, so that each job
neither starts Julia nor compiles the routing again.
"""
struct LocalJobs
    "settings read from cluster.toml"
    settings::Dict{String, Any}
    "requests waiting for these jobs, and the jobs running"
    handout::HandOut
end

LocalJobs(settings) = LocalJobs(settings, HandOut())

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
    handed_trips(cases, directories, departures, units=1:length(cases) * length(departures))

What a job is handed: the departures `units` ([`departure_case`](@ref)) of the round trips
of `cases` with their case-store `directories` over `departures`, and a hash of each case's
directory and inputs as `trips`, which tells apart cases that share a directory.
"""
function handed_trips(cases, directories, departures,
        units=1:(length(cases) * length(departures)))
    inputs = [sort!([name => entry.value for (name, entry) in case.assumptions.entries];
                  by=first) for case in cases]
    trips = content_hash.(tuple.(directories, inputs))
    return (; cases, directories, departures, units, trips)
end

"""
    write_batch(handed)

Write the departures `handed` ([`handed_trips`](@ref)), and what a job needs of the run in
use to store them as it would, to a batch file in the run's [`jobs_directory`](@ref) named
by its round-trip code and a hash of the rest, unless a stopped run wrote the same batch
already; return its path.
"""
function write_batch(handed)
    run = paper_run
    record = filter(((key, _),) -> key in ("git_commit", "git_dirty", "processor"),
        run.record)
    path = joinpath(mkpath(jobs_directory(run.directory)), string(run.trip_model, "-",
        content_hash((handed.trips, handed.departures, handed.units, run.only,
            sort(collect(record); by=first))), ".bin"))
    isfile(path) || serialize(path, (; run.directory, run.fidelity, record, run.only,
        run.trip_model, handed...))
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
    return length(batch.units) - length(missing_departures(batch))
end

"index in `batch` of the case and of the departure of its `k`-th departure"
departure_case(batch, k) = divrem(k - 1, length(batch.departures)) .+ 1

"round trip, as [`handed_trips`](@ref) names it, and departure [h] of the `k`-th departure
of `batch`"
function departure_key(batch, k)
    case, departure = departure_case(batch, k)
    return batch.trips[case], batch.departures[departure]
end

"""
    missing_departures(batch)

Those departures `units` of `batch` that the run in use still has to route: of a case whose
round trip it does not find in the case store, with no entry of its own there.
"""
missing_departures(batch) = filter(batch.units) do k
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
    batch_trips(path)

Route into the case store, in the run in use, the missing departures of the batch file
`path`, those of each case on one routing, then combine and store the round trip of each
of its cases whose departures are all stored.
"""
function batch_trips(path)
    batch = deserialize(path)
    todo = missing_departures(batch)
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
    cases = unique(first(departure_case(batch, k)) for k in batch.units)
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
lacks, routed and combined by `jobs` ([`batch_trips`](@ref)), waiting only for the jobs
holding their departures; any other task of the run may wait for its own at the same
time. Throws an error naming the departures still missing and how their jobs ended once
`retries(jobs)` launches in a row of a job holding them stored none.
"""
function job_trips(jobs, cases, directories, departures)
    handed = handed_trips(cases, directories, departures)
    request = Request(handed, missing_departures(handed), String[], String[],
        Channel{Any}(1))
    handout = jobs.handout
    @lock handout.lock begin
        push!(handout.requests, request)
        handout.running || Threads.@spawn hand_out!(jobs)
        handout.running = true
    end
    answer = take!(request.answer)
    isnothing(answer) || throw(answer)
end

"""
    hand_out!(jobs)

Every `poll_seconds(jobs)`, while requests wait or jobs run: launch again or give up the
jobs that ended ([`ended_jobs!`](@ref)), answer the requests whose jobs have all ended
([`answered_requests!`](@ref)) and pack the departures waiting into jobs
([`packed_jobs!`](@ref)), starting from the jobs a stopped run left running. Any error
answers every request waiting.
"""
function hand_out!(jobs)
    handout = jobs.handout
    try
        @lock handout.lock append!(handout.jobs, left_jobs(jobs))
        while true
            sleep(poll_seconds(jobs))
            @lock handout.lock begin
                ended_jobs!(jobs)
                answered_requests!(handout)
                packed_jobs!(jobs)
                if isempty(handout.requests) && isempty(handout.jobs)
                    handout.running = false
                    return
                end
            end
        end
    catch failure
        @lock handout.lock begin
            foreach(request -> put!(request.answer, failure), handout.requests)
            empty!(handout.requests)
            empty!(handout.jobs)
            handout.running = false
        end
    end
end

"""
    ended_jobs!(jobs)

Launch again each job of `jobs`' hand-out that ended with departures of its batch missing,
until `retries(jobs)` launches in a row stored none, then give it up, its departures still
missing lacking in each request waiting for it; drop the others.
"""
function ended_jobs!(jobs)
    handout = jobs.handout
    isempty(handout.jobs) && return
    alive = running(jobs, [job.handle for job in handout.jobs])
    for job in filter(job -> !(job.handle in alive), handout.jobs)
        missed = missing_departures(job.handed)
        job.fruitless = length(missed) < length(job.todo) ? 0 : job.fruitless + 1
        job.todo = missed
        if !isempty(missed)
            push!(job.ended, how_ended(jobs, job.handle))
            progress("  ", last(job.ended), " with ", length(missed),
                " departures missing of ", basename(job.batch))
            if job.fruitless <= retries(jobs)
                job.handle = launch(jobs, job.batch)
                continue
            end
            for request in job.requests
                append!(request.lacking, departure_labels.(Ref(job.handed), missed))
                push!(request.ended,
                    string(basename(job.batch), ": ", join(job.ended, ", ")))
            end
        end
        filter!(other -> other !== job, handout.jobs)
    end
end

"""
    answered_requests!(handout)

Answer and drop each request of `handout` whose departures are all in jobs that ended:
with nothing, or the error naming those of its departures still missing and how their jobs
ended.
"""
function answered_requests!(handout)
    for request in handout.requests
        isempty(request.units) || continue
        any(job -> any(other -> other === request, job.requests), handout.jobs) && continue
        put!(request.answer, isempty(request.lacking) ? nothing :
                             ErrorException(string("no entry in the case store for ",
                                 length(request.lacking), " departures. Jobs that ended ",
                                 "with departures missing:\n", join(request.ended, "\n"),
                                 "\nDepartures missing:\n",
                                 join(sort(request.lacking), "\n"))))
    end
    filter!(request -> !isready(request.answer), handout.requests)
end

"""
    attached!(handout)

Put each departure a request of `handout` waits for that a job routes in the care of that
job.
"""
function attached!(handout)
    routing = Dict(departure_key(job.handed, k) => job
                   for job in handout.jobs for k in job.todo)
    for request in handout.requests
        taken = filter(k -> haskey(routing, departure_key(request.handed, k)),
            request.units)
        foreach(k -> union!(routing[departure_key(request.handed, k)].requests, [request]),
            taken)
        setdiff!(request.units, taken)
    end
end

"""
    packed_jobs!(jobs)

Launch each departure a request of `jobs`' hand-out waits for that no job routes, once
([`attached!`](@ref)), in the order asked, as jobs over the same departure times while
fewer than `job_count(jobs) - 1` jobs run: those waiting over the departure times asked
first are spread evenly over the job slots free, at least `cores(jobs)` departures to a
job, so a job's start-up is paid over all it can take.
"""
function packed_jobs!(jobs)
    handout = jobs.handout
    attached!(handout)
    waiting = unique(((request, k),) -> departure_key(request.handed, k),
        [(request, k) for request in handout.requests for k in request.units])
    launched = 0
    while !isempty(waiting) && length(handout.jobs) < job_count(jobs) - 1
        departures = first(first(waiting)).handed.departures
        alike = findall(((request, _),) -> request.handed.departures == departures,
            waiting)
        free = job_count(jobs) - 1 - length(handout.jobs)
        picked = first(alike, max(cores(jobs), cld(length(alike), free)))
        packed = waiting[picked]
        deleteat!(waiting, picked)
        push!(handout.jobs, launched_job(jobs, packed))
        launched += 1
    end
    attached!(handout)
    launched > 0 && progress("  ", launched, " jobs launched, ", length(handout.jobs),
        " running, ", sum(request -> length(request.units), handout.requests; init=0),
        " departures waiting for a job")
end

"""
    launched_job(jobs, packed)

Job of `jobs` launched on a batch file of the departures `packed`, each a request and the
index of one of its departures ([`departure_case`](@ref)), all over the same departure
times.
"""
function launched_job(jobs, packed)
    departures = first(first(packed)).handed.departures
    cases, directories, trips, units = Any[], String[], String[], Int[]
    for (request, k) in packed
        case, departure = departure_case(request.handed, k)
        trip = request.handed.trips[case]
        if !(trip in trips)
            push!(trips, trip)
            push!(directories, request.handed.directories[case])
            push!(cases, request.handed.cases[case])
        end
        push!(units, (findfirst(==(trip), trips) - 1) * length(departures) + departure)
    end
    handed = handed_trips(cases, directories, departures, units)
    batch = write_batch(handed)
    return BatchJob(batch, handed, launch(jobs, batch), units, 0, String[], Request[])
end

"""
    left_jobs(jobs)

Jobs of `jobs` that a stopped run of the run in use left running on a batch file of its
round-trip code ([`left_running`](@ref)), waited for rather than launched again.
"""
function left_jobs(jobs)
    directory = jobs_directory(paper_run.directory)
    isdir(directory) || return BatchJob[]
    batches = written_by(directory, paper_run.trip_model)
    left = BatchJob[]
    for (batch, handle) in zip(batches, left_running(jobs, batches))
        isnothing(handle) && continue
        handed = deserialize(batch)
        push!(left, BatchJob(batch, handed, handle, missing_departures(handed), 0, String[],
            Request[]))
    end
    return left
end

"""
    job_command(cores, arguments...)

Command running cluster.jl with `arguments` on this Julia and the scripts environment with
`cores` threads.
"""
job_command(cores, arguments...) = `$(Base.julia_cmd()) --project=$(@__DIR__) -t $cores
    $(joinpath(@__DIR__, "cluster.jl")) $arguments`

"""
    launch(jobs, batch)

Submit a job routing the missing departures of the batch file `batch`, its id written to
its [`job_file`](@ref); return the id.
"""
function launch(jobs::SlurmJobs, batch)
    log = string(batch, "-%j.log")
    command = slurm_command(jobs.settings, :cases, log,
        job_command(cores(jobs), "batch", batch))
    id = strip(read(command, String))
    write(job_file(batch), id)
    return id
end

"""
    launch(jobs::LocalJobs, batch)

Start a task routing the missing departures of the batch file `batch` in the run in use;
return it.
"""
launch(::LocalJobs, batch) = Threads.@spawn batch_trips(batch)

"file holding the id of the last job launched on the batch file `batch`"
job_file(batch) = string(batch, ".job")

"""
    left_running(jobs, batches)

For each of the batch files `batches`, the id of the job last launched on it while it is
queued or running, else nothing.
"""
function left_running(jobs::SlurmJobs, batches)
    ids = [isfile(job_file(batch)) ? read(job_file(batch), String) : ""
           for batch in batches]
    alive = running(jobs, filter(!isempty, ids))
    return [id in alive ? id : nothing for id in ids]
end

"no task of a stopped run outlives its process"
left_running(::LocalJobs, batches) = fill(nothing, length(batches))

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
