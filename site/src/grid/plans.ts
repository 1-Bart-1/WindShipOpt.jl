// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { figureStyle } from "../paper";
import { kindOf, position, type Grid } from "./grid";

/** How the router planned a leg before it planned along the last path alone. */
export interface LegPlans {
  /** the row, counted from 0, the first plan took at each stage of the route's grid */
  path: number[];
  /** the open nodes [deg ×100] of each band planned after it, in the order planned */
  bands: { lat: number[]; lon: number[] }[];
}

/** The names in the figure theme of the plans on a grid, in the order made. */
export const PLANS = ["ocean_plan", "wide_band", "narrow_band"] as const;

/** The nodes of one plan: longitude and latitude [deg], and what the theme calls the plan. */
export interface PlanNodes {
  name: (typeof PLANS)[number];
  places: [number, number][];
}

/** The open nodes of every plan of `plans`, the first over `grid`. */
export function planNodes(grid: Grid, plans: LegPlans): PlanNodes[] {
  const ocean = [...grid.kind].flatMap((kind, node) => (kind === "w" ? [position(grid, node)] : []));
  const bands = plans.bands.map(({ lat, lon }) => lat.map((each, k): [number, number] => [lon[k] / 100, each / 100]));
  return [ocean, ...bands].map((places, k) => ({ name: PLANS[k], places }));
}

/** The colour of the plan `name`. */
export const planColour = (name: PlanNodes["name"]) => figureStyle.colours[name];

/** The nodes of `grid` the first of `plans` took, in the order sailed. */
export const firstPath = (grid: Grid, plans: LegPlans) => plans.path.map((row, stage) => stage * grid.laterals + row);

/** The 10 m wind a leg met at the nodes of the first plan: at each stage from its first row, counted from 0, onward [0.1 m/s]. */
export interface NodeWinds {
  from: number[];
  east: number[][];
  north: number[][];
}

/** One wind arrow at a node: east and north wind [m/s]. */
export interface NodeWind {
  node: number;
  east: number;
  north: number;
}

/** The winds of `winds` at the water nodes of `grid`, of every `every`-th stage and row. */
export function windsAt(grid: Grid, winds: NodeWinds, every: number): NodeWind[] {
  const arrows: NodeWind[] = [];
  for (let stage = 0; stage < grid.stages; stage += every)
    winds.east[stage].forEach((east, k) => {
      const row = winds.from[stage] + k;
      const node = stage * grid.laterals + row;
      if (row % every === 0 && kindOf(grid, node) === "w") arrows.push({ node, east: east / 10, north: winds.north[stage][k] / 10 });
    });
  return arrows;
}
