// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { geoAzimuthalEquidistant, type GeoProjection } from "d3-geo";
import { stateAt, type Leg } from "./passages";

/** Hours of the passage ahead of the ship that the router's window covers. */
export const WINDOW_HOURS = 24;

/** Room [nmi] the window leaves around the track it covers. */
const WINDOW_MARGIN = 40;

/** Nautical miles in a radian of a great circle. */
export const NMI_PER_RADIAN = (180 * 60) / Math.PI;

/** Half the width and half the height [nmi] of the router's window. */
export interface WindowExtent {
  halfWidth: number;
  halfHeight: number;
}

/** Longitude and latitude [deg] of `leg` at `hours` after leaving. */
const placeAt = (leg: Leg, hours: number): [number, number] => {
  const state = stateAt(leg, hours);
  return [state.lon, state.lat];
};

/** Longitude and latitude [deg] of the centre of the window when the ship is `hours` into `leg`: the middle of the hours it covers. */
export const windowCentre = (leg: Leg, hours: number) => placeAt(leg, Math.min(hours + WINDOW_HOURS / 2, leg.duration));

/** The projection, north up, of the window over `leg` at `hours` onto `width` by `height` pixels at `scale` [px per nmi]. */
export const windowProjection = (leg: Leg, hours: number, scale: number, width: number, height: number): GeoProjection => {
  const [lon, lat] = windowCentre(leg, hours);
  return geoAzimuthalEquidistant().rotate([-lon, -lat]).scale(scale * NMI_PER_RADIAN).translate([width / 2, height / 2]);
};

/**
 * The extent of the window over `leg` at `aspect` (width over height): the least that holds,
 * at every point of the passage, the track of the next `WINDOW_HOURS` with a margin.
 */
export function windowExtent(leg: Leg, aspect: number): WindowExtent {
  let halfWidth = 0;
  let halfHeight = 0;
  for (const tenths of leg.columns.t) {
    const hours = tenths / 10;
    const project = geoAzimuthalEquidistant().rotate(windowCentre(leg, hours).map((angle) => -angle) as [number, number]).scale(NMI_PER_RADIAN).translate([0, 0]);
    for (let ahead = 0; ahead <= WINDOW_HOURS; ahead += 1) {
      const [x, y] = project(placeAt(leg, Math.min(hours + ahead, leg.duration)))!;
      halfWidth = Math.max(halfWidth, Math.abs(x));
      halfHeight = Math.max(halfHeight, Math.abs(y));
    }
  }
  halfWidth += WINDOW_MARGIN;
  halfHeight += WINDOW_MARGIN;
  return halfWidth > aspect * halfHeight ? { halfWidth, halfHeight: halfWidth / aspect } : { halfWidth: aspect * halfHeight, halfHeight };
}

/** The outline [deg] of the window over `leg` at `hours` of `extent`, going round its edges in `steps` points each. */
export function windowOutline(leg: Leg, hours: number, extent: WindowExtent, steps = 8): [number, number][] {
  const projection = windowProjection(leg, hours, 1, 0, 0);
  const { halfWidth: x, halfHeight: y } = extent;
  const corners: [number, number][] = [[-x, -y], [x, -y], [x, y], [-x, y], [-x, -y]];
  return corners.slice(1).flatMap((to, k) => Array.from({ length: steps }, (_, step) => {
    const share = step / steps;
    const from = corners[k];
    return projection.invert!([from[0] + share * (to[0] - from[0]), from[1] + share * (to[1] - from[1])])!;
  })).concat([projection.invert!(corners[0])!]);
}
