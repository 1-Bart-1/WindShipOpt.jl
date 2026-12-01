// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { readFileSync } from "node:fs";
import { expect, test } from "vitest";
import { explorerPath } from "../data";
import { evaluated, inputValues, type ExplorerData } from "./explorer";
import { changedCount, changedInputs, inputGroups, paperCargoFactor, resetInputs } from "./inputs";
import { evaluate, type RecordedNode } from "./recording";

const path = explorerPath();
if (!path) throw new Error("no explorer.json in the run the site shows: run paper(:classes, :explorer; fidelity=:draft)");
const data: ExplorerData = JSON.parse(readFileSync(path, "utf8"));
const gap = (shown: number, model: number) => Math.abs(shown - model) / Math.abs(model);

test("an operation is evaluated on its operands, an input at its base unless given", () => {
  const nodes: RecordedNode[] = [["input", "price", 2], ["constant", 3], ["*", 0, 1], ["-", 2], ["^", 0, 1]];
  expect([...evaluate(nodes, {})]).toEqual([2, 3, 6, -6, 8]);
  expect([...evaluate(nodes, { price: 4 })]).toEqual([4, 3, 12, -12, 64]);
});

test("the site gives the model's cost of every design at the paper's inputs", () => {
  const values = evaluated(data, inputValues(data, {}, 1));
  const worst = Math.max(...data.designs.map((design) => gap(values[design.nodes.cost], design.cost)));
  expect(worst).toBeLessThan(1e-12);
});

test("the site gives the model's canopy price at the paper's inputs", () => {
  const values = evaluated(data, inputValues(data, {}, 1));
  expect(gap(values[data.canopy_price.node], data.canopy_price.value)).toBeLessThan(1e-12);
});

test("the site gives the model's cost of every design at changed inputs on the paper's routes", () => {
  const values = evaluated(data, inputValues(data, data.check.changes, 1));
  const worst = Math.max(...data.designs.map((design, k) => gap(values[design.nodes.cost], data.check.costs[k])));
  expect(worst).toBeLessThan(1e-12);
});

test("resetting each input, or all at once, gives back exactly the paper's inputs", () => {
  const names = inputGroups.flatMap((group) => group.controls.map((control) => control.name));
  const moved = Object.fromEntries(names.map((name) => [name, 1.5 * data.inputs[name].value + 0.01]));
  expect(changedInputs(data, moved)).toEqual(names);
  const paper = evaluated(data, inputValues(data, {}, 1));
  let changes = moved;
  for (const name of names) changes = resetInputs(changes, [name]);
  expect(changedInputs(data, changes)).toEqual([]);
  expect(evaluated(data, inputValues(data, changes, 1))).toEqual(paper);
  expect(evaluated(data, inputValues(data, resetInputs(moved, names), 1))).toEqual(paper);
});

test("the cargo value counts as a changed input, and its paper value gives back the paper's results", () => {
  const moved = { vlsfo_price: 2 * data.inputs.vlsfo_price.value };
  expect(changedCount(data, moved, 2)).toBe(2);
  expect(changedCount(data, {}, 2)).toBe(1);
  expect(changedCount(data, {}, paperCargoFactor)).toBe(0);
  const paper = evaluated(data, inputValues(data, {}, paperCargoFactor));
  expect(evaluated(data, inputValues(data, {}, 2))).not.toEqual(paper);
  expect(evaluated(data, inputValues(data, resetInputs(moved, Object.keys(moved)), paperCargoFactor))).toEqual(paper);
});
