// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { paperInputs } from "./paper";
import { evaluate, type RecordedNode } from "./recording";

/**
 * An input: the paper's value, its range, its unit, for a goal its value known today, and,
 * in runs since they were exported, its source and whether it is an estimate.
 */
export type Input = { value: number; low: number; high: number; unit: string; today: number; source?: string; estimate?: boolean };

/** What `input` is, for a reader: its source without its citation keys, or that it is an estimate. */
export function inputOrigin(input: Input): string | undefined {
  if (input.estimate) return "estimate";
  return input.source?.replace(/@[\w-]+(?: \[[^\]]*\])?:?\s*/g, "").trim() || undefined;
}

export type Design = {
  class: number;
  route: number;
  drive: string;
  rig: string;
  area: number;
  units: number;
  /** cost per tonne-km [USD] the model computed */
  cost: number;
  /**
   * recorded nodes of the cost per tonne-km [USD] and the savings [%]; null where the ship
   * without a rig to save against cannot sail the route
   */
  nodes: { cost: number; ammonia_saving: number | null; vlsfo_saving: number | null };
};

/** The explorer data the Julia model exports: explorer.json. */
export type ExplorerData = {
  fidelity: string;
  git_commit: string;
  departures: number;
  weather: string;
  inputs: Record<string, Input>;
  classes: { name: string; type: string; deadweight: number }[];
  routes: { name: string; label: string }[];
  designs: Design[];
  nodes: RecordedNode[];
  /** each recorded input at a value other than the paper's, with the cost per tonne-km [USD] the model gives each design there; missing in runs before it was exported */
  check?: { changes: Record<string, number>; costs: number[] };
};

/**
 * `data` with each input's value known today, source and estimate mark taken from the paper's
 * inputs where its run did not export them; an input with no value known today has its own.
 */
export function completed(data: ExplorerData): ExplorerData {
  const inputs = Object.fromEntries(Object.entries(data.inputs).map(([name, input]) => {
    const paper = paperInputs[name] ?? {};
    return [name, { ...input, today: input.today ?? paper.today ?? input.value, source: input.source ?? paper.source, estimate: input.estimate ?? paper.estimate }];
  }));
  return { ...data, inputs };
}

export const rigs = ["wings", "rotors", "suction", "kite", "lei", "vtol"] as const;

/** The rigs of `rigs` that `data` holds a design of: those the paper compares. */
export const shownRigs = (data: ExplorerData) =>
  rigs.filter((rig) => data.designs.some((design) => design.rig === rig));
export const drives = ["vlsfo", "ammonia"] as const;
export type Drive = (typeof drives)[number];

/** The drives of `drives` that `data` prices a design on; a run older than the paper's fuels lacks some. */
export const pricedDrives = (data: ExplorerData) =>
  drives.filter((drive) => data.designs.some((design) => design.drive === drive));

/** The inputs holding the price of each fuel a drive of `drives` burns, its main fuel first and the pilot fuel after it. */
export const fuelPrices: Record<Drive, string[]> = { vlsfo: ["vlsfo_price"], ammonia: ["e_ammonia_price", "vlsfo_price"] };

/** The cost per tonne-km of a ship without a rig [USD], and the part of it that buys its fuel [USD]. */
export type FuelBill = { design: Design; cost: number; fuel: number };

/**
 * The fuel bill of the ship without a rig at the paper's inputs, for each ship and route `data` prices on `drive`:
 * the cost lost when every fuel it burns is free.
 */
export function fuelBills(data: ExplorerData, drive: Drive): FuelBill[] {
  const bare = data.designs.map((design, k) => [design, k] as const).filter(([design]) => design.rig === "none" && design.drive === drive);
  const paid = outcomes(data, evaluated(data, {}));
  const free = outcomes(data, evaluated(data, Object.fromEntries(fuelPrices[drive].map((name) => [name, 0]))));
  return bare.map(([design, k]) => ({ design, cost: paid[k].cost, fuel: paid[k].cost - free[k].cost }));
}

/** What each drive of `drives` burns, in words. */
export const driveLabels: Record<string, string> = {
  vlsfo: "fuel oil (VLSFO)",
  ammonia: "e-ammonia",
};

/** The ship classes of `data` by index: those with a free deck, then those carrying containers on deck. */
export const deckGroups = (data: ExplorerData) => {
  const onDeck = (k: number) => data.classes[k].type === "container";
  const indices = data.classes.map((_, k) => k);
  return [
    { title: "Free deck", classes: indices.filter((k) => !onDeck(k)) },
    { title: "Cargo on deck", classes: indices.filter(onDeck) },
  ];
};

/** A design with its cost and savings at the reader's inputs. */
export type Outcome = {
  design: Design;
  cost: number;
  saving: number;
  ammoniaSaving: number;
  vlsfoSaving: number;
};

/** Value of `node` in the evaluated recording `values`, NaN for no node. */
const valueAt = (values: Float64Array, node: number | null) => (node === null ? NaN : values[node]);

/** Every design's outcome at the evaluated recording `values`, its saving on the fuel it burns. */
export const outcomes = (data: ExplorerData, values: Float64Array): Outcome[] =>
  data.designs.map((design) => {
    const ammoniaSaving = valueAt(values, design.nodes.ammonia_saving);
    const vlsfoSaving = valueAt(values, design.nodes.vlsfo_saving);
    const saving = design.drive === "vlsfo" ? vlsfoSaving : ammoniaSaving;
    return { design, cost: values[design.nodes.cost], saving, ammoniaSaving, vlsfoSaving };
  });

/** Evaluated recording of `data` at the input `values`. */
export const evaluated = (data: ExplorerData, values: Record<string, number>) =>
  evaluate(data.nodes, values);

/**
 * The ship without a rig and the cheapest design of each rig of class `ship` on `route`
 * with `drive`, by rig name; a rig with no feasible design is missing.
 */
export function bestDesigns(
  all: Outcome[],
  ship: number,
  route: number,
  drive: string,
): Map<string, Outcome> {
  const best = new Map<string, Outcome>();
  for (const outcome of all) {
    const { design } = outcome;
    if (design.class !== ship || design.route !== route || design.drive !== drive) continue;
    const current = best.get(design.rig);
    if (!current || outcome.cost < current.cost) best.set(design.rig, outcome);
  }
  return best;
}

/** The rig whose best design costs least among `best`, or undefined without one. */
export function bestRig(best: Map<string, Outcome>): string | undefined {
  let chosen: string | undefined;
  for (const rig of rigs)
    if (best.has(rig) && (!chosen || best.get(rig)!.cost < best.get(chosen)!.cost)) chosen = rig;
  return chosen;
}
