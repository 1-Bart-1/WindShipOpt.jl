// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { passagesDirectory } from "../../data";
import type { PassageIndex, RoutePassages } from "./passages";
import { bandOutline, guessColour, searchWords, type LegSearch } from "./search";

const track = (guess: number, excess: number | null) => ({ guess, excess, lat: [0, 100], lon: [0, 0] });
const search: LegSearch = {
  won: 2,
  first: [track(1, 5), track(2, 3.4)],
  later: [track(2, 7.3), track(2, 0)],
  band: [{ lat: [0, 100], lon: [-50, -50] }, { lat: [0, 100], lon: [50, 50] }],
  met_wind: { lat: [50], lon: [0], east: [80], north: [0] },
};

describe("the router's search of a passage", () => {
  it("has a colour for each guess, the ends of the scale beyond it", () => {
    expect(new Set([0.25, 0.5, 1, 2, 4].map(guessColour)).size).toBe(5);
    expect(guessColour(8)).toBe(guessColour(4));
  });

  it("covers the sea between its two edges", () => {
    expect(bandOutline(search.band)).toEqual([[-0.5, 0], [-0.5, 1], [0.5, 1], [0.5, 0]]);
  });

  it("is told from the first track to the passage", () => {
    expect(searchWords(search)).toContain("worth 2 times what");
    expect(searchWords({ ...search, won: 1 })).toContain("worth exactly what");
    expect(searchWords(search)).toContain("3.4 % more than the passage found, in 2 more searches");
    expect(searchWords({ ...search, first: [track(2, 0)] })).toContain("first track it found was the cheapest");
    expect(searchWords({ ...search, first: [track(2, null)] })).toContain("No ship could sail its first track");
  });

  const directory = passagesDirectory();
  it.runIf(directory)("ends, in every exported passage that records it, at the cheapest track", ({ skip }) => {
    const index: PassageIndex = JSON.parse(readFileSync(join(directory!, "passages.json"), "utf8"));
    const recorded = index.routes.flatMap((route) => {
      const passages: RoutePassages = JSON.parse(readFileSync(join(directory!, `passages-${route.name}.json`), "utf8"));
      return passages.legs.flatMap(({ searches }) => searches ?? []);
    });
    skip(recorded.length === 0, "the run recorded no searches");
    for (const { first, later } of recorded) {
      const costs = [...first, ...later].flatMap(({ excess }) => (excess === null ? [] : [excess]));
      expect(Math.min(...costs)).toBe(0);
    }
  });
});
