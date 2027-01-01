# SPDX-FileCopyrightText: 2026 Bart van de Lint
# SPDX-License-Identifier: AGPL-3.0-or-later

# Paper runs on a Slurm cluster, with the settings of cluster.toml; bin/cluster calls it.
# A submitted run is one job running `paper`, which hands each batch of round trips to jobs
# of its own. A run job ended by its wall time leaves a successor that resumes it. The jobs
# call this script as `run` and `batch`.

println("Julia started at ", Libc.strftime("%FT%T", time()))
command = isempty(ARGS) ? "help" : popfirst!(ARGS)
if command in ("batch", "estimate")
    include(joinpath(@__DIR__, "trips.jl"))
    include(joinpath(@__DIR__, "run_estimate.jl"))
else
    root = joinpath(@__DIR__, "..")
    include(joinpath(@__DIR__, "paper_runs.jl"))
end
progress("scripts of the ", command, " command loaded")

"""
    submit_run(fidelity, steps)

Submit the job running `paper(steps...; fidelity, resume=true)` with jobs computing its
round trips, unless a job of a paper run is queued or running already, its run jobs counted
anew ([`forget_stall`](@ref)); a smoke run starts from no earlier one
([`clear_smoke_runs`](@ref)).
"""
function submit_run(fidelity, steps)
    names = join(job_names, ",")
    queued = read(`squeue --me --noheader --name=$names --format=%i`, String)
    isempty(strip(queued)) || error("jobs of a paper run are queued or running already: ",
        join(split(queued), ", "))
    fidelity == "smoke" && clear_smoke_runs()
    forget_stall(Symbol(fidelity))
    id = submit_run_job(fidelity, steps)
    println("submitted job ", id, "; its log is ", run_log(id))
end

"""
    submit_run_job(fidelity, steps; after=nothing)

Submit a job running `paper(steps...; fidelity, resume=true)`, starting once the job `after`
has ended where one is given; return its id.
"""
function submit_run_job(fidelity, steps; after=nothing)
    settings = cluster_settings(Symbol(fidelity))
    job = job_command(settings["run_cores"], "run", fidelity, steps...)
    return strip(read(slurm_command(settings, :run, run_log("%j"), job; after), String))
end

"""
    clear_smoke_runs()

Delete every smoke run with its batches and the case stores it used, which no other
fidelity shares, so that the next smoke run routes everything again.
"""
function clear_smoke_runs()
    for (directory, _) in fidelity_runs(:smoke)
        for (store, _) in run_entries(directory)
            rm(joinpath(cases_directory, store); recursive=true, force=true)
        end
        rm(jobs_directory(directory); recursive=true, force=true)
        rm(directory; recursive=true)
    end
end

"log file of the run job `id`"
run_log(id) = joinpath(mkpath(joinpath(root, "output", "slurm")), "run-$id.log")

"""
    run_job(fidelity, steps)

Run `paper(steps...; fidelity, resume=true)` in this Slurm job, handing round trips to jobs
of its own where the `jobs` of cluster.toml are more than one ([`case_jobs_of`](@ref)),
with a successor job queued that resumes the run should this job be ended at its wall
time, and cancelled once the run finishes or fails. Stops before loading the paper's
scripts once more run jobs in a row than the `retries` of cluster.toml found the run with
nothing new kept by the job before.
"""
function run_job(fidelity, steps)
    settings = cluster_settings(Symbol(fidelity))
    stalled = stalled_run_jobs(Symbol(fidelity))
    stalled > settings["retries"] && error(stalled, " run jobs in a row found the ",
        fidelity, " run with nothing new kept by the job before: no step done, no ",
        "departure, round trip or flight-pattern column stored; their logs say how far ",
        "each got")
    progress("the job before kept ", stalled == 0 ? "new results" : "nothing new",
        "; loading the paper's scripts")
    successor = submit_run_job(fidelity, steps; after=ENV["SLURM_JOB_ID"])
    heartbeat(5)
    include(joinpath(@__DIR__, "paper.jl"))
    global case_jobs = case_jobs_of(settings)
    try
        @invokelatest paper(Symbol.(steps)...; fidelity=Symbol(fidelity), resume=true)
    finally
        success(`scancel $successor`) || println("could not cancel job ", successor)
    end
end

"""
    heartbeat(minutes)

Print the time every `minutes` [min] on an interactive thread, with whatever this job
printed since.
"""
heartbeat(minutes) = Threads.@spawn :interactive while true
    sleep(60minutes)
    progress("running")
end

"""
    print_jobs_status()

Print the paper-run jobs queued or running, and for the latest run at each fidelity the
steps it has done and how many departures of its batches are stored.
"""
function print_jobs_status()
    run(`squeue --me --name=$(join(job_names, ","))`)
    model = checkout_trip_model()
    for fidelity in keys(fidelities)
        runs = fidelity_runs(fidelity)
        isempty(runs) && continue
        directory, record = first(runs)
        done = [step["name"] for step in record["steps"]]
        println("\n", fidelity, " run ", basename(directory), ", commit ",
            first(record["git_commit"], 7), is_finished(record) ? ", finished" : "")
        println("  done: ", isempty(done) ? "none" : join(done, ", "))
        println("  still to do: ", join(setdiff(record["requested"], done), ", "))
        print_batches(jobs_directory(directory), model)
    end
end

"""
    print_batches(directory, model)

Print how many departures of the batch files in `directory` ([`write_batch`](@ref)) their
run no longer has to route ([`stored_count`](@ref)), over how many batches, and how many
batches other round-trip code than `model` wrote, which are not read.
"""
function print_batches(directory, model)
    isdir(directory) || return
    batches = filter(endswith(".bin"), readdir(directory; join=true))
    readable = written_by(directory, model)
    stored = sum(stored_count, readable; init=0)
    handed = sum(batch -> length(deserialize(batch).units), readable; init=0)
    println("  ", length(readable), " batches: ", stored, " of ", handed,
        " departures stored")
    other = length(batches) - length(readable)
    other > 0 && println("  ", other, " batches of other round-trip code, not read")
end

"""
    compute_batch(path)

Route into the case store the missing departures of the batch file `path`, as the run that
wrote it would, with its router settings.
"""
function compute_batch(path)
    model = checkout_trip_model()
    path in written_by(dirname(path), model) || error("batch ", path,
        " was written by other round-trip code than this checkout's ", model)
    heartbeat(5)
    global paper_run = batch_run(deserialize(path))
    fidelity_routing(() -> batch_trips(path), paper_run.fidelity)
end

if command == "submit"
    submit_run(ARGS[1], ARGS[2:end])
elseif command == "status"
    print_jobs_status()
elseif command == "run"
    run_job(ARGS[1], ARGS[2:end])
elseif command == "batch"
    compute_batch(only(ARGS))
elseif command == "estimate"
    print_estimate(; box_cores=isempty(ARGS) ? 20 : parse(Int, only(ARGS)))
else
    println("usage: bin/cluster submit draft|final|smoke [step ...] | bin/cluster status",
        " | bin/cluster estimate [box cores]")
end
