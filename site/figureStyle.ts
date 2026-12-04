// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { readFileSync } from "node:fs";
import { resolve } from "node:path";

/** The paper's figure theme, whose sizes, colours and labels the site draws its figures in. */
export const figureStylePath = resolve(import.meta.dirname, "..", "paper", "figure_style.toml");

/** The tables of the figure theme the site reads: sizes [pt], colours as `#RRGGBB`, colour maps and legend labels, each by name. */
export interface FigureStyle {
  sizes: Record<string, number>;
  colours: Record<string, string>;
  colour_maps: Record<string, string[]>;
  labels: Record<string, string>;
}

/** The value of one entry of the figure theme: a number, a string, or an array of strings. */
function entryValue(text: string): number | string | string[] {
  if (text.startsWith("[")) return [...text.matchAll(/"([^"]*)"/g)].map((match) => match[1]);
  if (text.startsWith('"')) return text.slice(1, text.indexOf('"', 1));
  return Number(text.split("#")[0]);
}

/** The table `name` of the figure theme `toml`, its entries by name, an array running on over lines. */
function table(toml: string, name: string): Record<string, number | string | string[]> {
  const body = toml.split(new RegExp(`^\\[${name}\\]`, "m"))[1]?.split(/^\[/m)[0] ?? "";
  const entries: Record<string, number | string | string[]> = {};
  for (const match of body.matchAll(/^"?([\w+ ]+?)"? = (\[[^\]]*\]|"[^"]*"|[\d.]+)/gm)) entries[match[1]] = entryValue(match[2]);
  return entries;
}

/** The figure theme `toml`, colours with a leading `#`. */
export function parseFigureStyle(toml: string): FigureStyle {
  const hex = (value: string) => `#${value}`;
  const colours = table(toml, "colours") as Record<string, string>;
  const maps = table(toml, "colour_maps") as Record<string, string[]>;
  return {
    sizes: table(toml, "sizes") as Record<string, number>,
    colours: Object.fromEntries(Object.entries(colours).map(([name, value]) => [name, hex(value)])),
    colour_maps: Object.fromEntries(Object.entries(maps).map(([name, values]) => [name, values.map(hex)])),
    labels: table(toml, "labels") as Record<string, string>,
  };
}

/** The figure theme. */
export const figureStyle = () => parseFigureStyle(readFileSync(figureStylePath, "utf8"));
