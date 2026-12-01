// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import type * as THREE from "three";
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
