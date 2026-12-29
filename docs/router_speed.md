# What the router does for speed

The paper describes the router's method and the approximations that change its answer. This page holds the rest: what the code does only to reach that answer sooner, why each is safe, and what the settings cost to run. The settings themselves are `RouterSettings` in `src/routing.jl` and the grids of the paper's table of grids, solver settings and constants. Unless a section says otherwise, every figure here is from development runs on the 12 development departures of the 140 m e-ammonia ship to Guadeloupe unless another case is named, on code of 14 and 15 November 2026 (commits 4c05b87 to 2b0e5e5) or earlier, so read them as guidance for the next change and measure again.

## The performance table

The router needs the fuel power of the ship models millions of times, so `PerformanceTable` in `src/performance.jl` solves each rig's best setting once per cell and the router reads the result: over speed through the water, true wind speed at 10 m height, true wind angle and the waves' added resistance, with the rig at its best setting and, for a kite, stowed. The heave and pitch of the launch mast behind the kite's extra launch wind in a sea are tabulated the same way, per metre of significant wave height over speed, peak period and heading. The grids are the paper's; they are the only way the tables change a result.

Building a table shares what its cells have in common. The resistance coefficient of a hull in regular waves does not depend on the sea's peak period, so it is computed once per speed, heading and wave frequency and summed over the spectrum of all sixteen periods. The force of a rig at a trim does not depend on the waves, so the scan over its trims is made once for all eight added resistances. From one added resistance to the next the best trim moves little, so within each family of trims (a wing attached or stalled, a suction sail with its fans off) a few steps from the last one replace a search, where it still needs no more engine output than every scanned trim. The search holds at the limits of heel, leeway and rudder, where the best trim of a slow ship in strong wind often lies. Where the rig pulls the ship alone, it takes the trim with the most thrust to spare. Of about 14,400 cells within 1.2 times the installed power, over wing sails, rotors, a kite and suction sails on the 140 m ship, 11 need over 0.1 % of that power more than a scan of 2,000 trims, against 282 with a search in every cell by Brent's method. In most of those the ship can hold only trims between two of the scanned ones. On four threads two tables take 0.14 s without a rig, 0.58 s with a kite and 0.66 s with rotors, against 1.6, 4.7 and 4.4 s (December 2026).

## Passages on known weather

Every result but those on forecasts lets the ship know the weather of its whole passage. Such a passage needs no re-planning, and `src/relay.jl` finds it without the time bins of `route`:

1. **Relay.** Stage by stage, each node keeps one passage per kite state, a baton, with its own clock: it reads the weather once, at the hour its cheapest passage arrives. Sixteen speeds are priced together from tables in single precision, and each course through the node takes its cheapest speed. A speed the engines cannot quite hold is replaced by the one that uses all their power: rounding down to the next of the sixteen instead turned ships away from storms they could cross slowly. A relay over the whole corridor, on every fifth row and hops of two stages, takes about 40 ms, or 70 ms with a kite.
2. **Price of a delay.** One passage per node has to weigh a cheap late arrival against a dear early one. Each stage has a price for an hour: what the edges ahead would cost more, sailed eight hours later rather than eight hours earlier, along the last track.
3. **Lanes.** Further relays keep every stage and row but only 12, then 6 rows to either side of the last track.
4. **Sailing.** Each track is sailed in the simulation that prices every leg (`sail_edge!` and `kite_passage`), which chooses the speed on each edge and when the kite flies. At its best effort it keeps thirteen arrivals an hour apart per stage and kite state, since the cheapest arrival at one stage is often not the start of the cheapest passage, and leaves each at the speed that is cheapest at three prices of an hour.
5. **Starts.** Five relays start with an hour worth 0.4 to 2.5 times the ship's time cost; the three cheapest are refined, and the best is refined again at three other prices. A single start misses the kite's best weather most often.

A liner's hour is worth what brings it in on time, found by bisection. A gale at departure holds the ship in port six hours at a time.

These passages run on a corridor a quarter as coarse as that of `route`, stages 11.25 nmi and rows 2.8 nmi apart (`KNOWN_WEATHER_SCALE`). A relay launches, lands and changes speed at stages alone, which costs a kite more than the other rigs. On 48 kite passages to New York and Houston the cost stays 2.1 % above the best known with stages 22.5 nmi apart, 0.7 % at 11.25 nmi and 0.8 % at 5.6 nmi; more starts, wider lanes or more relays at 22.5 nmi leave it at 1.6 % or more.

On the full check (every rig, the 140 m ship to Guadeloupe, Houston, New York and Bilbao and the Kamsarmax to Tubarão, 12 departures each), against a grid twice as fine again, no saving moves by more than 0.35 points and no gap between two rigs by more than 0.63, and every case is completed. Over its 240 round trips the cost is on average 0.1 % above the cheapest any run of either search found without a rig, 0.3 % with the kite and with wing sails and 0.1 % with rotors; the planner on forecasts, given the true weather, stays 1.3, 2.8, 1.3 and 1.6 % above it. The check took 0.83 thousand processor seconds against 8.8 thousand with that planner. The gain is smallest on the development case: tables and twelve round trips to Guadeloupe take 5.7 s without a rig, 16.6 s with the kite and 12.5 s with rotors, against 13.6, 42.2 and 35.3 s (four threads, quiet shared machine, December 2026).

Two ways to save a further quarter were rejected because the kite alone paid for them. Whole-corridor relays on 90 nmi hops raised its excess cost from 0.7 to 1.6 %. Sailing each track with seven arrivals and one price of an hour lowered its saving on all five routes and moved its gap to the rotors by up to 1.2 points.

A relay reads the weather only at the ends of an edge. On corridors with stages over 200 nmi apart, where that misjudges a kite by several per cent, `route` plans instead; on so few nodes it is quick.

What else was tried, on twelve passages of the development case with stages 45 nmi apart, scored by the same simulation as the excess cost [%] over the best passage then known (three starts for the relay and the bending, before the final sailing kept several arrivals):

| Search                                              | No rig | Kite | Rotors | ms a leg, kite |
| --------------------------------------------------- | -----: | ---: | -----: | -------------: |
| relay                                               |   0.07 | 1.13 |   0.55 |            711 |
| bending a track downhill                            |   0.27 | 6.35 |   2.92 |           1135 |
| sampling smooth tracks and keeping the best         |   0.18 | 7.95 |   8.02 |           1105 |
| labels in space and time, 12 h apart                |   1.04 | 9.83 |  12.16 |           2268 |

These were timed under load, so only the large differences count. The kite separates the kinds: when it can launch depends on the hour, so its cost has many valleys, and a search that follows one track ends in the nearest.

## Skipping states by the cost to go

This and the sections below are about `route` and the planner on forecasts, which planned passages on known weather too when these measurements were made.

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

## Where one round trip's time goes

Profiled warm on one thread on 22 November 2026, one round trip of the development case takes 8 to 10 s with rotors and 17 to 24 s with a kite, by departure. Half of it is the final pass along the path found, which tries every speed on time bins of a quarter hour, and the search and the cost to go take about a quarter each. In all three the time goes to the points sampled along the edges. Interpolating the weather and setting the sea state on the edge's course takes 35 to 40 % of the round trip, and finding the speed the engines hold at each point 35 % with rotors and 45 % with a kite. A speed the engines cannot hold is tried from the commanded speed down, 2.0 speeds per point on average with rotors and 3.7 with a kite. The weather reads are bound by arithmetic, not by memory: points near the last one, as the router reads them, take 170 ns for wind and waves, against 370 ns at random points, so storing the variables of a cell side by side would gain little. The lookup of the performance table already works on its four values at once.

Two things the profile showed are done once now, and give the same routes to the last bit on 54 round trips (four rigs to Guadeloupe over the 12 departures, the kite and the rotors to Houston over three):

- **The land check of the weather grid** found the nearest cell by building two arrays the length of the grid's axes on every call, and checked the small islands first. It now steps to the nearest cell and reads the grid before the islands. Re-planning checks every edge of its grid against land, so this was a tenth of a round trip with rotors, and 2.4 GB of the 2.75 GB a round trip allocated.
- **The fuels at an edge's first point** are kept for every speed commanded from that node at that time, with the kite aloft and down, where the same speed was looked up there again for each. That leaves a kite 12 % fewer lookups of the table per round trip and rotors 6 %.

A round trip now allocates 0.35 GB in 4 thousand allocations, against 2.75 GB in 2.85 million. Routing the 54 round trips on 4 threads took 215 s against 283 s, with garbage collection 1 % of the time against 5 %, on a shared machine whose load changed during the runs. On one thread the gain is 5 to 10 %, too close to the noise of the shared machine to state more firmly.

The arithmetic at each sampled point is lighter too, which moves results only by rounding: on the 36 development round trips no cost changes by more than 7 parts in 10^15. A lookup in the performance table finds its interval from a list of equal steps no wider than the narrowest interval and multiplies by the interval's reciprocal width, where it divided three times and walked the doubling knots of the added resistance one by one. Each routing speed keeps its propeller's constants, so the power delivered to the propeller needs no division. The weather sample multiplies by reciprocal grid spacings and divides by its weights only next to land. The kite's wind aloft takes one logarithm where it took two and searched the heights twice. The wind angle on a course takes one sine and cosine, where it took that pair twice. A speed whose table cell the engines cannot power is ruled out before the waves' added resistance is read. A leg routed with the kite now takes 0.89 times the processor time of the leg before, and one with rotors 0.93 times. These are medians of four pairs on one core of the shared machine, in the same process before and after. Allocation is unchanged.

The final pass still tries every speed on quarter-hour bins, but only within 6 h of the search's timing, where it searched 24 h either side. Its share of the routing time of one round trip to Guadeloupe (departure 2016 h, profiled warm) falls from 51 % to 18 % with the kite and from 51 % to 19 % with rotors. On the lean full check (every rig, the 140 m ship on four routes and the Kamsarmax to Tubarão, 20 cases), against the 24 h pass, no saving moves by more than 0.83 points and no gap between two rigs by more than 0.83, both on the Bilbao kite; every case the reference completes is completed. The check took 9.6 thousand processor seconds against 17.7 thousand for the 24 h pass, in runs on the shared machine at different loads. Trying only two speeds either side of the search's speed as well saved a few per cent more but moved the Houston kite's gap to rotors by 1.5 points, and four either side still by 0.98, so every speed stays.

The search for the speed held at a point skips, on an edge begun with the kite down, every speed whose table cell the engines cannot power with the kite stowed, before reading the table there. Such an edge takes the fastest speed it holds with the kite stowed, and a flying kite only where no speed holds stowed, so the speeds a flying kite could hold above it were read for nothing; where no speed holds stowed, a second pass finds the fastest a flying kite holds. The held speed is the same as before at every call, over the 47 million calls of one round trip to Guadeloupe (departure 4032 h) with the kite and with rotors. On that round trip, with the search commanding every eighth speed, the table is read 1.32 times per point with the kite, where it was 1.90, and 1.30 times with rotors as before; counting the speeds ruled out without reading it, 1.77 and 1.30 speeds per point, where they were 3.45 and 2.53. Over the calls of one leg, recorded and replayed in the same process while the search still commanded every fourth speed, the search takes 0.74 to 0.76 times as long with the kite and 0.94 to 0.98 times with rotors, allocating nothing either way.

## A coarser search

The planner on forecasts already plans coarse to fine. Each plan keeps every stage and row for 240 nmi ahead of the ship and sparser rows beyond, and the ship re-plans once it has sailed the near part. On the 14-day kite passage to Guadeloupe leaving at 2016 h it plans 17 times, each on 140 to 437 of the corridor's 10,884 nodes, and the search keeps 10 to 80 states per stage. A coarse pass over the whole corridor with a fine band around its path would therefore save little, and taking the search limit from a coarser corridor was already rejected (above). After the final pass was cut to 6 h, a profile of two round trips with the kite and with rotors puts 37 to 43 % of the routing time in the cost to go, 33 % in the search and 18.5 % in the final pass.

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
