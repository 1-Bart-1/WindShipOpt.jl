// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { driveLabels } from "../explorer";
import { rigNoun, type Leg, type PassageDesign, type PassageIndex } from "./passages";

/** The rigs a passage can be shown with. */
export const PASSAGE_RIGS = ["kite", "wings", "rotors"] as const;

/** Hours of passage a replayed passage shows per second. */
export const PASSAGE_RATE = 24;

/** Which passage is shown. */
export interface PassageSettings {
  /** name of the route; the first route of the run where it has no such route */
  route?: string;
  rig: (typeof PASSAGE_RIGS)[number];
  /** departure number */
  departure: number;
  direction: Leg["direction"];
}

/** The two ends of a leg of a route labelled `label`, which leaves from Rotterdam on the way out. */
export const legEnds = (label: string, direction: Leg["direction"]): [string, string] =>
  direction === "out" ? ["Rotterdam", label] : [label, "Rotterdam"];

/** Whether `design` carries a single unit of its rig, as a kite always does. */
const single = (design: PassageDesign) => design.rig === "kite" || (design.count ?? 1) === 1;

/** `design`'s rig as a noun, in the singular where it carries a single unit. */
const unitNoun = (design: PassageDesign) => (single(design) ? rigNoun(design.rig).replace(/s$/, "") : rigNoun(design.rig));

/** What `design` carries, as a phrase: a single unit of its area, or its units and their area in all. */
function carried(design: PassageDesign): string {
  const area = `${design.area.toLocaleString("en")} m²`;
  return single(design) ? `a ${area} ${unitNoun(design)}` : `${design.count} ${unitNoun(design)} of ${area} in all`;
}

/**
 * Title and one-line caption of the passage of `design` on the route labelled `label` from
 * departure number `departure` of `index`, with the fuel energy its rig saves [%] where known.
 */
export function passageCaption(index: PassageIndex, design: PassageDesign, label: string, departure: number,
  direction: Leg["direction"], saving: number | undefined): { title: string; caption: string } {
  const [from, to] = legEnds(label, direction);
  const rig = unitNoun(design);
  const fuel = index.drive ? ` on ${driveLabels[index.drive] ?? index.drive}` : "";
  const ship = `A ${design.length.toLocaleString("en")} m cargo ship${fuel} with ${carried(design)}`;
  const leaving = `leaves ${from} on ${index.departures[departure].label}`;
  const saves = single(design) ? "saves" : "save";
  const saved = saving === undefined ? "" : `; the ${rig} ${saves} ${Math.round(saving)} % of the fuel energy the ship burns on this passage without it`;
  return { title: `${from} → ${to} with ${single(design) ? "a " : ""}${rig}`, caption: `${ship} ${leaving}${saved}.` };
}
