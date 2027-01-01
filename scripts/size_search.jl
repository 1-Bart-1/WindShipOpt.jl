# SPDX-FileCopyrightText: 2026 Bart van de Lint
# SPDX-License-Identifier: AGPL-3.0-or-later

# The search for the cheapest size of a rig: route a size, find the cheapest size on its
# tracks by sailing them with others, route that, until the cheapest is one already routed.
# Included by paper.jl.

"""
    size_grid(lower, upper)

Areas [m^2] a size search may try: `lower`, every fourth power of two more than half a
step inside both bounds, and `upper`.
"""
function size_grid(lower, upper)
    lower == upper && return [lower]
    steps = ceil(Int, 4log2(lower) + 0.5):floor(Int, 4log2(upper) - 0.5)
    return [lower; [2.0^(step / 4) for step in steps]; upper]
end

"""
    nearest_step(grid, area)

Index of the area of `grid` nearest `area` [m^2] on a log scale.
"""
nearest_step(grid, area) = argmin(abs.(log.(grid ./ area)))

"""
    passages_at(area, routed)

[`Passages`](@ref WindShipOpt.Passages) of each service state with a rig of `area` [m^2],
linear in the square root of area through the (area, passages) `routed`, in order of area,
and on past their ends, no quantity below zero.
"""
function passages_at(area, routed)
    length(routed) == 1 && return last(only(routed))
    k = clamp(searchsortedfirst(first.(routed), area), 2, length(routed))
    (lower, from), (upper, to) = routed[k - 1], routed[k]
    share = (sqrt(area) - sqrt(lower)) / (sqrt(upper) - sqrt(lower))
    return [isnothing(a) || isnothing(b) ? nothing : passages_between(a, b, share)
            for (a, b) in zip(from, to)]
end

"`Passages` the `share` of the way from `from` to `to`, no quantity below zero"
passages_between(from, to, share) = WindShipOpt.Passages(
    (max((1 - share) * getfield(from, name) + share * getfield(to, name), 0.0)
     for name in fieldnames(WindShipOpt.Passages))...)

"""
    predicted_costs(tried, bare, grid, prices)

Cost of every area of `grid` from the round trips `tried`, by step of `grid`: what
`prices[step]` gives for its [`passages_at`](@ref) through the sizes tried and `bare`, the
(area, passages) known before the search. Exact at a size tried; `Inf` from the smallest
size that could not sail, `nothing` in `tried`, upwards.
"""
function predicted_costs(tried, bare, grid, prices)
    known = sort([bare; [(grid[step], trip.passages) for (step, trip) in tried
                         if !isnothing(trip)]]; by=first)
    isempty(known) && return fill(Inf, length(grid))
    failed = minimum((step for (step, trip) in tried if isnothing(trip));
        init=length(grid) + 1)
    return [step < failed ? prices[step](passages_at(grid[step], known)) : Inf
            for step in eachindex(grid)]
end

"""
    next_steps(cost, tried)

Steps to try next, from the `cost` of every step ([`predicted_costs`](@ref)) and the steps
`tried`: the cheapest, or where it is tried those of its neighbours that are not. None once
the cheapest is confirmed between its neighbours, or where no step has a finite cost.
"""
function next_steps(cost, tried)
    best = argmin(cost)
    isfinite(cost[best]) || return Int[]
    best in tried || return [best]
    return [step for step in (best - 1, best + 1)
            if step in eachindex(cost) && step ∉ tried]
end

"cost [USD/tkm] of a round trip, `Inf` where it is `nothing`"
trip_cost(trip) = isnothing(trip) ? Inf : trip.cost_per_tonne_km

"the step of the cheapest of the round trips `routed` by step, the smallest of equals"
cheapest_step(routed) = argmin(step -> trip_cost(routed[step]), sort(collect(keys(routed))))

"""
    next_sails(routed, resailed, bare, grid, prices)

What a size search sails next: the `steps` of `grid` on the tracks of the step `source`, or
routed anew where that is `nothing`; no steps once the cheapest size is routed.

`routed` holds the round trips of the steps routed and `resailed[source]` those of steps on
the tracks of `source`, `bare` and `prices` as for [`predicted_costs`](@ref). The tracks are
those of the cheapest size routed, sailed first with that size, its neighbours and the
largest, which tells whether the cost falls again far from it, and then with the [`next_steps`](@ref) until the cheapest size on them is confirmed, which is routed
unless it already is. Costs on the tracks compare only with each other, as sailing them
again refines them a little. Where no size routed could sail, one half as many steps up is
next.
"""
function next_sails(routed, resailed, bare, grid, prices)
    source = cheapest_step(routed)
    isnothing(routed[source]) && return (; source=nothing,
        steps=source == 1 ? Int[] : [source ÷ 2])
    sailed = get(resailed, source, Dict{Int, Any}())
    isempty(sailed) && return (; source, steps=intersect(eachindex(grid),
        [source - 1, source, source + 1, lastindex(grid)]))
    failed = filter(((_, trip),) -> isnothing(trip), routed)
    cost = predicted_costs(merge(sailed, failed), bare, grid, prices)
    steps = next_steps(cost, keys(sailed))
    isempty(steps) || return (; source, steps)
    cheapest = argmin(cost)
    return (; source=nothing, steps=haskey(routed, cheapest) ? Int[] : [cheapest])
end
