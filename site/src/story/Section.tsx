// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { useEffect, useRef, useState, type ReactNode, type RefObject } from "react";
import { drives, pricedDrives, type Drive, type ExplorerData } from "../explorer";
import { storyPages } from "./paging";

/** One screen of the story: a step label, a headline, a line or two of caption, what carries it, and a cue to the next. */
export function Section({ id, step, title, caption, scrolls, grows, last, late, children }: {
  id: string;
  step: string;
  title: ReactNode;
  caption?: ReactNode;
  /** whether what carries it may run longer than the screen, to be read by scrolling inside it */
  scrolls?: boolean;
  /** whether it may run longer than a phone's screen, the page growing to hold it; it fits a wider screen */
  grows?: boolean;
  /** whether it ends the story: it runs as long as it needs, read by scrolling the page, with no cue to a next page */
  last?: boolean;
  /** whether what carries it is built, and its data loaded, only once the page comes into view */
  late?: boolean;
  children: ReactNode;
}) {
  const page = useRef<HTMLElement>(null);
  const inView = useInView(page, "-1px 0px");
  const [built, setBuilt] = useState(!late);
  useEffect(() => { if (inView) setBuilt(true); }, [inView]);
  return (
    <section ref={page} id={id} aria-labelledby={`${id}-title`}
      className={`story-section flex ${last ? "min-h-svh" : grows ? "min-h-svh md:h-svh" : "h-svh"} flex-col gap-3 px-4 pb-2 pt-6 md:gap-4 md:px-12 md:pt-10`}>
      <header className="max-w-5xl space-y-2 md:pr-24">
        <span className="label">{step}</span>
        <h2 id={`${id}-title`} className="text-[1.7rem] leading-[0.95] md:text-[2.6rem]">{title}</h2>
        {caption && <p className="max-w-3xl text-sm text-ink md:text-lg">{caption}</p>}
      </header>
      <div className={`flex min-h-0 flex-1 flex-col md:pr-24 ${scrolls ? "overflow-y-auto overscroll-contain" : ""}`}>{built && children}</div>
      {!last && <Next />}
    </section>
  );
}

/** A down arrow with the word next, sliding to the page after the one it stands on. */
export function Next() {
  const button = useRef<HTMLButtonElement>(null);
  return (
    <button ref={button} className="mx-auto flex flex-none flex-col items-center gap-2 px-4 py-1.5 font-mono text-[11px] uppercase tracking-[0.25em] text-ink-light hover:text-ink"
      onClick={() => followingPage(button.current!)?.scrollIntoView({ behavior: "smooth" })}>
      <span className="pl-[0.25em]">next</span>
      <svg viewBox="0 0 28 12" className="h-3 w-7 motion-safe:animate-bounce" aria-hidden>
        <path d="M2 2l12 8L26 2" fill="none" stroke="currentColor" strokeWidth="1.75" strokeLinecap="round" strokeLinejoin="round" />
      </svg>
    </button>
  );
}

/** The page of the story after the one holding `element`, if any. */
function followingPage(element: HTMLElement): HTMLElement | undefined {
  const pages = storyPages();
  return pages[pages.indexOf(element.closest<HTMLElement>(".story-section")!) + 1];
}

/** Whether the element `ref` holds meets the middle of the screen, or the screen grown by `margin` [CSS], kept current. */
export function useInView(ref: RefObject<HTMLElement | null>, margin = "-50% 0px"): boolean {
  const [inView, setInView] = useState(false);
  useEffect(() => {
    const observer = new IntersectionObserver(([entry]) => setInView(entry.isIntersecting), { rootMargin: margin });
    observer.observe(ref.current!);
    return () => observer.disconnect();
  }, [ref, margin]);
  return inView;
}

/** Whether the media query `query` matches, kept current. */
export function useMedia(query: string): boolean {
  const [matches, setMatches] = useState(() => window.matchMedia(query).matches);
  useEffect(() => {
    const list = window.matchMedia(query);
    const change = () => setMatches(list.matches);
    list.addEventListener("change", change);
    return () => list.removeEventListener("change", change);
  }, [query]);
  return matches;
}

/** Whether the reader asked for less motion. */
export const useReducedMotion = () => useMedia("(prefers-reduced-motion: reduce)");

/** Whether the screen is phone-sized, where the heavy 3D views give way to simpler ones. */
export const usePhone = () => useMedia("(max-width: 767px)");

/** The fuel a page shows, e-ammonia to begin with, held to the fuels `data` priced where it is given. */
export function useDrive(data?: ExplorerData): [Drive, (drive: Drive) => void, readonly Drive[]] {
  const [drive, setDrive] = useState<Drive>("ammonia");
  const offered = data ? pricedDrives(data) : drives;
  return [offered.includes(drive) ? drive : (offered[0] ?? drive), setDrive, offered];
}

/** A two-way switch between fuel oil and e-ammonia; a fuel left out of `offered` cannot be picked. */
export const FuelSwitch = ({ drive, onChange, offered }: { drive: Drive; onChange: (drive: Drive) => void; offered?: readonly Drive[] }) => (
  <Switch label="Fuel" choices={[["vlsfo", "Fuel oil"], ["ammonia", "e-ammonia"]] as const} chosen={drive} onChange={onChange} offered={offered} />
);

/** A switch named `label` between the `choices`, each a value and its text, with `chosen` on; a value left out of `offered` cannot be picked. */
export function Switch<Value>({ label, choices, chosen, onChange, offered }: {
  label: string; choices: readonly (readonly [Value, string])[]; chosen: Value; onChange: (value: Value) => void; offered?: readonly Value[];
}) {
  return (
    <div className="inline-flex flex-wrap self-start rounded-[20px] border-2 border-ink p-0.5" role="radiogroup" aria-label={label}>
      {choices.map(([value, text]) => {
        const missing = offered && !offered.includes(value);
        return (
          <button key={text} role="radio" aria-checked={chosen === value} disabled={missing}
            title={missing ? "The run this site is built from has none of these." : undefined}
            className={`rounded-full px-3 py-1 font-mono text-sm disabled:opacity-40 md:px-4 ${chosen === value ? "bg-ink text-paper" : ""}`}
            onClick={() => onChange(value)}>{text}</button>
        );
      })}
    </div>
  );
}

/** A note in place of a view whose data this site was built without. */
export function Missing({ children }: { children: ReactNode }) {
  return <p className="rounded-[14px] bg-mustard/30 px-3 py-2 text-sm">{children}</p>;
}
