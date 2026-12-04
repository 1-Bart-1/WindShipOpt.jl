// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { figureStyle } from "../paper";
import { kindOf, type Grid } from "./grid";

/** What the router's search held at a node: not reached, pruned, kept with no estimate onward, or kept with its excess. */
export type NodeLevel = "unreached" | "pruned" | "unestimated" | "kept";

/** The digits of the two-character code of each water node in a leg's `search`, as passages_data.jl writes them. */
const DIGITS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";

/** The search a leg's router made over `grid`, per node; nodes the grid cannot use are "unreached". */
export interface NodeSearch {
  level: NodeLevel[];
  /** least cost of a passage through each kept node above that of the passage found [%]; NaN elsewhere */
  excess: Float64Array;
  /** greatest excess [%] the search kept a state at, or the greatest excess where it searched every state */
  top: number;
  /** least excess [%], at most 0 */
  bottom: number;
}

/** The excess [%] of code `code` from 3 on: tenths of a percent above -20 %. */
const codeExcess = (code: number) => (code - 3 - 200) / 10;

/** The greatest excess a search records [%], standing for that or more. */
export const EXCESS_CEILING = codeExcess(DIGITS.length ** 2 - 1);

/** The search of a leg over `grid` from its `search` codes, one per water node stage after stage, and the `limit` [%] it pruned at. */
export function readSearch(grid: Grid, search: string, limit: number | null): NodeSearch {
  const count = grid.kind.length;
  const level: NodeLevel[] = new Array(count).fill("unreached");
  const excess = new Float64Array(count).fill(NaN);
  let position = 0;
  for (let node = 0; node < count; node++) {
    if (kindOf(grid, node) !== "w") continue;
    const code = DIGITS.indexOf(search[position]) * DIGITS.length + DIGITS.indexOf(search[position + 1]);
    position += 2;
    level[node] = (["unreached", "pruned", "unestimated"] as const)[code] ?? "kept";
    if (code < 3) continue;
    excess[node] = codeExcess(code);
  }
  if (position !== search.length) throw new Error(`the search holds ${search.length / 2} nodes, the grid has ${position / 2} water nodes`);
  const kept = excess.filter((value) => !Number.isNaN(value));
  return { level, excess, top: limit ?? Math.max(...kept, 0), bottom: Math.min(0, ...kept) };
}

/** The colour of excess `value` [%] on the figure theme's excess map from `bottom` to `top`, on a square-root scale as the paper's figure. */
export function excessColour(value: number, bottom: number, top: number): string {
  const stops = figureStyle.colour_maps.excess;
  const share = Math.sqrt(Math.min(Math.max((value - bottom) / (top - bottom), 0), 1));
  const place = share * (stops.length - 1);
  const low = Math.min(Math.floor(place), stops.length - 2);
  const mix = (channel: number) => {
    const from = parseInt(stops[low].slice(1 + 2 * channel, 3 + 2 * channel), 16);
    const to = parseInt(stops[low + 1].slice(1 + 2 * channel, 3 + 2 * channel), 16);
    return Math.round(from + (place - low) * (to - from)).toString(16).padStart(2, "0");
  };
  return `#${mix(0)}${mix(1)}${mix(2)}`;
}

/** The 10 m wind a leg met at the router's nodes: from each stage's first lateral, counted from 0, every `rows` laterals [0.1 m/s]. */
export interface NodeWinds {
  rows: number;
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

/** The winds of `winds` at the water nodes of `grid` of the stages from `first` to `last`. */
export function windsAt(grid: Grid, winds: NodeWinds, first: number, last: number): NodeWind[] {
  const arrows: NodeWind[] = [];
  for (let stage = Math.max(first, 0); stage <= Math.min(last, grid.stages - 1); stage++) {
    winds.east[stage].forEach((east, k) => {
      const node = stage * grid.laterals + winds.from[stage] + k * winds.rows;
      if (kindOf(grid, node) === "w") arrows.push({ node, east: east / 10, north: winds.north[stage][k] / 10 });
    });
  }
  return arrows;
}
