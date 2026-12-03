// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { brandColour } from "../brand";
import type { NodeWinds } from "../grid/search";
import { figureColours } from "../paper";

/** One rig on a passage: the ship's hull and, where carried, the rig's geometry. */
export interface PassageDesign {
  rig: "none" | "kite" | "wings" | "rotors" | "suction" | "vtol" | "lei";
  area: number;
  length: number;
  beam: number;
  draft: number;
  depth: number;
  count?: number;
  height?: number;
  foot_height?: number;
  width?: number;
  diameter?: number;
  positions?: number[];
  offsets?: number[];
  span?: number;
  tether_length?: number;
  attach_height?: number;
  attach_position?: number;
}

export interface PassageIndex {
  fidelity: string;
  git_commit: string;
  weather: string;
  /** fuel the passage ship burns, a key of `driveLabels`; missing in runs before it was recorded */
  drive?: string;
  routes: { name: string; label: string }[];
  departures: { hours: number; label: string }[];
  designs: PassageDesign[];
  pattern_samples: number;
  port_hours: number;
}

/** Columns of a leg, one value per point the router sailed, in the units of passages_data.jl. */
export interface LegColumns {
  t: number[];
  lat: number[];
  lon: number[];
  course: number[];
  east: number[];
  north: number[];
  speed: number[];
  thrust: number[];
  /** rig thrust less the propeller thrust its own power would buy; missing in runs before it was exported */
  net_thrust?: number[];
  power: number[];
  apparent_wind: number[];
  apparent_angle: number[];
  /** apparent wind and angle on deck, at 10 m, as `apparent_wind` and `apparent_angle`; missing in runs before they were exported */
  deck_wind?: number[];
  deck_angle?: number[];
  flying: number[];
  event: number[];
  trim: { chord?: number[]; lift?: number[]; spin?: number[]; pattern?: (KitePattern | null)[] };
}

/**
 * The recorded cycle of a kite at equal fractions of its period: azimuths, elevations, nose
 * angles and nose pitches [deg], nose and pitch missing in runs before they were recorded, and
 * its period [s], 0 for a kite held still.
 */
export interface KitePattern {
  azimuth: number[];
  elevation: number[];
  nose?: number[];
  pitch?: number[];
  period: number;
}

export interface Leg {
  design: number;
  direction: "out" | "back";
  departure: number;
  start: number;
  duration: number;
  /** fuel energy of the leg [GJ]; missing in runs before it was recorded */
  fuel_energy?: number;
  columns: LegColumns;
  /** what the router's search held at each water node of the route's grid, two characters each; missing in runs before it was recorded */
  search?: string;
  /** excess [%] above the passage found at which the search pruned, null where it searched every state */
  limit_excess?: number | null;
  /** the 10 m wind the passage met at the grid's nodes */
  wind?: NodeWinds;
}

export interface RoutePassages {
  route: string;
  legs: Leg[];
}

export interface WindField {
  start: number;
  lat0: number;
  lon0: number;
  spacing: number;
  nlat: number;
  nlon: number;
  hours: number;
  east: number[][];
  north: number[][];
}

export interface RouteWinds {
  route: string;
  winds: (WindField | null)[];
}

/** The legs of `route`'s file for one design, direction and departure number; undefined if not routed. */
export const findLeg = (passages: RoutePassages, design: number, direction: Leg["direction"], departure: number) =>
  passages.legs.find((leg) => leg.design === design && leg.direction === direction && leg.departure === departure);

/** Fuel energy `leg` saves against `baseline` [%], or undefined where either lacks its fuel energy. */
export function fuelSaving(leg: Leg, baseline: Leg): number | undefined {
  if (leg.fuel_energy === undefined || !baseline.fuel_energy) return undefined;
  return 100 * (1 - leg.fuel_energy / baseline.fuel_energy);
}

/** Index of the last sample of `column` at or before `hours`, and the share of the way to the next. */
export function sampleAt(column: number[], hours: number): [number, number] {
  const tenths = hours * 10;
  let low = 0;
  let high = column.length - 1;
  if (tenths <= column[0]) return [0, 0];
  if (tenths >= column[high]) return [high, 0];
  while (high - low > 1) {
    const middle = (low + high) >> 1;
    if (column[middle] <= tenths) low = middle;
    else high = middle;
  }
  return [low, (tenths - column[low]) / (column[high] - column[low])];
}

const degreesPerRadian = 180 / Math.PI;

const interpolate = (from: number, to: number, share: number) => from + share * (to - from);

/** The shortest interpolation between two angles in degrees. */
export function interpolateAngle(from: number, to: number, share: number): number {
  const turned = ((((to - from) % 360) + 540) % 360) - 180;
  return from + share * turned;
}

export interface PassageState {
  hours: number;
  sample: number;
  lat: number;
  lon: number;
  course: number;
  windEast: number;
  windNorth: number;
  /** Recorded at the last sample; the panels draw the same held values. */
  speed: number;
  thrust: number;
  power: number;
  apparentWind: number;
  /** Apparent wind off the bow [deg], positive from starboard. */
  apparentAngle: number;
  /** Whether the kite is up, held from the sample it launched at to the one it landed at. */
  flying: boolean;
  chord?: number;
  /** Held at the last sample, as `speed`. */
  lift?: number;
  spin?: number;
  /** The recorded cycle of the kite, or undefined where none flies. */
  pattern?: KitePattern;
}

/**
 * The cycle of a recorded row of `samples` points [0.1 deg]: azimuths and elevations, then
 * nose angles and pitches where the run recorded them, then the period [0.1 s].
 */
export function readPattern(row: number[], samples: number): KitePattern {
  const block = (k: number) => row.slice(k * samples, (k + 1) * samples).map((tenths) => tenths / 10);
  const angles = (row.length - 1) / samples;
  return {
    azimuth: block(0),
    elevation: block(1),
    ...(angles === 4 && { nose: block(2), pitch: block(3) }),
    period: row[angles * samples] / 10,
  };
}

/**
 * `pattern` started at the sample, and run in the sense, that lines its samples up closest with
 * those of `previous`, its noses turned round where it runs backwards; the same closed path.
 */
export function alignCycle(pattern: KitePattern, previous: KitePattern): KitePattern {
  const count = pattern.azimuth.length;
  const order = (shift: number, backwards: boolean) =>
    Array.from({ length: count }, (_, i) => (backwards ? shift - i + count : shift + i) % count);
  const gap = (sample: number[]) => sample.reduce((sum, j, i) =>
    sum + (interpolateAngle(previous.azimuth[i], pattern.azimuth[j], 1) - previous.azimuth[i]) ** 2
    + (pattern.elevation[j] - previous.elevation[i]) ** 2, 0);
  let best = order(0, false);
  let backwards = false;
  for (const reversed of [false, true]) {
    for (let shift = 0; shift < count; shift++) {
      const candidate = order(shift, reversed);
      if (gap(candidate) < gap(best)) [best, backwards] = [candidate, reversed];
    }
  }
  const pick = (values: number[] | undefined, turn = 0) => values && best.map((j) => values[j] + turn);
  return {
    azimuth: pick(pattern.azimuth)!,
    elevation: pick(pattern.elevation)!,
    nose: pick(pattern.nose, backwards ? 180 : 0),
    pitch: pick(pattern.pitch),
    period: pattern.period,
  };
}

/**
 * `passages` as loaded from its file: each recorded row of `samples` points read by
 * `readPattern`, and each flown cycle of a leg aligned with the one before by `alignCycle`, so
 * blending two in time keeps a figure eight and the kite's place on it.
 */
export function readPassages(passages: RoutePassages, samples: number): RoutePassages {
  for (const leg of passages.legs) {
    const rows = leg.columns.trim.pattern as unknown as (number[] | null)[] | undefined;
    if (!rows) continue;
    let previous: KitePattern | undefined;
    leg.columns.trim.pattern = rows.map((row) => {
      if (!row) return null;
      const pattern = readPattern(row, samples);
      if (pattern.period === 0) return pattern;
      previous = previous ? alignCycle(pattern, previous) : pattern;
      return previous;
    });
  }
  return passages;
}

/** The first cycle the kite flies on `leg`, or undefined where it flies none. */
export const firstPattern = (leg: Leg) =>
  leg.columns.trim.pattern?.find((pattern, i) => pattern && pattern.period > 0 && leg.columns.flying[i] > 0) ?? undefined;

/** Hours [h] after leaving at which the kite is first launched on `leg`, or undefined where it never is. */
export const firstLaunch = (leg: Leg) => legEvents(leg).find((event) => event.kind === 1)?.hours;

function blendAngles(from: number[] | undefined, to: number[] | undefined, share: number) {
  return from && to && from.map((angle, i) => interpolateAngle(angle, to[i], share));
}

function blendPattern(from: KitePattern | null, to: KitePattern | null, share: number): KitePattern | undefined {
  if (!from || !to) return from ?? to ?? undefined;
  if ((from.period === 0) !== (to.period === 0)) return share < 0.5 ? from : to;
  return {
    azimuth: blendAngles(from.azimuth, to.azimuth, share)!,
    elevation: blendAngles(from.elevation, to.elevation, share)!,
    nose: blendAngles(from.nose, to.nose, share),
    pitch: blendAngles(from.pitch, to.pitch, share),
    period: interpolate(from.period, to.period, share),
  };
}

/** Uniform Catmull-Rom spline through `before`, `from`, `to`, `after` at `share` of the way from `from` to `to`, and its slope. */
function catmullRom(before: number, from: number, to: number, after: number, share: number): [number, number] {
  const a = -before + 3 * from - 3 * to + after;
  const b = 2 * before - 5 * from + 4 * to - after;
  const c = to - before;
  return [0.5 * (2 * from + share * (c + share * (b + share * a))), 0.5 * (c + share * (2 * b + share * 3 * a))];
}

/** A closed sequence of angles [deg] as a periodic spline at `share` of the cycle, unwrapped around the segment it falls in, and its slope per cycle. */
function cycleAngle(angles: number[], share: number): [number, number] {
  const count = angles.length;
  const position = (((share % 1) + 1) % 1) * count;
  const low = Math.floor(position);
  const near = (k: number, reference: number) => interpolateAngle(reference, angles[(k + count) % count], 1);
  const from = angles[low];
  const to = near(low + 1, from);
  const [value, slope] = catmullRom(near(low - 1, from), from, to, near(low + 2, to), position - low);
  return [value, slope * count];
}

/** Where on the recorded `pattern` the kite is at `share` of its cycle and how it is pointed, all in degrees. */
export interface CyclePose {
  azimuth: number;
  elevation: number;
  nose: number;
  pitch: number;
}

/**
 * The kite's pose at `share` of the cycle of `pattern`, interpolated smoothly and periodically
 * through its samples; the nose follows the path where the run did not record it.
 */
export function cyclePose(pattern: KitePattern, share: number): CyclePose {
  const [azimuth, azimuthRate] = cycleAngle(pattern.azimuth, share);
  const [elevation, elevationRate] = cycleAngle(pattern.elevation, share);
  const path = degreesPerRadian * Math.atan2(azimuthRate * Math.cos(elevation / degreesPerRadian), elevationRate);
  return {
    azimuth,
    elevation,
    nose: pattern.nose ? cycleAngle(pattern.nose, share)[0] : path,
    pitch: pattern.pitch ? cycleAngle(pattern.pitch, share)[0] : 0,
  };
}

/** The recorded state of `leg` at `hours` since it left: position, wind and the rig's pose interpolated between samples, the recorded numbers held. */
export function stateAt(leg: Leg, hours: number): PassageState {
  const columns = leg.columns;
  const [i, share] = sampleAt(columns.t, hours);
  const j = Math.min(i + 1, columns.t.length - 1);
  const at = (column: number[]) => interpolate(column[i], column[j], share);
  const { chord, lift, spin, pattern } = columns.trim;
  return {
    hours,
    sample: i,
    lat: at(columns.lat) / 100,
    lon: at(columns.lon) / 100,
    course: interpolateAngle(columns.course[i], columns.course[j], share),
    windEast: at(columns.east) / 10,
    windNorth: at(columns.north) / 10,
    speed: columns.speed[i] / 10,
    thrust: columns.thrust[i] / 10,
    power: columns.power[i] / 100,
    apparentWind: at(columns.apparent_wind) / 10,
    apparentAngle: interpolateAngle(columns.apparent_angle[i], columns.apparent_angle[j], share),
    flying: columns.flying[i] > 0,
    chord: chord && interpolateAngle(chord[i], chord[j], share),
    lift: lift && lift[i] / 100,
    spin: spin && spin[i] / 100,
    pattern: pattern && blendPattern(pattern[i], pattern[j], share),
  };
}

/** Length [days] of the time axis that carries `leg` and, where given, `baseline`. */
export const passageDays = (leg: Leg, baseline?: Leg) =>
  Math.max(...[leg, baseline].filter((each): each is Leg => each !== undefined).map((each) => each.columns.t[each.columns.t.length - 1])) / 240;

/** Launch, landing and forced-landing events of `leg`, with where they happened. */
export function legEvents(leg: Leg): { hours: number; lat: number; lon: number; kind: number }[] {
  const columns = leg.columns;
  return columns.event.flatMap((kind, i) =>
    kind === 0 ? [] : [{ hours: columns.t[i] / 10, lat: columns.lat[i] / 100, lon: columns.lon[i] / 100, kind }],
  );
}

/** The wind field at absolute time `hours` [h], interpolated linearly between frames, `[east, north]` per grid cell [m/s]. */
export function windAt(field: WindField, hours: number): { east: number[]; north: number[] } {
  const position = (hours - field.start) / field.hours;
  const low = Math.max(Math.min(Math.floor(position), field.east.length - 1), 0);
  const high = Math.min(low + 1, field.east.length - 1);
  const share = Math.min(Math.max(position - low, 0), 1);
  const blend = (frames: number[][]) => frames[low].map((value, i) => interpolate(value, frames[high][i], share) / 10);
  return { east: blend(field.east), north: blend(field.north) };
}

/** A time cursor shared by the linked views of a passage. */
export class Timeline {
  hours = 0;
  duration = 1;
  playing = false;
  /** Whether playing starts over from the beginning at the end rather than stopping there. */
  loop = false;
  /** Hours of passage per second of animation. */
  rate = 8;
  /** Seconds of animation shown, running on while paused. */
  seconds = 0;
  private listeners = new Set<() => void>();

  /** Advance the animation by `dt` [s], and the cursor with it while playing. */
  tick(dt: number) {
    this.seconds += dt;
    if (!this.playing) return;
    const hours = this.hours + dt * this.rate;
    this.set(this.loop && hours >= this.duration ? 0 : hours);
  }

  set(hours: number) {
    this.hours = Math.min(Math.max(hours, 0), this.duration);
    if (this.hours >= this.duration) this.playing = false;
    this.notify();
  }

  /** Pause if playing, else play on from the cursor, or from the start once at the end. */
  toggle() {
    if (!this.playing && this.hours >= this.duration) this.hours = 0;
    this.playing = !this.playing;
    this.notify();
  }

  private notify() {
    this.listeners.forEach((listener) => listener());
  }

  subscribe(listener: () => void) {
    this.listeners.add(listener);
    return () => this.listeners.delete(listener);
  }
}

export const RIG_LABELS: Record<PassageDesign["rig"], string> = {
  none: "No rig",
  kite: "Towing kite",
  lei: "LEI kite",
  wings: "Wing sails",
  rotors: "Flettner rotors",
  suction: "Suction sails",
  vtol: "VTOL kite",
};

/** `rig` as a noun in running text, lower case but for the name of Flettner. */
export const rigNoun = (rig: PassageDesign["rig"]) => (rig === "rotors" ? "Flettner rotors" : RIG_LABELS[rig].toLowerCase());

/** The colour `rig` is drawn in, the same as in the paper's figures; the ship without a rig in the site's ink. */
export const rigColour = (rig: PassageDesign["rig"]) => (rig === "none" ? brandColour("ink") : figureColours[rig]);
