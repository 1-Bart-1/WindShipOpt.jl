# SPDX-FileCopyrightText: 2026 Bart van de Lint
# SPDX-License-Identifier: AGPL-3.0-or-later

# Hands one round trip to a computing job of Slurm's, as a run on a cluster does. Called by
# bin/smoke, whose own run routes in tasks of its process.
include("trips.jl")

"""
    try_computing_job()

Have a computing job route and combine a round trip of the latest smoke run's code, stored
apart from the case store; raise an error where it does not.
"""
function try_computing_job()
    directory, record = first(fidelity_runs(:smoke))
    global paper_run = PaperRun(directory, :smoke, record, nothing,
        Dict{Symbol, Vector{Any}}(), checkout_trip_model(), StepTally())
    case, store = trip_case(ShipDesign(:vlsfo, 140.0)), mktempdir()
    job_trips(SlurmJobs(cluster_settings(:smoke)), [case], [store], sampled_departures())
    ismissing(stored_entry(store, case)) &&
        error("the computing job combined no round trip")
    println("a computing job routed and combined ", case_labels(case))
end

try_computing_job()
