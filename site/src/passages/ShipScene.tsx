// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import * as THREE from "three";
import { Line2 } from "three/examples/jsm/lines/Line2.js";
import { LineGeometry } from "three/examples/jsm/lines/LineGeometry.js";
import { LineMaterial } from "three/examples/jsm/lines/LineMaterial.js";
import { figureColours } from "../paper";
import hull from "../ship/hull.json";
import { cyclePose, rigColour, type KitePattern, type PassageDesign, type PassageState } from "./passages";
import { brandColour } from "../brand";
import { disposeTree, OrbitScene, type CameraView } from "./scene";

/** Seconds of animation one recorded kite cycle is shown in. */
export const CYCLE_SECONDS = 6;

/** Points drawn along the pattern's dashed loop. */
const LOOP_POINTS = 96;

/** Distance [m] ahead of the kite view's camera it turns about when dragged, so a drag looks round. */
const LOOK_AHEAD = 20;

/** Lowest height of the camera above the water [m]. */
const LOWEST_EYE = 1.5;

/** Seconds the ship view takes to settle on a new framing, and the kite view, which turns with its pattern at once, to narrow its field of view; it widens faster. */
const CAMERA_SETTLING = 0.4;
const NARROWING = 1.5;
const WIDENING = 0.1;

/** Opacity of the loop the kite last flew, or will fly first, while it is stowed. */
const STOWED_LOOP = 0.35;

/** Reach [kite spans] of the streaks around a flying kite, either way along the wind and across it. */
const STREAK_REACH = 3;

/** Share of a cycle either side of a point the kite's velocity there is taken over. */
const VELOCITY_STEP = 0.002;

/**
 * The air the streaks show: about `centre` [m] over `reach` [m] either way, along the apparent
 * `wind` [m/s], drifting `pace` [1/s] of their run each second of animation.
 */
interface Airflow {
  centre: THREE.Vector3;
  reach: number;
  wind: THREE.Vector3;
  pace: number;
}

/** What the ship scene frames: the ship with its rig close by, or the kite flying its pattern. */
export type ShipView = "ship" | "kite";

/** Direction the sunlight comes from: high, ahead and to starboard, so the side the ship view looks at is lit. */
const SUN = new THREE.Vector3(0.4, 0.7, 0.6).normalize();

/** A matte material in the CSS colour `colour`, shaded by the scene's light. */
const matte = (colour: string, options: THREE.MeshLambertMaterialParameters = {}) =>
  new THREE.MeshLambertMaterial({ color: colour, ...options });

/** A mesh of `geometry` in `material` that casts shadows and takes them. */
function solid(geometry: THREE.BufferGeometry, material: THREE.Material): THREE.Mesh {
  const mesh = new THREE.Mesh(geometry, material);
  mesh.castShadow = true;
  mesh.receiveShadow = true;
  return mesh;
}

/**
 * The paper's hull and deck of the passage ship, as triangles by colour name of the figure theme, scaled to the length,
 * beam and draft of `design`: x ahead, y up and z to starboard [m].
 */
export function hullGeometries(design: PassageDesign): Record<string, THREE.BufferGeometry> {
  const scale = [design.length / hull.length, design.beam / hull.beam, design.draft / hull.draft];
  return Object.fromEntries(Object.entries(hull.faces).map(([colour, faces]) => {
    const positions: number[] = [];
    for (const face of faces) {
      const corner = (k: number) => [face[3 * k] * scale[0], face[3 * k + 2] * scale[2], -face[3 * k + 1] * scale[1]];
      for (let k = 1; k + 1 < face.length / 3; k++) positions.push(...corner(0), ...corner(k), ...corner(k + 1));
    }
    const geometry = new THREE.BufferGeometry();
    geometry.setAttribute("position", new THREE.Float32BufferAttribute(positions, 3));
    geometry.computeVertexNormals();
    return [colour, geometry];
  }));
}

/** The hull and deck of `design`, each face shaded by the scene's light. */
function hullMesh(design: PassageDesign): THREE.Group {
  const group = new THREE.Group();
  for (const [colour, geometry] of Object.entries(hullGeometries(design))) group.add(solid(geometry, matte(figureColours[colour])));
  return group;
}

/** A foundation of `geometry` in the figure theme's ship colour, from the water line up to `height` [m] at `position` and `offset`. */
function foundation(geometry: THREE.BufferGeometry, height: number, position: number, offset: number): THREE.Mesh {
  geometry.translate(0, height / 2, 0);
  const mesh = solid(geometry, matte(figureColours.ship));
  mesh.position.set(position, 0, offset);
  return mesh;
}

/** Unit position at `azimuth` [deg from the bow, positive to starboard] and `elevation` [deg]: x ahead, y up, z to starboard. */
export function spherePosition(azimuth: number, elevation: number): THREE.Vector3 {
  const azimuthRadians = THREE.MathUtils.degToRad(azimuth);
  const elevationRadians = THREE.MathUtils.degToRad(elevation);
  return new THREE.Vector3(
    Math.cos(elevationRadians) * Math.cos(azimuthRadians),
    Math.sin(elevationRadians),
    Math.cos(elevationRadians) * Math.sin(azimuthRadians),
  );
}

/**
 * Rotation of a kite drawn with its span along x, its back along y and its chord along z, at `azimuth` and `elevation` [deg]
 * on its tether sphere: its nose `nose` [deg] from rising elevation towards rising azimuth and pitched `pitch` [deg] out of
 * the sphere, away from the ship.
 */
export function kiteAttitude(azimuth: number, elevation: number, nose: number, pitch: number): THREE.Quaternion {
  const radial = spherePosition(azimuth, elevation);
  const risingElevation = spherePosition(azimuth, elevation + 90);
  const risingAzimuth = spherePosition(azimuth + 90, 0);
  const [noseRadians, pitchRadians] = [nose, pitch].map(THREE.MathUtils.degToRad);
  const along = risingElevation.multiplyScalar(Math.cos(noseRadians)).addScaledVector(risingAzimuth, Math.sin(noseRadians));
  const chord = along.clone().multiplyScalar(Math.cos(pitchRadians)).addScaledVector(radial, Math.sin(pitchRadians));
  const back = radial.multiplyScalar(Math.cos(pitchRadians)).addScaledVector(along, -Math.sin(pitchRadians));
  const span = new THREE.Vector3().crossVectors(back, chord);
  return new THREE.Quaternion().setFromRotationMatrix(new THREE.Matrix4().makeBasis(span, back, chord));
}

/** Where the kite's tether leaves the ship of `design` [m]. */
const tetherAnchor = (design: PassageDesign) => new THREE.Vector3(design.attach_position!, design.attach_height!, 0);

/** Position [m] of the kite of `design` at `azimuth` and `elevation` [deg] on its tether sphere. */
const kitePosition = (design: PassageDesign, azimuth: number, elevation: number) =>
  tetherAnchor(design).addScaledVector(spherePosition(azimuth, elevation), design.tether_length!);

/** Velocity [m/s] of the kite of `design` at `share` of the cycle of `pattern`, zero for a kite held still. */
export function kiteVelocity(design: PassageDesign, pattern: KitePattern, share: number): THREE.Vector3 {
  if (pattern.period === 0) return new THREE.Vector3();
  const at = (shift: number) => {
    const pose = cyclePose(pattern, share + shift);
    return kitePosition(design, pose.azimuth, pose.elevation);
  };
  return at(VELOCITY_STEP).sub(at(-VELOCITY_STEP)).divideScalar(2 * VELOCITY_STEP * pattern.period);
}

/** The path of a kite's cycle on its tether sphere, without how it is pointed. */
type KitePath = Pick<KitePattern, "azimuth" | "elevation">;

/** Unit direction, seen from the tether's anchor, of the middle of the cycle `pattern`. */
function patternCentre(pattern: KitePath): THREE.Vector3 {
  const sum = new THREE.Vector3();
  pattern.azimuth.forEach((azimuth, i) => sum.add(spherePosition(azimuth, pattern.elevation[i])));
  return sum.normalize();
}

/** Share of the half height of a frame below its middle the horizon is put at, and above it the top of what is framed. */
const HORIZON = 0.75;
const TOP = 0.9;

/**
 * Half the vertical field of view and the upward pitch [rad] of a camera on the sea that puts
 * the horizon at `HORIZON` below the middle of the frame and `top` [rad above the horizon] at
 * `TOP` above it, at least `half` [rad] wide.
 */
export function fitAbove(top: number, half: number): { half: number; pitch: number } {
  const pitchOf = (half: number) => Math.atan(HORIZON * Math.tan(half));
  let low = half;
  let high = Math.PI / 2 - 0.01;
  if (Math.tan(top - pitchOf(low)) <= TOP * Math.tan(low)) return { half: low, pitch: pitchOf(low) };
  for (let k = 0; k < 40; k++) {
    const middle = (low + high) / 2;
    if (Math.tan(top - pitchOf(middle)) > TOP * Math.tan(middle)) low = middle;
    else high = middle;
  }
  return { half: high, pitch: pitchOf(high) };
}

/** A stand-in cycle in the middle of the wind window downwind of the ship at `state`, to frame the kite view where no flown cycle is known. */
function windowPattern(state: PassageState): KitePath {
  const samples = Array.from({ length: 16 }, (_, k) => (2 * Math.PI * k) / 16);
  return {
    azimuth: samples.map((angle) => state.apparentAngle + 180 + 30 * Math.sin(angle)),
    elevation: samples.map((angle) => 22 + 12 * Math.sin(2 * angle)),
  };
}

/** Camera position, target and vertical field of view [deg]. */
interface Framing {
  position: THREE.Vector3;
  target: THREE.Vector3;
  fov: number;
}

/** The ship carrying its rig on the water, with a kite on its tether where it flies. */
export class ShipScene extends OrbitScene {
  private root = new THREE.Group();
  private sun = new THREE.DirectionalLight(0xffffff, 2);
  private wings: THREE.Object3D[] = [];
  private rotors: THREE.Object3D[] = [];
  private kite?: THREE.Group;
  private bundle?: THREE.Object3D;
  private tether?: Line2;
  private loop?: Line2;
  private design?: PassageDesign;
  private view: ShipView = "ship";
  private streaks: { line: Line2; offset: number }[] = [];
  private spinAngle = 0;
  private seconds?: number;
  /** The cycle the kite last flew, or before it first flies the one it will: the kite view frames it while the kite is stowed. */
  private restingPattern?: KitePattern;
  /** Framing the camera eases towards; undefined once the viewer moves it. */
  private framing?: Framing;
  private framed = false;

  /** A ship drawn in `host`, at a video's pixels while `recording`. */
  constructor(host: HTMLElement, recording = false) {
    super(host, 36, 1, 40000, recording);
    this.controls.addEventListener("start", () => { this.framing = undefined; });
    this.renderer.shadowMap.enabled = true;
    this.renderer.shadowMap.type = THREE.PCFSoftShadowMap;
    this.scene.background = new THREE.Color(brandColour("sky"));
    const water = new THREE.Mesh(new THREE.CircleGeometry(30000, 64),
      new THREE.MeshBasicMaterial({ color: figureColours.sea }));
    water.rotation.x = -Math.PI / 2;
    this.sun.castShadow = true;
    this.sun.shadow.mapSize.set(2048, 2048);
    this.scene.add(water, new THREE.HemisphereLight(brandColour("sky"), brandColour("teal-light"), 3.5), this.sun, this.sun.target, this.root);
  }

  /** Aim the sun's shadows at a ship `length` [m] long and its rig `height` [m] tall, on the water around it. */
  private shadeShip(length: number, height: number) {
    const reach = Math.max(length, height) * 0.75;
    this.sun.position.copy(SUN).multiplyScalar(reach * 3);
    Object.assign(this.sun.shadow.camera, { left: -reach, right: reach, top: reach, bottom: -reach, near: reach, far: reach * 5 });
    this.sun.shadow.camera.updateProjectionMatrix();
    const shadows = new THREE.Mesh(new THREE.PlaneGeometry(4 * reach, 4 * reach), new THREE.ShadowMaterial({ opacity: 0.25 }));
    shadows.rotation.x = -Math.PI / 2;
    shadows.position.y = 0.05;
    shadows.receiveShadow = true;
    this.root.add(shadows);
  }

  override resize() {
    super.resize();
    const { clientWidth, clientHeight } = this.host;
    for (const line of [this.tether, this.loop, this.streaks[0]?.line]) line?.material.resolution.set(clientWidth, clientHeight);
    if (this.framing && this.design && this.view === "ship") this.framing = this.shipFraming(this.design);
    this.framed = false;
  }

  /** Whether the kite is stowed on deck; false for a ship without a kite. */
  get kiteStowed(): boolean {
    return Boolean(this.kite) && !this.kite!.visible;
  }

  /** Frame the kite view on `pattern`, the first cycle the kite will fly, until it flies. */
  expectPattern(pattern: KitePattern | undefined) {
    this.restingPattern = pattern;
  }

  /** Rebuild the ship and rig of `design`, framed as `view` asks. */
  showDesign(design: PassageDesign, view: ShipView) {
    this.design = design;
    this.view = view;
    disposeTree(this.root);
    this.root.clear();
    this.wings = [];
    this.rotors = [];
    this.kite = undefined;
    this.bundle = undefined;
    this.tether = undefined;
    this.loop = undefined;
    this.root.add(hullMesh(design));
    this.shadeShip(design.length, (design.foot_height ?? 0) + (design.height ?? 0));
    if (design.rig === "wings") {
      design.positions!.forEach((position, i) => this.addWing(design, position, design.offsets?.[i] ?? 0));
    } else if (design.rig === "rotors") {
      design.positions!.forEach((position, i) => this.addRotor(design, position, design.offsets?.[i] ?? 0));
    } else if (design.rig === "kite") {
      this.addKite(design);
    }
    this.addStreaks();
    this.framing = this.shipFraming(design);
    this.framed = false;
    this.updateCamera(0);
    this.framed = view === "ship";
  }

  /** The deck and the rig on it, from low on the starboard quarter, backed off on a tall frame and closer on a wide one. */
  private shipFraming(design: PassageDesign): Framing {
    const top = (design.height ?? design.length * 0.12) * 0.55;
    const { aspect } = this.camera;
    const reach = Math.max(design.length * 1.6, (design.height ?? 0) * 2.4) * (aspect < 1 ? 1 / aspect : Math.max(Math.min(1, 1.6 / aspect), 0.8));
    return { target: new THREE.Vector3(0, top, 0), position: new THREE.Vector3(-reach * 0.72, top + reach * 0.18, reach * 0.68), fov: 36 };
  }

  /**
   * The kite's cycle `pattern` from low behind the tether's anchor, looking up at it with the
   * horizon near the foot of the frame and the whole cycle above it.
   */
  private kiteFraming(design: PassageDesign, pattern: KitePath): Framing {
    const centre = patternCentre(pattern);
    const backward = new THREE.Vector3(centre.x, 0, centre.z).normalize().multiplyScalar(-design.tether_length! * 0.12);
    const position = tetherAnchor(design).add(backward);
    const points = pattern.azimuth.map((azimuth, i) => kitePosition(design, azimuth, pattern.elevation[i]).sub(position));
    const bearings = points.map((point) => Math.atan2(point.z, point.x));
    const middle = Math.atan2(Math.sin(Math.max(...bearings)) + Math.sin(Math.min(...bearings)), Math.cos(Math.max(...bearings)) + Math.cos(Math.min(...bearings)));
    const heading = new THREE.Vector3(Math.cos(middle), 0, Math.sin(middle));
    const side = new THREE.Vector3(-heading.z, 0, heading.x);
    const margin = (design.span! / design.tether_length!) * 0.8;
    const top = Math.max(...points.map((point) => Math.atan2(point.y, point.dot(heading)))) + margin;
    const across = Math.max(...points.map((point) => Math.abs(Math.atan2(point.dot(side), point.dot(heading))))) + margin;
    const { half, pitch } = fitAbove(top, Math.atan(Math.tan(across) / TOP / this.camera.aspect));
    const look = heading.clone().multiplyScalar(Math.cos(pitch)).setY(Math.sin(pitch));
    return { position, target: position.clone().addScaledVector(look, LOOK_AHEAD), fov: THREE.MathUtils.radToDeg(2 * half) };
  }

  private addWing(design: PassageDesign, position: number, offset: number) {
    const shape = new THREE.Shape();
    const halfWidth = design.width! / 2;
    const thickness = design.width! * 0.1;
    shape.moveTo(-halfWidth, 0);
    shape.quadraticCurveTo(0, thickness * 1.4, halfWidth, 0);
    shape.quadraticCurveTo(0, -thickness * 1.4, -halfWidth, 0);
    const geometry = new THREE.ExtrudeGeometry(shape, { depth: design.height!, bevelEnabled: false, curveSegments: 12 });
    geometry.rotateX(-Math.PI / 2);
    const wing = solid(geometry, matte(rigColour("wings")));
    wing.position.set(position, design.foot_height!, offset);
    this.root.add(wing, foundation(new THREE.BoxGeometry(design.width!, design.foot_height!, thickness * 1.4), design.foot_height!, position, offset));
    this.wings.push(wing);
  }

  private addRotor(design: PassageDesign, position: number, offset: number) {
    const radius = design.diameter! / 2;
    const rotor = new THREE.Group();
    rotor.add(solid(new THREE.CylinderGeometry(radius, radius, design.height!, 32), matte(rigColour("rotors"))));
    const cap = solid(new THREE.CylinderGeometry(radius * 1.25, radius * 1.25, design.height! * 0.012, 32), matte(brandColour("ink")));
    cap.position.y = design.height! / 2;
    for (const side of [1, -1]) {
      const stripe = solid(new THREE.BoxGeometry(radius * 0.5, design.height!, radius * 0.08), matte(brandColour("paper")));
      stripe.position.set(side * radius * 0.97, 0, 0);
      rotor.add(stripe);
    }
    rotor.add(cap);
    rotor.position.set(position, design.foot_height! + design.height! / 2, offset);
    this.root.add(rotor, foundation(new THREE.CylinderGeometry(radius, radius, design.foot_height!, 32), design.foot_height!, position, offset));
    this.rotors.push(rotor);
  }

  private addKite(design: PassageDesign) {
    const span = design.span!;
    const chord = design.area / span;
    const segments = 14;
    const positions: number[] = [];
    const indices: number[] = [];
    for (let i = 0; i <= segments; i++) {
      const station = -1 + (2 * i) / segments;
      const x = (station * span) / 2;
      const y = -0.25 * span * station * station;
      positions.push(x, y, -chord / 2, x, y, chord / 2);
      if (i < segments) indices.push(2 * i, 2 * i + 1, 2 * i + 2, 2 * i + 1, 2 * i + 3, 2 * i + 2);
    }
    const geometry = new THREE.BufferGeometry();
    geometry.setAttribute("position", new THREE.Float32BufferAttribute(positions, 3));
    geometry.setIndex(indices);
    geometry.computeVertexNormals();
    this.kite = new THREE.Group().add(solid(geometry, matte(rigColour("kite"), { side: THREE.DoubleSide })));
    this.root.add(this.kite);
    const bundle = solid(new THREE.SphereGeometry(design.beam * 0.22, 16, 16), matte(rigColour("kite")));
    bundle.scale.y = 0.5;
    bundle.position.set(design.attach_position!, design.attach_height! + 2, 0);
    this.bundle = bundle;
    this.root.add(bundle);
    const mast = solid(new THREE.CylinderGeometry(0.4, 0.6, design.attach_height!, 8), matte(brandColour("ink")));
    mast.position.set(design.attach_position!, design.attach_height! / 2, 0);
    this.root.add(mast);
    const resolution = new THREE.Vector2(this.host.clientWidth, this.host.clientHeight);
    const dash = design.tether_length! * 0.015;
    this.tether = new Line2(new LineGeometry(), new LineMaterial({ color: brandColour("ink"), linewidth: 2, resolution }));
    this.loop = new Line2(new LineGeometry(), new LineMaterial({ color: figureColours.accent, linewidth: 3, transparent: true, dashed: true, dashSize: dash, gapSize: dash * 0.7, resolution }));
    for (const line of [this.tether, this.loop]) {
      line.frustumCulled = false;
      this.root.add(line);
    }
  }

  private addStreaks() {
    this.streaks = [];
    const material = new LineMaterial({ color: brandColour("mid"), linewidth: 2, transparent: true, opacity: 0.8, resolution: new THREE.Vector2(this.host.clientWidth, this.host.clientHeight) });
    const geometry = new LineGeometry().setPositions([0, 0, 0, 1, 0, 0]);
    for (let i = 0; i < 60; i++) {
      const line = new Line2(geometry, material);
      this.root.add(line);
      this.streaks.push({ line, offset: Math.random() });
    }
  }

  /** Draw the rig at the recorded `state` at `seconds` [s] of animation; the spin and the kite's cycle follow those seconds. */
  update(state: PassageState, seconds: number) {
    const design = this.design;
    if (!design) return;
    const dt = this.seconds === undefined ? 0 : Math.min(Math.max(seconds - this.seconds, 0), 0.1);
    this.seconds = seconds;
    for (const wing of this.wings) wing.rotation.y = -THREE.MathUtils.degToRad(state.chord ?? 0);
    this.spinAngle += dt * (state.spin ?? 0) * 3;
    for (const rotor of this.rotors) rotor.rotation.y = -this.spinAngle;
    this.updateKite(state, seconds);
    this.updateStreaks(this.airflow(state, seconds), dt);
    this.updateCamera(dt);
  }

  private updateKite(state: PassageState, seconds: number) {
    const design = this.design!;
    if (!this.kite) return;
    const { pattern } = state;
    const flying = Boolean(pattern) && state.flying;
    this.kite.visible = flying;
    this.bundle!.visible = !flying && this.view === "ship";
    this.tether!.visible = flying;
    if (flying && pattern!.period > 0) this.restingPattern = pattern;
    const shown = flying ? pattern! : this.view === "kite" ? this.restingPattern : undefined;
    this.loop!.visible = Boolean(shown) && shown!.period > 0;
    this.loop!.material.opacity = flying ? 1 : STOWED_LOOP;
    if (this.loop!.visible) this.drawLoop(design, shown!);
    if (this.framing && this.view === "kite") this.framing = this.kiteFraming(design, shown ?? windowPattern(state));
    if (!flying) return;
    const pose = cyclePose(pattern!, pattern!.period === 0 ? 0 : seconds / CYCLE_SECONDS);
    const anchor = tetherAnchor(design);
    const position = kitePosition(design, pose.azimuth, pose.elevation);
    this.kite.position.copy(position);
    this.kite.quaternion.copy(kiteAttitude(pose.azimuth, pose.elevation, pose.nose, pose.pitch));
    this.tether!.geometry.setPositions([...anchor.toArray(), ...position.toArray()]);
  }

  private drawLoop(design: PassageDesign, pattern: KitePattern) {
    this.loop!.geometry.setPositions(Array.from({ length: LOOP_POINTS + 1 }, (_, k) => {
      const point = cyclePose(pattern, k / LOOP_POINTS);
      return kitePosition(design, point.azimuth, point.elevation).toArray();
    }).flat());
    this.loop!.computeLineDistances();
  }

  /**
   * The air the streaks show: around the kite, the apparent wind it flies in, the wind the ship
   * feels less the kite's own velocity, sped up as the kite's cycle is; else around the deck.
   */
  private airflow(state: PassageState, seconds: number): Airflow {
    const design = this.design!;
    const angle = THREE.MathUtils.degToRad(state.apparentAngle);
    const wind = new THREE.Vector3(-Math.cos(angle), 0, -Math.sin(angle)).multiplyScalar(state.apparentWind);
    const pattern = state.pattern;
    if (this.view === "ship" || !this.kite?.visible || !pattern) {
      return { centre: new THREE.Vector3(0, design.length * 0.15, 0), reach: design.length, wind, pace: 0.3 + state.apparentWind / 40 };
    }
    const reach = design.span! * STREAK_REACH;
    const apparent = wind.sub(kiteVelocity(design, pattern, seconds / CYCLE_SECONDS));
    const speedUp = pattern.period > 0 ? pattern.period / CYCLE_SECONDS : 1;
    return { centre: this.kite.position.clone(), reach, wind: apparent, pace: (apparent.length() * speedUp) / (2 * reach) };
  }

  /** Drift the streaks along `flow` for `dt` [s] of animation, spread across it in lanes and layers. */
  private updateStreaks(flow: Airflow, dt: number) {
    const speed = flow.wind.length();
    const direction = speed > 0 ? flow.wind.clone().divideScalar(speed) : new THREE.Vector3(-1, 0, 0);
    const across = new THREE.Vector3(0, 1, 0).cross(direction);
    if (across.lengthSq() < 1e-6) across.set(0, 0, 1);
    across.normalize();
    const rise = direction.clone().cross(across);
    const orientation = new THREE.Quaternion().setFromUnitVectors(new THREE.Vector3(1, 0, 0), direction);
    const travel = dt * flow.pace;
    this.streaks.forEach((streak, i) => {
      streak.offset = (streak.offset + travel) % 1;
      const lane = ((i * 0.618) % 1) - 0.5;
      const layer = ((i * 0.381) % 1) * 0.8 + 0.05;
      streak.line.position.copy(flow.centre)
        .addScaledVector(direction, (streak.offset - 0.5) * 2 * flow.reach)
        .addScaledVector(across, lane * 2 * flow.reach)
        .addScaledVector(rise, (layer - 0.4) * flow.reach * 0.6);
      if (streak.line.position.y < 2) streak.line.position.y = 2 + layer * 10;
      streak.line.scale.setScalar(flow.reach * 0.12);
      streak.line.quaternion.copy(orientation);
    });
  }

  /** Ease the camera back to the framing of the view shown, as it was before the viewer moved it. */
  resetView() {
    if (this.design) this.framing = this.shipFraming(this.design);
  }

  /** The view as the viewer moved it, undefined where they have not. */
  get cameraView(): CameraView | undefined {
    return this.framing || !this.design ? undefined : this.currentView();
  }

  set cameraView(view: CameraView) {
    this.framing = undefined;
    this.showView(view);
  }

  /** Ease the camera towards its framing, unless the viewer has moved it. */
  private updateCamera(dt: number) {
    if (!this.framing) return;
    const ease = (seconds: number) => (this.framed ? 1 - Math.exp(-dt / seconds) : 1);
    const share = this.view === "ship" ? ease(CAMERA_SETTLING) : 1;
    this.camera.position.lerp(this.framing.position, share);
    this.controls.target.lerp(this.framing.target, share);
    const zoom = this.view === "ship" ? share : ease(this.framing.fov > this.camera.fov ? WIDENING : NARROWING);
    this.camera.fov += (this.framing.fov - this.camera.fov) * zoom;
    this.framed = true;
    this.camera.updateProjectionMatrix();
  }

  override render() {
    this.controls.update();
    if (this.camera.position.y < LOWEST_EYE) {
      this.camera.position.y = LOWEST_EYE;
      this.camera.lookAt(this.controls.target);
    }
    this.renderer.render(this.scene, this.camera);
  }
}
