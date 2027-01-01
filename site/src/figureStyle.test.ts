// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { expect, test } from "vitest";
import { parseFigureStyle } from "../figureStyle";
import { figureStyle } from "./paper";

test("the figure theme's numbers, words and lists are read by name, past their comments", () => {
  const style = parseFigureStyle(`[sizes] # [pt]
text = 8.0 # labels
[colours]
"kite+rotors" = "225555" # a pair
[colour_maps]
excess = ["440154",
    "FDE725"] # viridis
[labels]
excess = "best passage, %"
[router]
arrow_wind = 15.0 # [m/s]
excess_ticks = [0, 1, 50] # [%]
`);
  expect(style).toEqual({
    sizes: { text: 8 }, colours: { "kite+rotors": "#225555" }, colour_maps: { excess: ["#440154", "#FDE725"] },
    labels: { excess: "best passage, %" }, router: { arrow_wind: 15, excess_ticks: [0, 1, 50] },
  });
});

test("the paper's theme holds the scale and ticks of the router's map", () => {
  expect(figureStyle.router.arrow_wind).toBeGreaterThan(0);
  expect(figureStyle.router.excess_ticks[0]).toBe(0);
});
