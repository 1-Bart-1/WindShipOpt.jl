// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { describe, expect, it } from "vitest";
import type { Leg, PassageDesign } from "../passages/passages";
import { petalOf, windRose } from "./wind";

const hull = { length: 140, beam: 22, draft: 8, depth: 12 };
const designs: PassageDesign[] = [{ rig: "kite", area: 1000, ...hull }, { rig: "none", area: 0, ...hull }];

/** A leg of design `design` at the times [h], apparent winds [m/s] and angles [deg] given. */
const leg = (design: number, hours: number[], wind: number[], angle: number[]): Leg => ({
  design, direction: "out", departure: 0, start: 0, duration: hours.at(-1)!,
  columns: {
    t: hours.map((value) => 10 * value), lat: [], lon: [], course: [], east: [], north: [], speed: [], thrust: [], power: [],
    apparent_wind: wind.map((value) => 10 * value), apparent_angle: angle, flying: [], event: [], trim: {},
  },
});

describe("the rose of apparent wind around a route's ship", () => {
  it("weights each point by the time to the next, on the ship without a rig alone", () => {
    const passages = { route: "r", legs: [leg(1, [0, 3, 4], [10, 20, 20], [0, 90, 92]), leg(0, [0, 1], [5, 5], [180, 180])] };
    const rose = windRose(passages, designs);
    expect(rose.share[petalOf(0)]).toBeCloseTo(0.75);
    expect(rose.share[petalOf(90)]).toBeCloseTo(0.25);
    expect(rose.share[petalOf(180)]).toBe(0);
    expect(rose.speed[petalOf(90)]).toBeCloseTo(20);
    expect(rose.mean).toBeCloseTo(12.5);
  });

  it("counts only the passages sailed in the direction asked for, and both without one", () => {
    const back = { ...leg(1, [0, 1], [8, 8], [90, 90]), direction: "back" as const };
    const passages = { route: "r", legs: [leg(1, [0, 1], [8, 8], [0, 0]), back] };
    expect(windRose(passages, designs, "out").share[petalOf(0)]).toBe(1);
    expect(windRose(passages, designs, "back").share[petalOf(90)]).toBe(1);
    expect(windRose(passages, designs).share[petalOf(90)]).toBeCloseTo(0.5);
  });

  it("follows the ship carrying the rig asked for", () => {
    const passages = { route: "r", legs: [leg(1, [0, 1], [8, 8], [0, 0]), leg(0, [0, 1], [8, 8], [120, 120])] };
    expect(windRose(passages, designs, undefined, "kite").share[petalOf(120)]).toBe(1);
  });

  it("keeps port and starboard apart and wraps astern onto one petal", () => {
    expect(petalOf(-90)).not.toBe(petalOf(90));
    expect(petalOf(-180)).toBe(petalOf(180));
  });
});
