# SPDX-FileCopyrightText: 2026 Bart van de Lint
# SPDX-License-Identifier: AGPL-3.0-or-later

# The search for the cheapest size of a rig: which sizes to route first, what the ship would
# do with the sizes not routed, and which to route next, until the cheapest is confirmed.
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
    start_sizes(grid, guess; several_minima)

Areas [m^2] of `grid` a size search routes first: the one nearest `guess` and, where the
cost over area can have `several_minima`, the largest.
"""
function start_sizes(grid, guess; several_minima)
    nearest = grid[nearest_step(grid, guess)]
    return several_minima ? unique([nearest, last(grid)]) : [nearest]
end

"""
    neighbour_sizes(area, grid)

The area [m^2] of `grid` nearest `area`, then its neighbours.
"""
function neighbour_sizes(area, grid)
    centre = nearest_step(grid, area)
    return grid[filter(in(eachindex(grid)), [centre, centre - 1, centre + 1])]
end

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
`prices[step]` gives for its [`passages_at`](@ref) through the sizes routed and `bare`, the
(area, passages) known before the search. Exact at a size routed; `Inf` from a size that
could not be routed, `nothing` in `tried`, up to the next one routed.
"""
function predicted_costs(tried, bare, grid, prices)
    routed = sort([bare; [(grid[step], trip.passages) for (step, trip) in tried
                          if !isnothing(trip)]]; by=first)
    isempty(routed) && return fill(Inf, length(grid))
    return map(eachindex(grid)) do step
        below = maximum(filter(<=(step), keys(tried)); init=0)
        below > 0 && isnothing(tried[below]) && return Inf
        return prices[step](passages_at(grid[step], routed))
    end
end

"""
    next_steps(cost, tried)

Steps to route next, from the `cost` of every step ([`predicted_costs`](@ref)) and the steps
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
