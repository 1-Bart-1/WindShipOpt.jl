# What the router does for speed

The paper describes the router's method and the approximations that change its answer. This page holds the rest: what the code does only to reach that answer sooner, why each is safe, and what the settings cost to run. The settings themselves are `RouterSettings` in `src/routing.jl` and the grids of the paper's table of grids, solver settings and constants. Every figure here is from development runs on the 12 development departures of the 140 m e-ammonia ship to Guadeloupe unless another case is named, on code of 14 and 15 November 2026 (commits 4c05b87 to 2b0e5e5) or earlier, so read them as guidance for the next change and measure again.

## The performance table

The router needs the fuel power of the ship models millions of times, so `PerformanceTable` in `src/performance.jl` solves each rig's best setting once per cell and the router reads the result: over speed through the water, true wind speed at 10 m height, true wind angle and the waves' added resistance, with the rig at its best setting and, for a kite, stowed. The heave and pitch of the launch mast behind the kite's extra launch wind in a sea are tabulated the same way, per metre of significant wave height over speed, peak period and heading. The grids are the paper's; they are the only way the tables change a result.

## The planner of known weather

With perfect foresight, which is every result but the forecast result, `planned_passage` in `src/planner.jl` finds a passage. It runs the same kind of backward programme three times over: once over the whole ocean on a coarse grid, then in two bands around the path found, each narrower than the one before, and then along the last path alone at every speed. Each path is sailed and costed by the same simulation as every other leg, so its cost never rests on the plan's shortcuts, and the cheapest one sailed is returned. A band is planned up to three times, each time around its own result, while that saves over 0.3 % or while the ship sails the path for over 2 % more than planned. What makes it fast:

- **Rates at fixed points.** The cost per hour of each course and speed is read once at each node and hour, and once at each of two points along the 90 nmi legs of the first band. A leg costs the mean of its rates, the two ends counting half, each read between the hours for when the ship passes. The kite can be launched or landed at every point. The search below samples the weather along each edge again for every speed and time it leaves at, and there spends nearly all its time.
- **Fuel from a table of engine output.** `EngineOutputs` holds what the engines must make at each speed, stored so that all the speeds at one place and hour are read together. It interpolates the output instead of the thrust.
- **A backward programme.** Values are kept on fixed hours and read between them, so there are no states to store, sort or prune.

A leg read only at its ends can miss a patch of storm in the middle that no speed gets through: the ship then holds there, and pays for it. With only the ends read and stages 120 nmi apart over the ocean and 45 nmi in the second band, the 140 m e-ammonia ship with a 3,200 m² kite held on 3 of 24 legs between Rotterdam and New York, and its passages cost 7.6 % more on average than the best found by any setting. With 60 and 22.5 nmi it held on none and they cost 1.6 % more, for 40 % more computing time.

Reading the weather along the legs lets the first band plan on longer legs, which turns the ship by finer angles between its rows. Against legs of 60 nmi read at their ends, out from Rotterdam and back, 96 passages per rig to Guadeloupe and to Houston and 144 to New York (29 December 2026, ± the standard error):

| Change in the cost of a passage [%] | no rig | rotors | kite |
|---|---|---|---|
| Guadeloupe, mean | −0.29 ± 0.03 | −0.48 ± 0.24 | −0.23 ± 0.17 |
| Guadeloupe, median | −0.26 | −0.22 | −0.12 |
| Houston, mean | −0.19 ± 0.04 | −0.03 ± 0.25 | +0.21 ± 0.36 |
| Houston, median | −0.16 | −0.20 | −0.07 |
| New York, mean | −0.27 ± 0.06 | −0.38 ± 0.25 | −0.06 ± 0.32 |
| New York, median | −0.24 | −0.22 | −0.15 |

It takes 6 to 25 % more processor time a passage. Single winter passages with a rig move by up to 32 % either way, because a small change of plan decides whether the ship meets a gale it must hold in.

Legs of 120 nmi with three points gain another 0.1 % without a rig to Guadeloupe and Houston, but to New York they cost the kite 0.52 ± 0.22 % more than legs of 90 nmi with two, so they would tilt the comparison between rigs. Legs of 90 nmi without points along them cost up to 66 % more on single passages to Houston. The other plans read their legs at the ends only. On 24 legs per rig and route, one point along the legs of the ocean plan changes the cost to Guadeloupe by 0.00 ± 0.00 % without a rig, −0.13 ± 0.11 % with rotors and +1.05 ± 0.60 % with the kite, and to New York by −0.14 ± 0.09, +1.89 ± 1.81 and −0.25 ± 0.30 %, for 29 to 45 % more processor time. One along those of the second band changes it by at most 0.13 % either way, except the kite's to New York by +0.28 ± 0.31 %, for about 13 % more. The ocean plan only has to find the track the first band then searches around.

Before a path is sailed, each of its nodes gets the cost from there on with the kite up and with it down, from which the ship decides when to launch. An edge the weather stops at the planned hour counts there as the longest hold at sea. Were it infinite, every node before it would read infinite, and the ship would fly its kite regardless of the plan: a kite ship to Houston never launched for a gale ten days ahead, fell 18 h behind and was caught in another. The search below does count it as infinite, but adopts only plans the ship can sail on the weather they were made on: of 653 plans it adopted on 36 legs to Guadeloupe, none had such an edge.

A coarse plan can also be right about the track and days wrong about the time, since it sails too slowly or meets weather it did not see. The first band therefore reaches 24 h either side of the path's own times. With 9 h, the kite ship's 24 legs between Rotterdam and New York cost 5.8 % more than a plan at twice the fidelity, against 1.8 % with 24 h and up to six repeats.

On 36 legs of the development case (no rig, kite and rotors, 29 December 2026) the planner takes 0.58 s of processor time a leg and the search 6.6 s, 11 times as much, with the tables built beforehand. Three settings that would save more time were left out, since they cost mostly the kite and would tilt the comparison between rigs. Before the first band read points along its legs, the kite ship's passages on 144 other legs to Guadeloupe and Houston cost 1.8 % more than a plan at twice the fidelity. Weighing half as many speeds over the ocean raises that by about 1 %, and leaving out of the ocean plan the hours only a fast ship reaches by 0.7 to 4.9 %, since a kite ship in a good wind sails at up to twice its cheapest speed in calm water. Trying fewer speeds along the last path makes single passages up to 25 % more expensive.

The full check (all gate cases, `a4ab05a9`, 27 December 2026) measured the search and the planner before it read points along its legs against the savings extrapolated to a converged plan from the planner and the planner at twice the fidelity. Neither meets the standard of 3 points on a saving and 1 on a gap, and the planner is the closer of the two except on the way to Houston, where a kite's outbound passages can cost up to 14 % more than at twice the fidelity, on much the same track but at other times. The shortfall in points of saving, and in the gap between kite and rotors:

| 140 m ship to, or bulk carrier | kite, planner | kite, search | rotors, planner | rotors, search | gap, planner | gap, search |
|---|---|---|---|---|---|---|
| Guadeloupe | 2.2 | 3.7 | 1.1 | 1.8 | 1.1 | 2.0 |
| Houston | 5.0 | 4.2 | 0.5 | 1.2 | 4.5 | 3.0 |
| New York | 2.1 | 2.6 | 0.7 | 1.3 | 1.4 | 1.3 |
| Kamsarmax to Tubarao | 0.6 | 2.2 | 0.3 | 1.2 | 0.3 | 1.0 |

With the points along the legs, the same check (`scripts/router_gate.jl`, against its `--reference` run, both at `ca701623`, 29 December 2026) gives the shortfall against one common reference: the planner at twice the fidelity, points included, not extrapolated. Every case is completed. The points bring the gap between kite and rotors closer to the reference to Houston, but move it further away in the other three cases, most of all to New York. On all three routes of the 140 m ship in the table it is over the standard's 1 point. Extrapolating to a converged plan, as the check itself does, doubles every shortfall with the points:

| 140 m ship to, or bulk carrier | kite, ends only | kite, points | rotors, ends only | rotors, points | gap, ends only | gap, points |
|---|---|---|---|---|---|---|
| Guadeloupe | 1.1 ± 0.3 | 1.4 ± 0.4 | 0.6 ± 0.2 | 0.4 ± 0.2 | 0.4 | 1.0 |
| Houston | 1.9 ± 0.5 | 1.5 ± 0.3 | 0.4 ± 0.2 | 0.4 ± 0.2 | 1.5 | 1.1 |
| New York | 1.6 ± 1.5 | 2.6 ± 1.9 | 0.5 ± 0.4 | 0.5 ± 0.4 | 1.1 | 2.2 |
| Kamsarmax to Tubarao | 0.4 ± 0.1 | 0.4 ± 0.1 | 0.3 ± 0.1 | 0.2 ± 0.1 | 0.1 | 0.2 |

One winter departure, 23 points short with the points and 13 without, carries most of the kite's shortfall to New York; over all 72 departures its passages there cost the same with the points as without, within the error. Before the points, on twelve departures no setting was chosen on, against twice the fidelity without extrapolation, the planner's savings are at most 1.5 points short and the gap between kite and rotors moves at most 0.9. Ocean stages and rows of 30 nmi instead of 60 made the two worst Houston passages 8 % cheaper, for about half as much processor time again on them.

## How far its passages are from the optimum

The planner was judged against the best passage known for each of 216 legs of the 140 m e-ammonia ship with no rig, a 3,200 m² kite and 800 m² of rotors (29 December 2026, planner of `61144367`): out to Guadeloupe and back on 12 departures, and out to Houston and back on 24. Twelve departures to each were drawn at random from those no setting was chosen on. The other 12 to Houston are those of the full check above. Each leg was searched three times. Two searches start from plans on ocean grids about twice as fine, one of them also from the planner at twice its fidelity throughout. The third, run twice on the departures drawn at random, starts from the planner on several grids of about its own fineness, from the search of #833, which carries the cheapest passage to each point forward from departure on its own clock rather than on fixed hours, and, to Guadeloupe, from a value function over the whole ocean. Every search then improves its tracks in small random steps of place, time and speed. All tracks, the planner's own included, are costed by one simulation with twice as many speeds and weather samples, and the cheapest is the reference. None crosses land. How much more the planner's passages cost, in per cent, the means with their standard error over the departures:

| 140 m ship to | rig | mean per leg | median | largest | legs over 3 % |
|---|---|---:|---:|---:|---:|
| Guadeloupe | none | 0.7 ± 0.1 | 0.6 | 1.6 | 0 of 24 |
| Guadeloupe | kite | 2.1 ± 0.4 | 1.7 | 10.3 | 2 of 24 |
| Guadeloupe | rotors | 1.5 ± 0.4 | 1.0 | 8.4 | 2 of 24 |
| Houston | none | 0.6 ± 0.1 | 0.5 | 2.6 | 0 of 48 |
| Houston | kite | 3.9 ± 0.4 | 3.1 | 12.4 | 25 of 48 |
| Houston | rotors | 1.6 ± 0.2 | 1.2 | 8.2 | 5 of 48 |

A rig's passages miss by more than the bare ship's, so the savings come out too low, by these points of cost per tonne-kilometre:

| 140 m ship to | kite | rotors | kite's gap to rotors |
|---|---:|---:|---:|
| Guadeloupe | 1.0 ± 0.3 | 0.4 ± 0.3 | 0.5 ± 0.1 |
| Houston, all 24 departures | 2.3 ± 0.3 | 0.6 ± 0.1 | 1.7 ± 0.3 |
| Houston, the 12 drawn at random | 1.8 ± 0.4 | 0.7 ± 0.2 | 1.1 ± 0.3 |
| Houston, the 12 of the full check | 2.9 ± 0.4 | 0.6 ± 0.2 | 2.3 ± 0.4 |

Against these references the planner meets the standard of 3 points on a saving and 1 on a gap to Guadeloupe. To Houston it breaks the standard on the gap, where the kite stands about 1.7 points too low against the rotors. The full check gives 5.0 and 4.5 points for the kite and the gap to Houston because it extrapolates: on its 12 departures a plan at twice the fidelity moves them by 2.5 and 2.2, and the full check doubles that. The searches find about what that finer plan finds and nothing near the doubled figure, but cannot rule it out.

Most of the kite's miss is a different passage rather than a badly tuned one, since improving the planner's own track in small steps gains only 0.5 to 1.3 %. Of the 27 kite passages that cost over 3 % more, the best one known arrives earlier on 22, by 30 h in the median over all 27.

These are least misses, since a cheaper passage may exist. One search alone gives the kite a mean miss 0.3 to 0.6 % smaller than all three, and the third adds 0.1 to 0.2 %, so more searches of this kind would add little. The value function also estimates the optimum on its own, with a kite's launches free. On the two legs of one departure to Guadeloupe, on its finest grid, it lies 0.3 % below the reference with the kite and 0.2 to 0.5 % above it with rotors and no rig. It still fell by up to 1.2 % at the last refinement, so the optimum may lie a per cent or so below the reference. It is no proven bound, and to Houston its grid was too coarse for the straits and gave nothing. In a steady wind from astern along the equator, where the optimum is known, the planner's passages of 720, 900 and 1,800 nmi with rotors cost 1.0, 1.3 and 1.2 % more. The test suite holds the longest within 1 % of tacking at the best angle along the equator itself, 0.4 % above the optimum, which gains from the shorter degrees of longitude to either side.

The rest of this page is about the search of `route`, which `forecast_route` still re-plans with daily on forecasts, and falls back on where the planner finds no passage.

## Skipping states by the cost to go

A coarser backward programme (`CostToGo` in `src/routing.jl`) estimates the cost from each node and aloft state to the destination on time knots 24 h apart. The forward programme skips any state or edge whose cost so far plus this estimate exceeds the estimate at departure by more than 3 %, repeats at 6 % if its best passage ends above that limit or it finds none, and then searches all states. The paper states the rule and its measured effect on the savings. How the settings were chosen:

- **Knot spacing.** The estimate interpolates linearly in time between its knots, so it cannot time a passage to a spell of good wind. On the worst of 36 legs it reads 23 % high for a kite and 22 % for rotors with knots 48 h apart, and 15 % and 10 % at 24 h; finer weather samples leave that unchanged and more speeds change it by about two points. Averaged over those legs it reads high by 6.5 % for a kite, 5.6 % for rotors, 2.3 % for wing sails and 1.1 % without a rig at 48 h. How far the cost to go departs on average from a straight line between knots ranks the rigs nearly the same way, at 1.9 % for a kite, 2.4 % for rotors, 1.3 % for wing sails and 0.7 % without a rig, but it explains less than half of the difference between legs; the rest, which leaves a kite reading 2.6 % high on average even with knots 6 h apart, is not traced. Knots 12 h and 6 h apart read closer still but lost one rotor case 0.44 points of cost saving, so the spacing stops at 24 h.
- **Margins.** Against a search of all states on 24 cases (two ships on three routes, bare and with each rig, at stages 360 nmi and 180 nmi apart), the settings in use leave the wing sails' cost saving no lower, the rotors' at most 0.01 points lower and the ship without a rig unchanged, at about 30 % more run time than knots 48 h apart with the kite searched within 10 %, then 20 %, which lost up to 0.27 points.
- **Both kite states.** The search keeps an arrival with the kite up and one with it down at every row, time bin and stage. Keeping only the one with the lower cost, the kite up counting as cheaper by the cost of a launch, saved 6 % of the run time at equal margins and moved the kite's cost saving by −0.19 ± 0.35 points at the base inputs. It drops long flights when the canopy is expensive, though. At half the canopy life, routing again with it cost 1.55 ± 0.54 points of the kite's saving more than the route found at the base life, costed at the half life, worse on 10 of the 12 development departures. Keeping both states gains 0.74 ± 0.52 points there, as a better search must, and moves the saving at the base inputs by −0.15 ± 0.58 points. Its 36 kite round trips took 3,140 processor seconds against 3,547 for the one-state search, on the shared machine under load.
- **Rejected.** Taking the search limit from the best cost on the next coarser corridor lost up to 0.94 points on the kite at up to twice the run time. Two cheaper ways of discarding states, dropping an arrival later and more expensive than another and stopping at the first speed that costs more, lost 2 to 5 points of cost saving, because a later, more expensive arrival often meets better weather.

## What the grid costs to run

The paper's convergence table gives the change of the cost saving on each grid against the reference. The computing time of one rig's 12 round trips on each, in CPU seconds on a shared machine, so ratios under about 1.2 are not firm:

| Stages, rows [nmi]                           | CPU [s] |
| -------------------------------------------- | ------: |
| 240, 60, time steps 4 times as long          |     160 |
| 120, 30, time steps twice as long            |     359 |
| 60, 15, far rows every eighth                |     914 |
| 30, 7.5, far rows every eighth               |    2257 |
| 60, 15                                       |    1972 |
| 60, 15, time bins halved                     |    2926 |
| 60, 7.5, far rows every eighth               |    2216 |
| 45, 11.25                                    |    2199 |
| 45, 11.25, graded, near 480 nmi              |    2124 |
| 45, 11.25, graded, every second row at first |    1428 |
| 45, 11.25, graded: the results               |     919 |
| 240, 60, whole corridor                      |    3391 |
| 30, 7.5, steps halved: the reference         |   13539 |

Of the grids that meet the paper's standard (each rig's saving within 3 points of the reference and the gap between two rigs within 1 point), the grid of the results is the fastest tried. The reference takes 15 times its computing time. Halving the rows alone, to 7.5 nmi, meets the standard narrowly at more than twice the time. Keeping every fourth row to the end of each plan, rather than half as many each time the distance ahead doubles, takes 2.4 times the time; keeping every stage and row for the first 480 nmi, or every second row at first, 1.6 to 2.3 times. The search of the whole corridor at once on stages 240 nmi apart takes 3.7 times the time of the results. Against the check grid of stages 30 nmi and rows 7.5 nmi apart at the time steps of the results, the plan that keeps every fourth row to the end takes more than twice the time of the graded plan. A draft on stages 240 nmi apart and half the departures takes about as long as a draft on the grid of the results with one in six of them.

## Planning on forecasts

- Sailed live, a ship values the passage beyond the current edge by the backward estimate of the cost to go. Taking that estimate from an earlier plan beyond four days, instead of making it all on each day's forecast, runs in under half the time on two ships and five routes with four departures each, and in under a third on the 12 development departures; the paper gives what it does to the savings.
- Valuing by the backward estimate over the whole corridor takes five times the run time of sailing live by the plan's own cost. The two faster ways, the plan's own cost and the estimate made only on the coarse planning grid, move the gap between kite and rotors by more than the one point to which every faster method is held, as the paper's appendix on planning on forecasts gives.
- Planning on the blend of forecast and climatology takes the same run time as planning on the corrected forecast with another year's weather beyond it.

## What a routing process holds in memory

- **States of the search.** The forward programme has a state for every row of the corridor, time bin, kite state and stage, of 47 bytes each. Held whole that is 672 MB for a plan of the route to Guadeloupe (429 rows, 401 time bins of 3 h up to the longest passage of 1200 h, 22 stages) on every thread that routes, and up to 3.7 GB where a search takes a whole corridor. A pass reaches few of them, since the cost to go keeps it near the best passage and no passage takes 1200 h, so `RouteWorkspace` in `src/routing.jl` holds the states by row, the lateral nodes of one time bin, kite state and stage, and only the rows a pass wrote to: about 65 MB per thread on that route, with the same routes to the last bit at the same run time.
- **Wave directions.** The east and north components of the wave direction, which the weather interpolates, are files beside the ERA5 directions, written on first use and memory-mapped like the rest of the weather, so the processes on a machine share them. Computed in each process they took 676 MB of it, as they still do where the weather folder cannot be written to.

Routing the three ships of the development case on 4 threads, a process holds 2.4 GB at the end, 1.0 GB of it weather and libraries shared with other processes, against 5.8 GB with the states held whole and the components computed in each process.

## Where the time of a round trip by the search goes

Profiled warm on one thread on 22 November 2026, one round trip of the development case takes 8 to 10 s with rotors and 17 to 24 s with a kite, by departure. Half of it is the final pass along the path found, which tries every speed on time bins of a quarter hour, and the search and the cost to go take about a quarter each. In all three the time goes to the points sampled along the edges. Interpolating the weather and setting the sea state on the edge's course takes 35 to 40 % of the round trip, and finding the speed the engines hold at each point 35 % with rotors and 45 % with a kite. A speed the engines cannot hold is tried from the commanded speed down, 2.0 speeds per point on average with rotors and 3.7 with a kite. The weather reads are bound by arithmetic, not by memory: points near the last one, as the router reads them, take 170 ns for wind and waves, against 370 ns at random points, so storing the variables of a cell side by side would gain little. The lookup of the performance table already works on its four values at once.

Two things the profile showed are done once now, and give the same routes to the last bit on 54 round trips (four rigs to Guadeloupe over the 12 departures, the kite and the rotors to Houston over three):

- **The land check of the weather grid** found the nearest cell by building two arrays the length of the grid's axes on every call, and checked the small islands first. It now steps to the nearest cell and reads the grid before the islands. Re-planning checks every edge of its grid against land, so this was a tenth of a round trip with rotors, and 2.4 GB of the 2.75 GB a round trip allocated.
- **The fuels at an edge's first point** are kept for every speed commanded from that node at that time, with the kite aloft and down, where the same speed was looked up there again for each. That leaves a kite 12 % fewer lookups of the table per round trip and rotors 6 %.

A round trip now allocates 0.35 GB in 4 thousand allocations, against 2.75 GB in 2.85 million. Routing the 54 round trips on 4 threads took 215 s against 283 s, with garbage collection 1 % of the time against 5 %, on a shared machine whose load changed during the runs. On one thread the gain is 5 to 10 %, too close to the noise of the shared machine to state more firmly.

The arithmetic at each sampled point is lighter too, which moves results only by rounding: on the 36 development round trips no cost changes by more than 7 parts in 10^15. A lookup in the performance table finds its interval from a list of equal steps no wider than the narrowest interval and multiplies by the interval's reciprocal width, where it divided three times and walked the doubling knots of the added resistance one by one. Each routing speed keeps its propeller's constants, so the power delivered to the propeller needs no division. The weather sample multiplies by reciprocal grid spacings and divides by its weights only next to land. The kite's wind aloft takes one logarithm where it took two and searched the heights twice. The wind angle on a course takes one sine and cosine, where it took that pair twice. A speed whose table cell the engines cannot power is ruled out before the waves' added resistance is read. A leg routed with the kite now takes 0.89 times the processor time of the leg before, and one with rotors 0.93 times. These are medians of four pairs on one core of the shared machine, in the same process before and after. Allocation is unchanged.

The final pass still tries every speed on quarter-hour bins, but only within 6 h of the search's timing, where it searched 24 h either side. Its share of the routing time of one round trip to Guadeloupe (departure 2016 h, profiled warm) falls from 51 % to 18 % with the kite and from 51 % to 19 % with rotors. On the lean full check (every rig, the 140 m ship on four routes and the Kamsarmax to Tubarão, 20 cases), against the 24 h pass, no saving moves by more than 0.83 points and no gap between two rigs by more than 0.83, both on the Bilbao kite; every case the reference completes is completed. The check took 9.6 thousand processor seconds against 17.7 thousand for the 24 h pass, in runs on the shared machine at different loads. Trying only two speeds either side of the search's speed as well saved a few per cent more but moved the Houston kite's gap to rotors by 1.5 points, and four either side still by 0.98, so every speed stays.

The search for the speed held at a point skips, on an edge begun with the kite down, every speed whose table cell the engines cannot power with the kite stowed, before reading the table there. Such an edge takes the fastest speed it holds with the kite stowed, and a flying kite only where no speed holds stowed, so the speeds a flying kite could hold above it were read for nothing; where no speed holds stowed, a second pass finds the fastest a flying kite holds. The held speed is the same as before at every call, over the 47 million calls of one round trip to Guadeloupe (departure 4032 h) with the kite and with rotors. On that round trip, with the search commanding every eighth speed, the table is read 1.32 times per point with the kite, where it was 1.90, and 1.30 times with rotors as before; counting the speeds ruled out without reading it, 1.77 and 1.30 speeds per point, where they were 3.45 and 2.53. Over the calls of one leg, recorded and replayed in the same process while the search still commanded every fourth speed, the search takes 0.74 to 0.76 times as long with the kite and 0.94 to 0.98 times with rotors, allocating nothing either way.

## A coarser search

A perfect-foresight passage is already planned coarse to fine. Each plan keeps every stage and row for 240 nmi ahead of the ship and sparser rows beyond, and the ship re-plans once it has sailed the near part. On the 14-day kite passage to Guadeloupe leaving at 2016 h it plans 17 times, each on 140 to 437 of the corridor's 10,884 nodes, and the search keeps 10 to 80 states per stage. A coarse pass over the whole corridor with a fine band around its path would therefore save little, and taking the search limit from a coarser corridor was already rejected (above). After the final pass was cut to 6 h, a profile of two round trips with the kite and with rotors puts 37 to 43 % of the routing time in the cost to go, 33 % in the search and 18.5 % in the final pass.

The margins stay at 3 % and 6 %. On the 12 development departures, about 2,100 searches, we searched every passage again within 12 %, then 24 %. That search's best path ran more than 1 % above the estimate at departure in 5.5 % of searches without a rig, 18.6 % with the kite and 24.6 % with rotors, and more than 3 % in 0.5, 6.1 and 6.1 %. A 3 % pass that cuts off the best path often keeps a worse one within its limit rather than retrying, so a lower margin would cost accuracy, not only retries.

Each setting that coarsens the search was tried alone on the development case and compared with the reference grid, extrapolated from both:

| Setting                                    | Kite  | Rotors | Kite's gap to rotors |
| ------------------------------------------ | ----: | -----: | -------------------: |
| as in use                                  | −1.19 | −0.62  | −0.57                |
| far rows every eighth                      | −2.81 | −0.62  | −2.19                |
| fine part 160 nmi                          | −1.84 | −0.87  | −0.97                |
| cost-to-go knots 48 h                      | −0.68 | −1.25  | +0.58                |
| every eighth speed                         | −0.93 | −0.74  | −0.18                |
| every eighth speed, knots 48 h             | −0.78 | −1.14  | +0.36                |
| every sixteenth speed                      | −1.04 | −1.47  | +0.44                |

Far rows every eighth fail the standard. Of the rest, every eighth speed took the least processor time, 419 s against 474 s for the 160 nmi fine part and 480 s for 48 h knots, so the search now commands every eighth table speed and the cost to go every sixteenth. On the lean full check (every rig, the 140 m ship to Guadeloupe, Houston, New York and Bilbao and the Kamsarmax to Tubarão, 12 departures each), against every fourth speed, no saving moves by more than 0.48 points and no gap between two rigs by more than 0.53, and every case is completed; the check took 14.6 thousand processor seconds against 16.6 thousand. Every sixteenth speed took 14.0 thousand but moved the New York kite's saving by 1.74 points and the Kamsarmax kite's by 1.33. One round trip to Guadeloupe (departure 2016 h, warm, five pairs on the quiet shared machine, median) takes 18.6 s against 23.0 s with the kite (0.81×) and 19.6 s against 21.2 s with rotors (0.92×), allocating 0.86 GB against 0.89 GB and 0.85 GB against 0.84 GB.

Each pull request into `main` times a leg routed with rotors and one with a kite, as a round trip routes them, against `main` on the same runner, and the comparison is posted on the pull request (`benchmark/benchmarks.jl`, run by AirspeedVelocity.jl). The weather there is a small grid of smoothly varying wind and waves, so the times are for comparing two versions, not for the run time of the paper's cases. The test suite checks that what runs per edge and per leg does not allocate (`test/hot_path_checks.jl`).
