// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

/** Size [CSS px] a video's frame is laid out at. */
export const VIDEO_FRAME = { width: 1280, height: 720 };

/** Device pixels per CSS pixel a video is drawn at, giving frames of 1920 by 1080 pixels. */
export const VIDEO_SCALE = 1.5;

/** Frames per second of a video. */
export const VIDEO_RATE = 30;

/** Frames of a video showing `seconds` of animation from its first frame to its last, then holding the last `hold` seconds [s]. */
export const videoFrames = (seconds: number, hold: number) => Math.ceil(seconds * VIDEO_RATE) + 1 + Math.round(hold * VIDEO_RATE);

/** Bits per second a video is encoded at. */
const BITRATE = 8e6;

/** Whether `node` shows on screen only: a button, or what the class `screen-only` marks. */
const screenOnly = (node: Node) => node instanceof Element && (node.tagName === "BUTTON" || node.classList.contains("screen-only"));

/**
 * An MP4 video of the element `frame`, laid out at `VIDEO_FRAME`, of `count` frames: `show` lays out frame number k and
 * resolves once it is drawn, `progress` is told the share recorded so far. Undefined once `signal` aborts.
 */
export async function recordVideo(frame: HTMLElement, count: number, show: (k: number) => Promise<void>,
  progress: (share: number) => void, signal: AbortSignal): Promise<Blob | undefined> {
  const { BufferTarget, CanvasSource, getFirstEncodableVideoCodec, Mp4OutputFormat, Output } = await import("mediabunny");
  const { createContext, destroyContext, domToCanvas } = await import("modern-screenshot");
  const canvas = Object.assign(document.createElement("canvas"), { width: VIDEO_FRAME.width * VIDEO_SCALE, height: VIDEO_FRAME.height * VIDEO_SCALE });
  const codec = await getFirstEncodableVideoCodec(["avc", "vp9", "av1"], { width: canvas.width, height: canvas.height, bitrate: BITRATE });
  if (!codec) throw new Error("this browser cannot encode video");
  const output = new Output({ format: new Mp4OutputFormat({ fastStart: "in-memory" }), target: new BufferTarget() });
  const source = new CanvasSource(canvas, { codec, bitrate: BITRATE, keyFrameInterval: 2 });
  output.addVideoTrack(source, { frameRate: VIDEO_RATE });
  await output.start();
  const drawing = canvas.getContext("2d")!;
  let page: Awaited<ReturnType<typeof createContext>> | undefined;
  try {
    page = await createContext(frame, { scale: VIDEO_SCALE, filter: (node) => !screenOnly(node), ...VIDEO_FRAME });
    for (let k = 0; k < count; k++) {
      if (signal.aborted) {
        await output.cancel();
        return undefined;
      }
      await show(k);
      drawing.drawImage(await domToCanvas(page), 0, 0, canvas.width, canvas.height);
      await source.add(k / VIDEO_RATE, 1 / VIDEO_RATE);
      progress((k + 1) / count);
    }
    await output.finalize();
  } catch (error) {
    await output.cancel();
    throw error;
  } finally {
    if (page) destroyContext(page);
  }
  return new Blob([output.target.buffer!], { type: "video/mp4" });
}

/** Save `blob` as the file `name`, as a download. */
export function saveFile(blob: Blob, name: string) {
  const link = Object.assign(document.createElement("a"), { href: URL.createObjectURL(blob), download: name });
  link.click();
  setTimeout(() => URL.revokeObjectURL(link.href), 60_000);
}
