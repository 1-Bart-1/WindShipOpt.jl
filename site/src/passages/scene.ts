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

/** Where a camera stands, the point it turns about and its vertical field of view [deg]. */
export interface CameraView {
  position: THREE.Vector3;
  target: THREE.Vector3;
  fov: number;
}

/** The views of a page's 3D scenes as the reader left them, by scene, for a video of the page to start from. */
export type Cameras = Partial<Record<string, CameraView>>;

/** A 3D view drawn into `host` whose camera the viewer turns: its renderer, camera and controls. */
export abstract class OrbitScene {
  protected scene = new THREE.Scene();
  protected camera: THREE.PerspectiveCamera;
  protected renderer: THREE.WebGLRenderer;
  protected controls: OrbitControls;
  /** Called when the viewer starts to turn the view. */
  onMoved?: () => void;

  /**
   * A view whose camera has a vertical field of view `fov` [deg] and sees from `near` to `far`, drawn at a video's
   * pixels while `recording`, its picture then kept to be copied.
   */
  constructor(protected host: HTMLElement, fov: number, near: number, far: number, recording = false) {
    const { clientWidth, clientHeight } = host;
    this.renderer = new THREE.WebGLRenderer({ antialias: true, preserveDrawingBuffer: recording });
    this.renderer.setPixelRatio(recording ? VIDEO_SCALE : Math.min(window.devicePixelRatio, 2));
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

  /** Where the camera stands now. */
  protected currentView(): CameraView {
    return { position: this.camera.position.clone(), target: this.controls.target.clone(), fov: this.camera.fov };
  }

  /** Put the camera where `view` has it. */
  protected showView(view: CameraView) {
    this.camera.position.copy(view.position);
    this.controls.target.copy(view.target);
    this.camera.fov = view.fov;
    this.camera.updateProjectionMatrix();
    this.controls.update();
  }

  render() {
    this.controls.update();
    this.renderer.render(this.scene, this.camera);
  }

  dispose() {
    disposeTree(this.scene);
    this.controls.dispose();
    this.renderer.dispose();
    this.renderer.forceContextLoss();
    this.renderer.domElement.remove();
  }
}
