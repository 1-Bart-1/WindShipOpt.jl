// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { useEffect } from "react";

/** Quiet time after a wheel event before another starts a new gesture [ms]: a touchpad's coasting comes faster. */
const GESTURE_GAP = 250;

/** Least time one page turn holds off the next [ms], about as long as the slide takes. */
const TURN_TIME = 700;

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

/** The page after or before the one whose top is nearest the top of the window. */
function neighbour(down: boolean): HTMLElement | undefined {
  const pages = [...document.querySelectorAll<HTMLElement>(".story-section")];
  const distances = pages.map((page) => Math.abs(page.getBoundingClientRect().top));
  const current = distances.indexOf(Math.min(...distances));
  return pages[current + (down ? 1 : -1)];
}

/** Turn the story one page per wheel gesture, however hard the flick, leaving boxes that scroll inside a page to scroll. */
export function useOnePagePerGesture() {
  useEffect(() => {
    let turned = -Infinity;
    let last = -Infinity;
    const wheel = (event: WheelEvent) => {
      if (event.defaultPrevented || event.ctrlKey || Math.abs(event.deltaY) <= Math.abs(event.deltaX)) return;
      const down = event.deltaY > 0;
      if (scrollsInside(event.target as Element, down)) return;
      event.preventDefault();
      const now = performance.now();
      const sameGesture = now - last < GESTURE_GAP || now - turned < TURN_TIME;
      last = now;
      if (sameGesture) return;
      turned = now;
      neighbour(down)?.scrollIntoView({ behavior: "smooth" });
    };
    window.addEventListener("wheel", wheel, { passive: false });
    return () => window.removeEventListener("wheel", wheel);
  }, []);
}
