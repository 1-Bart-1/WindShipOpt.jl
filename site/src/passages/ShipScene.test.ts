// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import * as THREE from "three";
import { describe, expect, it } from "vitest";
import { fitAbove, hullGeometries, kiteAttitude, spherePosition } from "./ShipScene";
import type { PassageDesign } from "./passages";

const axis = (x: number, y: number, z: number, attitude: THREE.Quaternion) => new THREE.Vector3(x, y, z).applyQuaternion(attitude);
const degrees = THREE.MathUtils.radToDeg;

describe("the kite drawn on its tether", () => {
  for (const [azimuth, elevation, nose, pitch] of [[-40, 20, 0, 0], [-150, 15, 80, 12], [30, 60, -120, -5], [10, 5, 170, 30]]) {
    it(`points its nose as recorded and lies square to it at ${azimuth}°, ${elevation}°, nose ${nose}°, pitch ${pitch}°`, () => {
      const attitude = kiteAttitude(azimuth, elevation, nose, pitch);
      const radial = spherePosition(azimuth, elevation);
      const back = axis(0, 1, 0, attitude);
      const chord = axis(0, 0, 1, attitude);
      const risingElevation = spherePosition(azimuth, elevation + 90);
      const risingAzimuth = spherePosition(azimuth + 90, 0);
      expect(degrees(Math.atan2(chord.dot(risingAzimuth), chord.dot(risingElevation)))).toBeCloseTo(nose, 6);
      expect(degrees(Math.asin(chord.dot(radial)))).toBeCloseTo(pitch, 6);
      expect(degrees(back.angleTo(radial))).toBeCloseTo(Math.abs(pitch), 6);
      expect(axis(1, 0, 0, attitude).cross(back).distanceTo(chord)).toBeLessThan(1e-9);
    });
  }
});

describe("the view of the kite's pattern", () => {
  const onScreen = (angle: number, { half, pitch }: { half: number; pitch: number }) => Math.tan(angle - pitch) / Math.tan(half);

  it("puts the horizon near the foot of the frame and the top of the pattern near its head", () => {
    const framing = fitAbove(0.6, 0.1);
    expect(onScreen(0, framing)).toBeCloseTo(-0.75, 9);
    expect(onScreen(0.6, framing)).toBeCloseTo(0.9, 6);
  });

  it("widens to hold a low pattern's breadth, the horizon kept where it was", () => {
    const framing = fitAbove(0.2, 0.5);
    expect(framing.half).toBe(0.5);
    expect(onScreen(0, framing)).toBeCloseTo(-0.75, 9);
    expect(onScreen(0.2, framing)).toBeLessThan(0.9);
  });
});

describe("the hull of the 3D view", () => {
  const extent = (design: PassageDesign) => {
    const box = new THREE.Box3();
    for (const geometry of Object.values(hullGeometries(design))) {
      geometry.computeBoundingBox();
      box.union(geometry.boundingBox!);
    }
    return box.getSize(new THREE.Vector3());
  };
  const ship: PassageDesign = { rig: "none", area: 0, length: 140, beam: 21.74, draft: 9.06, depth: 11.96 };

  it("is the paper's hull form with its deck and deckhouse, about as long and broad as the ship", () => {
    const geometries = hullGeometries(ship);
    expect(Object.keys(geometries)).toEqual(expect.arrayContaining(["deck", "ship", "topsides"]));
    const size = extent(ship);
    expect(size.x / ship.length).toBeGreaterThan(1);
    expect(size.x / ship.length).toBeLessThan(1.15);
    expect(size.z).toBeCloseTo(ship.beam, 0);
  });

  it("stretches with the ship it carries", () => {
    const longer = extent({ ...ship, length: 280, beam: 43.48 });
    const size = extent(ship);
    expect(longer.x / size.x).toBeCloseTo(2, 6);
    expect(longer.z / size.z).toBeCloseTo(2, 6);
  });
});
