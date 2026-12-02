// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { describe, expect, it } from "vitest";
import type { Leg, PassageDesign } from "../passages/passages";
import { angleBin, rigPolars } from "./rigs";

const hull = { length: 140, beam: 22, draft: 8, depth: 12 };
const designs: PassageDesign[] = [
  { rig: "none", area: 0, ...hull },
  { rig: "kite", area: 1000, ...hull },
];

/** A leg of design `design` whose samples have the thrusts [kN], apparent winds [m/s], angles [deg] and kite states given. */
const leg = (design: number, thrust: number[], wind: number[], angle: number[], flying: number[]): Leg => ({
  design, direction: "out", departure: 0, start: 0, duration: thrust.length,
  columns: {
    t: thrust.map((_, k) => 10 * k), lat: thrust.map(() => 0), lon: thrust.map(() => 0),
    course: thrust.map(() => 0), east: thrust.map(() => 0), north: thrust.map(() => 0),
    speed: thrust.map(() => 100), thrust: thrust.map((value) => 10 * value), power: thrust.map(() => 100),
    apparent_wind: wind.map((value) => 10 * value), apparent_angle: angle, flying, event: thrust.map(() => 0),
    trim: {},
  },
});

describe("a rig's pull against the wind angle", () => {
  it("is the median thrust per m² scaled to 10 m/s of apparent wind, the same from either side", () => {
    const passages = { route: "r", legs: [leg(1, [100, 400, 900], [10, 20, 30], [-90, 92, 88], [1, 1, 1])] };
    const [kite] = rigPolars(passages, designs);
    expect(kite.design.rig).toBe("kite");
    expect(kite.pull[angleBin(90)]).toBeCloseTo(100);
    expect(kite.moment[angleBin(90)]?.apparentWind).toBeCloseTo(30);
  });

  it("leaves out a stowed kite, light airs and the ship without a rig", () => {
    const passages = { route: "r", legs: [leg(1, [500, 100], [10, 2], [120, 120], [0, 1]), leg(0, [0], [10], [90], [0])] };
    const polars = rigPolars(passages, designs);
    expect(polars).toHaveLength(1);
    expect(polars[0].pull.every(Number.isNaN)).toBe(true);
  });

  it("is drawn once per rig, for its first design, however many sizes the passages hold", () => {
    const sizes = [...designs, { rig: "kite" as const, area: 2000, ...hull }];
    const passages = { route: "r", legs: [leg(1, [100], [10], [90], [1]), leg(2, [800], [10], [90], [1])] };
    const polars = rigPolars(passages, sizes);
    expect(polars.map((polar) => polar.design.area)).toEqual([1000]);
  });
});
