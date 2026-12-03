// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { useEffect, useRef, useState } from "react";
import { Panels } from "../passages/Panels";
import { GlobeCanvas, SceneFrame, ShipViews } from "../passages/PassageView";
import { findLeg, fuelSaving, RIG_LABELS, rigColour, firstPattern, stateAt, type PassageIndex, type RoutePassages } from "../passages/passages";
import { Clock, Provenance, TrackLegend, usePassage } from "../replay/Replay";
import { legEnds, REPLAY_RIGS, type ReplaySettings } from "../replay/replay";
import { Select } from "../Select";
import { Missing, Section, Switch, useInView, useReducedMotion } from "./Section";
import { useGridData } from "../grid/GridView";
import { RouterWindow } from "../passages/RouterWindow";

/** One routed passage replayed, the ship beside the same ship without a rig, with the fuel each rig saves on it to pick from. */
export function Passage({ index }: { index?: PassageIndex | null }) {
  return (
    <Section id="passage" scrolls step="One passage" title="The router steers for the wind"
      caption="One routed passage in the weather it met, beside the same ship without a rig, dashed. The router lays a grid of points along the route, drawn around the ship in the inset: from each point it may step to a fan of points on the next line, and of all the ways through it keeps the cheapest. Each rig sails at the size cheapest for this ship in the paper's size sweep, the same on every route.">
      {index ? <Replayed index={index} /> : <Missing>{index === null ? "This run exported no routed passages." : "Loading the passage…"}</Missing>}
    </Section>
  );
}

function Replayed({ index }: { index: PassageIndex }) {
  const [settings, setSettings] = useState<ReplaySettings>({ rig: "kite", departure: 0, direction: "out", frame: "wide", rate: 24, autoplay: false, fromDeparture: true });
  const { route, departure, passages, winds, leg, baseline, design, words, timeline, playing } = usePassage(index, settings);
  timeline.loop = true;
  const grid = useGridData()?.grids[route.name];
  const box = useRef<HTMLDivElement>(null);
  const inView = useInView(box, 0.5);
  const still = useReducedMotion();
  const paused = useRef(false);
  useEffect(() => {
    timeline.duration = leg ? leg.duration : 1;
    timeline.set(0);
  }, [leg, timeline]);
  useEffect(() => {
    timeline.playing = Boolean(leg) && inView && !still && !paused.current;
    timeline.set(timeline.hours);
  }, [leg, inView, still, timeline]);
  const set = (change: Partial<ReplaySettings>) => setSettings({ ...settings, ...change });
  const toggle = () => { paused.current = timeline.playing; timeline.toggle(); };

  return (
    <div ref={box} className="flex min-h-0 flex-1 flex-col gap-3">
      <p className="text-sm md:text-base"><span className="font-semibold">{words?.title}.</span> {words?.caption}</p>
      <div className="mb-1 flex flex-wrap gap-2">
        <Switch label="Rig" choices={REPLAY_RIGS.filter((rig) => index.designs.some((entry) => entry.rig === rig)).map((rig) => [rig, RIG_LABELS[rig]] as const)}
          chosen={settings.rig} onChange={(rig) => set({ rig })} />
        <Switch label="Route" choices={index.routes.map((entry) => [entry.name, entry.label] as const)} chosen={route.name} onChange={(name) => set({ route: name })} />
      </div>
      {passages && !leg && <Missing>The ship could not sail this route from this departure; pick another.</Missing>}
      <div className="grid shrink-0 gap-3 md:min-h-0 md:flex-1 md:shrink md:grid-cols-2">
        <div className="relative flex flex-col gap-3 md:min-h-0">
          <SceneFrame title="The passage" aspect="h-[55svh] md:h-full md:min-h-[300px]" shown={Boolean(leg)}>
            <GlobeCanvas leg={leg} baseline={baseline} rig={settings.rig} field={winds?.winds[departure] ?? undefined} timeline={timeline} />
            <Clock timeline={timeline} />
            {design && <TrackLegend design={design} baseline={baseline !== undefined} winds={Boolean(winds)} className="bottom-2 left-3 text-xs" />}
          </SceneFrame>
          {grid && leg && <RouterWindow grid={grid} leg={leg} colour={rigColour(settings.rig)} timeline={timeline} className="md:absolute md:bottom-2 md:right-2 md:w-[min(46%,280px)]" />}
        </div>
        <div className="flex min-h-0 flex-col gap-3">
          <SceneFrame title="Ship and rig" aspect="h-[40svh] md:h-full md:min-h-[220px]" shown={Boolean(leg)}>
            {design && <ShipViews design={design} stateOf={(hours) => leg && stateAt(leg, hours)} firstPattern={leg && firstPattern(leg)} timeline={timeline} />}
          </SceneFrame>
          {leg && <div className="panel py-2"><Panels leg={leg} baseline={baseline} colour={rigColour(settings.rig)} timeline={timeline} panelHeight={52} /></div>}
        </div>
      </div>
      <div className="flex flex-wrap items-end gap-x-6 gap-y-3">
        <button className="button" disabled={!leg} onClick={toggle}>{playing ? "Pause" : "Play"}</button>
        {passages && <RigSavings index={index} passages={passages} settings={{ ...settings, departure }} onPick={(rig) => set({ rig })} />}
        <Select label="Departure" value={departure} onChange={(value: number) => set({ departure: value })}
          options={index.departures.map((entry, k) => [k, entry.label])} />
        <Select label="Direction" value={settings.direction} onChange={(direction: ReplaySettings["direction"]) => set({ direction })}
          options={(["out", "back"] as const).map((direction) => [direction, legEnds(route.label, direction).join(" → ")])} />
      </div>
      <Provenance index={index} />
    </div>
  );
}

/** The fuel energy each rig saves on the passage of `settings` against the same ship without a rig, each a button picking it. */
function RigSavings({ index, passages, settings, onPick }: {
  index: PassageIndex;
  passages: RoutePassages;
  settings: ReplaySettings;
  onPick: (rig: ReplaySettings["rig"]) => void;
}) {
  const leg = (rig: string) => findLeg(passages, index.designs.findIndex((design) => design.rig === rig), settings.direction, settings.departure);
  const bare = leg("none");
  const rigs = REPLAY_RIGS.filter((rig) => index.designs.some((design) => design.rig === rig));
  const savings = rigs.map((rig) => {
    const rigged = leg(rig);
    return rigged && bare ? fuelSaving(rigged, bare) : undefined;
  });
  const top = Math.max(...savings.map((saving) => Math.abs(saving ?? 0)), 1);
  return (
    <div className="grid min-w-[260px] flex-1 gap-1" role="radiogroup" aria-label="Rig">
      <span className="label">Fuel energy saved on this passage</span>
      {rigs.map((rig, k) => (
        <button key={rig} role="radio" aria-checked={settings.rig === rig} onClick={() => onPick(rig)}
          className={`grid grid-cols-[8rem_1fr_3.5rem] items-center gap-2 rounded-full px-2 text-left text-sm ${settings.rig === rig ? "bg-ink/10 font-semibold" : ""}`}>
          <span>{RIG_LABELS[rig]}</span>
          <span className="h-2.5 rounded-full bg-paper-deep">
            <span className="block h-full rounded-full" style={{ width: `${(100 * Math.max(savings[k] ?? 0, 0)) / top}%`, background: rigColour(rig) }} />
          </span>
          <span className="text-right font-mono">{savings[k] === undefined ? "–" : `${Math.round(savings[k])} %`}</span>
        </button>
      ))}
    </div>
  );
}
