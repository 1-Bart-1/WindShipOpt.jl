// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { useEffect } from "react";

/** Quiet time after a wheel event before another starts a new gesture [ms]: a touchpad's coasting comes faster. */
const GESTURE_GAP = 150;

/** How much harder a wheel event must push than the one before it, once a touchpad's coasting has begun to fade, to start a new gesture [-]. */
const NEW_PUSH = 1.5;

/** Least wheel push [px] that can start a new gesture inside the coasting, above the jitter of its tail. */
const LEAST_PUSH = 10;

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
const storyPages = () => [...document.querySelectorAll<HTMLElement>(".story-section")];

/** The index in `pages` of the page whose top is nearest the top of the window. */
function nearest(pages: HTMLElement[]): number {
  const distances = pages.map((page) => Math.abs(page.getBoundingClientRect().top));
  return distances.indexOf(Math.min(...distances));
}

/** What the wheel did last: when [ms], how hard [px], and whether its push was fading. */
export interface WheelTrace {
  last: number;
  push: number;
  fading: boolean;
}

/** Whether a wheel event of push `strength` [px] at `now` [ms] starts a new gesture after `trace`, which it then updates. */
export function startsGesture(trace: WheelTrace, now: number, strength: number): boolean {
  const start = now - trace.last >= GESTURE_GAP || (trace.fading && strength > Math.max(NEW_PUSH * trace.push, LEAST_PUSH));
  trace.fading = !start && strength < trace.push;
  trace.last = now;
  trace.push = strength;
  return start;
}

/** Turn the story one page per wheel gesture, however hard the flick, leaving boxes that scroll inside a page to scroll; a gesture made while a page still slides turns on from the page it slides to. */
export function useOnePagePerGesture() {
  useEffect(() => {
    const trace: WheelTrace = { last: -Infinity, push: 0, fading: false };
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
