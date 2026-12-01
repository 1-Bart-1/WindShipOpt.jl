// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { describe, expect, it } from "vitest";
import { parseNumbers } from "../paperNumbers";
import { paperNumbers, resultsRun } from "./paper";

describe("the paper's numbers on the site", () => {
  it("read each macro as the text a reader sees", () => {
    const tex = [
      String.raw`\newcommand{\NumFleetSavedAmmonia}{\num{1200}}`,
      String.raw`\newcommand{\NumMarginOilRotors}{\(2.5 \pm 0.5\)}`,
      String.raw`\newcommand{\NumSideForceKite}{$-$3 to 1}`,
      String.raw`\newcommand{\NumMarketOilKiteSales}{\num{9.8}--\num{29}}`,
      String.raw`\newcommand{\NumTrailing}{save at most 19\,\% of the cost\inpaper{ (\cref{sec:res_forces})}.}`,
      String.raw`\newcommand{\NumResultsRun}{the final run at commit \commit{770761c42391458d077c2ace9ccab85eb606de94}}`,
    ].join("\n");
    expect(parseNumbers(tex)).toEqual({
      FleetSavedAmmonia: "1,200",
      MarginOilRotors: "2.5 ± 0.5",
      SideForceKite: "−3 to 1",
      MarketOilKiteSales: "9.8–29",
      Trailing: "save at most 19 % of the cost.",
      ResultsRun: "the final run at commit 770761c42391458d077c2ace9ccab85eb606de94",
    });
  });

  it("name the run the paper's results come from", () => {
    expect(paperNumbers.ResultsRun).toBeDefined();
    expect(resultsRun()?.commit).toMatch(/^[0-9a-f]{40}$/);
  });
});
