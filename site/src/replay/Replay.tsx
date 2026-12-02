// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { useEffect, useRef, useState, type ReactNode } from "react";
import { Commit } from "../Commit";
import { Guarded } from "../Guarded";
import { figureColours } from "../paper";
import { Select } from "../Select";
import { Panels } from "../passages/Panels";
import { GlobeCanvas, SceneFrame, ShipViews, useClock, usePassageIndex, useRoutePassages } from "../passages/PassageView";
import { findLeg, fuelSaving, RIG_LABELS, rigColour, rigNoun, firstPattern, stateAt, Timeline, type PassageDesign, type PassageIndex } from "../passages/passages";
import { FRAMES, legEnds, startHours, passageCaption, RATES, readSettings, REPLAY_RIGS, settingsQuery, type Frame, type ReplaySettings } from "./replay";

/** A routed passage of a wind-assisted ship, full screen in a frame fit for a video, with its controls while paused. */
export function Replay() {
  const index = usePassageIndex();
  const [settings, setSettings] = useState(() => readSettings(window.location.search));
  useEffect(() => { window.history.replaceState(null, "", `?${settingsQuery(settings)}`); }, [settings]);
  if (index === undefined) return <Stage frame={settings.frame}><Note>Loading the routed passages…</Note></Stage>;
  if (index === null)
    return <Stage frame={settings.frame}><Note>The run this site is built from holds no routed passages.</Note></Stage>;
  return (
    <Guarded what="The passage">
      <Passage index={index} settings={settings} onChange={setSettings} />
    </Guarded>
  );
}

/** The routed passage `settings` pick from `index`, with the same ship without a rig, on a time cursor, and its playback state. */
export function usePassage(index: PassageIndex, settings: ReplaySettings) {
  const route = index.routes.find((entry) => entry.name === settings.route) ?? index.routes[0];
  const departure = Math.min(settings.departure, index.departures.length - 1);
  const { passages, winds, failed } = useRoutePassages(route.name, index.pattern_samples);
  const rigged = index.designs.findIndex((design) => design.rig === settings.rig);
  const bare = index.designs.findIndex((design) => design.rig === "none");
  const leg = passages && findLeg(passages, rigged, settings.direction, departure);
  const baseline = passages && findLeg(passages, bare, settings.direction, departure);
  const timeline = useRef(new Timeline()).current;
  useClock(timeline);
  const loading = (!passages && !failed) || winds === undefined;
  const { playing, ended } = usePlayback(timeline);
  useEffect(() => {
    timeline.rate = settings.rate;
  }, [timeline, settings.rate]);
  const design = index.designs[rigged] as PassageDesign | undefined;
  const saving = leg && baseline ? fuelSaving(leg, baseline) : undefined;
  const words = design && passageCaption(index, design, route.label, departure, settings.direction, saving);
  return { route, departure, passages, winds, failed, leg, baseline, design, words, timeline, loading, playing, ended };
}

function Passage({ index, settings, onChange }: { index: PassageIndex; settings: ReplaySettings; onChange: (settings: ReplaySettings) => void }) {
  const { route, departure, winds, failed, passages, leg, baseline, design, words, timeline, loading, playing, ended } = usePassage(index, settings);
  const autoplay = useRef(settings.autoplay).current;
  const [controls, setControls] = useState(!autoplay);

  useEffect(() => {
    timeline.duration = leg ? leg.duration : 1;
    timeline.playing = Boolean(leg) && !loading && autoplay;
    timeline.set(leg ? startHours(leg, settings) : 0);
  }, [leg, loading, timeline, autoplay, settings.fromDeparture]);
  useEffect(() => {
    document.documentElement.dataset.replay = loading ? "loading" : !leg ? "unsailed" : playing ? "playing" : ended ? "ended" : "paused";
  }, [loading, leg, playing, ended]);

  const toggle = () => {
    if (!leg) return;
    setControls(timeline.playing);
    timeline.toggle();
  };
  useEffect(() => {
    const key = (event: KeyboardEvent) => {
      if (event.key !== " " || event.target instanceof HTMLInputElement || event.target instanceof HTMLSelectElement) return;
      event.preventDefault();
      toggle();
    };
    window.addEventListener("keydown", key);
    return () => window.removeEventListener("keydown", key);
  });

  const square = settings.frame === "square";
  const set = (change: Partial<ReplaySettings>) => onChange({ ...settings, ...change });

  return (
    <Stage frame={settings.frame} onClick={() => { if (playing) toggle(); }} controls={(controls || !leg) && (
      <Controls index={index} settings={{ ...settings, route: route.name, departure }} onChange={set}
        playing={playing} disabled={!leg} onToggle={toggle} />
    )}>
      <div className={`flex h-full flex-col p-6 ${square ? "gap-3" : "gap-4"}`}>
        <header className="space-y-1">
          <h1 className={`${square ? "text-[34px]" : "text-[44px]"} leading-[0.95]`}>{settings.title ?? words?.title ?? "A routed passage"}</h1>
          <p className="text-[17px] leading-snug">{words?.caption ?? `This run routed no passage with ${rigNoun(settings.rig)}.`}</p>
        </header>
        {loading && <Note>Loading the passage…</Note>}
        {failed && <Note>The passages of this route could not be loaded.</Note>}
        {passages && !leg && <Note>The ship could not sail this route from this departure; pick another.</Note>}
        {leg && design && (
          <div className={`grid min-h-0 flex-1 gap-4 ${square ? "grid-rows-[1fr_auto]" : "grid-cols-[auto_minmax(0,1fr)]"}`}>
            <div className={`grid min-h-0 gap-3 ${square ? "grid-cols-2" : "aspect-square h-full"}`}>
              <SceneFrame title="The passage" aspect="h-full" shown>
                <GlobeCanvas leg={leg} baseline={baseline} rig={settings.rig} field={winds?.winds[departure] ?? undefined} timeline={timeline} />
                <Clock timeline={timeline} />
                <TrackLegend design={design} baseline={baseline !== undefined} winds={Boolean(winds)} className="bottom-2 left-3 text-[11px]" />
              </SceneFrame>
              {square && <ShipFrame design={design} stateOf={(hours) => stateAt(leg, hours)} firstPattern={firstPattern(leg)} timeline={timeline} />}
            </div>
            <div className="flex min-h-0 flex-col gap-3">
              {!square && <div className="min-h-0 flex-1"><ShipFrame design={design} stateOf={(hours) => stateAt(leg, hours)} firstPattern={firstPattern(leg)} timeline={timeline} /></div>}
              <div className="panel py-2">
                <Panels leg={leg} baseline={baseline} colour={rigColour(settings.rig)} timeline={timeline} panelHeight={square ? 56 : 64} />
              </div>
            </div>
          </div>
        )}
        <Provenance index={index} />
      </div>
    </Stage>
  );
}

/** What the globe's lines are: the passage with the rig of `design`, the same ship without a rig and the wind arrows, where drawn. */
export function TrackLegend({ design, baseline, winds, grid = false, className }: { design: PassageDesign; baseline: boolean; winds: boolean; grid?: boolean; className: string }) {
  return (
    <div className={`pointer-events-none absolute rounded bg-paper/80 px-1.5 leading-snug ${className}`}>
      <p><span className="mr-1 inline-block h-1 w-4 align-middle" style={{ background: rigColour(design.rig) }} />with {rigNoun(design.rig)}</p>
      {baseline && <p><span className="mr-1 inline-block w-4 border-t-2 border-dashed border-ink/60 align-middle" />same ship, no rig</p>}
      {winds && <p>▲ wind at 10 m</p>}
      {grid && <p><span className="mr-1 inline-block h-1.5 w-1.5 rounded-full bg-ink/50 align-middle" />router's grid</p>}
      {grid && <p><span className="mr-1 inline-block h-0.5 w-4 align-middle" style={{ background: figureColours.accent }} />steps open from the ship's node</p>}
    </div>
  );
}

/** Whether `timeline` plays and whether its cursor is at the end, kept current. */
function usePlayback(timeline: Timeline) {
  const [playing, setPlaying] = useState(timeline.playing);
  const [ended, setEnded] = useState(false);
  useEffect(() => {
    const stop = timeline.subscribe(() => { setPlaying(timeline.playing); setEnded(timeline.hours >= timeline.duration); });
    return () => { stop(); };
  }, [timeline]);
  return { playing, ended };
}

/** Days and hours since the ship left, at the cursor of `timeline`. */
export function Clock({ timeline }: { timeline: Timeline }) {
  const [hours, setHours] = useState(timeline.hours);
  useEffect(() => {
    const stop = timeline.subscribe(() => setHours(Math.floor(timeline.hours)));
    return () => { stop(); };
  }, [timeline]);
  const day = Math.floor(hours / 24);
  return <p className="absolute right-3 top-2 z-10 rounded bg-paper/80 px-1.5 font-mono text-lg">day {day}, {hours - day * 24} h</p>;
}

function ShipFrame(props: Parameters<typeof ShipViews>[0]) {
  return (
    <SceneFrame title="Ship and rig" aspect="h-full" shown>
      <ShipViews {...props} />
    </SceneFrame>
  );
}

/** The run, its fidelity and commit, and the weather it sailed in, for the foot of the frame. */
export function Provenance({ index }: { index: PassageIndex }) {
  return (
    <footer className="font-mono text-[11px] leading-tight text-ink-light">
      Model output of WindShipOpt.jl, routed in {index.weather}: the {index.fidelity} run at commit <Commit hash={index.git_commit} />
      {index.fidelity !== "final" && ", coarser routing than a final run's"}.
    </footer>
  );
}

/** The frame `frame`, scaled to fit the window above `controls`. */
function Stage({ frame, controls, onClick, children }: { frame: Frame; controls?: ReactNode; onClick?: () => void; children: ReactNode }) {
  const { width, height } = FRAMES[frame];
  const area = useRef<HTMLDivElement>(null);
  const [scale, setScale] = useState(1);
  useEffect(() => {
    const element = area.current!;
    const observer = new ResizeObserver(() => setScale(Math.min(element.clientWidth / width, element.clientHeight / height)));
    observer.observe(element);
    return () => observer.disconnect();
  }, [width, height]);
  return (
    <div className="fixed inset-0 flex flex-col bg-paper-deep">
      <div ref={area} className="relative min-h-0 flex-1 overflow-hidden">
        <div className="absolute left-1/2 top-1/2 overflow-hidden bg-paper" onClick={onClick}
          style={{ width, height, transform: `translate(-50%, -50%) scale(${scale})` }}>
          {children}
        </div>
      </div>
      {controls}
    </div>
  );
}

function Note({ children }: { children: ReactNode }) {
  return <p className="m-6 rounded-[14px] bg-mustard/30 px-3 py-2">{children}</p>;
}

function Controls({ index, settings, onChange, playing, disabled, onToggle }: {
  index: PassageIndex;
  settings: ReplaySettings;
  onChange: (change: Partial<ReplaySettings>) => void;
  playing: boolean;
  disabled: boolean;
  onToggle: () => void;
}) {
  const label = index.routes.find((entry) => entry.name === settings.route)?.label ?? "";
  const record = `npm --prefix site run record -- '${settingsQuery({ ...settings, autoplay: false })}'`;
  return (
    <div className="flex flex-wrap items-end gap-3 border-t-2 border-ink bg-paper px-4 py-3 text-sm">
      <button className="button" disabled={disabled} onClick={onToggle}>{playing ? "Pause" : "Play"}</button>
      <Select label="Rig" value={settings.rig} onChange={(rig: ReplaySettings["rig"]) => onChange({ rig })}
        options={REPLAY_RIGS.filter((rig) => index.designs.some((design) => design.rig === rig)).map((rig) => [rig, RIG_LABELS[rig]])} />
      <Select label="Route" value={settings.route ?? ""} onChange={(route: string) => onChange({ route })}
        options={index.routes.map((entry) => [entry.name, entry.label])} />
      <Select label="Departure" value={settings.departure} onChange={(departure: number) => onChange({ departure })}
        options={index.departures.map((entry, k) => [k, entry.label])} />
      <Select label="Direction" value={settings.direction} onChange={(direction: ReplaySettings["direction"]) => onChange({ direction })}
        options={(["out", "back"] as const).map((direction) => [direction, legEnds(label, direction).join(" → ")])} />
      <Select label="Speed" value={settings.rate} onChange={(rate: number) => onChange({ rate })}
        options={RATES.map((rate) => [rate, `${rate} h of passage per s`])} />
      <Select label="Frame" value={settings.frame} onChange={(frame: Frame) => onChange({ frame })}
        options={(Object.keys(FRAMES) as Frame[]).map((frame) => [frame, FRAMES[frame].label])} />
      <label className="grid gap-1">
        <span className="label">Title</span>
        <input className="w-72 rounded-[14px] border-2 border-ink bg-paper px-3 py-1.5" value={settings.title ?? ""}
          placeholder="the passage's own" onChange={(event) => onChange({ title: event.target.value || undefined })} />
      </label>
      {settings.rig === "kite" && (
        <label className="flex items-center gap-2 pb-2">
          <input type="checkbox" checked={settings.fromDeparture} onChange={(event) => onChange({ fromDeparture: event.target.checked })} />
          <span className="label">Start at departure</span>
        </label>
      )}
      <label className="flex items-center gap-2 pb-2">
        <input type="checkbox" checked={settings.autoplay} onChange={(event) => onChange({ autoplay: event.target.checked })} />
        <span className="label">Play on opening</span>
      </label>
      <p className="basis-full font-mono text-xs text-ink-light">
        Space plays and pauses, and a click on the frame pauses; these controls hide while it plays. To record an mp4: {record}
      </p>
    </div>
  );
}
