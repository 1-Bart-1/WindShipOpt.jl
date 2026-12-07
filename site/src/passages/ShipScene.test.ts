// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import * as THREE from "three";
import { describe, expect, it } from "vitest";
import { framePoints, hullGeometries, kiteAttitude, kiteVelocity, spherePosition } from "./ShipScene";
import type { KitePattern, PassageDesign } from "./passages";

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

describe("the kite's own motion, which its apparent wind is less", () => {
  const design: PassageDesign = { rig: "kite", area: 3200, length: 140, beam: 22, draft: 9, depth: 12, tether_length: 400, attach_position: 60, attach_height: 20 };
  const samples = Array.from({ length: 16 }, (_, k) => (360 * k) / 16);
  const circle: KitePattern = { azimuth: samples, elevation: samples.map(() => 30), nose: samples.map(() => 90), pitch: samples.map(() => 0), period: 40 };

  it("is the speed of its path along it, square to its tether", () => {
    for (const share of [0, 0.13, 0.5]) {
      const velocity = kiteVelocity(design, circle, share);
      const radius = 400 * Math.cos(THREE.MathUtils.degToRad(30));
      expect(velocity.length()).toBeCloseTo((2 * Math.PI * radius) / 40, 1);
      expect(velocity.dot(spherePosition(360 * share, 30))).toBeCloseTo(0, 6);
      expect(velocity.dot(spherePosition(360 * share + 90, 0))).toBeGreaterThan(0);
    }
  });

  it("is none for a kite held still", () => {
    expect(kiteVelocity(design, { ...circle, period: 0 }, 0.3).length()).toBe(0);
  });
});

describe("the view of the kite's pattern", () => {
  const onScreen = (point: THREE.Vector3, { look, half }: { look: THREE.Vector3; half: number }, aspect: number) => {
    const right = look.clone().cross(new THREE.Vector3(0, 1, 0)).normalize();
    const up = right.clone().cross(look);
    const depth = point.dot(look) * Math.tan(half);
    return [point.dot(right) / depth / aspect, point.dot(up) / depth];
  };
  const loop = Array.from({ length: 16 }, (_, k) => spherePosition(30 * Math.sin((2 * Math.PI * k) / 16), 30 + 12 * Math.sin((4 * Math.PI * k) / 16)).multiplyScalar(1000));

  for (const aspect of [0.6, 1.8]) {
    it(`fills a frame ${aspect} wide over high with the cycle, centred, whatever its height above the sea`, () => {
      const framing = framePoints(loop, aspect, 0.05);
      const reach = loop.map((point) => onScreen(point, framing, aspect)).flat().map(Math.abs);
      expect(Math.max(...reach)).toBeLessThan(0.85);
      expect(Math.max(...reach)).toBeGreaterThan(0.6);
    });
  }

  it("draws a kite held still large, its room round it filling the frame", () => {
    const still = [spherePosition(10, 50).multiplyScalar(1000)];
    const framing = framePoints(still, 1.8, 0.1);
    expect(onScreen(still[0], framing, 1.8).map(Math.abs)).toEqual([expect.closeTo(0, 9), expect.closeTo(0, 9)]);
    expect(Math.tan(framing.half)).toBeCloseTo(Math.tan(0.1) / 0.85, 9);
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
