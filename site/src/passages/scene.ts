// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import * as THREE from "three";
import { OrbitControls } from "three/examples/jsm/controls/OrbitControls.js";

/** Controls that turn `camera` about its target on a drag over `element`, leaving the wheel and a vertical swipe to scroll the page. */
export function pageOrbitControls(camera: THREE.Camera, element: HTMLElement): OrbitControls {
  const controls = new OrbitControls(camera, element);
  controls.enablePan = false;
  controls.enableZoom = false;
  controls.enableDamping = true;
  element.style.touchAction = "pan-y";
  return controls;
}

/** Free the GPU buffers of `root` and of everything under it. */
export function disposeTree(root: THREE.Object3D) {
  root.traverse((object) => {
    const { geometry, material } = object as THREE.Mesh;
    geometry?.dispose();
    for (const each of [material].flat()) {
      (each as THREE.MeshBasicMaterial | undefined)?.map?.dispose();
      each?.dispose();
    }
    (object as THREE.InstancedMesh).dispose?.();
  });
}

/** A 3D view drawn into `host`, its camera turned by the viewer: the renderer, camera and controls both passage views share. */
export abstract class OrbitScene {
  protected scene = new THREE.Scene();
  protected camera: THREE.PerspectiveCamera;
  protected renderer: THREE.WebGLRenderer;
  protected controls: OrbitControls;
  /** Called when the viewer starts to turn the view. */
  onMoved?: () => void;

  /** A view with a camera of field of view `fov` [deg] seeing from `near` to `far`, on a see-through canvas where `alpha`. */
  constructor(protected host: HTMLElement, fov: number, near: number, far: number, alpha = false) {
    const { clientWidth, clientHeight } = host;
    this.renderer = new THREE.WebGLRenderer({ antialias: true, alpha });
    this.renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
    this.renderer.setSize(clientWidth, clientHeight);
    host.appendChild(this.renderer.domElement);
    this.camera = new THREE.PerspectiveCamera(fov, clientWidth / clientHeight, near, far);
    this.controls = pageOrbitControls(this.camera, this.renderer.domElement);
    this.controls.addEventListener("start", () => this.onMoved?.());
  }

  /** Put the camera back where it stood before the viewer turned it. */
  abstract resetView(): void;

  /** Fit the camera and canvas to the host's size. */
  resize() {
    const { clientWidth, clientHeight } = this.host;
    this.camera.aspect = clientWidth / clientHeight;
    this.camera.updateProjectionMatrix();
    this.renderer.setSize(clientWidth, clientHeight);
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
