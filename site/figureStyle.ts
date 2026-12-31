// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { readFileSync } from "node:fs";
import { resolve } from "node:path";

/** The paper's figure theme, whose sizes, colours and labels the site draws its figures in. */
export const figureStylePath = resolve(import.meta.dirname, "..", "paper", "figure_style.toml");

/** The tables of the figure theme the site reads: sizes [pt], colours as `#RRGGBB`, colour maps, legend labels and the scales of the router's map, each by name. */
export interface FigureStyle {
  sizes: Record<string, number>;
  colours: Record<string, string>;
  colour_maps: Record<string, string[]>;
  labels: Record<string, string>;
  /** wind [m/s] an arrow draws as long as the arrows lie apart, and the ticks of the colour bar of the excess [%] */
  router: { arrow_wind: number; excess_ticks: number[] };
}

/** The table `name` of the figure theme `toml`, its entries by name, an array running on over lines. */
function table<Entries>(toml: string, name: string): Entries {
  const body = toml.split(new RegExp(`^\\[${name}\\]`, "m"))[1]?.split(/^\[/m)[0] ?? "";
  const entries = body.matchAll(/^"?([\w+ ]+?)"? = (\[[^\]]*\]|"[^"]*"|[\d.]+)/gm);
  return Object.fromEntries([...entries].map(([, key, value]) => [key, JSON.parse(value)])) as Entries;
}

/** The figure theme `toml`, colours with a leading `#`. */
export function parseFigureStyle(toml: string): FigureStyle {
  const hex = (value: string) => `#${value}`;
  const colours = table<Record<string, string>>(toml, "colours");
  const maps = table<Record<string, string[]>>(toml, "colour_maps");
  return {
    sizes: table(toml, "sizes"),
    colours: Object.fromEntries(Object.entries(colours).map(([name, value]) => [name, hex(value)])),
    colour_maps: Object.fromEntries(Object.entries(maps).map(([name, values]) => [name, values.map(hex)])),
    labels: table(toml, "labels"),
    router: table(toml, "router"),
  };
}

/** The figure theme. */
export const figureStyle = () => parseFigureStyle(readFileSync(figureStylePath, "utf8"));
