// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { readdirSync, statSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { passagesDirectory } from "../../data";
import * as THREE from "three";
import { alignCycle, cyclePose, findLeg, fuelSaving, interpolateAngle, legEvents, passageDays, readPassages, readPattern, sampleAt, stateAt, Timeline, windAt, type KitePattern, type Leg, type WindField } from "./passages";
import { disposeTree } from "./scene";

/** A recorded cycle of two samples, its angles and period [deg, s] from `first` up in steps of 2. */
const cycle = (first: number): KitePattern => readPattern([10, 20, 30, 40, 50, 60, 70, 80, 90].map((tenths) => tenths + 10 * (first - 1)), 2);

const leg: Leg = {
  design: 1,
  direction: "out",
  departure: 0,
  start: 100,
  duration: 12,
  columns: {
    t: [0, 60, 120],
    lat: [1000, 1100, 1200],
    lon: [-500, -600, -700],
    course: [350, 10, 20],
    east: [10, 20, 30],
    north: [0, 0, 0],
    speed: [100, 110, 120],
    thrust: [500, 600, 700],
    power: [1000, 900, 800],
    apparent_wind: [100, 100, 100],
    apparent_angle: [-170, 170, 160],
    flying: [0, 1, 1],
    event: [0, 1, 0],
    trim: { pattern: [null, cycle(1), cycle(3)] },
  },
};

describe("a passage replayed at a time", () => {
  it("finds the sample before the time and the share of the way to the next", () => {
    expect(sampleAt(leg.columns.t, 0)).toEqual([0, 0]);
    expect(sampleAt(leg.columns.t, 3)).toEqual([0, 0.5]);
    expect(sampleAt(leg.columns.t, 6)).toEqual([1, 0]);
    expect(sampleAt(leg.columns.t, 12)).toEqual([2, 0]);
    expect(sampleAt(leg.columns.t, 99)).toEqual([2, 0]);
  });

  it("interpolates angles the short way round", () => {
    expect(interpolateAngle(350, 10, 0.5)).toBeCloseTo(360);
    expect(interpolateAngle(-170, 170, 0.5)).toBeCloseTo(-180);
  });

  it("shows the recorded state exactly at a sample", () => {
    const state = stateAt(leg, 6);
    expect(state.lat).toBe(11);
    expect(state.lon).toBe(-6);
    expect(state.speed).toBe(11);
    expect(state.thrust).toBe(60);
    expect(state.power).toBe(9);
    expect(state.flying).toBe(true);
    expect(state.pattern?.azimuth).toEqual([1, 2]);
    expect(state.pattern?.elevation).toEqual([3, 4]);
    expect(state.pattern?.nose).toEqual([5, 6]);
    expect(state.pattern?.pitch).toEqual([7, 8]);
    expect(state.pattern?.period).toBe(9);
  });

  it("switches between a still kite and a flown pattern rather than blending them", () => {
    const still = readPattern([30, 30, 50, 50, 70, 70, 90, 90, 0], 2);
    const held: Leg = { ...leg, columns: { ...leg.columns, trim: { pattern: [null, cycle(1), still] } } };
    expect(stateAt(held, 8)?.pattern?.period).toBe(9);
    expect(stateAt(held, 10)?.pattern?.period).toBe(0);
    expect(stateAt(held, 10)?.pattern?.azimuth).toEqual([3, 3]);
  });

  it("keeps the kite stowed until the sample it launched at", () => {
    expect(stateAt(leg, 3).flying).toBe(false);
    expect(stateAt(leg, 5.9).flying).toBe(false);
    expect(stateAt(leg, 6).flying).toBe(true);
  });

  it("holds speed, thrust, power and the rig's numbers at the recorded sample between samples", () => {
    const wings: Leg = { ...leg, columns: { ...leg.columns, trim: { chord: [0, 20, 40], lift: [100, 150, 200], spin: [10, 20, 30] } } };
    const state = stateAt(wings, 3);
    expect([state.speed, state.thrust, state.power]).toEqual([10, 50, 10]);
    expect([state.lift, state.spin]).toEqual([1, 0.1]);
  });

  it("lists the launches where the run launched", () => {
    expect(legEvents(leg)).toEqual([{ hours: 6, lat: 11, lon: -6, kind: 1 }]);
  });

  it("finds a leg by design, direction and departure", () => {
    expect(findLeg({ route: "x", legs: [leg] }, 1, "out", 0)).toBe(leg);
    expect(findLeg({ route: "x", legs: [leg] }, 1, "back", 0)).toBeUndefined();
  });
});

describe("a recorded kite cycle", () => {
  it("is read from a row of azimuths, elevations, nose angles, pitches and period, or of the first two and period in older runs", () => {
    expect(readPattern([10, 20, 30, 40, 50, 60, 70, 80, 90], 2)).toEqual({ azimuth: [1, 2], elevation: [3, 4], nose: [5, 6], pitch: [7, 8], period: 9 });
    expect(readPattern([10, 20, 30, 40, 90, 60, 70, 80, 90], 4)).toEqual({ azimuth: [1, 2, 3, 4], elevation: [9, 6, 7, 8], period: 9 });
  });

  it("is read into every leg of a loaded route, its stowed samples left empty", () => {
    const loaded = { route: "x", legs: [{ ...leg, columns: { ...leg.columns, trim: { pattern: [null, [10, 20, 30, 40, 90]] } } }] } as unknown as Parameters<typeof readPassages>[0];
    expect(readPassages(loaded, 2).legs[0].columns.trim.pattern).toEqual([null, { azimuth: [1, 2], elevation: [3, 4], period: 9 }]);
  });

  // A figure eight on the tether sphere, 16 samples a cycle as a run records it.
  const eight = (share: number) => ({ azimuth: -40 + 25 * Math.sin(2 * Math.PI * share), elevation: 22 + 10 * Math.sin(4 * Math.PI * share) });
  const samples = Array.from({ length: 16 }, (_, k) => eight(k / 16));
  const pattern: KitePattern = { azimuth: samples.map((point) => point.azimuth), elevation: samples.map((point) => point.elevation), period: 60 };

  it("passes through the recorded samples and closes on itself", () => {
    samples.forEach((point, k) => {
      expect(cyclePose(pattern, k / 16).azimuth).toBeCloseTo(point.azimuth, 9);
      expect(cyclePose(pattern, k / 16).elevation).toBeCloseTo(point.elevation, 9);
    });
    expect(cyclePose(pattern, 1.25).azimuth).toBeCloseTo(cyclePose(pattern, 0.25).azimuth, 9);
  });

  it("follows the figure eight between samples far closer than straight lines between them", () => {
    for (let k = 0; k < 16; k++) {
      const share = (k + 0.5) / 16;
      const { azimuth, elevation } = cyclePose(pattern, share);
      const truth = eight(share);
      const straight = (samples[k].elevation + samples[(k + 1) % 16].elevation) / 2;
      expect(Math.hypot(azimuth - truth.azimuth, elevation - truth.elevation)).toBeLessThan(0.25);
      expect(Math.abs(elevation - truth.elevation)).toBeLessThanOrEqual(Math.abs(straight - truth.elevation) + 1e-9);
    }
  });

  it("turns the nose along the path where the run did not record it", () => {
    const along = (Math.atan2(50 * Math.PI * Math.cos((22 * Math.PI) / 180), 40 * Math.PI) * 180) / Math.PI;
    expect(Math.abs(cyclePose(pattern, 0).nose - along)).toBeLessThan(3);
    expect(Math.abs(cyclePose(pattern, 0.25).nose)).toBeGreaterThan(90);
  });

  it("starts a cycle where it lines up with the one before and runs it the same way round, so blending the two keeps a figure eight", () => {
    const shifted = (k: number) => (values: number[]) => values.map((_, i) => values[(i + k) % 16]);
    const backwards = (values: number[]) => values.map((_, i) => values[(16 - i) % 16]);
    const nose = samples.map((_, k) => 10 * k);
    const recorded = { ...pattern, nose, pitch: nose };
    const later = { azimuth: backwards(shifted(5)(pattern.azimuth)), elevation: backwards(shifted(5)(pattern.elevation)), nose: backwards(shifted(5)(nose)), pitch: backwards(shifted(5)(nose)), period: 60 };
    const aligned = alignCycle(later, recorded);
    expect(aligned.azimuth).toEqual(pattern.azimuth);
    expect(aligned.elevation).toEqual(pattern.elevation);
    expect(aligned.pitch).toEqual(nose);
    expect(aligned.nose).toEqual(nose.map((angle) => angle + 180));
  });

  it("keeps the recorded nose and pitch where the run recorded them, across the turn at ±180°", () => {
    const recorded = { ...pattern, nose: samples.map((_, k) => (k % 2 ? 175 : -175)), pitch: samples.map(() => 5) };
    expect(Math.abs(cyclePose(recorded, 1 / 32).nose)).toBeGreaterThan(175);
    expect(cyclePose(recorded, 0.3).pitch).toBeCloseTo(5, 9);
  });
});

describe("the time cursor", () => {
  it("stops at the end of the passage and plays again from the start", () => {
    const timeline = new Timeline();
    timeline.duration = 10;
    timeline.toggle();
    expect(timeline.playing).toBe(true);
    timeline.set(10);
    expect(timeline.playing).toBe(false);
    expect(timeline.hours).toBe(10);
    timeline.toggle();
    expect(timeline.playing).toBe(true);
    expect(timeline.hours).toBe(0);
  });

  it("runs the animation on while paused and the passage only while playing", () => {
    const timeline = new Timeline();
    timeline.duration = 10;
    timeline.rate = 4;
    timeline.tick(0.5);
    expect([timeline.seconds, timeline.hours]).toEqual([0.5, 0]);
    timeline.toggle();
    timeline.tick(0.5);
    expect([timeline.seconds, timeline.hours]).toEqual([1, 2]);
  });
});

describe("the panels' time axis", () => {
  it("spans the longer of the passage and its baseline", () => {
    const baseline = { ...leg, columns: { ...leg.columns, t: [0, 60, 480] } };
    expect(passageDays(leg, baseline)).toBe(2);
    expect(passageDays(baseline, leg)).toBe(2);
    expect(passageDays(leg)).toBe(0.5);
  });
});

describe("the three.js scene helpers", () => {
  it("disposes the geometry and material of everything under an object", () => {
    const geometry = new THREE.BufferGeometry();
    const material = new THREE.MeshBasicMaterial();
    let disposed = 0;
    geometry.addEventListener("dispose", () => disposed++);
    material.addEventListener("dispose", () => disposed++);
    const root = new THREE.Group();
    root.add(new THREE.Mesh(geometry, material));
    disposeTree(root);
    expect(disposed).toBe(2);
  });
});

describe("the fuel energy a rig saves on a passage", () => {
  it("is the share of the fuel energy the ship without a rig burns, unknown where a run did not record it", () => {
    expect(fuelSaving({ ...leg, fuel_energy: 750 }, { ...leg, fuel_energy: 1000 })).toBeCloseTo(25, 12);
    expect(fuelSaving(leg, { ...leg, fuel_energy: 1000 })).toBeUndefined();
  });
});

describe("the exported wind field", () => {
  const field: WindField = { start: 0, lat0: 0, lon0: 0, spacing: 5, nlat: 1, nlon: 1, hours: 12, east: [[10], [20]], north: [[0], [40]] };
  it("is interpolated between frames and clamped to them", () => {
    expect(windAt(field, 6)).toEqual({ east: [1.5], north: [2] });
    expect(windAt(field, -1)).toEqual({ east: [1], north: [0] });
    expect(windAt(field, 99)).toEqual({ east: [2], north: [4] });
  });
});

describe("the passage files", () => {
  const directory = passagesDirectory();
  it.runIf(directory)("fit a static site", () => {
    const files = readdirSync(directory!).filter((name) => /^(passages|winds)-.*\.json$/.test(name));
    expect(files.length).toBeGreaterThan(0);
    const bytes = (name: string) => statSync(join(directory!, name)).size;
    for (const name of files) expect(bytes(name)).toBeLessThan(3_500_000);
    expect(files.reduce((total, name) => total + bytes(name), 0)).toBeLessThan(25_000_000);
  });
});
