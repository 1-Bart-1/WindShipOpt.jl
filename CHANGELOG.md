# Changelog

## Unreleased

### Added

- `WindShipOpt.cycle_wear_cost(rig, assumptions)`: what one kite launch and landing wears out of the kite, the part of `cycle_cost` beyond crew and turn.
- `WindShipOpt.SEARCH_RUNS`, a scoped value: the kite's flight-pattern search restarts its Nelder-Mead run from the last minimum until a run finds nothing lower, at most this many runs. It is 1 by default, as before, so results do not change; `with(WindShipOpt.SEARCH_RUNS => 16) do ... end` searches to convergence, and the pattern tables are cached per value.
- `Ship(design, assumptions; courses=Float64[])` builds a ship whose kite flies no course, so it is priced and weighed without computing its pattern table; the paper tables price each fleet cell's rig this way.

### Changed

- BREAKING: a ram-air canopy keeps the SkySails kite's proportions at every size, `canopy_chord_cells` (16, 9 to 18) cells across its chord, replacing the fixed `canopy_cell_width` and `canopy_structure_chord`, so every kite sews 4.3 m^2 of cloth per projected m^2 and costs the surveyed price. Its cloth stays at `canopy_cloth_weight` while aged cloth keeps `canopy_cloth_margin` (3, 2.4 to 3.7) times the peak tension near the leading edge, and grows heavier in proportion past it (`WindShipOpt.cloth_weight`); `canopy_skin_radius` becomes `canopy_skin_radius_ratio`, with the new `canopy_leading_edge_pressure_ratio` and `canopy_cloth_uv_loss`. Cloth is priced at a series maker's price, `canopy_cloth_series_ratio` (0.6) times the retail line. The 3,200 m^2 kite's canopy falls from 1.10 to 0.52 kg/m^2 and from USD 330 to 170 per projected m^2; kite results change.
- BREAKING: the assumption `kite_min_turn_radius` is replaced by `kite_turn_loss_radius` (1.05 spans, 0.95 to 1.2): a soft kite's lift in a turn of radius R is its polar's times 1 - (R_L/R)^4, fitted to steady circles of the TU Delft V3 kite in V3Kite.jl, and the pattern search chooses each pattern's turn radius against that loss. `KiteModel` gains `lift_loss_radius`, `SteeringPattern` gains `turn_radius` and a steered search runs over six parameters. Kite results change.
- BREAKING: `ShipDesign` no longer takes `kite_aspect_ratio`; a design's kite flies the aspect ratio of the assumption `kite_aspect_ratio`, which `with_value` or `with_kite_aspect_ratio` changes. `WindShipOpt.kite_aspect_ratio(design, assumptions)` is gone with it.
- BREAKING: `form_factor`, `return_corridor`, `jonswap` and `added_resistance` are no longer exported; call them as `WindShipOpt.<name>`.
- `with_changed` refuses a change naming a field the object does not have.
