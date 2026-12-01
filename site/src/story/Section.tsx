// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { useEffect, useState, type ReactNode, type RefObject } from "react";

/** One screen of the story: a step label, a headline, a line or two of caption, and what carries it. */
export function Section({ id, step, title, caption, tall, children }: {
  id: string;
  step: string;
  title: ReactNode;
  caption?: ReactNode;
  /** whether it may run longer than the screen, to be read by scrolling inside it */
  tall?: boolean;
  children: ReactNode;
}) {
  return (
    <section id={id} aria-labelledby={`${id}-title`}
      className={`story-section flex min-h-svh flex-col gap-4 px-4 pb-6 pt-8 md:px-12 md:pt-10 ${tall ? "" : "md:h-svh"}`}>
      <header className="max-w-5xl space-y-2 md:pr-24">
        <span className="label">{step}</span>
        <h2 id={`${id}-title`} className="text-3xl leading-[0.95] md:text-[2.6rem]">{title}</h2>
        {caption && <p className="max-w-3xl text-ink md:text-lg">{caption}</p>}
      </header>
      <div className="flex min-h-0 flex-1 flex-col md:pr-24">{children}</div>
    </section>
  );
}

/** Whether at least `share` of the element `ref` holds is on screen, kept current. */
export function useInView(ref: RefObject<HTMLElement | null>, share = 0.5): boolean {
  const [inView, setInView] = useState(false);
  useEffect(() => {
    const observer = new IntersectionObserver(([entry]) => setInView(entry.isIntersecting), { threshold: share });
    observer.observe(ref.current!);
    return () => observer.disconnect();
  }, [ref, share]);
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

/** A two-way switch between fuel oil and e-ammonia. */
export function FuelSwitch({ drive, onChange }: { drive: string; onChange: (drive: string) => void }) {
  return (
    <div className="inline-flex self-start rounded-full border-2 border-ink p-0.5" role="radiogroup" aria-label="Fuel">
      {([["vlsfo", "Fuel oil"], ["ammonia", "e-ammonia"]] as const).map(([name, text]) => (
        <button key={name} role="radio" aria-checked={drive === name}
          className={`rounded-full px-4 py-1 font-mono text-sm ${drive === name ? "bg-ink text-paper" : ""}`}
          onClick={() => onChange(name)}>{text}</button>
      ))}
    </div>
  );
}

/** A note in place of a view whose data this site was built without. */
export function Missing({ children }: { children: ReactNode }) {
  return <p className="rounded-[14px] bg-mustard/30 px-3 py-2 text-sm">{children}</p>;
}
