// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { describe, expect, it } from "vitest";
import { newTrace, startsGesture } from "./paging";

/** The number of gestures the wheel events `events`, each a time [ms] and push [px], start. */
function gestures(events: [number, number][]): number {
  const trace = newTrace();
  return events.filter(([time, push]) => startsGesture(trace, time, push)).length;
}

/** A touchpad flick from `start` [ms]: pushes rising, then coasting down to `tail` [px], one event every 16 ms. */
function flick(start: number, tail = 1): [number, number][] {
  const pushes = [5, 15, 40, 60];
  for (let push = 50; push >= tail; push *= 0.9) pushes.push(push);
  return pushes.map((push, k) => [start + 16 * k, push]);
}

describe("one page per wheel gesture", () => {
  it("turns once for a touchpad flick, however long it coasts", () => {
    expect(gestures(flick(0))).toBe(1);
  });

  it("turns again for a second flick made while the first still coasts", () => {
    const first = flick(0, 8);
    expect(gestures([...first, ...flick(first.at(-1)![0] + 16)])).toBe(2);
  });

  it("turns once while the fingers still move, however unevenly they push", () => {
    const pushes = [8, 20, 45, 30, 12, 50, 25, 10, 40, 60, 35, 15, 45, 30];
    expect(gestures([...pushes.map((push, k) => [16 * k, push] as [number, number]), ...flick(16 * pushes.length).slice(4)])).toBe(1);
  });

  it("turns once for a fast spin of a mouse wheel and twice for two separate notches", () => {
    expect(gestures([0, 40, 80, 120, 160].map((time) => [time, 100]))).toBe(1);
    expect(gestures([[0, 100], [300, 100]])).toBe(2);
  });
});
