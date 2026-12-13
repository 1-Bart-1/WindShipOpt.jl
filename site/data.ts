// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { existsSync, readdirSync, readFileSync } from "node:fs";
import { join, resolve } from "node:path";

const stored = resolve(import.meta.dirname, "..", "output", "runs");

/** Whether the run in `directory` is of `fidelity`, from its run.toml. */
function hasFidelity(directory: string, fidelity: string): boolean {
  const record = join(directory, "run.toml");
  return existsSync(record) && readFileSync(record, "utf8").match(/^fidelity = "(\w+)"/m)?.[1] === fidelity;
}

/**
 * Directory of the run the site shows: `RUN_DIRECTORY` if set, else the newest final run of `runs`
 * that holds routed passages, else the newest such draft run.
 */
function runDirectory(runs: string): string | undefined {
  if (process.env.RUN_DIRECTORY) return resolve(process.env.RUN_DIRECTORY);
  const routed = (existsSync(runs) ? readdirSync(runs).sort().reverse() : [])
    .map((name) => join(runs, name))
    .filter((directory) => existsSync(join(directory, "passages.json")));
  return routed.find((directory) => hasFidelity(directory, "final")) ?? routed.find((directory) => hasFidelity(directory, "draft"));
}

/** Path of `file` of the run of `runs` the site shows, if that run holds it. */
function runFile(file: string, runs: string): string | undefined {
  const directory = runDirectory(runs);
  return directory && existsSync(join(directory, file)) ? join(directory, file) : undefined;
}

/** Path of the explorer data the site shows, if its run holds them. */
export const explorerPath = (runs = stored) => runFile("explorer.json", runs);

/** Directory of the routed passages the site shows, if its run holds them. */
export const passagesDirectory = (runs = stored) => (runFile("passages.json", runs) ? runDirectory(runs) : undefined);

/** Path of the router grids the passage page shows, if its run holds them. */
export const gridsPath = (runs = stored) => runFile("grids.json", runs);
