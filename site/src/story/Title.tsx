// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { RIG_LABELS } from "../passages/passages";
import { Next } from "./Section";
import { ShipDrawing } from "./ShipDrawing";

/** The three main rigs the story compares, in the order it names them. */
const MAIN_RIGS = ["kite", "wings", "rotors"] as const;

/** The title page: the question, the paper it comes from, and the three rigs drawn on their ships in the colours the story keeps. */
export function Title() {
  return (
    <section id="title" aria-labelledby="title-title" className="story-section flex h-svh flex-col px-4 pb-2 pt-10 md:px-12 md:pt-16">
      <div className="flex min-h-0 flex-1 flex-col justify-center gap-6 md:gap-8 md:pb-6 md:pr-24">
        <span className="label self-start">Wind-assisted cargo ships</span>
        <h1 id="title-title" className="text-[2.6rem] leading-[0.92] md:text-[5.2rem]">Which wind rig pays on which cargo ship?</h1>
        <p className="max-w-3xl text-ink-light md:text-lg">
          The companion to the paper <i>Towing kites, wing sails and Flettner rotors on cargo ships: a routed cost
          comparison across ship classes, routes and fuels</i>.
        </p>
        <ul className="grid min-h-0 grid-cols-3 grid-rows-[minmax(0,1fr)] gap-3 md:gap-10">
          {MAIN_RIGS.map((rig) => (
            <li key={rig} className="flex min-h-0 flex-col items-center justify-end gap-3 md:gap-4">
              <ShipDrawing rig={rig} className="min-h-0 w-full object-contain object-bottom" />
              <span className="font-mono text-xs md:text-sm">{RIG_LABELS[rig]}</span>
            </li>
          ))}
        </ul>
      </div>
      <Next />
    </section>
  );
}
