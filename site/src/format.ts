// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

/** `value` with at most `digits` decimals and thousands separated, or a dash where it is not a number. */
export const formatted = (value: number, digits = 1) =>
  Number.isFinite(value) ? value.toLocaleString("en", { maximumFractionDigits: digits, signDisplay: "negative" }) : "–";
