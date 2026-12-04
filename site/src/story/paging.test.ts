// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { describe, expect, it } from "vitest";
import { newTrace, startsGesture } from "./paging";

/** The number of gestures wheel events at the times `times` [ms] start. */
function gestures(times: number[]): number {
  const trace = newTrace();
  return times.filter((time) => startsGesture(trace, time)).length;
}

/** Wheel events every 16 ms from `start` for `length` [ms], as a touchpad's flick and its coasting send them. */
const flick = (start: number, length: number) => Array.from({ length: Math.floor(length / 16) }, (_, k) => start + 16 * k);

describe("one page per wheel gesture", () => {
  it("turns once for a touchpad flick, however long it coasts", () => {
    expect(gestures(flick(0, 2000))).toBe(1);
  });

  it("turns once for a flick with a pause inside it", () => {
    expect(gestures([...flick(0, 200), ...flick(460, 300)])).toBe(1);
  });

  it("turns twice for two scrolls with a pause between them", () => {
    expect(gestures([...flick(0, 300), ...flick(600, 300)])).toBe(2);
    expect(gestures([0, 40, 80, 120, 160, 500])).toBe(2);
  });
});
