// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import type { GeoProjection } from "d3-geo";

/**
 * One outbound corridor of grids.json. Nodes run stage after stage, `laterals` per stage;
 * bit k of `edges` is the edge to row `lateral + k - reach` of the next stage, and of
 * `backward` that edge running more than 90° off the course of the centre line.
 */
export interface Grid {
  stages: number;
  laterals: number;
  reach: number;
  stage_spacing: number;
  lateral_spacing: number;
  lat: number[];
  lon: number[];
  kind: string;
  edges: number[];
  backward: number[];
  row_backward: number[];
}

/** grids.json: the grid of every route the run routes on, keyed by route name. */
export interface GridData {
  fidelity: string;
  git_commit: string;
  weather: string;
  routes: { name: string; label: string }[];
  grids: Record<string, Grid>;
}

/** Open water or unusable. */
export type NodeKind = "w" | "x";

/** An edge from node `from` to node `to` of the next stage. */
export interface Edge {
  from: number;
  to: number;
  backward: boolean;
}

/** Longitude and latitude [deg] of `node`. */
export const position = (grid: Grid, node: number): [number, number] => [grid.lon[node] / 100, grid.lat[node] / 100];

/** Each node as a unit vector from the earth's centre: x to 0° 0°, y to 90° east, z to the north pole. */
export interface UnitVectors {
  x: Float64Array;
  y: Float64Array;
  z: Float64Array;
}

/** Canvas position [px] of each node, and how far it faces the viewer: above 0 on the near side. */
export interface ScreenPoints {
  x: Float64Array;
  y: Float64Array;
  facing: Float64Array;
}

/** Room for the screen points of `count` nodes. */
export const screenPoints = (count: number): ScreenPoints =>
  ({ x: new Float64Array(count), y: new Float64Array(count), facing: new Float64Array(count) });

/** The unit vectors of the nodes of `grid`. */
export function unitVectors(grid: Grid): UnitVectors {
  const count = grid.kind.length;
  const sphere = { x: new Float64Array(count), y: new Float64Array(count), z: new Float64Array(count) };
  for (let node = 0; node < count; node++) {
    const [lon, lat] = position(grid, node).map((degrees) => (degrees * Math.PI) / 180);
    sphere.x[node] = Math.cos(lat) * Math.cos(lon);
    sphere.y[node] = Math.cos(lat) * Math.sin(lon);
    sphere.z[node] = Math.sin(lat);
  }
  return sphere;
}

/**
 * Project `sphere` into `screen` as the orthographic `globe` does, from its first two rotation
 * angles, its scale and its centre.
 */
export function faceGlobe(sphere: UnitVectors, globe: GeoProjection, screen: ScreenPoints) {
  const [lonAngle, latAngle] = globe.rotate().map((degrees) => (-degrees * Math.PI) / 180);
  const [cosLon, sinLon, cosLat, sinLat] = [Math.cos(lonAngle), Math.sin(lonAngle), Math.cos(latAngle), Math.sin(latAngle)];
  const [centreX, centreY] = globe.translate();
  const scale = globe.scale();
  for (let node = 0; node < sphere.x.length; node++) {
    const toFacing = sphere.x[node] * cosLon + sphere.y[node] * sinLon;
    screen.facing[node] = toFacing * cosLat + sphere.z[node] * sinLat;
    screen.x[node] = centreX + scale * (sphere.y[node] * cosLon - sphere.x[node] * sinLon);
    screen.y[node] = centreY - scale * (sphere.z[node] * cosLat - toFacing * sinLat);
  }
}

/**
 * Canvas position [px] where the great circle from node `near` on the near side of `globe` to
 * node `far` behind it meets the globe's edge, from their points in `screen`.
 */
export function horizon({ x, y, facing }: ScreenPoints, near: number, far: number, globe: GeoProjection): [number, number] {
  const share = facing[near] / (facing[near] - facing[far]);
  const [centreX, centreY] = globe.translate();
  const offsetX = x[near] + share * (x[far] - x[near]) - centreX;
  const offsetY = y[near] + share * (y[far] - y[near]) - centreY;
  const stretch = globe.scale() / Math.hypot(offsetX, offsetY);
  return [centreX + stretch * offsetX, centreY + stretch * offsetY];
}

/** The kind of `node`. */
export const kindOf = (grid: Grid, node: number) => grid.kind[node] as NodeKind;

/** The edges the router may take from `node` to the next stage. */
export function edgesFrom(grid: Grid, node: number): Edge[] {
  const result: Edge[] = [];
  for (let step = 0; step <= 2 * grid.reach; step++) {
    if (!(grid.edges[node] & (1 << step))) continue;
    const to = node + grid.laterals + step - grid.reach;
    result.push({ from: node, to, backward: (grid.backward[node] & (1 << step)) !== 0 });
  }
  return result;
}

/** The steps open from `node` to the next stage the ship reaches: forward on the way out, and on the way back, where the router sails the same grid from the port, the edges into `node` reversed. */
export function optionsFrom(grid: Grid, node: number, direction: "out" | "back"): Edge[] {
  if (direction === "out") return edgesFrom(grid, node);
  const options: Edge[] = [];
  const first = node - grid.laterals - grid.reach;
  for (let from = Math.max(first, 0); from <= first + 2 * grid.reach && from < node; from++)
    for (const edge of edgesFrom(grid, from))
      if (edge.to === node) options.push({ from: node, to: from, backward: edge.backward });
  return options;
}

/** The open node of `grid` nearest the point at `lat` and `lon` [deg]. */
export function nearestOpenNode(grid: Grid, lat: number, lon: number): number {
  const shrink = Math.cos((lat * Math.PI) / 180);
  let nearest = -1;
  let least = Infinity;
  for (let node = 0; node < grid.kind.length; node++) {
    if (kindOf(grid, node) !== "w") continue;
    const distance = (grid.lat[node] / 100 - lat) ** 2 + (shrink * (grid.lon[node] / 100 - lon)) ** 2;
    if (distance < least) [least, nearest] = [distance, node];
  }
  return nearest;
}

/** Where `node` lies seen from `centre` on a passage sailed `direction`: stages ahead, and rows to starboard. */
export function seenFrom(grid: Grid, centre: number, node: number, direction: "out" | "back"): [number, number] {
  const sign = direction === "out" ? 1 : -1;
  const stage = (each: number) => Math.floor(each / grid.laterals);
  const turned = (offset: number) => sign * offset || 0;
  return [turned(stage(node) - stage(centre)), turned((node % grid.laterals) - (centre % grid.laterals))];
}

/** The nodes of `grid` from `behind` stages behind `centre` to `ahead` stages ahead of it and at most `half` rows to either side, sailed `direction`. */
export function nodesAround(grid: Grid, centre: number, direction: "out" | "back", behind: number, ahead: number, half: number): number[] {
  const nodes: number[] = [];
  for (let node = 0; node < grid.kind.length; node++) {
    const [along, across] = seenFrom(grid, centre, node, direction);
    if (along >= -behind && along <= ahead && Math.abs(across) <= half) nodes.push(node);
  }
  return nodes;
}

/** Every edge of `grid`. */
export const gridEdges = (grid: Grid): Edge[] => grid.edges.flatMap((_, node) => edgesFrom(grid, node));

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

export interface GridCounts {
  usable: number;
  unusable: number;
  edges: number;
  backwardEdges: number;
  backwardRowSteps: number;
}

/** Node and edge counts of `grid`; row steps count only between usable nodes. */
export function gridCounts(grid: Grid): GridCounts {
  const counts = { usable: 0, unusable: 0, edges: 0, backwardEdges: 0, backwardRowSteps: 0 };
  for (let node = 0; node < grid.kind.length; node++) {
    const kind = kindOf(grid, node);
    if (kind === "x") counts.unusable++;
    else counts.usable++;
    for (const edge of edgesFrom(grid, node)) {
      counts.edges++;
      if (edge.backward) counts.backwardEdges++;
    }
    const next = node + grid.laterals;
    if (grid.row_backward[node] && kind !== "x" && next < grid.kind.length && kindOf(grid, next) !== "x") counts.backwardRowSteps++;
  }
  return counts;
}

/** Longitude and latitude [deg] at the middle of the backward ones of `edges` of `grid`, or undefined if there are none. */
export function foldCentre(grid: Grid, edges: Edge[]): [number, number] | undefined {
  const ends = edges.filter((edge) => edge.backward).flatMap((edge) => [edge.from, edge.to]);
  if (ends.length === 0) return undefined;
  const mean = (values: number[]) => values.reduce((sum, value) => sum + value, 0) / values.length;
  return [mean(ends.map((node) => position(grid, node)[0])), mean(ends.map((node) => position(grid, node)[1]))];
}

/** `count` routes in words: a plain number below a million, else in powers of ten. */
export function formatCount(count: number): string {
  if (count === 0) return "No";
  if (count < 1e6) return Math.round(count).toLocaleString("en");
  const exponent = Math.floor(Math.log10(count));
  return `${(count / 10 ** exponent).toFixed(1)} × 10^${exponent}`;
}
