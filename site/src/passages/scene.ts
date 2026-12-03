// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import * as THREE from "three";
import { OrbitControls } from "three/examples/jsm/controls/OrbitControls.js";
import { VIDEO_SCALE } from "./video";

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

/** A WebGL renderer drawing at the screen's pixels, or at a video's while `recording`, its picture then kept to be copied. */
export function sceneRenderer(recording: boolean, alpha = false): THREE.WebGLRenderer {
  const renderer = new THREE.WebGLRenderer({ antialias: true, alpha, preserveDrawingBuffer: recording });
  renderer.setPixelRatio(recording ? VIDEO_SCALE : Math.min(window.devicePixelRatio, 2));
  return renderer;
}

/** Where a camera stands, the point it turns about and its vertical field of view [deg]. */
export interface CameraView {
  position: THREE.Vector3;
  target: THREE.Vector3;
  fov: number;
}

/** The views of a page's 3D scenes as the reader left them, by scene, for a video of the page to start from. */
export type Cameras = Partial<Record<string, CameraView>>;

/** The view of `camera` turned about by `controls`. */
export const cameraView = (camera: THREE.PerspectiveCamera, controls: OrbitControls): CameraView =>
  ({ position: camera.position.clone(), target: controls.target.clone(), fov: camera.fov });

/** Put `camera`, turned about by `controls`, where `view` has it. */
export function setCameraView(camera: THREE.PerspectiveCamera, controls: OrbitControls, view: CameraView) {
  camera.position.copy(view.position);
  controls.target.copy(view.target);
  camera.fov = view.fov;
  camera.updateProjectionMatrix();
  controls.update();
}
