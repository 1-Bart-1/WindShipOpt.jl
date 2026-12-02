// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { readFileSync } from "node:fs";
import { resolve } from "node:path";

/** The paper's model inputs, data/assumptions.yaml. */
export const inputsPath = resolve(import.meta.dirname, "..", "data", "assumptions.yaml");

/** One input of the inputs file: its numbers, unit, source and whether it is an estimate, where it has them. */
export type PaperInput = { value?: number; low?: number; high?: number; today?: number; unit?: string; source?: string; estimate?: boolean };

/** Each input of the inputs file `yaml`, a top-level name with indented `key: value` fields, by name. */
export function parseInputs(yaml: string): Record<string, PaperInput> {
  const inputs: Record<string, PaperInput> = {};
  let current: Record<string, unknown> | undefined;
  for (const line of yaml.split("\n")) {
    const name = line.match(/^(\w+):\s*$/);
    if (name) inputs[name[1]] = current = {};
    const field = line.match(/^ {2}(value|low|high|today|unit|source|estimate): (.+)$/);
    if (!field || !current) continue;
    const text = field[2].trim().replace(/^"(.*)"$/, "$1");
    current[field[1]] = field[1] === "estimate" ? text === "true" : field[1] === "unit" || field[1] === "source" ? text : Number(text);
  }
  return inputs;
}

/** The paper's inputs by name. */
export const paperInputs = () => parseInputs(readFileSync(inputsPath, "utf8"));
