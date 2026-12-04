// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { driveLabels } from "../explorer";
import { firstLaunch, rigNoun, type Leg, type PassageDesign, type PassageIndex } from "../passages/passages";

/** The frame sizes a replay is laid out in, by name. */
export type Frame = "wide" | "square";

/**
 * Size each frame is laid out at [CSS px], what it is called, and the device pixels per CSS
 * pixel that record it 1080 pixels high.
 */
export const FRAMES: Record<Frame, { width: number; height: number; label: string; recordScale: number }> = {
  wide: { width: 1280, height: 720, label: "Landscape 16:9", recordScale: 1.5 },
  square: { width: 800, height: 800, label: "Square 1:1", recordScale: 1.35 },
};

/** Playback speeds a replay offers [hours of passage per second]. */
export const RATES = [8, 24, 48];

/** Hours [h] of passage a kite replay shows before the kite's first launch. */
const BEFORE_LAUNCH = 12;

/** The rigs a replay can show the passage of. */
export const REPLAY_RIGS = ["kite", "wings", "rotors"] as const;

/** What a replay shows and how, as its address writes it. */
export interface ReplaySettings {
  /** name of the route; the first route of the run where it has no such route */
  route?: string;
  rig: (typeof REPLAY_RIGS)[number];
  /** departure number */
  departure: number;
  direction: Leg["direction"];
  frame: Frame;
  /** hours of passage per second */
  rate: number;
  /** whether it plays as soon as the passage is loaded */
  autoplay: boolean;
  /** whether a kite replay starts at departure rather than shortly before the kite's first launch */
  fromDeparture: boolean;
  /** title in place of the one the passage gives */
  title?: string;
}

/** The settings the address query `search` gives, each at its default where it gives none or a value not offered. */
export function readSettings(search: string): ReplaySettings {
  const query = new URLSearchParams(search);
  const departure = Number(query.get("departure"));
  const rate = Number(query.get("rate"));
  const frame = query.get("frame");
  const rig = REPLAY_RIGS.find((name) => name === query.get("rig"));
  return {
    route: query.get("route") || undefined,
    rig: rig ?? "kite",
    departure: Number.isInteger(departure) && departure >= 0 ? departure : 0,
    direction: query.get("direction") === "back" ? "back" : "out",
    frame: frame === "square" ? frame : "wide",
    rate: RATES.includes(rate) ? rate : 24,
    autoplay: query.get("autoplay") === "1",
    fromDeparture: query.get("start") === "departure",
    title: query.get("title") || undefined,
  };
}

/** The address query that gives `settings` back through `readSettings`. */
export function settingsQuery(settings: ReplaySettings): string {
  const query = new URLSearchParams();
  if (settings.route) query.set("route", settings.route);
  query.set("rig", settings.rig);
  query.set("departure", String(settings.departure));
  query.set("direction", settings.direction);
  query.set("frame", settings.frame);
  query.set("rate", String(settings.rate));
  if (settings.autoplay) query.set("autoplay", "1");
  if (settings.fromDeparture) query.set("start", "departure");
  if (settings.title) query.set("title", settings.title);
  return query.toString();
}

/** Hours [h] after leaving that a replay of `leg` with `settings` starts at. */
export function startHours(leg: Leg, settings: ReplaySettings): number {
  const launch = settings.rig === "kite" && !settings.fromDeparture ? firstLaunch(leg) : undefined;
  return launch === undefined ? 0 : Math.max(launch - BEFORE_LAUNCH, 0);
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
