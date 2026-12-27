// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

/**
 * The grid of the router's first plan in one direction of a route. Nodes run stage after stage, `laterals` per stage;
 * bit k of `edges` is the edge to row `lateral + k - reach` of the next stage.
 */
export interface Grid {
  stages: number;
  laterals: number;
  reach: number;
  /** distance between the rows [nmi] */
  lateral_spacing: number;
  lat: number[];
  lon: number[];
  kind: string;
  edges: number[];
}

/** grids.json: the grids out and back of every route the run routes on, keyed by route name. */
export interface GridData {
  grids: Record<string, { out: Grid; back: Grid }>;
}

/** Open water or unusable. */
export type NodeKind = "w" | "x";

/** An edge from node `from` to node `to` of the next stage. */
export interface Edge {
  from: number;
  to: number;
}

/** Longitude and latitude [deg] of `node`. */
export const position = (grid: Grid, node: number): [number, number] => [grid.lon[node] / 100, grid.lat[node] / 100];

/** The kind of `node`. */
export const kindOf = (grid: Grid, node: number) => grid.kind[node] as NodeKind;

/** The edges the router may take from `node` to the next stage. */
export function edgesFrom(grid: Grid, node: number): Edge[] {
  const result: Edge[] = [];
  for (let step = 0; step <= 2 * grid.reach; step++) {
    if (!(grid.edges[node] & (1 << step))) continue;
    const to = node + grid.laterals + step - grid.reach;
    result.push({ from: node, to });
  }
  return result;
}

/** Number of paths from each node with `seed` to every node downstream, over the stages from `first` to `last`. */
function pathsForward(grid: Grid, seed: (node: number) => boolean, first: number, last: number): Float64Array {
  const counts = new Float64Array(grid.kind.length);
  for (let node = first * grid.laterals; node < (first + 1) * grid.laterals; node++) if (seed(node)) counts[node] = 1;
  for (let node = first * grid.laterals; node < last * grid.laterals; node++) {
    if (!counts[node]) continue;
    for (const edge of edgesFrom(grid, node)) counts[edge.to] += counts[node];
  }
  return counts;
}

/** Number of paths from every node upstream to the nodes with `seed`, over the stages from `first` to `last`. */
function pathsBackward(grid: Grid, seed: (node: number) => boolean, first: number, last: number): Float64Array {
  const counts = new Float64Array(grid.kind.length);
  for (let node = last * grid.laterals; node < (last + 1) * grid.laterals; node++) if (seed(node)) counts[node] = 1;
  for (let node = last * grid.laterals - 1; node >= first * grid.laterals; node--)
    for (const edge of edgesFrom(grid, node)) counts[node] += counts[edge.to];
  return counts;
}

export interface RoutesThrough {
  /** Number of routes from the first stage to the port that pass through the node. */
  count: number;
  /** Every edge on at least one of them. */
  edges: Edge[];
}

/** The routes from the start of `grid` to its port through `node`. */
export function routesThrough(grid: Grid, node: number): RoutesThrough {
  const stage = Math.floor(node / grid.laterals);
  const last = grid.stages - 1;
  const usable = (each: number) => kindOf(grid, each) !== "x";
  const fromStart = pathsForward(grid, usable, 0, stage);
  const toNode = pathsBackward(grid, (each) => each === node, 0, stage);
  const fromNode = pathsForward(grid, (each) => each === node, stage, last);
  const toPort = pathsBackward(grid, usable, stage, last);
  const edges: Edge[] = [];
  const firstOfStage = stage * grid.laterals;
  for (let each = 0; each < last * grid.laterals; each++) {
    const before = each < firstOfStage && fromStart[each] > 0;
    const after = each >= firstOfStage && fromNode[each] > 0;
    if (!before && !after) continue;
    for (const edge of edgesFrom(grid, each)) if (before ? toNode[edge.to] > 0 : toPort[edge.to] > 0) edges.push(edge);
  }
  return { count: fromStart[node] * toPort[node], edges };
}

/** `count` routes in words: a plain number below a million, else in powers of ten. */
export function formatCount(count: number): string {
  if (count === 0) return "No";
  if (count < 1e6) return Math.round(count).toLocaleString("en");
  const exponent = Math.floor(Math.log10(count));
  return `${(count / 10 ** exponent).toFixed(1)} × 10^${exponent}`;
}
