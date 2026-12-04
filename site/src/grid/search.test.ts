// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { gridsPath, passagesDirectory } from "../../data";
import { figureStyle } from "../paper";
import type { PassageIndex, RoutePassages } from "../passages/passages";
import type { Grid, GridData } from "./grid";
import { excessColour, readSearch, windsAt } from "./search";

// Three stages of three rows, open water at nodes 1, 3, 4, 5 and 7.
const grid: Grid = {
  stages: 3,
  laterals: 3,
  reach: 1,
  stage_spacing: 90,
  lateral_spacing: 60,
  lat: [0, 0, 0, 100, 100, 100, 200, 200, 200],
  lon: [-100, 0, 100, -100, 0, 100, -100, 0, 100],
  kind: "xwxwwwxwx",
  edges: [0, 0b111, 0, 0b100, 0b010, 0b001, 0, 0, 0],
};

describe("the router's search on a passage", () => {
  it("reads each water node's code: kept at 0 %, pruned, kept at 2.5 %, kept with no estimate, not reached", () => {
    const search = readSearch(grid, "DLABDkACAA", 3);
    expect(search.level).toEqual(["unreached", "kept", "unreached", "pruned", "kept", "unestimated", "unreached", "unreached", "unreached"]);
    expect([search.excess[1], search.excess[4]]).toEqual([0, 2.5]);
    expect(Number.isNaN(search.excess[3])).toBe(true);
    expect([search.bottom, search.top]).toEqual([0, 3]);
    expect(readSearch(grid, "DLABDkACAA", null).top).toBe(2.5);
    expect(() => readSearch(grid, "DLAB", 3)).toThrow();
  });

  it("colours the excess on the theme's map from its first colour at the least to its last at the greatest", () => {
    const stops = figureStyle.colour_maps.excess.map((colour) => colour.toLowerCase());
    expect(excessColour(0, 0, 4)).toBe(stops[0]);
    expect(excessColour(4, 0, 4)).toBe(stops[stops.length - 1]);
    expect(excessColour(9, 0, 4)).toBe(stops[stops.length - 1]);
    expect(excessColour(1, 0, 4)).toBe(stops[(stops.length - 1) / 2]);
  });

  it("places each wind on its node every few rows and leaves out the nodes the router cannot use", () => {
    const winds = { rows: 2, from: [0, 1, 1], east: [[10, 20], [30], [40]], north: [[-10, -20], [-30], [-40]] };
    expect(windsAt(grid, winds, 0, 2)).toEqual([{ node: 4, east: 3, north: -3 }, { node: 7, east: 4, north: -4 }]);
    expect(windsAt(grid, winds, 2, 5).map((wind) => wind.node)).toEqual([7]);
  });

  const directory = passagesDirectory();
  const grids = gridsPath();
  it.runIf(directory && grids)("reads every exported passage's search over the water nodes of its route's grid", () => {
    const data: GridData = JSON.parse(readFileSync(grids!, "utf8"));
    const index: PassageIndex = JSON.parse(readFileSync(join(directory!, "passages.json"), "utf8"));
    for (const route of index.routes) {
      const passages: RoutePassages = JSON.parse(readFileSync(join(directory!, `passages-${route.name}.json`), "utf8"));
      for (const leg of passages.legs.filter((each) => each.search)) {
        const search = readSearch(data.grids[route.name], leg.search!, leg.limit_excess ?? null);
        expect(search.level).toContain("kept");
        expect(leg.wind!.from).toHaveLength(data.grids[route.name].stages);
      }
    }
  });
});
