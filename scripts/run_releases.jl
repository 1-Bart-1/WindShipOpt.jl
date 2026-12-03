# SPDX-FileCopyrightText: 2026 Bart van de Lint
# SPDX-License-Identifier: AGPL-3.0-or-later

# Keeps paper runs as assets of GitHub releases, so that no run lives only on the machine
# that ran it. Each commit has one release, tagged run-<commit>, with at most one paper run
# per fidelity and every method study's run beside them: an archive of the run's directory
# and the round trips and pattern tables it uses, labelled with the run's name and steps done. A run is copied
# with rsync from a checkout, here or on a cluster, and back. Included by runs.jl, paper.jl
# and cluster.jl after paper_runs.jl; github_releases.jl reaches GitHub, and test/sets.jl
# stands in for it.

"largest archive a release takes [B]"
ASSET_LIMIT = 2^31

"fidelities whose runs are kept; a smoke run only tries out a cluster's path"
kept_fidelities = (:draft, :final)

"lock held by each push of [`keep_run`](@ref), so that a run's pushes never overlap"
push_lock = ReentrantLock()

"tag of the release keeping the runs of `commit`"
release_tag(commit) = "run-$commit"

"whether `studies`, as paper/study_runs.toml, names run `name` as a method study's run"
study_named(name, studies) = any(study -> study["run"] == name, values(studies))

"""
    study_run(name, record, studies)

Whether run `name` of record `record` holds a method study: one `studies` names
([`study_named`](@ref)), or one that recorded a study.
"""
study_run(name, record, studies) =
    study_named(name, studies) ||
    any(endswith("_record"), [get(record, "requested", String[]);
                              [step["name"] for step in record["steps"]]])

"""
    asset_name(name, record, studies)

Name of the asset holding run `name` of record `record`: its own for a method study's run
([`study_run`](@ref)), else the one its fidelity's paper runs share.
"""
asset_name(name, record, studies) =
    (study_run(name, record, studies) ? name : record["fidelity"]) * ".tar.gz"

"label of the asset holding run `name` of record `record`: its name and steps done"
run_label(name, record) = "run $name, $(length(record["steps"])) steps"

"""
    labelled_run(label)

Name and steps done of the run an asset labelled `label` ([`run_label`](@ref)) holds.
"""
function labelled_run(label)
    found = match(r"^run (\S+), (\d+) steps$", label)
    isnothing(found) && error("no run in the asset label \"$label\"")
    return found[1], parse(Int, found[2])
end

"""
    RunAsset

An asset of a release keeping a run.
"""
struct RunAsset
    "tag of its release"
    tag::String
    "file name, [`asset_name`](@ref)"
    name::String
    "label, [`run_label`](@ref)"
    label::String
end

"""
    run_assets(releases)

Every [`RunAsset`](@ref) of the releases of `releases` that keep runs.
"""
function run_assets end

"""
    replace_asset(releases, tag, commit, name, label, path)

Upload the file at `path` as the asset `name` labelled `label` of the release `tag` of
`releases`, made as a prerelease of `commit` where there is none, replacing the asset of
that name only once the new one is uploaded.
"""
function replace_asset end

"""
    download_asset(releases, tag, name, path)

Download the asset `name` of the release `tag` of `releases` to `path`.
"""
function download_asset end

"""
    push_run(releases, name, checkout=root)

Copy run `name` and the round trips and pattern tables it uses from the repository
`checkout`, a path here or `user@host:path` ([`copy_run`](@ref)), and upload them as its asset ([`asset_name`](@ref)) in the release of its
commit, unless that holds another run with at least as many steps done.
"""
function push_run(releases, name, checkout=root)
    mktempdir() do scratch
        copy_run(checkout, name, scratch)
        record = TOML.parsefile(joinpath(scratch, "runs", name, "run.toml"))
        tag = release_tag(record["git_commit"])
        asset = asset_name(name, record, TOML.parsefile(study_runs_path))
        for kept in run_assets(releases)
            (kept.tag, kept.name) == (tag, asset) || continue
            other, steps = labelled_run(kept.label)
            other != name && steps >= length(record["steps"]) &&
                error("release $tag keeps run $other with $steps steps at ",
                    record["fidelity"], " fidelity; run $name has no more")
        end
        archive = joinpath(scratch, asset)
        run(`tar -czf $archive -C $scratch runs cases pattern_tables`)
        size = filesize(archive)
        size < ASSET_LIMIT || error("the archive of run $name, ",
            Base.format_bytes(size), ", is over GitHub's limit")
        replace_asset(releases, tag, record["git_commit"], asset, run_label(name, record),
            archive)
        println("pushed run ", name, " (", Base.format_bytes(size), ") to release ", tag)
    end
end

"""
    keep_run(releases, directory)

Push the run in `directory`, if any, to `releases` ([`push_run`](@ref)), or print why it
is not there yet and how to push it by hand.
"""
function keep_run(releases, directory)
    isnothing(directory) && return
    name = basename(directory)
    try
        lock(() -> push_run(releases, name), push_lock)
    catch exception
        exception isa InterruptException && rethrow()
        println("run ", name, " is not on GitHub yet; push it with `bin/runs push ", name,
            "` where gh is signed in: ", sprint(showerror, exception))
    end
end

"""
    copy_run(checkout, name, scratch)

Copy with rsync run `name` of the repository `checkout` to runs/ in the directory
`scratch`, the pattern tables it used ([`run_tables`](@ref)) to pattern_tables/, and the
case-store entries it uses ([`run_entries`](@ref)), round trips and their departures, to
cases/.
"""
function copy_run(checkout, name, scratch)
    occursin(r"^[\w.-]+$", name) || throw(ArgumentError("no run named $name"))
    run(`rsync -a $checkout/output/runs/$name $(mkpath(joinpath(scratch, "runs")))`)
    directory = joinpath(scratch, "runs", name)
    tables = mkpath(joinpath(scratch, "pattern_tables"))
    listed = joinpath(directory, "cases", "pattern_tables.txt")
    isfile(listed) &&
        run(`rsync -a --files-from=$listed $checkout/output/pattern_tables/ $tables`)
    entries = run_entries(directory)
    cases = mkpath(joinpath(scratch, "cases"))
    isempty(entries) && return
    filters = joinpath(scratch, "entries.txt")
    open(filters, "w") do io
        for (store, model) in entries
            println(io, "+ /$store/\n+ /$store/$model-*.bin\n+ /$store/departures/\n" *
                        "+ /$store/departures/*/\n+ /$store/departures/*/$model-*.bin")
        end
        println(io, "- *")
    end
    run(`rsync -a --filter=". $filters" $checkout/output/cases/ $cases`)
end

"""
    pull_runs(releases, wanted, checkout=root)

Download the runs kept in `releases` whose name is `wanted`, or whose commit starts with
it, into the repository `checkout`, a path here or `user@host:path` ([`place_run`]
(@ref)).
"""
function pull_runs(releases, wanted, checkout=root)
    assets = filter(run_assets(releases)) do asset
        endswith(asset.name, ".tar.gz") &&
            (first(labelled_run(asset.label)) == wanted ||
             startswith(asset.tag, release_tag(wanted)))
    end
    isempty(assets) && error("no release keeps a run named $wanted or of commit $wanted")
    for asset in assets
        mktempdir() do scratch
            archive = joinpath(scratch, asset.name)
            download_asset(releases, asset.tag, asset.name, archive)
            run(`tar -xzf $archive -C $scratch`)
            place_run(scratch, labelled_run(asset.label)..., checkout)
        end
    end
end

"""
    place_run(scratch, name, steps, checkout)

Copy run `name`, with `steps` steps done, from runs/ in `scratch` into the repository
`checkout` where it has no such run or one with fewer steps done, and add to its case store
and its pattern tables the entries in cases/ and pattern_tables/ that it lacks.
"""
function place_run(scratch, name, steps, checkout)
    there = mkpath(joinpath(scratch, "there"))
    record = `rsync -a $checkout/output/runs/$name/run.toml $there`
    if success(pipeline(record; stderr=devnull)) &&
       length(TOML.parsefile(joinpath(there, "run.toml"))["steps"]) >= steps
        println("run ", name, " is there with as many steps done; left as it is")
    else
        run(`rsync -a -R --delete $scratch/./runs/$name/ $checkout/output`)
        println("pulled run ", name, " into ", checkout)
    end
    mkpath(joinpath(scratch, "pattern_tables"))
    run(`rsync -a --ignore-existing $scratch/cases $scratch/pattern_tables $checkout/output`)
end

"""
    backfill_runs(directory=runs_directory, studies=TOML.parsefile(study_runs_path))

The runs in `directory` worth keeping, and those skipped, each with why: every run named
in `studies`, and of the paper runs at one commit and fidelity the one with most steps
done; a method study's run that `studies` does not name is skipped.
"""
function backfill_runs(directory=runs_directory, studies=TOML.parsefile(study_runs_path))
    kept = String[]
    candidates = Dict{Tuple{String, String}, Vector{Tuple{Int, String}}}()
    skipped = Pair{String, String}[]
    for name in readdir(directory)
        path = joinpath(directory, name, "run.toml")
        isfile(path) || continue
        record = TOML.parsefile(path)
        if !haskey(record, "git_commit")
            push!(skipped, name => "its record names no commit")
        elseif study_named(name, studies)
            push!(kept, name)
        elseif study_run(name, record, studies)
            push!(skipped, name => "a method study's run the paper does not read")
        else
            runs = get!(candidates, (record["git_commit"], record["fidelity"]), [])
            push!(runs, (length(record["steps"]), name))
        end
    end
    for ((commit, fidelity), runs) in candidates
        sort!(runs; rev=true)
        push!(kept, last(first(runs)))
        for (_, name) in runs[2:end]
            push!(skipped, name => "run $(last(first(runs))) is kept for its $fidelity " *
                                   "at $(first(commit, 7))")
        end
    end
    return sort(kept), sort(skipped)
end
