// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import type { FigureStyle } from "../figureStyle";
import type { PaperInput } from "../paperInputs";

declare const __PAPER_NUMBERS__: Record<string, string>;
declare const __FIGURE_STYLE__: FigureStyle;
declare const __PAPER_INPUTS__: Record<string, PaperInput>;

/** The paper's result numbers as plain text, by their macro name without `Num`, from paper/sections/numbers.tex. */
export const paperNumbers: Record<string, string> = __PAPER_NUMBERS__;

/** The paper's figure theme, from paper/figure_style.toml. */
export const figureStyle: FigureStyle = __FIGURE_STYLE__;

/** The paper's figure colours by name, as `#RRGGBB`. */
export const figureColours = figureStyle.colours;

/** The paper's model inputs by name, from data/assumptions.yaml. */
export const paperInputs: Record<string, PaperInput> = __PAPER_INPUTS__;

/** The paper's number `name` as text, or a dash where the paper has none written. */
export const paperText = (name: string) => paperNumbers[name] ?? "–";

/** The leading value and its ± error of the paper's number `name`, NaN for either it lacks. */
export function paperValue(name: string): { value: number; error: number } {
  const match = paperNumbers[name]?.replace(/,/g, "").match(/^(-?[\d.]+)(?: ± ([\d.]+))?/);
  return { value: match ? Number(match[1]) : NaN, error: match?.[2] ? Number(match[2]) : NaN };
}

/** The lowest and highest value of the paper's range `name`, such as "9 to 20" or "5.2–18"; one value gives both. */
export function paperRange(name: string): [number, number] {
  const values = (paperNumbers[name] ?? "").replace(/,/g, "").match(/-?[\d.]+/g)?.map(Number) ?? [];
  return values.length ? [values[0], values[values.length - 1]] : [NaN, NaN];
}

/** Fidelity and commit of the run the paper's results come from, where the paper names one. */
export function resultsRun(): { fidelity: string; commit: string } | undefined {
  const match = paperNumbers.ResultsRun?.match(/the (\w+) run at commit ([0-9a-f]{40})/);
  return match ? { fidelity: match[1], commit: match[2] } : undefined;
}
