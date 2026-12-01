# Changelog

## Unreleased

### Added

- The companion site's replay page, `site/replay.html`: one routed passage of the kite ship full screen in a 16:9 or 1:1 frame for a video, with the fuel energy the kite saves on it, and `npm --prefix site run record` to record it to an mp4. The passage files record each leg's fuel energy and the ship's fuel.
- `WindShipOpt.cycle_wear_cost(rig, assumptions)`: what one kite launch and landing wears out of the kite, the part of `cycle_cost` beyond crew and turn.
- `Ship(design, assumptions; courses=Float64[])` builds a ship whose kite flies no course, so it is priced and weighed without computing its pattern table; the paper tables price each fleet cell's rig this way.

### Changed

- The companion explorer leaves out inputs its run's data lacks and replaces a part it cannot draw with a note, instead of going blank on data older than the site; it builds without explorer data and then still shows the routed passages.
- BREAKING: the assumption `kite_min_turn_radius` is replaced by `kite_turn_loss_radius` (1.05 spans, 0.95 to 1.2): a soft kite's lift in a turn of radius R is its polar's times 1 - (R_L/R)^4, fitted to steady circles of the TU Delft V3 kite in V3Kite.jl, and the pattern search chooses each pattern's turn radius against that loss. `KiteModel` gains `lift_loss_radius`, `SteeringPattern` gains `turn_radius` and a steered search runs over six parameters. Kite results change.
- BREAKING: `ShipDesign` no longer takes `kite_aspect_ratio`; a design's kite flies the aspect ratio of the assumption `kite_aspect_ratio`, which `with_value` or `with_kite_aspect_ratio` changes. `WindShipOpt.kite_aspect_ratio(design, assumptions)` is gone with it.
- BREAKING: `form_factor`, `return_corridor`, `jonswap` and `added_resistance` are no longer exported; call them as `WindShipOpt.<name>`.
- `with_changed` refuses a change naming a field the object does not have.
