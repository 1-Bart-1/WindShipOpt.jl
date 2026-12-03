// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { rigColour } from "../passages/passages";

/** A rig the drawing can carry: one of the three main ones, or none. */
export type DrawnRig = "none" | "kite" | "wings" | "rotors";

/** Positions along the deck of the drawing's three deck rigs [px of its 430-wide frame]. */
const STATIONS = [150, 220, 290];

/** A bulk carrier in side view, bow to the right, under way on a line of sea, carrying `rig` in its colour. */
export function ShipDrawing({ rig, className }: { rig: DrawnRig; className?: string }) {
  const colour = rig === "none" ? undefined : rigColour(rig);
  return (
    <svg viewBox="0 0 430 170" className={className} role="img" aria-label={rig === "none" ? "A cargo ship without a rig" : `A cargo ship with ${rig}`}>
      <path d="M0 138 q12 -5 25 0 t25 0 t25 0 t25 0 t25 0 t25 0 t25 0 t25 0 t25 0 t25 0 t25 0 t25 0 t25 0 t25 0 t25 0 t25 0 t25 0 t25 0"
        fill="none" stroke="var(--brand-mid)" strokeWidth="2" />
      <path d="M34 104 H364 L384 90 L374 134 H52 Q34 134 34 118 Z" fill="var(--brand-ink)" />
      <path d="M45 126 H377" stroke="var(--brand-paper-deep)" strokeWidth="2" opacity="0.6" />
      {[96, 146, 196, 246, 296].map((x) => <rect key={x} x={x} y={96} width={42} height={8} rx={1.5} fill="var(--brand-ink-light)" />)}
      <rect x={46} y={62} width={36} height={42} fill="var(--brand-paper)" stroke="var(--brand-ink)" strokeWidth="2.5" />
      {[52, 61, 70].map((x) => <rect key={x} x={x} y={68} width={6} height={5} fill="var(--brand-ink)" />)}
      <rect x={54} y={48} width={14} height={14} fill="var(--brand-ink)" />
      {rig === "rotors" && STATIONS.map((x) => (
        <g key={x}>
          <rect x={x - 8} y={30} width={16} height={66} fill={colour} />
          <rect x={x - 11} y={27} width={22} height={4} fill="var(--brand-ink)" />
        </g>
      ))}
      {rig === "wings" && STATIONS.map((x) => (
        <path key={x} d={`M${x - 4} 96 L${x - 4} 24 Q${x + 10} 20 ${x + 14} 26 L${x + 14} 96 Z`} fill={colour} />
      ))}
      {rig === "kite" && (
        <g>
          <path d="M370 92 V70" stroke="var(--brand-ink)" strokeWidth="3" />
          <path d="M370 70 L405 20" stroke="var(--brand-ink)" strokeWidth="1.2" />
          <path d="M384 22 Q405 0 427 18 Q414 15 405 21 Q396 15 384 22 Z" fill={colour} />
        </g>
      )}
    </svg>
  );
}
