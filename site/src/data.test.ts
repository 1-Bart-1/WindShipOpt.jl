// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, beforeEach, expect, test, vi } from "vitest";
import { explorerPath, gridsPath, passagesDirectory } from "../data";

let runs: string;
beforeEach(() => { runs = mkdtempSync(join(tmpdir(), "runs-")); vi.stubEnv("RUN_DIRECTORY", ""); });
afterEach(() => { rmSync(runs, { recursive: true }); vi.unstubAllEnvs(); });

/** A run `name` of `fidelity` holding `files`. */
function addRun(name: string, fidelity: string, files: string[]) {
  mkdirSync(join(runs, name));
  writeFileSync(join(runs, name, "run.toml"), `fidelity = "${fidelity}"\n`);
  for (const file of files) writeFileSync(join(runs, name, file), "{}");
}

test("every file comes from the newest run with passages, a final one before a draft, and what it lacks is missing", () => {
  addRun("1", "final", ["passages.json", "explorer.json"]);
  addRun("2", "final", ["passages.json", "grids.json"]);
  addRun("3", "final", ["explorer.json"]);
  addRun("4", "draft", ["passages.json", "explorer.json", "grids.json"]);
  expect(passagesDirectory(runs)).toBe(join(runs, "2"));
  expect(gridsPath(runs)).toBe(join(runs, "2", "grids.json"));
  expect(explorerPath(runs)).toBeUndefined();
});

test("a draft run is shown until there is a final one, and a smoke run never", () => {
  addRun("1", "draft", ["passages.json"]);
  addRun("2", "smoke", ["passages.json"]);
  expect(passagesDirectory(runs)).toBe(join(runs, "1"));
});

test("the run directory asked for is shown whatever it holds", () => {
  addRun("1", "final", ["passages.json", "grids.json"]);
  addRun("2", "smoke", ["grids.json"]);
  vi.stubEnv("RUN_DIRECTORY", join(runs, "2"));
  expect(passagesDirectory(runs)).toBeUndefined();
  expect(gridsPath(runs)).toBe(join(runs, "2", "grids.json"));
});
