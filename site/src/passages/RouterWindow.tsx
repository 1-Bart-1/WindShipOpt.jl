// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { useEffect, useMemo, useState } from "react";
import { kindOf, nearestOpenNode, nodesAround, optionsFrom, seenFrom, type Grid } from "../grid/grid";
import { figureColours } from "../paper";
import type { Leg, Timeline } from "./passages";

/** Stages the window shows behind and ahead of the ship, and rows to either side of it. */
const BEHIND = 1;
const AHEAD = 6;
const HALF = 9;

const WIDTH = 250;
const HEIGHT = 150;
const PAD = 10;
const STAGE = (WIDTH - 2 * PAD) / (BEHIND + AHEAD);
const ROW = (HEIGHT - 2 * PAD) / (2 * HALF);

/** The path of `leg` on `grid`, one open node a stage, and the node of each point of `leg` on it. */
function pathOf(grid: Grid, leg: Leg): { path: number[]; atPoint: number[] } {
  const byStage = new Map<number, number>();
  const atPoint = leg.columns.lat.map((lat, k) => {
    const node = nearestOpenNode(grid, lat / 100, leg.columns.lon[k] / 100);
    const stage = Math.floor(node / grid.laterals);
    if (!byStage.has(stage)) byStage.set(stage, node);
    return byStage.get(stage)!;
  });
  return { path: [...byStage.values()], atPoint };
}

/** Index of the point of `leg` the ship has reached `hours` after leaving. */
const pointAt = (leg: Leg, hours: number) => {
  const { t } = leg.columns;
  let k = 0;
  while (k + 1 < t.length && t[k + 1] <= 10 * hours) k++;
  return k;
};

/**
 * The router's grid around the ship as it sails `leg`, as in the paper's figure of the router: the grid's points,
 * the steps open from the ship's point to the next stage, and the path the router chose, in `colour`.
 */
export function RouterWindow({ grid, leg, colour, timeline, className }: { grid: Grid; leg: Leg; colour: string; timeline: Timeline; className: string }) {
  const { path, atPoint } = useMemo(() => pathOf(grid, leg), [grid, leg]);
  const [centre, setCentre] = useState(atPoint[0]);
  useEffect(() => {
    const follow = () => setCentre(atPoint[pointAt(leg, timeline.hours)]);
    follow();
    const stop = timeline.subscribe(follow);
    return () => { stop(); };
  }, [timeline, leg, atPoint]);
  if (centre === undefined || centre < 0) return null;

  const direction = leg.direction;
  const place = (node: number) => {
    const [along, across] = seenFrom(grid, centre, node, direction);
    return [PAD + (along + BEHIND) * STAGE, HEIGHT / 2 + across * ROW] as const;
  };
  const inside = (node: number) => {
    const [along, across] = seenFrom(grid, centre, node, direction);
    return along >= -BEHIND && along <= AHEAD && Math.abs(across) <= HALF;
  };
  const chosen = path.filter(inside).map((node) => place(node).join(",")).join(" ");
  const steps = optionsFrom(grid, centre, direction);
  const [x, y] = place(centre);
  return (
    <figure className={`pointer-events-none rounded border border-ink/30 bg-paper p-1.5 ${className}`}>
      <figcaption className="px-0.5 font-mono text-[10px] uppercase tracking-wider">Router grid near the ship</figcaption>
      <svg viewBox={`0 0 ${WIDTH} ${HEIGHT}`} className="w-full" role="img"
        aria-label="The router's grid around the ship, the steps open from its point to the next stage and the path chosen">
        {nodesAround(grid, centre, direction, BEHIND, AHEAD, HALF).map((node) => {
          const [cx, cy] = place(node);
          return kindOf(grid, node) === "w"
            ? <circle key={node} cx={cx} cy={cy} r={1.4} fill="var(--brand-ink)" opacity={0.55} />
            : <circle key={node} cx={cx} cy={cy} r={1} fill="var(--brand-ink-light)" opacity={0.25} />;
        })}
        <polyline points={chosen} fill="none" stroke={colour} strokeWidth={2.5} strokeLinejoin="round" />
        {steps.map((step) => {
          const [ex, ey] = place(step.to);
          return (
            <g key={step.to}>
              <line x1={x} y1={y} x2={ex} y2={ey} stroke={figureColours.accent} strokeWidth={1.5} />
              <circle cx={ex} cy={ey} r={2.4} fill={figureColours.accent} />
            </g>
          );
        })}
        <circle cx={x} cy={y} r={4} fill="var(--brand-ink)" stroke="var(--brand-paper)" strokeWidth={1.5} />
      </svg>
      <p className="flex flex-wrap gap-x-3 text-[10px] leading-tight">
        <span><span className="mr-1 inline-block h-1.5 w-1.5 rounded-full bg-ink/60 align-middle" />grid point</span>
        <span><span className="mr-1 inline-block h-0.5 w-3 align-middle" style={{ background: figureColours.accent }} />steps open from the ship</span>
        <span><span className="mr-1 inline-block h-1 w-3 align-middle" style={{ background: colour }} />path chosen</span>
      </p>
    </figure>
  );
}
