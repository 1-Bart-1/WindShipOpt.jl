// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { describe, expect, it } from "vitest";
import type { Leg, PassageDesign } from "../passages/passages";
import { angleBin, drawnShare, rigPolars } from "./rigs";

const hull = { length: 140, beam: 22, draft: 8 };
const designs: PassageDesign[] = [
  { rig: "none", area: 0, ...hull },
  { rig: "kite", area: 1000, ...hull },
];

/** A leg of design `design` whose samples have the net forces [kN], winds on deck [m/s], angles on deck [deg] and kite states given, the gross thrust twice the net. */
const leg = (design: number, force: number[], wind: number[], angle: number[], flying: number[]): Leg => ({
  design, direction: "out", departure: 0, start: 0, duration: force.length,
  columns: {
    t: force.map((_, k) => 10 * k), lat: force.map(() => 0), lon: force.map(() => 0),
    course: force.map(() => 0), east: force.map(() => 0), north: force.map(() => 0),
    speed: force.map(() => 100), thrust: force.map((value) => 20 * value), net_thrust: force.map((value) => 10 * value),
    power: force.map(() => 100), apparent_wind: wind.map((value) => 15 * value), apparent_angle: angle.map((value) => value + 30),
    deck_wind: wind.map((value) => 10 * value), deck_angle: angle, flying, event: force.map(() => 0), trim: {},
  },
});

describe("a rig's force against the wind angle on deck", () => {
  it("is the median net force in kN with about 10 m/s of wind on deck, the same from either side", () => {
    const passages = { route: "r", legs: [leg(1, [100, 300, 200, 900], [9, 10, 12, 20], [-90, 92, 88, 90], [1, 1, 1, 1])] };
    const [kite] = rigPolars(passages, designs)!;
    expect(kite.design.rig).toBe("kite");
    expect(kite.force[angleBin(90)]).toBeCloseTo(200);
    expect(kite.moment[angleBin(90)]?.apparentWind).toBeCloseTo(18);
  });

  it("counts the samples at which the rig holds the ship back, and is drawn as none where they outweigh the rest", () => {
    const passages = { route: "r", legs: [leg(1, [-30, -10, 40], [10, 10, 10], [0, 0, 0], [1, 1, 1])] };
    const force = rigPolars(passages, designs)![0].force[0];
    expect(force).toBeCloseTo(-10);
    expect([drawnShare(force, 40), drawnShare(NaN, 40), drawnShare(10, 40)]).toEqual([0, 0, 0.25]);
  });

  it("leaves out a stowed kite, other winds, a bin of too few samples and the ship without a rig", () => {
    const passages = {
      route: "r",
      legs: [leg(1, [500, 100, 100, 100], [10, 2, 10, 10], [120, 120, 60, 60], [0, 1, 1, 1]), leg(0, [0], [10], [90], [0])],
    };
    const polars = rigPolars(passages, designs)!;
    expect(polars).toHaveLength(1);
    expect(polars[0].force.every(Number.isNaN)).toBe(true);
    expect(polars[0].moment.every((moment) => moment === undefined)).toBe(true);
  });

  it("is drawn once per rig, for its first design, however many sizes the passages hold", () => {
    const sizes = [...designs, { rig: "kite" as const, area: 2000, ...hull }];
    const passages = { route: "r", legs: [leg(1, [100], [10], [90], [1]), leg(2, [800], [10], [90], [1])] };
    const polars = rigPolars(passages, sizes)!;
    expect(polars.map((polar) => polar.design.area)).toEqual([1000]);
  });

  it("is not drawn from passages that predate the net force and the wind on deck", () => {
    const old = leg(1, [100, 100, 100], [10, 10, 10], [90, 90, 90], [1, 1, 1]);
    delete old.columns.net_thrust;
    expect(rigPolars({ legs: [old] }, designs)).toBeUndefined();
  });
});
