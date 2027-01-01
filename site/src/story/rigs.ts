// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { stateAt, type Leg, type PassageDesign, type PassageState, type RoutePassages } from "../passages/passages";

/** Width of the bins of apparent wind angle on deck a rig's force is gathered in [deg]. */
export const ANGLE_STEP = 15;

/** Centres of the bins of apparent wind angle off the bow, from ahead to astern [deg]. */
export const ANGLES = Array.from({ length: 180 / ANGLE_STEP + 1 }, (_, k) => k * ANGLE_STEP);

/** Wind on deck [m/s] a rig's force is compared at, and how far from it a sample may lie. */
export const DECK_WIND = { centre: 10, band: 2 };

/** Fewest samples a bin needs for a median of a rig's force. */
const LEAST_SAMPLES = 3;

/** A sailed sample: the leg it lies on, its number, the rig's net forward force [kN] and the wind on deck [m/s]. */
interface Sample {
  leg: Leg;
  sample: number;
  force: number;
  wind: number;
}

/** Index of the bin of `ANGLES` holding the apparent wind angle `angle` [deg], from either side. */
export const angleBin = (angle: number) => Math.min(Math.round(Math.abs(angle) / ANGLE_STEP), ANGLES.length - 1);

/** Whether every leg of `passages` carries the rig's net force and the wind on deck. */
const hasNetForce = (passages: RoutePassages) =>
  passages.legs.every(({ columns }) => columns.net_thrust && columns.deck_wind && columns.deck_angle);

/** Every sample of `legs`, for a kite those it flies at, with the wind on deck within `DECK_WIND`, by angle bin on deck. */
function binnedSamples(legs: Leg[], design: PassageDesign): Sample[][] {
  const bins: Sample[][] = ANGLES.map(() => []);
  for (const leg of legs) {
    const { net_thrust, deck_wind, deck_angle, flying } = leg.columns;
    net_thrust!.forEach((tenths, sample) => {
      const wind = deck_wind![sample] / 10;
      if (Math.abs(wind - DECK_WIND.centre) > DECK_WIND.band || (design.rig === "kite" && !flying[sample])) return;
      bins[angleBin(deck_angle![sample])].push({ leg, sample, force: tenths / 10, wind });
    });
  }
  return bins;
}

const median = (values: number[]) => {
  if (values.length < LEAST_SAMPLES) return NaN;
  const sorted = [...values].sort((a, b) => a - b);
  const middle = sorted.length >> 1;
  return sorted.length % 2 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2;
};

/** One rig's force against the apparent wind angle on deck, and a recorded moment to draw it in at each angle. */
export interface RigPolar {
  design: PassageDesign;
  /** median net forward force of the rig with `DECK_WIND` on deck, by bin of `ANGLES` [kN]; NaN where it met that wind too rarely */
  force: number[];
  /** the state of the rig at the sample of each bin with the strongest wind, where it has a force */
  moment: (PassageState | undefined)[];
}

/**
 * The force of each rig of `designs` on the passages `passages` against the apparent wind angle on deck, for the
 * first design of each rig, the one the story's passage sails; the ship without a rig left out. Undefined where
 * the passages predate the net force and the wind on deck.
 */
export function rigPolars(passages: RoutePassages, designs: PassageDesign[]): RigPolar[] | undefined {
  if (!hasNetForce(passages)) return undefined;
  return designs.flatMap((design, index) => {
    if (design.rig === "none" || design.area <= 0) return [];
    if (designs.findIndex((other) => other.rig === design.rig) !== index) return [];
    const bins = binnedSamples(passages.legs.filter((leg) => leg.design === index), design);
    return [{
      design,
      force: bins.map((bin) => median(bin.map((sample) => sample.force))),
      moment: bins.map((bin) => {
        if (bin.length < LEAST_SAMPLES) return undefined;
        const strongest = bin.reduce((best, sample) => (sample.wind > best.wind ? sample : best));
        return stateAt(strongest.leg, strongest.leg.columns.t[strongest.sample] / 10);
      }),
    }];
  });
}

/** The strongest force of any rig of `polars` at any angle [kN], the scale they are drawn on; 1 where none pulled. */
export const strongestForce = (polars: RigPolar[]) => Math.max(...polars.flatMap((polar) => polar.force.filter(Number.isFinite)), 1);

/** The share of the strongest force `top` drawn for `force`: none where it holds the ship back or is missing. */
export const drawnShare = (force: number, top: number) => (force > 0 ? force / top : 0);
