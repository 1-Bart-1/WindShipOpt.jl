// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { useEffect, useMemo, useRef, useState } from "react";
import { legEnds, PASSAGE_RATE, PASSAGE_RIGS, passageCaption, type PassageSettings } from "../passages/caption";
import { useClock, useRoutePassages } from "../passages/PassageView";
import { findLeg, fuelSaving, RIG_LABELS, rigColour, Timeline, type PassageIndex, type RoutePassages } from "../passages/passages";
import { useGridData } from "../passages/RouterWindow";
import type { Cameras } from "../passages/scene";
import { readSearch } from "../grid/search";
import { Select } from "../Select";
import { PassageFigure, Provenance } from "./PassageFigure";
import { PassageVideo } from "./PassageVideo";
import { Missing, Section, Switch, useInView, useMedia, useReducedMotion } from "./Section";

/** One routed passage replayed, the ship beside the same ship without a rig, with the fuel each rig saves on it to pick from. */
export function Passage({ index }: { index?: PassageIndex | null }) {
  return (
    <Section id="passage" grows step="One passage" title="The router steers for the wind"
      caption="One routed passage in the weather it met, beside the same ship without a rig, dashed. The router lays a grid of nodes along the route and keeps the cheapest of all the passages through it. The map follows the ship over the next day, each node coloured by how much more the router estimated the best passage through it to cost than the one it found. Pause and click a node to see every passage the router allowed through it. Each rig sails at the size cheapest for this ship in the paper's size sweep, the same on every route.">
      {index ? <Replayed index={index} /> : <Missing>{index === null ? "This run exported no routed passages." : "Loading the passage…"}</Missing>}
    </Section>
  );
}

/** The routed passage `settings` pick from `index`, with the same ship without a rig and the router's search, and what to call it. */
function usePassage(index: PassageIndex, settings: PassageSettings) {
  const route = index.routes.find((entry) => entry.name === settings.route) ?? index.routes[0];
  const departure = Math.min(settings.departure, index.departures.length - 1);
  const { passages, winds } = useRoutePassages(route.name, index.pattern_samples);
  const design = index.designs.find((entry) => entry.rig === settings.rig);
  const leg = passages && findLeg(passages, index.designs.findIndex((entry) => entry.rig === settings.rig), settings.direction, departure);
  const baseline = passages && findLeg(passages, index.designs.findIndex((entry) => entry.rig === "none"), settings.direction, departure);
  const grid = useGridData()?.grids[route.name];
  const search = useMemo(() => (grid && leg?.search ? readSearch(grid, leg.search, leg.limit_excess ?? null) : undefined), [grid, leg]);
  const saving = leg && baseline ? fuelSaving(leg, baseline) : undefined;
  const words = design && passageCaption(index, design, route.label, departure, settings.direction, saving);
  return { route, departure, passages, field: winds?.winds[departure] ?? undefined, leg, baseline, design, grid, search, words };
}

/** Whether `timeline` plays, kept current. */
function usePlaying(timeline: Timeline) {
  const [playing, setPlaying] = useState(timeline.playing);
  useEffect(() => {
    const stop = timeline.subscribe(() => setPlaying(timeline.playing));
    return () => { stop(); };
  }, [timeline]);
  return playing;
}

function Replayed({ index }: { index: PassageIndex }) {
  const [settings, setSettings] = useState<PassageSettings>({ rig: "kite", departure: 0, direction: "out" });
  const passage = usePassage(index, settings);
  const { route, departure, passages, leg, baseline, design, field, grid, search, words } = passage;
  const timeline = useRef(Object.assign(new Timeline(), { loop: true, rate: PASSAGE_RATE })).current;
  const [recording, setRecording] = useState(false);
  useClock(timeline, !recording);
  const playing = usePlaying(timeline);
  const cameras = useRef<Cameras>({}).current;
  const wide = useMedia("(min-width: 768px)");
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
  const set = (change: Partial<PassageSettings>) => setSettings({ ...settings, ...change });
  const toggle = () => { paused.current = timeline.playing; timeline.toggle(); };
  const ends = legEnds(route.label, settings.direction);

  return (
    <div ref={box} className="flex min-h-0 flex-1 flex-col gap-3">
      <p className="text-sm md:text-base"><span className="font-semibold">{words?.title}.</span> {words?.caption}</p>
      <div className="mb-1 flex flex-wrap gap-2">
        <Switch label="Rig" choices={PASSAGE_RIGS.filter((rig) => index.designs.some((entry) => entry.rig === rig)).map((rig) => [rig, RIG_LABELS[rig]] as const)}
          chosen={settings.rig} onChange={(rig) => set({ rig })} />
        <Switch label="Route" choices={index.routes.map((entry) => [entry.name, entry.label] as const)} chosen={route.name} onChange={(name) => set({ route: name })} />
      </div>
      {passages && !leg && <Missing>The ship could not sail this route from this departure; pick another.</Missing>}
      {leg && design ? (
        <PassageFigure leg={leg} baseline={baseline} design={design} field={field} grid={grid} search={search} ends={ends}
          timeline={timeline} playing={playing} wide={wide} cameras={cameras} />
      ) : <div className="flex-1" />}
      <div className="flex flex-wrap items-end gap-x-6 gap-y-3">
        <div className="flex gap-2">
          <button className="button" disabled={!leg} onClick={toggle}>{playing ? "Pause" : "Play"}</button>
          <button className="button-outline" disabled={!leg || !design || recording} onClick={() => setRecording(true)}
            title="Save this passage, as shown now, as a video for sharing">Save video</button>
        </div>
        {passages && <RigSavings index={index} passages={passages} settings={{ ...settings, departure }} onPick={(rig) => set({ rig })} />}
        <Select label="Departure" value={departure} onChange={(value: number) => set({ departure: value })}
          options={index.departures.map((entry, k) => [k, entry.label])} />
        <Select label="Direction" value={settings.direction} onChange={(direction: PassageSettings["direction"]) => set({ direction })}
          options={(["out", "back"] as const).map((direction) => [direction, legEnds(route.label, direction).join(" → ")])} />
      </div>
      <Provenance index={index} />
      {recording && leg && design && words && (
        <PassageVideo index={index} figure={{ leg, baseline, design, field, grid, search, ends, cameras }} words={words}
          name={`passage-${settings.rig}-${route.name}-${index.departures[departure].label}-${settings.direction}.mp4`}
          onClose={() => setRecording(false)} />
      )}
    </div>
  );
}

/** The fuel energy each rig saves on the passage of `settings` against the same ship without a rig, each a button picking it. */
function RigSavings({ index, passages, settings, onPick }: {
  index: PassageIndex;
  passages: RoutePassages;
  settings: PassageSettings;
  onPick: (rig: PassageSettings["rig"]) => void;
}) {
  const leg = (rig: string) => findLeg(passages, index.designs.findIndex((design) => design.rig === rig), settings.direction, settings.departure);
  const bare = leg("none");
  const rigs = PASSAGE_RIGS.filter((rig) => index.designs.some((design) => design.rig === rig));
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
