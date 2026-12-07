// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { useEffect } from "react";

/** Quiet time after a wheel event before another starts a new gesture [ms]: a touchpad's coasting comes faster. */
const GESTURE_GAP = 250;

/** Least time between two page turns [ms], so that a pause inside one long flick never turns a second page. */
const TURN_GAP = 500;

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

/** Whether the page under the top of the window is taller than the window and has further to go `down` or up before its edge. */
export function scrollsPage(pages: HTMLElement[], down: boolean): boolean {
  const page = pages.find((each) => {
    const { top, bottom } = each.getBoundingClientRect();
    return top <= 1 && bottom > 1;
  });
  if (!page) return false;
  const { top, bottom } = page.getBoundingClientRect();
  return down ? bottom - window.innerHeight > 1 : top < -1;
}

/** The pages of the story, top to bottom. */
export const storyPages = () => [...document.querySelectorAll<HTMLElement>(".story-section")];

/** The index in `pages` of the page whose top is nearest the top of the window. */
function nearest(pages: HTMLElement[]): number {
  const distances = pages.map((page) => Math.abs(page.getBoundingClientRect().top));
  return distances.indexOf(Math.min(...distances));
}

/** What the wheel did: its last event and its last page turn [ms]. */
export interface WheelTrace {
  last: number;
  turned: number;
}

/** A trace of no wheel events yet. */
export const newTrace = (): WheelTrace => ({ last: -Infinity, turned: -Infinity });

/** Whether a wheel event at `now` [ms] starts a new gesture after `trace`, which it then updates: after a quiet gap, and not too soon after the last turn. */
export function startsGesture(trace: WheelTrace, now: number): boolean {
  const start = now - trace.last >= GESTURE_GAP && now - trace.turned >= TURN_GAP;
  trace.last = now;
  if (start) trace.turned = now;
  return start;
}

/** Turn the story one page per wheel gesture, however hard the flick, leaving boxes inside a page and pages taller than the window to scroll; a gesture made while a page still slides turns on from the page it slides to. */
export function useOnePagePerGesture() {
  useEffect(() => {
    const trace = newTrace();
    let target: HTMLElement | undefined;
    const wheel = (event: WheelEvent) => {
      if (event.defaultPrevented || event.ctrlKey || Math.abs(event.deltaY) <= Math.abs(event.deltaX)) return;
      const down = event.deltaY > 0;
      const pages = storyPages();
      if (scrollsInside(event.target as Element, down) || scrollsPage(pages, down)) return;
      event.preventDefault();
      if (!startsGesture(trace, event.timeStamp)) return;
      const sliding = target && Math.abs(target.getBoundingClientRect().top) > 2 ? pages.indexOf(target) : -1;
      target = pages[(sliding >= 0 ? sliding : nearest(pages)) + (down ? 1 : -1)] ?? target;
      target?.scrollIntoView({ behavior: "smooth" });
    };
    window.addEventListener("wheel", wheel, { passive: false });
    return () => window.removeEventListener("wheel", wheel);
  }, []);
}
