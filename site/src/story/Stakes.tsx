// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { useEffect, useRef, useState } from "react";
import { inputOrigin, type ExplorerData, type Input } from "../explorer";
import { FuelSwitch, Missing, Section, useInView, useReducedMotion } from "./Section";

/** The spread of CO₂ cuts published studies predict for wind rigs [%], from the review of Huang et al. (2025). */
const publishedCuts = { low: 2, high: 48, source: "Huang et al. 2025, a review of 48 studies" };

/** The opening: what a zero-emission fuel does to a ship's fuel bill, and how far apart published savings lie. */
export function Stakes({ data }: { data?: ExplorerData }) {
  const oil = data?.inputs.vlsfo_price;
  const ammonia = data?.inputs.e_ammonia_price;
  const ratio = oil && ammonia ? ammonia.value / oil.value : NaN;
  return (
    <Section id="question" step="Wind-assisted cargo ships" title="Which wind rig pays on which cargo ship?"
      caption={<>Zero-emission fuel costs {Number.isFinite(ratio) ? `about ${Math.round(ratio)} times` : "several times"} what fuel oil does. Kites, wing sails and rotors can pay part of that bill, but they have never been compared in money on equal terms.</>}>
      <div className="grid flex-1 items-end gap-8 md:grid-cols-[3fr_2fr]">
        {oil && ammonia ? <FuelBill oil={oil} ammonia={ammonia} /> : <Missing>The fuel prices come with the explorer's data, which this site was built without.</Missing>}
        <PublishedCuts />
      </div>
      <p className="mt-4 animate-bounce text-center font-mono text-sm text-ink-light" aria-hidden>scroll ↓</p>
    </Section>
  );
}

/** The price of a gigajoule of fuel oil against e-ammonia, the bar growing as the switch flips to e-ammonia. */
function FuelBill({ oil, ammonia }: { oil: Input; ammonia: Input }) {
  const [drive, setDrive] = useState("vlsfo");
  const box = useRef<HTMLDivElement>(null);
  const inView = useInView(box, 0.6);
  const still = useReducedMotion();
  const flipped = useRef(false);
  useEffect(() => {
    if (!inView || flipped.current || still) return;
    const timer = window.setTimeout(() => { flipped.current = true; setDrive("ammonia"); }, 1200);
    return () => clearTimeout(timer);
  }, [inView, still]);
  const top = Math.max(oil.high, ammonia.high);
  const shown = drive === "vlsfo" ? oil : ammonia;
  const share = (value: number) => `${(100 * value) / top}%`;
  return (
    <div ref={box} className="flex h-full min-h-[300px] flex-col gap-3">
      <FuelSwitch drive={drive} onChange={(value) => { flipped.current = true; setDrive(value); }} />
      <div className="relative flex min-h-0 flex-1 items-end gap-6">
        <div className="relative h-full w-40 md:w-56" aria-hidden>
          <div className="absolute bottom-0 w-full rounded-t-[10px] border-2 border-dashed border-ink/40" style={{ height: share(ammonia.value) }} />
          <div className="absolute bottom-0 w-full rounded-t-[10px] bg-orange transition-[height] duration-700 ease-out motion-reduce:transition-none"
            style={{ height: share(shown.value) }} />
          <div className="absolute left-1/2 w-0.5 -translate-x-1/2 bg-ink transition-all duration-700 motion-reduce:transition-none"
            style={{ bottom: share(shown.low), height: `${(100 * (shown.high - shown.low)) / top}%` }} />
        </div>
        <div className="pb-2">
          <p className="font-display text-6xl leading-none md:text-8xl">{Math.round(shown.value)}<span className="text-2xl md:text-3xl"> USD/GJ</span></p>
          <p className="mt-2 max-w-xs text-sm">
            {drive === "vlsfo" ? "Fuel oil (VLSFO)" : "e-ammonia"}, {Math.round(shown.low)} to {Math.round(shown.high)}
            {inputOrigin(shown) && <span className="text-ink-light"> · {inputOrigin(shown)}</span>}
          </p>
          <p className="mt-3 font-mono text-sm">e-ammonia ÷ fuel oil = {(ammonia.value / oil.value).toFixed(1)}</p>
        </div>
      </div>
    </div>
  );
}

/** The spread of CO₂ cuts published studies predict, as one range on a scale from nothing to half. */
function PublishedCuts() {
  const { low, high, source } = publishedCuts;
  return (
    <figure className="space-y-3 pb-2">
      <figcaption className="text-sm">What published studies predict a wind rig cuts from a ship's CO₂</figcaption>
      <div className="relative h-12 rounded-full bg-paper-deep" role="img" aria-label={`${low} to ${high} %`}>
        <div className="absolute inset-y-2 rounded-full bg-teal" style={{ left: `${low * 2}%`, width: `${(high - low) * 2}%` }} />
        <span className="absolute -bottom-6 whitespace-nowrap font-mono text-sm" style={{ left: `${low * 2}%` }}>{low} %</span>
        <span className="absolute -bottom-6 -translate-x-full whitespace-nowrap font-mono text-sm" style={{ left: `${high * 2}%` }}>{high} %</span>
      </div>
      <p className="pt-5 text-sm text-ink-light">All predicted, counting fuel or CO₂ rather than money, on different ships, routes and methods ({source}).</p>
    </figure>
  );
}
