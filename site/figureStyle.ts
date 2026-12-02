// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { readFileSync } from "node:fs";
import { resolve } from "node:path";

/** The paper's figure theme, whose colours the site draws its rigs in. */
export const figureStylePath = resolve(import.meta.dirname, "..", "paper", "figure_style.toml");

/** Each colour of the `[colours]` table of the figure theme `toml`, by name, as `#RRGGBB`. */
export function parseColours(toml: string): Record<string, string> {
  const table = toml.split(/^\[colours\]/m)[1]?.split(/^\[/m)[0] ?? "";
  const colours: Record<string, string> = {};
  for (const match of table.matchAll(/^"?([\w+]+)"? = "([0-9A-Fa-f]{6})"/gm)) colours[match[1]] = `#${match[2]}`;
  return colours;
}

/** The figure theme's colours by name. */
export const figureColours = () => parseColours(readFileSync(figureStylePath, "utf8"));
