// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { readFileSync } from "node:fs";
import { describe, expect, it, test } from "vitest";
import { explorerPath } from "../data";
import { evaluated, fuelBills, fuelPrices, pricedDrives, type ExplorerData } from "./explorer";
import { changedInputs, inputGroups, offeredControls, resetInputs } from "./inputs";
import { evaluate, type RecordedNode } from "./recording";

const path = explorerPath();
const gap = (shown: number, model: number) => Math.abs(shown - model) / Math.abs(model);

test("an operation is evaluated on its operands, an input at its base unless given", () => {
  const nodes: RecordedNode[] = [["input", "price", 2], ["constant", 3], ["*", 0, 1], ["-", 2], ["^", 0, 1]];
  expect([...evaluate(nodes, {})]).toEqual([2, 3, 6, -6, 8]);
  expect([...evaluate(nodes, { price: 4 })]).toEqual([4, 3, 12, -12, 64]);
});

test("the fuel bill of a ship on e-ammonia holds the fuel oil of its pilot flame", () => {
  const nodes: RecordedNode[] = [["input", "e_ammonia_price", 40], ["input", "vlsfo_price", 20], ["+", 0, 1], ["constant", 100], ["+", 2, 3]];
  const design = { rig: "none", drive: "ammonia", nodes: { cost: 4, ammonia_saving: null, vlsfo_saving: null } };
  const [bill] = fuelBills({ designs: [design], nodes } as unknown as ExplorerData, "ammonia");
  expect([bill.cost, bill.fuel]).toEqual([160, 60]);
});

describe.runIf(path)("the explorer's data", () => {
  const data = path ? (JSON.parse(readFileSync(path, "utf8")) as ExplorerData) : ({} as ExplorerData);

  it("give the model's cost of every design at the paper's inputs", () => {
    const values = evaluated(data, {});
    const worst = Math.max(...data.designs.map((design) => gap(values[design.nodes.cost], design.cost)));
    expect(worst).toBeLessThan(1e-12);
  });

  it.runIf(data.check)("give the model's cost of every design with every input changed, on the paper's routes", () => {
    const { changes, costs } = data.check!;
    expect(changedInputs(data, changes)).toEqual(Object.keys(changes));
    const values = evaluated(data, changes);
    const worst = Math.max(...data.designs.map((design, k) => gap(values[design.nodes.cost], costs[k])));
    expect(worst).toBeLessThan(1e-12);
  });

  it("charge a ship without a rig its fuel bill again for each time its fuel prices are added", () => {
    for (const drive of pricedDrives(data)) {
      const doubled = evaluated(data, Object.fromEntries(fuelPrices[drive].map((name) => [name, 2 * data.inputs[name].value])));
      const worst = Math.max(...fuelBills(data, drive).map(({ design, cost, fuel }) => gap(doubled[design.nodes.cost], cost + fuel)));
      expect(worst).toBeLessThan(1e-12);
    }
  });

  it("are exactly the paper's again once each input, or all at once, is reset", () => {
    const names = inputGroups.flatMap((group) => offeredControls(data, group.controls)).map((control) => control.name);
    const moved = Object.fromEntries(names.map((name) => [name, 1.5 * data.inputs[name].value + 0.01]));
    expect(changedInputs(data, moved)).toEqual(names);
    const paper = evaluated(data, {});
    let changes = moved;
    for (const name of names) changes = resetInputs(changes, [name]);
    expect(changedInputs(data, changes)).toEqual([]);
    expect(evaluated(data, changes)).toEqual(paper);
    expect(evaluated(data, resetInputs(moved, names))).toEqual(paper);
  });
});
