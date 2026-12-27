// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { gridsPath, passagesDirectory } from "../../data";
import { figureStyle } from "../paper";
import type { PassageIndex, RoutePassages } from "../passages/passages";
import { edgesFrom, type Grid, type GridData } from "./grid";
import { firstPath, planColour, planNodes, PLANS, windsAt } from "./plans";

// Three stages of three rows, open water at nodes 1, 3, 4, 5 and 7.
const grid: Grid = {
  stages: 3,
  laterals: 3,
  reach: 1,
  lateral_spacing: 60,
  lat: [0, 0, 0, 100, 100, 100, 200, 200, 200],
  lon: [-100, 0, 100, -100, 0, 100, -100, 0, 100],
  kind: "xwxwwwxwx",
  edges: [0, 0b111, 0, 0b100, 0b010, 0b001, 0, 0, 0],
};
const plans = { path: [1, 0, 1], bands: [{ lat: [0, 150], lon: [0, -50] }] };

describe("the router's plans of a passage", () => {
  it("place the open nodes of the first plan on its grid and those of a band where it lay", () => {
    expect(planNodes(grid, plans)).toEqual([
      { name: "ocean_plan", places: [[0, 0], [-1, 1], [0, 1], [1, 1], [0, 2]] },
      { name: "wide_band", places: [[0, 0], [-0.5, 1.5]] },
    ]);
    expect(firstPath(grid, plans)).toEqual([1, 3, 7]);
  });

  it("each have a colour and a name of their own in the paper's theme", () => {
    expect(new Set(PLANS.map(planColour)).size).toBe(3);
    expect(PLANS.every((name) => figureStyle.labels[name])).toBe(true);
  });

  it("places each wind on its node and leaves out the rows and stages between and the nodes the plan cannot use", () => {
    const winds = { from: [0, 1, 1], east: [[10, 20], [30], [40, 50]], north: [[-10, -20], [-30], [-40, -50]] };
    expect(windsAt(grid, winds, 1)).toEqual([{ node: 1, east: 2, north: -2 }, { node: 4, east: 3, north: -3 }, { node: 7, east: 4, north: -4 }]);
    expect(windsAt(grid, winds, 2)).toEqual([]);
  });

  const directory = passagesDirectory();
  const grids = gridsPath();
  it.runIf(directory && grids)("follow, in every exported passage, edges of the grid of its route and direction", () => {
    const data: GridData = JSON.parse(readFileSync(grids!, "utf8"));
    const index: PassageIndex = JSON.parse(readFileSync(join(directory!, "passages.json"), "utf8"));
    for (const route of index.routes) {
      const passages: RoutePassages = JSON.parse(readFileSync(join(directory!, `passages-${route.name}.json`), "utf8"));
      for (const leg of passages.legs.filter((each) => each.plans)) {
        const each = data.grids[route.name][leg.direction];
        const path = firstPath(each, leg.plans!);
        expect(path.slice(1).every((to, k) => edgesFrom(each, path[k]).some((edge) => edge.to === to))).toBe(true);
        expect(leg.wind!.from).toHaveLength(each.stages);
      }
    }
  });
});
