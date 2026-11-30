# SPDX-FileCopyrightText: 2026 Bart van de Lint
# SPDX-License-Identifier: AGPL-3.0-or-later

# Paper runs on a Slurm cluster, with the settings of cluster.toml; bin/cluster calls it.
# A submitted run is one job running `paper`, which hands each batch of round trips to jobs
# of its own. A run job ended by its wall time leaves a successor that resumes it. The jobs
# call this script as `run` and `shard`.
using Printf

command = isempty(ARGS) ? "help" : popfirst!(ARGS)
if command in ("shard", "estimate")
    include(joinpath(@__DIR__, "trips.jl"))
    include(joinpath(@__DIR__, "run_estimate.jl"))
elseif command == "run"
    include(joinpath(@__DIR__, "paper.jl"))
else
    root = joinpath(@__DIR__, "..")
    include(joinpath(@__DIR__, "paper_runs.jl"))
end

"""
    submit_run(fidelity, steps)

Submit the job running `paper(steps...; fidelity, resume=true)` with jobs computing its
round trips, unless a job of a paper run is queued or running already.
"""
function submit_run(fidelity, steps)
    names = join(job_names, ",")
    queued = read(`squeue --me --noheader --name=$names --format=%i`, String)
    isempty(strip(queued)) || error("jobs of a paper run are queued or running already: ",
        join(split(queued), ", "))
    id = submit_run_job(fidelity, steps)
    println("submitted job ", id, "; its log is ", run_log(id))
end

"""
    submit_run_job(fidelity, steps; after=nothing)

Submit a job running `paper(steps...; fidelity, resume=true)`, starting once the job `after`
has ended where one is given; return its id.
"""
function submit_run_job(fidelity, steps; after=nothing)
    settings = cluster_settings()
    cores, memory_per_core = settings["run_cores"], settings["run_memory_per_core"]
    job = job_command(cores, "run", fidelity, steps...)
    command = slurm_command(settings, cores, memory_per_core, job_names.run, run_log("%j"),
        job; after)
    return strip(read(command, String))
end

"log file of the run job `id`"
run_log(id) = joinpath(mkpath(joinpath(root, "output", "slurm")), "run-$id.log")

"""
    run_job(fidelity, steps)

Run `paper(steps...; fidelity, resume=true)` in this Slurm job, handing round trips to jobs
of its own where the `jobs` of cluster.toml are more than one, with a successor job queued
that resumes the run should this job be ended at its wall time, and cancelled once the run
finishes or fails. Stops before that once more run jobs in a row than the `retries` of
cluster.toml found the run with nothing new done.
"""
function run_job(fidelity, steps)
    settings = cluster_settings()
    stalled = stalled_run_jobs(Symbol(fidelity))
    stalled > settings["retries"] && error(stalled, " run jobs in a row found the ",
        fidelity, " run with no step done and no departure stored since the one before")
    successor = submit_run_job(fidelity, steps; after=ENV["SLURM_JOB_ID"])
    global case_jobs = settings["jobs"] > 1 ? SlurmJobs(settings) : nothing
    try
        paper(Symbol.(steps)...; fidelity=Symbol(fidelity), resume=true)
    finally
        success(`scancel $successor`) || println("could not cancel job ", successor)
    end
end

"""
    print_jobs_status()

Print the paper-run jobs queued or running, and for the latest run at each fidelity the
steps it has done and how many departures of each of its batches are stored.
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

Print for each batch file in `directory` ([`write_batch`](@ref)) how many of its
departures its run no longer has to route ([`stored_count`](@ref)), and that it is not read
where round-trip code other than `model` wrote it.
"""
function print_batches(directory, model)
    isdir(directory) || return
    readable = written_by(directory, model)
    for file in filter(endswith(".bin"), readdir(directory; join=true))
        started = floor(unix2datetime(mtime(file)), Second)
        if file in readable
            @printf("  batch of %s UTC: %d of %d departures stored\n", started,
                stored_count(file), departure_count(deserialize(file)))
        else
            println("  batch of ", started, " UTC: of other round-trip code, not read")
        end
    end
end

"""
    compute_shard(path, shard, shards)

Route into the case store the missing departures of shard `shard` of `shards` of the
batch file `path`, as the run that wrote it would.
"""
function compute_shard(path, shard, shards)
    model = checkout_trip_model()
    path in written_by(dirname(path), model) || error("batch ", path,
        " was written by other round-trip code than this checkout's ", model)
    global paper_run = batch_run(deserialize(path))
    shard_trips(path, shard, shards)
end

if command == "submit"
    submit_run(ARGS[1], ARGS[2:end])
elseif command == "status"
    print_jobs_status()
elseif command == "run"
    run_job(ARGS[1], ARGS[2:end])
elseif command == "shard"
    compute_shard(ARGS[1], parse(Int, ARGS[2]), parse(Int, ARGS[3]))
elseif command == "estimate"
    print_estimate(; box_cores=isempty(ARGS) ? 20 : parse(Int, only(ARGS)))
else
    println("usage: bin/cluster submit draft|final [step ...] | bin/cluster status | ",
        "bin/cluster estimate [box cores]")
end
