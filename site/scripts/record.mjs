// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

// Records the replay page to an mp4, one frame at a time in headless Chromium, encoded by ffmpeg:
//   npm --prefix site run record -- '<the replay page's address query>' [<file.mp4>]
// The browser is CHROME, else the first Chrome or Chromium found where they are usually installed.
// It draws on the GPU and encodes on a hardware encoder where one works, else in software, at
// the lowest priority so the machine stays usable.
import { spawn, spawnSync } from "node:child_process";
import { existsSync, readdirSync } from "node:fs";
import { once } from "node:events";
import { setPriority } from "node:os";
import { join, resolve } from "node:path";
import puppeteer from "puppeteer-core";
import { createServer } from "vite";

const framesPerSecond = 30;
const endHoldSeconds = 2;
const browsers = [
  "/usr/bin/chromium",
  "/usr/bin/chromium-browser",
  "/usr/bin/google-chrome",
  "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
  "C:/Program Files/Google/Chrome/Application/chrome.exe",
];

/** Chromium's flags for each way of drawing WebGL, the GPU first and the software renderer last. */
const renderers = [
  ["--use-angle=vulkan", "--enable-features=Vulkan", "--enable-gpu", "--ignore-gpu-blocklist"],
  ["--use-gl=angle", "--use-angle=gl-egl", "--enable-gpu", "--ignore-gpu-blocklist"],
  ["--use-angle=swiftshader", "--enable-unsafe-swiftshader"],
];

/** The ffmpeg options of each H.264 encoder, hardware first: before the input, the filter after it, and the encoder's. */
const renderNodes = existsSync("/dev/dri") ? readdirSync("/dev/dri").filter((name) => name.startsWith("renderD")).map((name) => join("/dev/dri", name)) : [];
const encoders = [
  { name: "h264_nvenc", input: [], filter: "format=yuv420p", options: ["-c:v", "h264_nvenc", "-preset", "p5", "-tune", "hq", "-rc", "vbr", "-cq", "23", "-b:v", "0"] },
  ...renderNodes.map((node) => ({ name: `h264_vaapi on ${node}`, input: ["-vaapi_device", node], filter: "format=nv12,hwupload", options: ["-c:v", "h264_vaapi", "-qp", "22"] })),
  { name: "h264_qsv", input: [], filter: "format=nv12", options: ["-c:v", "h264_qsv", "-global_quality", "23"] },
  { name: "libx264", input: [], filter: "format=yuv420p", options: ["-c:v", "libx264", "-preset", "veryfast", "-crf", "20"] },
];

/** The ffmpeg arguments that encode with `encoder` from frames in `format` on standard input to `file`, or to nothing. */
const encoding = (encoder, format, file) => ["-y", "-loglevel", "error", ...encoder.input, ...format,
  "-vf", `scale=out_range=tv,${encoder.filter}`, ...encoder.options, "-movflags", "+faststart", ...(file ? [file] : ["-f", "null", "-"])];

/** The first of `encoders` that encodes a test picture here. */
function workingEncoder() {
  const test = ["-f", "lavfi", "-i", "testsrc=size=256x256:duration=0.2:rate=30"];
  return encoders.find((encoder) => spawnSync("ffmpeg", encoding(encoder, test)).status === 0);
}

/** WebGL's renderer in a page of `chromium`, or undefined where it has no WebGL. */
async function webglRenderer(chromium) {
  const page = await chromium.newPage();
  const renderer = await page.evaluate(() => {
    const gl = document.createElement("canvas").getContext("webgl2");
    const info = gl?.getExtension("WEBGL_debug_renderer_info");
    return gl ? gl.getParameter(info ? info.UNMASKED_RENDERER_WEBGL : gl.RENDERER) : undefined;
  });
  await page.close();
  return renderer;
}

/** Headless Chromium drawing WebGL on the first of `renderers` that works here, the GPU where it can, and its renderer. */
async function launch(executablePath, viewport) {
  for (const flags of renderers) {
    const chromium = await puppeteer.launch({ executablePath, args: [...flags, "--hide-scrollbars", "--no-proxy-server"], defaultViewport: viewport });
    const renderer = await webglRenderer(chromium);
    const software = /SwiftShader|llvmpipe/i.test(renderer ?? "");
    if (renderer && (!software || flags === renderers.at(-1))) return { chromium, renderer };
    await chromium.close();
  }
  throw new Error("headless Chromium draws no WebGL here");
}

/** Stands in for the page's clock and animation frames, so each frame is drawn when `advanceClock` asks. */
function installManualClock() {
  let now = 0;
  let next = 1;
  let callbacks = new Map();
  performance.now = () => now;
  window.requestAnimationFrame = (callback) => { callbacks.set(next, callback); return next++; };
  window.cancelAnimationFrame = (id) => callbacks.delete(id);
  window.advanceClock = (milliseconds) => {
    now += milliseconds;
    const due = callbacks;
    callbacks = new Map();
    due.forEach((callback) => callback(now));
  };
}

setPriority(19);
const [query = "", output] = process.argv.slice(2);
const browser = process.env.CHROME ?? browsers.find((path) => existsSync(path));
if (!browser) throw new Error("no Chrome or Chromium found: set CHROME to its executable");

const server = await createServer({ root: resolve(import.meta.dirname, ".."), logLevel: "error", server: { port: 0 } });
await server.listen();
const { FRAMES, readSettings, settingsQuery } = await server.ssrLoadModule("/src/replay/replay.ts");
const settings = readSettings(query);
const { width, height, recordScale } = FRAMES[settings.frame];
const file = output ?? `replay-${settings.rig}-${settings.route ?? "route"}-${settings.departure}-${settings.direction}-${settings.frame}.mp4`;

const encoder = workingEncoder();
if (!encoder) throw new Error("ffmpeg encodes no H.264 here");
const { chromium, renderer } = await launch(browser, { width, height, deviceScaleFactor: recordScale });
console.log(`drawing on ${renderer}, encoding with ${encoder.name}`);
try {
  const page = await chromium.newPage();
  await page.evaluateOnNewDocument(installManualClock);
  await page.goto(`${server.resolvedUrls.local[0]}replay.html?${settingsQuery({ ...settings, autoplay: true })}`);
  const state = () => page.evaluate(() => document.documentElement.dataset.replay);
  await page.waitForFunction(() => (document.documentElement.dataset.replay ?? "loading") !== "loading", { polling: 100 });
  await page.evaluate(() => document.fonts.ready);
  if ((await state()) !== "playing") throw new Error(`the replay does not play: it is ${await state()}`);

  const frames = ["-f", "image2pipe", "-c:v", "mjpeg", "-framerate", String(framesPerSecond), "-i", "-"];
  const ffmpeg = spawn("ffmpeg", encoding(encoder, frames, file), { stdio: ["pipe", "inherit", "inherit"] });
  const frame = async () => {
    await page.evaluate((milliseconds) => window.advanceClock(milliseconds), 1000 / framesPerSecond);
    const image = await page.screenshot({ type: "jpeg", quality: 92 });
    if (!ffmpeg.stdin.write(image)) await once(ffmpeg.stdin, "drain");
  };
  let count = 0;
  while ((await state()) === "playing") {
    await frame();
    if (++count % framesPerSecond === 0) process.stdout.write(`\r${count / framesPerSecond} s recorded`);
  }
  for (let k = 0; k < endHoldSeconds * framesPerSecond; k++) await frame();
  ffmpeg.stdin.end();
  const [code] = await once(ffmpeg, "close");
  if (code !== 0) throw new Error(`ffmpeg failed with exit code ${code}`);
  console.log(`\r${file}: ${(count / framesPerSecond).toFixed(1)} s of passage and ${endHoldSeconds} s held at its end`);
} finally {
  await chromium.close();
  await server.close();
}
