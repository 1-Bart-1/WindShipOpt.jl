// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { useMemo, useState } from "react";
import { Commit } from "../Commit";
import { figureColours, figureStyle } from "../paper";
import { Panels } from "../passages/Panels";
import { GlobeCanvas, SceneFrame, ShipViews, useTimeline } from "../passages/PassageView";
import { firstPattern, rigColour, rigNoun, stateAt, type Leg, type PassageDesign, type PassageIndex, type RouteWinds, type Timeline } from "../passages/passages";
import { RouterWindow } from "../passages/RouterWindow";
import { WINDOW_HOURS, windowExtent } from "../passages/routerView";
import { GUESS_RANGE, guessColour } from "../passages/search";
import type { Cameras } from "../passages/scene";
import { Missing } from "./Section";

export interface PassageFigureProps {
  leg: Leg;
  /** the same passage without a rig, where routed */
  baseline?: Leg;
  design: PassageDesign;
  /** the wind the passage left in */
  field?: RouteWinds["winds"][number];
  timeline: Timeline;
  /** whether it is laid out side by side, as on a screen at least as wide as a tablet, or stacked */
  wide: boolean;
  /** whether it is drawn for a video, starting from the views of its 3D scenes `cameras` keep */
  recording?: boolean;
  cameras?: Cameras;
}

/** A routed passage: the router's map around the ship, the globe, the ship and its rig, and the passage's speed panels, on one time cursor. */
export function PassageFigure({ leg, baseline, design, field, timeline, wide, recording, cameras }: PassageFigureProps) {
  const [aspect, setAspect] = useState(1);
  const { searches } = leg;
  const extent = useMemo(() => windowExtent(leg, aspect), [leg, aspect]);
  return (
    <div className={`grid gap-3 ${wide ? `shrink-0 grow ${searches ? "grid-cols-2" : "grid-rows-[auto_1fr]"}` : "shrink-0"}`}>
      {searches ? (
        <SceneFrame title="The router near the ship" aspect={wide ? "h-full min-h-[400px]" : "h-[50svh]"} shown>
          <div className="h-full px-3 pb-2 pt-9">
            <RouterWindow leg={leg} search={searches} extent={extent} timeline={timeline} onAspect={setAspect} />
          </div>
        </SceneFrame>
      ) : <Missing>This run did not record how the router found the passage.</Missing>}
      <div className="flex min-h-0 flex-col gap-3">
        <div className={`grid gap-3 ${wide ? "min-h-[230px] flex-1 grid-cols-2" : ""}`}>
          <SceneFrame title="The passage" aspect={wide ? "h-full" : "h-[55svh]"} shown>
            <GlobeCanvas leg={leg} baseline={baseline} rig={design.rig} field={field} timeline={timeline}
              router={searches && { search: searches, extent }} recording={recording} cameras={cameras} />
            <Clock timeline={timeline} />
            <TrackLegend design={design} baseline={baseline !== undefined} winds={Boolean(field)} router={Boolean(searches)} />
          </SceneFrame>
          <SceneFrame title="Ship and rig" aspect={wide ? "h-full" : "h-[40svh]"} shown>
            <ShipViews design={design} stateOf={(hours) => stateAt(leg, hours)} firstPattern={firstPattern(leg)} timeline={timeline}
              recording={recording} cameras={cameras} />
          </SceneFrame>
        </div>
        <div className="panel py-2">
          <Panels leg={leg} baseline={baseline} colour={rigColour(design.rig)} timeline={timeline} panelHeight={wide ? 44 : 80}
            windowHours={searches && WINDOW_HOURS} />
        </div>
      </div>
    </div>
  );
}

/** The colours of the guesses, from the least to the greatest. */
const GUESS_GRADIENT = `linear-gradient(to right, ${[GUESS_RANGE[0], 0.5, 1, 2, GUESS_RANGE[1]].map(guessColour).join(", ")})`;

/** What the globe's lines are: the passage with the rig of `design`, the same ship without a rig, the wind arrows and the router's first tracks and window, where drawn. */
function TrackLegend({ design, baseline, winds, router }: { design: PassageDesign; baseline: boolean; winds: boolean; router: boolean }) {
  return (
    <div className="pointer-events-none absolute bottom-2 left-3 rounded bg-paper/80 px-1.5 text-xs leading-snug">
      <p><span className="mr-1 inline-block h-1 w-4 align-middle" style={{ background: rigColour(design.rig) }} />with {rigNoun(design.rig)}</p>
      {baseline && <p><span className="mr-1 inline-block w-4 border-t-2 border-dashed border-ink/60 align-middle" />same ship, no rig</p>}
      {winds && <p>▲ wind at 10 m</p>}
      {router && <p><span className="mr-1 inline-block h-1 w-4 align-middle" style={{ background: GUESS_GRADIENT }} />first track of each guess, patient to hurried</p>}
      {router && <p><span className="mr-1 inline-block h-2.5 w-4 border-2 align-middle" style={{ borderColor: figureColours.accent }} />{figureStyle.labels.window}</p>}
    </div>
  );
}

/** Days and hours since the ship left, at the cursor of `timeline`. */
function Clock({ timeline }: { timeline: Timeline }) {
  const hours = useTimeline(timeline, () => Math.floor(timeline.hours));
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
