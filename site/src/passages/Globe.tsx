// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import * as THREE from "three";
import type { OrbitControls } from "three/examples/jsm/controls/OrbitControls.js";
import { Line2 } from "three/examples/jsm/lines/Line2.js";
import { LineGeometry } from "three/examples/jsm/lines/LineGeometry.js";
import { LineMaterial } from "three/examples/jsm/lines/LineMaterial.js";
import { LineSegments2 } from "three/examples/jsm/lines/LineSegments2.js";
import { LineSegmentsGeometry } from "three/examples/jsm/lines/LineSegmentsGeometry.js";
import { geoEquirectangular, geoPath, type GeoPermissibleObjects } from "d3-geo";
import { feature, mesh } from "topojson-client";
import land from "world-atlas/land-110m.json";
import { legEvents, windAt, type Leg, type PassageState, type WindField } from "./passages";
import { brandColour } from "../brand";
import { kindOf, optionsFrom, position, type Grid } from "../grid/grid";
import { figureColours } from "../paper";
import { disposeTree, pageOrbitControls } from "./scene";

/** Unit vector of a latitude and longitude in degrees, on the sphere of the land texture. */
export function surfacePoint(lat: number, lon: number, radius = 1): THREE.Vector3 {
  const phi = THREE.MathUtils.degToRad(lat);
  const lambda = THREE.MathUtils.degToRad(lon);
  return new THREE.Vector3(radius * Math.cos(phi) * Math.cos(lambda), radius * Math.sin(phi), -radius * Math.cos(phi) * Math.sin(lambda));
}

const topology = land as unknown as Parameters<typeof feature>[0] & { objects: { land: never } };

/** Width of the land texture [px]; its height is half of it. */
const TEXTURE_WIDTH = 4096;

/** The land filled in `ground` on `sea`, as a texture over the whole sphere. */
function landTexture(sea: string, ground: string): THREE.CanvasTexture {
  const canvas = document.createElement("canvas");
  canvas.width = TEXTURE_WIDTH;
  canvas.height = TEXTURE_WIDTH / 2;
  const context = canvas.getContext("2d")!;
  context.fillStyle = sea;
  context.fillRect(0, 0, canvas.width, canvas.height);
  context.fillStyle = ground;
  const projection = geoEquirectangular().scale(canvas.width / (2 * Math.PI)).translate([canvas.width / 2, canvas.height / 2]);
  context.beginPath();
  geoPath(projection, context)(feature(topology, topology.objects.land) as unknown as GeoPermissibleObjects);
  context.fill();
  const texture = new THREE.CanvasTexture(canvas);
  texture.colorSpace = THREE.SRGBColorSpace;
  return texture;
}

/** The coastlines as line segments just above the sphere, leaving out the cuts along the antimeridian and the south pole. */
function coastlines(colour: string): THREE.LineSegments {
  const lines = mesh(topology, topology.objects.land) as unknown as { coordinates: number[][][] };
  const cut = ([lon, lat]: number[], [nextLon, nextLat]: number[]) =>
    (Math.abs(lon) > 179.9 && Math.abs(nextLon) > 179.9) || (lat < -89.9 && nextLat < -89.9);
  const points = lines.coordinates.flatMap((line) => line.slice(1).flatMap((next, i) =>
    cut(line[i], next) ? [] : [surfacePoint(line[i][1], line[i][0], 1.0015), surfacePoint(next[1], next[0], 1.0015)]));
  return new THREE.LineSegments(new THREE.BufferGeometry().setFromPoints(points), new THREE.LineBasicMaterial({ color: colour }));
}

/** A round dot, for points drawn as sprites. */
function dotTexture(): THREE.CanvasTexture {
  const canvas = document.createElement("canvas");
  canvas.width = canvas.height = 32;
  const context = canvas.getContext("2d")!;
  context.fillStyle = "#fff";
  context.beginPath();
  context.arc(16, 16, 14, 0, 2 * Math.PI);
  context.fill();
  return new THREE.CanvasTexture(canvas);
}

/** Points at `positions` in `colour`, `size` pixels across whatever the zoom. */
function dots(positions: THREE.Vector3[], colour: string, size: number, opacity: number, texture: THREE.Texture): THREE.Points {
  const geometry = new THREE.BufferGeometry().setFromPoints(positions);
  const material = new THREE.PointsMaterial({ color: colour, size, sizeAttenuation: false, map: texture, alphaTest: 0.5, transparent: opacity < 1, opacity });
  return new THREE.Points(geometry, material);
}

/** The router's grid on the globe: its open nodes, and the steps open from the node the ship is at. */
interface GridLayer {
  grid: Grid;
  direction: Leg["direction"];
  /** each open node, and where it sits on the globe */
  nodes: number[];
  points: THREE.Vector3[];
  /** the node the steps are drawn from */
  at: number;
  options: LineSegments2;
  reached: THREE.Points;
}

/** A globe with the wind field, the routed tracks of a passage and the ship on them. */
export class GlobeScene {
  private scene = new THREE.Scene();
  private camera: THREE.PerspectiveCamera;
  private renderer: THREE.WebGLRenderer;
  private controls: OrbitControls;
  private track?: Line2;
  private reference?: Line2;
  private events: THREE.Object3D[] = [];
  private ship = new THREE.Group();
  private arrows?: THREE.InstancedMesh;
  private field?: WindField;
  private material: LineMaterial;
  private referenceMaterial: LineMaterial;
  private dummy = new THREE.Object3D();
  private dot = dotTexture();
  private gridNodes?: THREE.Points;
  private gridLayer?: GridLayer;
  private optionMaterial: LineMaterial;

  constructor(private host: HTMLElement) {
    const { clientWidth, clientHeight } = host;
    this.renderer = new THREE.WebGLRenderer({ antialias: true, alpha: true });
    this.renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
    this.renderer.setSize(clientWidth, clientHeight);
    host.appendChild(this.renderer.domElement);
    this.camera = new THREE.PerspectiveCamera(30, clientWidth / clientHeight, 0.1, 20);
    this.camera.position.set(0, 0, 4.2);
    this.controls = pageOrbitControls(this.camera, this.renderer.domElement);
    this.controls.dampingFactor = 0.08;
    this.scene.background = new THREE.Color(brandColour("paper"));
    const texture = landTexture(brandColour("sky"), brandColour("paper-deep"));
    texture.anisotropy = this.renderer.capabilities.getMaxAnisotropy();
    const sphere = new THREE.Mesh(new THREE.SphereGeometry(1, 128, 96), new THREE.MeshBasicMaterial({ map: texture }));
    this.scene.add(sphere, coastlines(brandColour("ink")));
    this.material = new LineMaterial({ color: new THREE.Color(brandColour("orange")), linewidth: 4, resolution: new THREE.Vector2(clientWidth, clientHeight) });
    this.referenceMaterial = new LineMaterial({ color: new THREE.Color(brandColour("ink")), linewidth: 1.5, opacity: 0.5, transparent: true, dashed: true, dashSize: 0.02, gapSize: 0.015, resolution: new THREE.Vector2(clientWidth, clientHeight) });
    this.optionMaterial = new LineMaterial({ color: new THREE.Color(figureColours.accent), linewidth: 2, resolution: new THREE.Vector2(clientWidth, clientHeight) });
    const hull = new THREE.Mesh(new THREE.ConeGeometry(0.012, 0.05, 12), new THREE.MeshBasicMaterial({ color: brandColour("ink") }));
    hull.rotation.x = Math.PI / 2;
    const ring = new THREE.Mesh(new THREE.TorusGeometry(0.026, 0.004, 8, 32), new THREE.MeshBasicMaterial({ color: brandColour("ink") }));
    this.ship.add(hull, ring);
    this.scene.add(this.ship);
  }

  resize() {
    const { clientWidth, clientHeight } = this.host;
    this.camera.aspect = clientWidth / clientHeight;
    this.camera.updateProjectionMatrix();
    this.renderer.setSize(clientWidth, clientHeight);
    this.material.resolution.set(clientWidth, clientHeight);
    this.referenceMaterial.resolution.set(clientWidth, clientHeight);
    this.optionMaterial.resolution.set(clientWidth, clientHeight);
  }

  private polyline(leg: Leg, material: LineMaterial): Line2 {
    const columns = leg.columns;
    const points = columns.lat.flatMap((lat, i) => surfacePoint(lat / 100, columns.lon[i] / 100, 1.002).toArray());
    const geometry = new LineGeometry();
    geometry.setPositions(points);
    return new Line2(geometry, material).computeLineDistances();
  }

  showLeg(leg: Leg, reference: Leg | undefined, trackColour: string) {
    for (const old of [this.track, this.reference]) {
      if (old) {
        this.scene.remove(old);
        old.geometry.dispose();
      }
    }
    this.material.color.set(trackColour);
    this.track = this.polyline(leg, this.material);
    this.scene.add(this.track);
    this.reference = undefined;
    if (reference) {
      this.reference = this.polyline(reference, this.referenceMaterial);
      this.scene.add(this.reference);
    }
    for (const event of this.events) {
      this.scene.remove(event);
      disposeTree(event);
    }
    this.events = legEvents(leg).map(({ lat, lon, kind }) => {
      const marker = new THREE.Mesh(
        new THREE.SphereGeometry(kind === 1 ? 0.009 : 0.007, 12, 12),
        new THREE.MeshBasicMaterial({ color: brandColour(kind === 1 ? "teal" : kind === 3 ? "rust" : "mustard") }),
      );
      marker.position.copy(surfacePoint(lat, lon, 1.004));
      this.scene.add(marker);
      return marker;
    });
    const middle = Math.floor(leg.columns.lat.length / 2);
    const target = surfacePoint(leg.columns.lat[middle] / 100, leg.columns.lon[middle] / 100, this.camera.position.length());
    this.camera.position.copy(target);
    this.controls.update();
  }

  showWinds(field: WindField | undefined) {
    this.field = field;
    if (this.arrows) {
      this.scene.remove(this.arrows);
      disposeTree(this.arrows);
    }
    this.arrows = undefined;
    if (!field) return;
    const shape = new THREE.Shape([new THREE.Vector2(-0.3, -0.5), new THREE.Vector2(0.3, -0.5), new THREE.Vector2(0, 0.6)]);
    const geometry = new THREE.ShapeGeometry(shape);
    const count = field.nlat * field.nlon;
    this.arrows = new THREE.InstancedMesh(geometry, new THREE.MeshBasicMaterial({ color: brandColour("ink"), side: THREE.DoubleSide, transparent: true, opacity: 0.55 }), count);
    this.scene.add(this.arrows);
  }

  /** Draw the open nodes of `grid`, the router's grid of the leg shown, sailed `direction`; none without one. */
  showGrid(grid: Grid | undefined, direction: Leg["direction"]) {
    for (const old of [this.gridNodes, this.gridLayer?.options, this.gridLayer?.reached]) {
      if (old) {
        this.scene.remove(old);
        disposeTree(old);
      }
    }
    this.gridNodes = undefined;
    this.gridLayer = undefined;
    if (!grid) return;
    const nodes = [...grid.kind].flatMap((_, node) => (kindOf(grid, node) === "w" ? [node] : []));
    const points = nodes.map((node) => {
      const [lon, lat] = position(grid, node);
      return surfacePoint(lat, lon, 1.003);
    });
    this.gridNodes = dots(points, brandColour("ink"), 2.5, 0.45, this.dot);
    const options = new LineSegments2(new LineSegmentsGeometry(), this.optionMaterial);
    const reached = dots([], figureColours.accent, 6, 1, this.dot);
    this.gridLayer = { grid, direction, nodes, points, at: -1, options, reached };
    this.scene.add(this.gridNodes, options, reached);
  }

  /** Draw the steps open from the open grid node nearest `here` to the next stage. */
  private showOptions(layer: GridLayer, here: THREE.Vector3) {
    let nearest = 0;
    for (let k = 1; k < layer.points.length; k++)
      if (layer.points[k].distanceToSquared(here) < layer.points[nearest].distanceToSquared(here)) nearest = k;
    const node = layer.nodes[nearest];
    if (node === layer.at) return;
    layer.at = node;
    const at = (each: number) => {
      const [lon, lat] = position(layer.grid, each);
      return surfacePoint(lat, lon, 1.004);
    };
    const ends = optionsFrom(layer.grid, node, layer.direction).map((edge) => at(edge.to));
    const geometry = new LineSegmentsGeometry();
    geometry.setPositions(ends.flatMap((end) => [...at(node).toArray(), ...end.toArray()]));
    layer.options.geometry.dispose();
    layer.options.geometry = geometry;
    layer.reached.geometry.dispose();
    layer.reached.geometry = new THREE.BufferGeometry().setFromPoints(ends);
  }

  /** Move the ship to the `state` at absolute time `time`, and the wind field with it. */
  update(state: PassageState, time: number) {
    const position = surfacePoint(state.lat, state.lon, 1.01);
    this.ship.position.copy(position);
    const north = surfacePoint(state.lat + 0.5, state.lon, 1.01).sub(position).normalize();
    const east = position.clone().cross(new THREE.Vector3(0, 1, 0)).normalize().negate();
    const up = position.clone().normalize();
    const heading = THREE.MathUtils.degToRad(state.course);
    const forward = north.multiplyScalar(Math.cos(heading)).add(east.multiplyScalar(Math.sin(heading))).normalize();
    this.ship.matrix.lookAt(new THREE.Vector3(), forward.clone().negate(), up);
    this.ship.quaternion.setFromRotationMatrix(this.ship.matrix);
    if (this.arrows && this.field) this.updateArrows(this.field, time);
    if (this.gridLayer) this.showOptions(this.gridLayer, surfacePoint(state.lat, state.lon, 1.003));
  }

  private updateArrows(field: WindField, time: number) {
    const { east, north } = windAt(field, time);
    for (let i = 0; i < field.nlat; i++) {
      for (let j = 0; j < field.nlon; j++) {
        const lat = field.lat0 + i * field.spacing;
        const lon = field.lon0 + j * field.spacing;
        const k = i * field.nlon + j;
        const position = surfacePoint(lat, lon, 1.005);
        const speed = Math.hypot(east[k], north[k]);
        const northward = surfacePoint(lat + 0.5, lon, 1.005).sub(position).normalize();
        const eastward = position.clone().cross(new THREE.Vector3(0, 1, 0)).normalize().negate();
        const heading = northward.multiplyScalar(north[k] || 1e-3).add(eastward.multiplyScalar(east[k] || 1e-3)).normalize();
        this.dummy.position.copy(position);
        this.dummy.up.copy(heading);
        this.dummy.lookAt(position.clone().multiplyScalar(2));
        this.dummy.scale.setScalar(0.01 + 0.0028 * speed);
        this.dummy.updateMatrix();
        this.arrows!.setMatrixAt(k, this.dummy.matrix);
      }
    }
    this.arrows!.instanceMatrix.needsUpdate = true;
  }

  render() {
    this.controls.update();
    this.renderer.render(this.scene, this.camera);
  }

  dispose() {
    disposeTree(this.scene);
    this.controls.dispose();
    this.renderer.dispose();
    this.renderer.domElement.remove();
  }
}
