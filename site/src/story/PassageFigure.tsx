// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { useEffect, useMemo, useState } from "react";
import { Commit } from "../Commit";
import { figureColours, figureStyle } from "../paper";
import type { Grid } from "../grid/grid";
import type { NodeSearch } from "../grid/search";
import { Panels } from "../passages/Panels";
import { GlobeCanvas, SceneFrame, ShipViews } from "../passages/PassageView";
import { firstPattern, rigColour, rigNoun, stateAt, type Leg, type PassageDesign, type PassageIndex, type RouteWinds, type Timeline } from "../passages/passages";
import { RouterWindow } from "../passages/RouterWindow";
import { WINDOW_HOURS, windowExtent } from "../passages/routerView";
import type { Cameras } from "../passages/scene";

export interface PassageFigureProps {
  leg: Leg;
  /** the same passage without a rig, where routed */
  baseline?: Leg;
  design: PassageDesign;
  /** the wind the passage left in */
  field?: RouteWinds["winds"][number];
  /** the router's grid of the route, where the run exported it, and what its search held at each node */
  grid?: Grid;
  search?: NodeSearch;
  /** the route's ends in the order sailed */
  ends: [string, string];
  timeline: Timeline;
  playing: boolean;
  /** whether it is laid out side by side, as on a screen at least as wide as a tablet, or stacked */
  wide: boolean;
  /** whether it is drawn for a video, starting from the views of its 3D scenes `cameras` keep */
  recording?: boolean;
  cameras?: Cameras;
}

/** A routed passage: the router's map around the ship, the globe, the ship and its rig, and the passage's speed panels, on one time cursor. */
export function PassageFigure({ leg, baseline, design, field, grid, search, ends, timeline, playing, wide, recording, cameras }: PassageFigureProps) {
  const [aspect, setAspect] = useState(1);
  const extent = useMemo(() => windowExtent(leg, aspect), [leg, aspect]);
  return (
    <div className={`grid gap-3 ${wide ? "min-h-0 flex-1 grid-cols-2" : "shrink-0"}`}>
      <SceneFrame title="The router near the ship" aspect={wide ? "h-full min-h-[300px]" : "h-[50svh]"} shown={Boolean(grid)}>
        {grid && (
          <div className="h-full px-3 pb-2 pt-9">
            <RouterWindow grid={grid} leg={leg} search={search} extent={extent} timeline={timeline} playing={playing}
              onAspect={setAspect} ends={ends} />
          </div>
        )}
      </SceneFrame>
      <div className="flex min-h-0 flex-col gap-3">
        <div className={`grid gap-3 ${wide ? "min-h-[130px] flex-1 grid-cols-2" : ""}`}>
          <SceneFrame title="The passage" aspect={wide ? "h-full" : "h-[55svh]"} shown>
            <GlobeCanvas leg={leg} baseline={baseline} rig={design.rig} field={field} timeline={timeline}
              router={grid && { grid, search, extent }} recording={recording} cameras={cameras} />
            <Clock timeline={timeline} />
            <TrackLegend design={design} baseline={baseline !== undefined} winds={Boolean(field)} window={Boolean(grid)} />
          </SceneFrame>
          <SceneFrame title="Ship and rig" aspect={wide ? "h-full" : "h-[40svh]"} shown>
            <ShipViews design={design} stateOf={(hours) => stateAt(leg, hours)} firstPattern={firstPattern(leg)} timeline={timeline}
              recording={recording} cameras={cameras} />
          </SceneFrame>
        </div>
        <div className="panel py-2">
          <Panels leg={leg} baseline={baseline} colour={rigColour(design.rig)} timeline={timeline} panelHeight={wide ? 44 : 80}
            windowHours={grid && WINDOW_HOURS} />
        </div>
      </div>
    </div>
  );
}

/** What the globe's lines are: the passage with the rig of `design`, the same ship without a rig, the wind arrows and the router's window, where drawn. */
function TrackLegend({ design, baseline, winds, window }: { design: PassageDesign; baseline: boolean; winds: boolean; window: boolean }) {
  return (
    <div className="pointer-events-none absolute bottom-2 left-3 rounded bg-paper/80 px-1.5 text-xs leading-snug">
      <p><span className="mr-1 inline-block h-1 w-4 align-middle" style={{ background: rigColour(design.rig) }} />with {rigNoun(design.rig)}</p>
      {baseline && <p><span className="mr-1 inline-block w-4 border-t-2 border-dashed border-ink/60 align-middle" />same ship, no rig</p>}
      {winds && <p>▲ wind at 10 m</p>}
      {window && <p><span className="mr-1 inline-block h-2.5 w-4 border-2 align-middle" style={{ borderColor: figureColours.accent }} />{figureStyle.labels.window}</p>}
    </div>
  );
}

/** Days and hours since the ship left, at the cursor of `timeline`. */
function Clock({ timeline }: { timeline: Timeline }) {
  const [hours, setHours] = useState(timeline.hours);
  useEffect(() => {
    const follow = () => setHours(Math.floor(timeline.hours));
    follow();
    const stop = timeline.subscribe(follow);
    return () => { stop(); };
  }, [timeline]);
  const day = Math.floor(hours / 24);
  return <p className="absolute right-3 top-2 z-10 rounded bg-paper/80 px-1.5 font-mono text-lg">day {day}, {hours - day * 24} h</p>;
}

/** The run, its fidelity and commit, and the weather it sailed in. */
export function Provenance({ index }: { index: PassageIndex }) {
  return (
    <footer className="font-mono text-[11px] leading-tight text-ink-light">
      Model output of WindShipOpt.jl, routed in {index.weather}: the {index.fidelity} run at commit <Commit hash={index.git_commit} />
      {index.fidelity !== "final" && ", coarser routing than a final run's"}.
    </footer>
  );
}
