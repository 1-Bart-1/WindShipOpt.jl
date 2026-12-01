// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

// Records the replay page to an mp4, one frame at a time in headless Chromium, encoded by ffmpeg:
//   npm --prefix site run record -- '<the replay page's address query>' [<file.mp4>]
// The browser is CHROME, else the first Chrome or Chromium found where they are usually installed.
import { spawn } from "node:child_process";
import { existsSync } from "node:fs";
import { once } from "node:events";
import { resolve } from "node:path";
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

const [query = "", output] = process.argv.slice(2);
const browser = process.env.CHROME ?? browsers.find((path) => existsSync(path));
if (!browser) throw new Error("no Chrome or Chromium found: set CHROME to its executable");

const server = await createServer({ root: resolve(import.meta.dirname, ".."), logLevel: "error", server: { port: 0 } });
await server.listen();
const { FRAMES, readSettings, settingsQuery } = await server.ssrLoadModule("/src/replay/replay.ts");
const settings = readSettings(query);
const { width, height, recordScale } = FRAMES[settings.frame];
const file = output ?? `replay-${settings.rig}-${settings.route ?? "route"}-${settings.departure}-${settings.direction}-${settings.frame}.mp4`;

const chromium = await puppeteer.launch({
  executablePath: browser,
  args: ["--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--hide-scrollbars", "--no-proxy-server"],
  defaultViewport: { width, height, deviceScaleFactor: recordScale },
});
try {
  const page = await chromium.newPage();
  await page.evaluateOnNewDocument(installManualClock);
  await page.goto(`${server.resolvedUrls.local[0]}replay.html?${settingsQuery({ ...settings, autoplay: true })}`);
  const state = () => page.evaluate(() => document.documentElement.dataset.replay);
  await page.waitForFunction(() => (document.documentElement.dataset.replay ?? "loading") !== "loading", { polling: 100 });
  await page.evaluate(() => document.fonts.ready);
  if ((await state()) !== "playing") throw new Error(`the replay does not play: it is ${await state()}`);

  const encoder = spawn("ffmpeg", ["-y", "-loglevel", "error", "-f", "image2pipe", "-c:v", "mjpeg",
    "-framerate", String(framesPerSecond), "-i", "-", "-vf", "scale=out_range=tv,format=yuv420p",
    "-c:v", "libx264", "-preset", "slow", "-crf", "18", "-movflags", "+faststart", file], { stdio: ["pipe", "inherit", "inherit"] });
  const frame = async () => {
    await page.evaluate((milliseconds) => window.advanceClock(milliseconds), 1000 / framesPerSecond);
    const image = await page.screenshot({ type: "jpeg", quality: 92 });
    if (!encoder.stdin.write(image)) await once(encoder.stdin, "drain");
  };
  let count = 0;
  while ((await state()) === "playing") {
    await frame();
    if (++count % framesPerSecond === 0) process.stdout.write(`\r${count / framesPerSecond} s recorded`);
  }
  for (let k = 0; k < endHoldSeconds * framesPerSecond; k++) await frame();
  encoder.stdin.end();
  const [code] = await once(encoder, "close");
  if (code !== 0) throw new Error(`ffmpeg failed with exit code ${code}`);
  console.log(`\r${file}: ${(count / framesPerSecond).toFixed(1)} s of passage and ${endHoldSeconds} s held at its end`);
} finally {
  await chromium.close();
  await server.close();
}
