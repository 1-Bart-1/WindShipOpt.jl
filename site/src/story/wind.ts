// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import type { Leg, PassageDesign, RoutePassages } from "../passages/passages";

/** Width of a petal of the rose of apparent wind angle [deg]. */
export const PETAL = 15;

/** Number of petals around the ship. */
export const PETALS = 360 / PETAL;

/** How the apparent wind on the deck of a route's ship is spread around it over every passage. */
export interface WindRose {
  /** share of the sailing time the wind blows from each petal, ahead first and turning to starboard [-] */
  share: number[];
  /** mean apparent wind speed of each petal over that time [m/s]; NaN where it never blew from it */
  speed: number[];
  /** mean apparent wind speed over all the sailing time [m/s] */
  mean: number;
}

/** Index of the petal holding the apparent wind angle `angle` [deg], positive to starboard. */
export const petalOf = (angle: number) => ((Math.round(angle / PETAL) % PETALS) + PETALS) % PETALS;

/**
 * The rose of the apparent wind on deck of the ship of `designs` carrying `rig`, the first such design, over every leg it sails
 * in `passages`, or only those sailed in `direction` where given, each point weighted by the time to the next.
 * Undefined where the passages predate the wind on deck.
 */
export function windRose(passages: RoutePassages, designs: PassageDesign[], direction?: Leg["direction"], rig: PassageDesign["rig"] = "none"): WindRose | undefined {
  const shown = designs.findIndex((design) => design.rig === rig);
  const time = Array<number>(PETALS).fill(0);
  const windTime = Array<number>(PETALS).fill(0);
  for (const leg of passages.legs.filter((each) => each.design === shown && (!direction || each.direction === direction))) {
    const { t, deck_wind, deck_angle } = leg.columns;
    if (!deck_wind || !deck_angle) return undefined;
    for (let k = 0; k + 1 < t.length; k++) {
      const step = (t[k + 1] - t[k]) / 10;
      const petal = petalOf(deck_angle[k]);
      time[petal] += step;
      windTime[petal] += (step * deck_wind[k]) / 10;
    }
  }
  const total = time.reduce((sum, value) => sum + value, 0);
  return {
    share: time.map((value) => (total ? value / total : 0)),
    speed: time.map((value, petal) => (value ? windTime[petal] / value : NaN)),
    mean: total ? windTime.reduce((sum, value) => sum + value, 0) / total : NaN,
  };
}
