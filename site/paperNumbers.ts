// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { existsSync, readFileSync } from "node:fs";
import { resolve } from "node:path";

/** The paper's generated result numbers, the macros the paper and its extended abstract read. */
export const numbersPath = resolve(import.meta.dirname, "..", "paper", "sections", "numbers.tex");

/** The LaTeX `tex` of one macro body as plain text: numbers, ± and thin spaces as a reader sees them. */
export function plainText(tex: string): string {
  return tex
    .replace(/\\inpaper\{(?:[^{}]|\{[^{}]*\})*\}/g, "")
    .replace(/\\commit\{([0-9a-f]+)\}/g, "$1")
    .replace(/\\num\{([^{}]*)\}/g, (_, value: string) => Number(value).toLocaleString("en", { maximumFractionDigits: 6 }))
    .replace(/\\numrange\{([^{}]*)\}\{([^{}]*)\}/g, "$1 to $2")
    .replace(/\\pm/g, "±")
    .replace(/\$-\$/g, "−")
    .replace(/\\[()]/g, "")
    .replace(/\\,/g, " ")
    .replace(/\\%/g, "%")
    .replace(/--/g, "–")
    .replace(/\s+/g, " ")
    .trim();
}

/** Each `\newcommand{\Num<name>}{<body>}` of the numbers file `tex`, by `<name>`, as plain text. */
export function parseNumbers(tex: string): Record<string, string> {
  const numbers: Record<string, string> = {};
  for (const match of tex.matchAll(/^\\newcommand\{\\Num(\w+)\}\{(.*)\}$/gm)) numbers[match[1]] = plainText(match[2]);
  return numbers;
}

/** The paper's result numbers by name, empty where the paper has none written. */
export const paperNumbers = () => (existsSync(numbersPath) ? parseNumbers(readFileSync(numbersPath, "utf8")) : {});
