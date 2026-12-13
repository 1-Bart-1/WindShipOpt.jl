// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import type { MAIN_RIGS } from "../passages/passages";
import above from "../ship/above.png";
import sideKite from "../ship/side-kite.png";
import sideNone from "../ship/side-none.png";
import sideRotors from "../ship/side-rotors.png";
import sideWings from "../ship/side-wings.png";

/** A rig the drawing can carry: one of the three main ones, or none. */
type DrawnRig = "none" | (typeof MAIN_RIGS)[number];

/** The paper's figure build's side view of the 140 m passage ship carrying each rig, those with a rig to one frame. */
const SIDES: Record<DrawnRig, string> = { none: sideNone, kite: sideKite, wings: sideWings, rotors: sideRotors };

/** The 140 m passage ship in side view, bow to the right, carrying `rig` at its reference size, as the paper draws it. */
export function ShipDrawing({ rig, className }: { rig: DrawnRig; className?: string }) {
  return <img src={SIDES[rig]} className={className} alt={rig === "none" ? "A cargo ship without a rig" : `A cargo ship with ${rig}`} />;
}

/** The paper's drawing of the ship seen from above, bow up, `length` long in the units of the SVG it sits in, on a disc centred on `centre`. */
export function ShipFromAbove({ centre, length }: { centre: number; length: number }) {
  return (
    <g>
      <circle cx={centre} cy={centre} r={length * 0.56} fill="var(--brand-paper-deep)" />
      <image href={above} x={centre - length / 2} y={centre - length / 2} width={length} height={length} />
    </g>
  );
}
