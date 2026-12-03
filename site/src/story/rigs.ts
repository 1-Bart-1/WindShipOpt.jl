// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { stateAt, type Leg, type PassageDesign, type PassageState, type RoutePassages } from "../passages/passages";

/** Width of the bins of apparent wind angle a rig's pull is gathered in [deg]. */
export const ANGLE_STEP = 15;

/** Centres of the bins of apparent wind angle off the bow, from ahead to astern [deg]. */
export const ANGLES = Array.from({ length: 180 / ANGLE_STEP + 1 }, (_, k) => k * ANGLE_STEP);

/** Lowest apparent wind [m/s] a sample needs to count towards a rig's pull. */
const LEAST_WIND = 4;

/** A sailed sample: the leg it lies on, its number, and the pull of the rig per m² at 10 m/s of apparent wind [N/m²]. */
interface Sample {
  leg: Leg;
  sample: number;
  pull: number;
  wind: number;
}

/** Index of the bin of `ANGLES` holding the apparent wind angle `angle` [deg], from either side. */
export const angleBin = (angle: number) => Math.min(Math.round(Math.abs(angle) / ANGLE_STEP), ANGLES.length - 1);

/** Every sample of `legs` at which `design`'s rig pulls, by angle bin. */
function binnedSamples(legs: Leg[], design: PassageDesign): Sample[][] {
  const bins: Sample[][] = ANGLES.map(() => []);
  for (const leg of legs) {
    const { thrust, apparent_wind, apparent_angle, flying } = leg.columns;
    thrust.forEach((tenths, sample) => {
      const wind = apparent_wind[sample] / 10;
      if (tenths <= 0 || wind < LEAST_WIND || (design.rig === "kite" && !flying[sample])) return;
      const pull = ((100 * tenths) / design.area) * (100 / (wind * wind));
      bins[angleBin(apparent_angle[sample])].push({ leg, sample, pull, wind });
    });
  }
  return bins;
}

const median = (values: number[]) => {
  if (!values.length) return NaN;
  const sorted = [...values].sort((a, b) => a - b);
  const middle = sorted.length >> 1;
  return sorted.length % 2 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2;
};

/** One rig's pull against the apparent wind angle, and a recorded moment to draw it in at each angle. */
export interface RigPolar {
  design: PassageDesign;
  /** median pull per m² of rig at 10 m/s of apparent wind, by bin of `ANGLES` [N/m²]; NaN where it never pulled */
  pull: number[];
  /** the state of the rig at the sample of each bin with the strongest wind, where it pulled */
  moment: (PassageState | undefined)[];
}

/**
 * The pull of each rig of `designs` on the passages `passages` against the apparent wind angle, for the
 * first design of each rig, the one the story's passage sails; the ship without a rig left out.
 */
export function rigPolars(passages: RoutePassages, designs: PassageDesign[]): RigPolar[] {
  return designs.flatMap((design, index) => {
    if (design.rig === "none" || design.area <= 0) return [];
    if (designs.findIndex((other) => other.rig === design.rig) !== index) return [];
    const bins = binnedSamples(passages.legs.filter((leg) => leg.design === index), design);
    return [{
      design,
      pull: bins.map((bin) => median(bin.map((sample) => sample.pull))),
      moment: bins.map((bin) => {
        if (!bin.length) return undefined;
        const strongest = bin.reduce((best, sample) => (sample.wind > best.wind ? sample : best));
        return stateAt(strongest.leg, strongest.leg.columns.t[strongest.sample] / 10);
      }),
    }];
  });
}

/** The strongest pull of any rig of `polars` at any angle [N/m²], the scale they are drawn on; 1 where none pulled. */
export const strongestPull = (polars: RigPolar[]) => Math.max(...polars.flatMap((polar) => polar.pull.filter(Number.isFinite)), 1);
