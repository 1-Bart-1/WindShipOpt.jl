# WindShipOpt.jl

> **Work in progress.** The model, its inputs and the paper are still changing, and the numbers in this repository are drafts that later runs replace. Do not cite or rely on them yet.

Design optimisation of wind-assisted coasters for long ocean routes. It compares towing kites, wing sails and Flettner rotors, with suction sails and the rigid VTOL kite beside them, alone or combined, on cargo ships from coasters to Megamax container ships, on VLSFO, e-methanol or e-ammonia, with weather routing on every voyage. The figure of merit is the cost per tonne-kilometre of the transport service.

## Model chain

1. **Hull**: Holtrop–Mennen (1984) calm-water resistance, with Kijima side-force slope and slender-body induced drag for leeway.
2. **Rig**: rigid wings and suction sails via a lifting-line polar and Flettner rotors via fitted coefficients, with array interference; kite via a quasi-steady crosswind model without reeling, with pattern centre, width, heading and angle of attack optimised per wind; all limited by heel and leeway.
3. **Propulsion**: actuator-disk propeller with a viscous loss factor; a diesel engine on VLSFO, diesel-electric gensets on e-methanol or a dual-fuel engine on e-ammonia, each with a part-load efficiency curve.
4. **Performance table**: required thrust over (speed, 10 m wind, true wind angle), kite flown and stowed, plus added resistance over (speed, peak period, wave heading), per design.
5. **Routing**: forward dynamic programming over (stage, lateral node, arrival time) in a corridor, minimising fuel cost plus time cost.
6. **Economics**: capital annuity, crew, maintenance, port calls and cargo interest; the time cost per hour makes the per-voyage optimum the per-tonne-km optimum.

Every number the model assumes, with its sensitivity range and the reason for it, is in [`data/assumptions.yaml`](data/assumptions.yaml).

## Running the paper

The paper's results come from `paper` in `scripts/paper.jl`, as a draft run (fast, marked as a draft) or a final run (a clean tree on a pushed commit). [`docs/paper_runs.md`](docs/paper_runs.md) says how a run is kept and how to rerun only what a change made out of date; [`docs/router_speed.md`](docs/router_speed.md) says what the router does only for speed and what its settings cost. Results land in `output/runs/<start time>/`, and the figures and tables in `paper/`.

**On a workstation.** Install Julia with [juliaup](https://github.com/JuliaLang/juliaup), then:

```bash
./bin/install          # the Julia version and packages this repo is on
./bin/weather          # ERA5 and NOAA forecasts from public stores, no account; some hours, resumable
cd scripts && julia +$(../bin/julia_version) --project=. -t auto -e 'include("paper.jl"); paper(; fidelity=:draft)'
```

A final run takes days on a workstation, so it belongs on the box or a cluster.

**On the box**, the project's shared server, the weather and the store of routed round trips already exist: link them into the checkout with `ln -s /var/lib/windship/era5 era5` and `ln -s /var/lib/windship/output output`, then start `paper` as above. Runs there share the store, so a later run reuses every round trip an earlier one routed.

**On DelftBlue**, TU Delft's cluster, a run needs only a NetID: [`docs/paper_runs.md`](docs/paper_runs.md#runs-on-a-slurm-cluster) has the setup and how to submit, watch and keep a run.

To try the model on one ship without the paper: `./bin/run_julia scripts/compare_designs.jl`.

## Companion site

`site/` is the paper's companion website. It tells the extended abstract's story in screens that snap from one to the next, each carried by a figure, an animation or a replay: the question, with what a zero-emission fuel does to the fuel bill and how far apart published savings lie; the model, with the routed rigs drawn in 3D and a wind dial that turns each rig's pull, gathered from the routed passages, around the ship; one routed passage replayed beside the same ship without a rig, with the fuel energy each rig saves on it; the answer, a map of the cheapest rig per ship and route under the paper's advice; what the rigs are worth to shipping; and what the answer rests on, the goals beside what is known today with the few inputs that move it most. Its words and the numbers it quotes come from the paper's own generated numbers, `paper/sections/numbers.tex`, read when the site is built. On a phone the 3D views show one rig at a time.

Behind a button follows the explorer: a reader picks a ship, a route and a fuel, changes the prices and rig goals, and sees each rig's best size and what it saves against the same ship on e-ammonia and on fuel oil. Each input marks when it differs from the paper's value and has a button that sets it back, and one button sets back all of them. It evaluates the model's own cost formulas, recorded over those inputs, on the voyages the class study routed, so no cost formula is written twice and the site routes nothing of its own. It offers only inputs that change what a voyage costs, over their range in the paper, and fuel and carbon prices, which shift the ship's speed, only by a moderate change. Last, for the expert, come the router's grid, every routed passage of every rig and size, and how far to trust a recosted input. A full paper run writes the site's data into its run directory at its end; `paper(:site; fidelity)` packs them again from the run in use.

The site is published at <https://1-bart-1.github.io/WindShipOpt.jl/>, built from the run the paper's results name: on every change to `site/` or to that run, a workflow downloads the run from its GitHub release (`docs/paper_runs.md`) and deploys the site, which names the run's commit and fidelity. Until that run has a release, the workflow leaves the site as it is and says so in its summary. Built locally, it reads its data from the newest final run, or from the newest draft run until there is one; `RUN_DIRECTORY=<path>` picks another run. With Node.js 20.19, or 22.12 or later:

```bash
./bin/explorer              # http://localhost:5173
npm --prefix site test      # fails where the site and the model disagree at the paper's inputs or changed ones
npm --prefix site run build # static site in site/dist
```

The passages are the round trips the wind angle step routes: the passage figure's ship without a rig and with the reference size of the kite, the wing sails and the rotors on every route and every sampled departure, with the state of the ship and rig at each point the router sailed. A build without such a run leaves them out.

`replay.html` shows one of those passages alone, full screen in a frame for a video, landscape 16:9 or square 1:1: the ship on the globe in the moving wind field beside the same ship without a rig, the ship and its rig, and the speed, thrust and fuel power along the way, under a title and a caption naming the route, the ship, its fuel and the fuel energy the rig saves on that passage, and the run, its fidelity and commit at its foot. Its controls pick the rig, route, departure, direction, playback speed and frame, and hide while it plays; its address keeps them, so a link opens the same replay, and `autoplay=1` plays it on opening. `npm --prefix site run record -- '<that address query>' [<file.mp4>]` records it frame by frame in headless Chrome or Chromium (`CHROME=<path>` picks one) and encodes it with ffmpeg, 1080 pixels high.

Either page shows what its run's data holds: a part the data lacks or cannot draw, as in a run older than the site, is left out or replaced by a note, and the explorer names the commit the site is built at where it is not the run's.

## Status

Runs on ERA5 wind and waves when `era5/atlantic_wide/` exists, otherwise on synthetic weather. Not in the model: currents, batteries with regeneration, a coastline finer than the ERA5 grid, an outer design optimiser.

## Licence

Everything here is © 2026 Bart van de Lint under the [GNU Affero General Public License v3.0 or later](LICENSES/AGPL-3.0-or-later.txt): the code, the paper, the data notes and the inputs. A few files belong to others and keep their own licence: the TeX Gyre Termes fonts in `data/fonts/` (LPPL 1.3c or later), the tables taken from the Fourth IMO GHG Study 2020 in `data/market/` (all rights reserved by the IMO), and `bin/reuse_lint` (MIT). The repository follows the [REUSE specification](https://reuse.software): every file's copyright and licence is in its header or in [`REUSE.toml`](REUSE.toml), the licence texts are in [`LICENSES/`](LICENSES/), and `./bin/reuse_lint` checks it.
