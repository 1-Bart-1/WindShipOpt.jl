// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { gridsPath } from "../../data";
import { edgesFrom, formatCount, routesThrough, type Grid, type GridData } from "./grid";

// Three stages of three rows: one start node, a fan, and the port in the middle of the last stage.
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

describe("the router's grid", () => {
  it("reads each edge bit as a step of rows to the next stage", () => {
    expect(edgesFrom(grid, 1).map((edge) => edge.to)).toEqual([3, 4, 5]);
    expect(edgesFrom(grid, 3)).toEqual([{ from: 3, to: 7 }]);
    expect(edgesFrom(grid, 5).map((edge) => edge.to)).toEqual([7]);
  });

  it("counts the routes through a node and finds every edge on them", () => {
    expect(routesThrough(grid, 1).count).toBe(3);
    const through = routesThrough(grid, 3);
    expect(through.count).toBe(1);
    expect(through.edges.map((edge) => [edge.from, edge.to])).toEqual([[1, 3], [3, 7]]);
    expect(routesThrough(grid, 0).count).toBe(0);
  });

  it("writes huge route counts in powers of ten", () => {
    expect(formatCount(0)).toBe("No");
    expect(formatCount(12345)).toBe("12,345");
    expect(formatCount(3.2e41)).toBe("3.2 × 10^41");
  });

  const path = gridsPath();
  it.runIf(path)("lead every exported edge to a usable node of the next stage, and every start to the port", () => {
    const data: GridData = JSON.parse(readFileSync(path!, "utf8"));
    const astray: string[] = [];
    const each_way = Object.entries(data.grids).filter(([, ways]) => ways.out).flatMap(([route, { out, back }]) => [[`${route} out`, out], [`${route} back`, back]] as const);
    for (const [route, each] of each_way) {
      for (let node = 0; node < each.kind.length; node++)
        for (const edge of edgesFrom(each, node))
          if (Math.floor(edge.to / each.laterals) !== Math.floor(node / each.laterals) + 1 || each.kind[edge.to] === "x")
            astray.push(`${route} ${node}→${edge.to}`);
      expect(routesThrough(each, (each.laterals - 1) / 2).count).toBeGreaterThan(0);
    }
    expect(astray).toEqual([]);
  });
});
