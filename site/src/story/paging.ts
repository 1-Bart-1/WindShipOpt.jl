// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { useEffect } from "react";

/** Quiet time after a wheel event before another starts a new gesture [ms]: a touchpad's coasting comes faster. */
const GESTURE_GAP = 250;

/** Share of a gesture's strongest push its coasting must fade below before a fresh push can start a new gesture [-]. */
const FADED = 0.25;

/** How much harder than the weakest push since the fade a fresh push must be to start a new gesture [-]. */
const NEW_PUSH = 2;

/** Least time a gesture lasts before a fresh push inside its stream of wheel events can start another [ms]. */
const LEAST_GESTURE = 300;

/** Least push [px] that can start a new gesture inside a stream of wheel events, above the jitter of a coasting tail. */
const LEAST_PUSH = 20;

/** Whether a wheel turning `down` over `target` scrolls a box inside the page, one that has further to go that way. */
export function scrollsInside(target: Element | null, down: boolean): boolean {
  for (let box = target; box && !box.classList.contains("story-section"); box = box.parentElement) {
    const { overflowY } = getComputedStyle(box);
    if (overflowY !== "auto" && overflowY !== "scroll") continue;
    const room = down ? box.scrollHeight - box.clientHeight - box.scrollTop : box.scrollTop;
    if (room > 1) return true;
  }
  return false;
}

/** The pages of the story, top to bottom. */
export const storyPages = () => [...document.querySelectorAll<HTMLElement>(".story-section")];

/** The index in `pages` of the page whose top is nearest the top of the window. */
function nearest(pages: HTMLElement[]): number {
  const distances = pages.map((page) => Math.abs(page.getBoundingClientRect().top));
  return distances.indexOf(Math.min(...distances));
}

/** What the wheel did since the gesture began: when it began and its last event [ms], its strongest push and its weakest push since that [px]. */
export interface WheelTrace {
  start: number;
  last: number;
  peak: number;
  low: number;
}

/** A trace of no wheel events yet. */
export const newTrace = (): WheelTrace => ({ start: -Infinity, last: -Infinity, peak: 0, low: Infinity });

/**
 * Whether a wheel event of push `strength` [px] at `now` [ms] starts a new gesture after `trace`, which it then updates:
 * after a quiet gap, or inside a touchpad's coasting once that has faded well below its peak and a clearly harder push comes.
 */
export function startsGesture(trace: WheelTrace, now: number, strength: number): boolean {
  const faded = now - trace.start >= LEAST_GESTURE && trace.low < FADED * trace.peak;
  const start = now - trace.last >= GESTURE_GAP || (faded && strength > Math.max(NEW_PUSH * trace.low, LEAST_PUSH));
  trace.last = now;
  if (start) {
    trace.start = now;
    trace.peak = strength;
    trace.low = Infinity;
  } else if (strength > trace.peak) {
    trace.peak = strength;
    trace.low = Infinity;
  } else {
    trace.low = Math.min(trace.low, strength);
  }
  return start;
}

/** Turn the story one page per wheel gesture, however hard the flick, leaving boxes that scroll inside a page to scroll; a gesture made while a page still slides turns on from the page it slides to. */
export function useOnePagePerGesture() {
  useEffect(() => {
    const trace = newTrace();
    let target: HTMLElement | undefined;
    const wheel = (event: WheelEvent) => {
      if (event.defaultPrevented || event.ctrlKey || Math.abs(event.deltaY) <= Math.abs(event.deltaX)) return;
      const down = event.deltaY > 0;
      if (scrollsInside(event.target as Element, down)) return;
      event.preventDefault();
      if (!startsGesture(trace, event.timeStamp, Math.abs(event.deltaY))) return;
      const pages = storyPages();
      const sliding = target && Math.abs(target.getBoundingClientRect().top) > 2 ? pages.indexOf(target) : -1;
      target = pages[(sliding >= 0 ? sliding : nearest(pages)) + (down ? 1 : -1)] ?? target;
      target?.scrollIntoView({ behavior: "smooth" });
    };
    window.addEventListener("wheel", wheel, { passive: false });
    return () => window.removeEventListener("wheel", wheel);
  }, []);
}
