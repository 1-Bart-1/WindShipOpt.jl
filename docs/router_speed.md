# What the router does for speed

The paper describes the router's method and the approximations that change its answer. This page holds the rest: what the code does only to reach that answer sooner, why each is safe, and what the settings cost to run. The settings themselves are `RouterSettings` in `src/routing.jl` and the grids of the paper's table of grids, solver settings and constants. Unless a section names another case, every figure here is from development runs on the 12 development departures of the 140 m e-ammonia ship to Guadeloupe, on code of 14 and 15 November 2026 (commits 4c05b87 to 2b0e5e5) or earlier, so read them as guidance for the next change and measure again.

## The performance table

The router needs the fuel power of the ship models millions of times, so `PerformanceTable` in `src/performance.jl` solves each rig's best setting once per cell and the router reads the result: over speed through the water, true wind speed at 10 m height, true wind angle and the waves' added resistance, with the rig at its best setting and, for a kite, stowed. The heave and pitch of the launch mast behind the kite's extra launch wind in a sea are tabulated the same way, per metre of significant wave height over speed, peak period and heading. The grids are the paper's; they are the only way the tables change a result.

Building a table shares what its cells have in common. The resistance coefficient of a hull in regular waves does not depend on the sea's peak period, so it is computed once per speed, heading and wave frequency and summed over the spectrum of all sixteen periods. The force of a rig at a trim does not depend on the waves, so the scan over its trims is made once for all eight added resistances. From one added resistance to the next the best trim moves little, so within each family of trims (a wing attached or stalled, a suction sail with its fans off) a few steps from the last one replace a search, where it still needs no more engine output than every scanned trim. A kite flown over rotors or wings has two trims to choose together; those steps move one at a time and can stop short beside a limit of heel, leeway or rudder, so there a simplex search over both follows. The search holds at the limits of heel, leeway and rudder, where the best trim of a slow ship in strong wind often lies. Where the rig pulls the ship alone, it takes the trim with the most thrust to spare. Of about 14,400 cells within 1.2 times the installed power, over wing sails, rotors, a kite and suction sails on the 140 m ship, 11 need over 0.1 % of that power more than a scan of 2,000 trims, against 282 with a search in every cell by Brent's method. In most of those the ship can hold only trims between two of the scanned ones. On four threads two tables take 0.14 s without a rig, 0.58 s with a kite and 0.66 s with rotors, against 1.6, 4.7 and 4.4 s (December 2026). Of about 15,900 cells with a kite over rotors or wings, on the 85 m methanol and 140 m e-ammonia ships, 13 need over 0.1 % of the installed power more than the best trim any search found, against 78 without the simplex search and 11 with it in every cell. It adds about 45 % to the processor time of such a table, and in every cell it would add 130 to 170 % (January 2027).

## Passages on known weather

The cost results let the ship know the weather of its whole passage. Such a passage needs no re-planning, and `src/relay.jl` finds it without the time bins of `route`. At every point it keeps the one passage that is cheapest so far plus still to come, one with the kite up and one with it down. The cost still to come depends on the hour of arrival, and what an hour later adds to it, the cost of lateness, is what the search guesses and then measures:

1. **Guess.** An hour is worth between a quarter and four times the ship's time cost, in nine guesses each 1.4 times the last (`HOUR_GUESSES`). Each guess is followed through on its own and the cheapest passage wins.
2. **Search** (`relay!`). Stage by stage, each node keeps one passage per kite state with its own clock and reads the weather once, at the hour that passage arrives. Sixteen speeds are priced together from tables in single precision, and each course through the node takes its cheapest speed; one the engines cannot quite hold is replaced by the one that uses all their power. The first search covers the whole corridor on every fifth row and hops of two stages, later ones every row and stage within 34 nmi of the last track.
3. **Sail** (`sail_track`). The track is sailed in the simulation that prices every leg (`sail_edge!` and `kite_passage`), which chooses the speed on each edge and when the kite flies. It keeps seven arrivals an hour apart per stage and kite state.
4. **Measure** (`lateness_costs`). Along the track as sailed, what the edges ahead would cost more eight hours later than eight hours earlier gives the cost of lateness at every stage. The next search uses the mean of this and the last value. Steps 2 to 4 repeat until two rounds find nothing cheaper.

A liner's hour is worth what brings it in on time, found by bisection.

What each part is worth, as the mean cost over the best passage known on the development passages with a kite and with rotors [%], each pair of columns from one comparison:

| Part                                        | With: kite | rotors | Without: kite | rotors |
| ------------------------------------------- | ---------: | -----: | ------------: | -----: |
| moving halfway to each measurement          |       0.81 |   0.37 |          1.28 |   1.30 |
| sailing every round, not only the last      |       0.91 |   0.50 |          2.00 |   1.14 |
| several arrivals per stage in the sailing   |       2.00 |   1.14 |          5.58 |   1.65 |
| a second round without a gain before ending |       1.10 |   0.66 |          1.47 |   1.10 |

The guesses, against the cheapest of thirteen from an eighth to eight, on 141 passages through the year, mean excess [%] and the search time over that of the first row:

| Guesses                    | Kite, Houston | Guadeloupe | New York | Rotors, Houston | Guadeloupe | Time |
| -------------------------- | ------------: | ---------: | -------: | --------------: | ---------: | ---: |
| 7, 1/8 to 8, doubling      |          0.67 |       0.41 |     0.23 |            0.47 |       0.30 | 1.00 |
| 7, 0.35 to 2.8, 1.4 apart  |          0.39 |       0.21 |     0.22 |            0.16 |       0.13 | 0.93 |
| 9, 1/4 to 4, 1.4 apart     |          0.22 |       0.09 |     0.04 |            0.06 |       0.04 | 1.22 |
| 11, 0.18 to 5.7, 1.4 apart |          0.02 |       0.08 |     0.01 |            0.00 |       0.04 | 1.54 |

Guesses close together are worth more than a wide range, and the nine are used. Following only the best four of them after one round takes 0.78 of the time of the first row, at 0.26 to 0.41 % on each of these; the search does without that extra rule. Restarts around the best passage, a parabola through the costs of three speeds, a limit on the cost of lateness and three prices of an hour in the sailing changed nothing measurable, so the search has none of them.

Storms are where a passage is most easily lost, and four parts are there for them:

- **The first track is a candidate itself**, since the searches near it can end in weather no speed gets through.
- **Outrunning.** Where a storm stops the first search of any guess, or makes its track impossible to sail, two more guesses hurry the ship, at 5.7 and 8 times its time cost (`OUTRUNNING_GUESSES`).
- **Waiting in port.** While a search is stopped, the ship also considers leaving six hours later, up to three days, and takes the cheapest of these departures. Where none gets through it waits on, up to the 1200 h of the longest passage, for the first that does: with its one 800 m² rotor out of service, the 140 m ship leaving Rotterdam on 10 March 2019 waits 108 h.
- **Closer guesses.** The departure chosen is searched again from ten guesses halfway between the others (`CLOSER_GUESSES`), because in a storm guesses that differ little can end on quite different routes.

What each is worth, on the departures the settings were chosen on. A storm stopped a search on 34 of 240 passages to New York and Houston:

| Part                         | Passages                     | Excess cost measured [%]   | Without | With | Search time |
| ---------------------------- | ---------------------------- | -------------------------- | ------: | ---: | ----------: |
| first track a candidate      | 24 to New York, kite         | largest                    |    11.6 |  1.2 |             |
| outrunning                   | 34 stopped                   | largest, of 13 guesses     |      18 |  0.8 |             |
| waiting while any is stopped | 240 to New York and Houston  | largest, rotors            |      50 |  1.3 |         1.6 |
| closer guesses               | 20 stopped, kite             | mean                       |    0.51 | 0.19 |         1.2 |
| closer guesses               | 6 stopped to New York, rotors | mean                      |    0.19 | 0.00 |         1.2 |

Without waiting, here, means waiting only where no guess reaches port; that cost up to 16 % with a kite, 10 % without a rig and 5 % with wing sails, and 1.3 % is the largest excess left with any rig. The search times are ratios, for waiting over all 240 passages and for closer guesses over the stopped ones.

Variants that were not taken: two more patient guesses gained nothing; closer guesses at every departure considered left 0.12 % with a kite, for 1.6 times the search time; steps of twelve hours in port take 1.27 times but miss up to 3.6 %; and where no search is stopped, free choice of the departure within two days gained 0.0 to 0.1 % on 15 passages.

The width searched near a track is a distance and not a number of rows, so that a finer grid searches the same sea. With twelve rows at any spacing, a grid twice as fine cost up to 6 % more on single passages.

These passages run on a corridor a quarter as coarse as that of `route`, stages 11.25 nmi and rows 2.8 nmi apart (`KNOWN_WEATHER_SCALE`), as a relay launches, lands and changes speed at stages alone, which costs a kite more than the other rigs. With an earlier form of this search, 48 kite passages to New York and Houston cost 2.1 % over the best known with stages 22.5 nmi apart, 0.7 % at 11.25 nmi and 0.8 % at 5.6 nmi.

How far its passages are from the best ones was measured at commit 7c668118 on 12 random departures that no setting was chosen on, out and back to Guadeloupe, Houston and New York, 288 passages of the 140 m e-ammonia ship. The best passage is the cheapest of this search, the planner of `main` on the same performance tables, this same search made harder, from 17 guesses on a grid twice as fine with random improvement of its two best tracks, improvement of `main`'s track and, for no rig, kite and rotors to Guadeloupe and Houston, the tracks of the search of #834, which took one of its starts from an earlier version of this router. All are costed by one simulation that samples the weather along each edge twice as finely. The excess cost [%], mean and largest over 24 passages each, is therefore a lower bound: the first and the last of these share this method, all share its ship model and weather, and every one may miss the same passage:

| Rig        | Guadeloupe | Houston    | New York   | `main`: Guadeloupe | Houston     | New York    |
| ---------- | ---------: | ---------: | ---------: | -----------------: | ----------: | ----------: |
| none       | 0.30 / 0.4 | 0.22 / 0.6 | 0.02 / 0.1 |         1.56 / 2.4 |  1.16 / 3.4 |  1.43 / 4.2 |
| kite       | 1.10 / 4.0 | 2.16 / 6.2 | 1.04 / 3.5 |        5.13 / 24.1 | 7.19 / 31.5 | 8.43 / 57.7 |
| wing sails | 0.48 / 2.9 | 0.39 / 1.9 | 0.37 / 2.9 |         1.63 / 5.0 |  1.97 / 8.5 |  2.24 / 8.1 |
| rotors     | 1.26 / 6.1 | 1.36 / 4.1 | 0.49 / 2.5 |        3.92 / 10.6 | 3.85 / 12.2 | 2.82 / 12.7 |

On the finer sampling six of `main`'s 288 passages, two without a rig and four with a kite, meet weather the engines cannot hold; they are left out. None of this search's do. The error of a saving, as the saving found less that of the best passages, with its standard error over the 12 departures [points]. As wing sails have no tracks from #834, the last two columns leave those out for every rig:

| Route      | Kite         | Wing sails   | Rotors       | Kite less rotors | Kite less wings | Less rotors, same reference | Less wings, same reference |
| ---------- | -----------: | -----------: | -----------: | ---------------: | --------------: | --------------------------: | -------------------------: |
| Guadeloupe | −0.74 ± 0.18 | −0.16 ± 0.07 | −0.72 ± 0.16 |     −0.01 ± 0.22 |    −0.58 ± 0.22 |                −0.13 ± 0.07 |               −0.07 ± 0.09 |
| Houston    | −1.39 ± 0.18 | −0.17 ± 0.06 | −0.94 ± 0.19 |     −0.45 ± 0.27 |    −1.22 ± 0.21 |                −0.19 ± 0.20 |               −0.37 ± 0.18 |
| New York   | −0.74 ± 0.18 | −0.24 ± 0.13 | −0.34 ± 0.09 |     −0.40 ± 0.21 |    −0.49 ± 0.19 |                −0.40 ± 0.21 |               −0.49 ± 0.19 |

So the search understates every rig's saving, the kite's most. On the 96 passages to Houston on departures that settings were chosen on, the mean excess is 0.29 % without a rig, 2.33 % with a kite, 0.67 % with wing sails and 1.68 % with rotors. There the coarser sampling hid a storm on three: two with wing sails that the engines cannot hold on the finer one, left out of that mean, and one with a kite that costs 13 % more on it than planned.

More of the same search does not remove the rest. On the independent departures nine guesses cost 0.03 % more than thirteen. Settling the cheapest passage once more on a finer grid, on the Houston departures used for tuning, gained 0.15 % with a kite, 0.22 % with wing sails and 0.05 % with rotors, so it left the gap between kite and wing sails as it was and is not done. Charging nothing for lateness at the last stage, in port, in the sailing step alone or in the searches too, made the passages 0.07 % and 0.12 % more expensive on average on 26 tuning passages, so the charge fades there as at any other stage.

By `scripts/router_gate.jl` at the same commit, against a grid twice as fine and extrapolated from the two, every saving moves by less than 1.0 points, within the 3 allowed. One gap misses its limit of 1 point: kite less wing sails to New York, by −1.10, where one of the twelve kite round trips moves by −5.1 points. That grid takes 3.2 times the processor time.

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
