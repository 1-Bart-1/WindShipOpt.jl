// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { useEffect, useMemo, useRef, useState } from "react";
import { GlobeScene } from "./Globe";
import { Panels } from "./Panels";
import { CYCLE_SECONDS, ShipScene, type ShipView } from "./ShipScene";
import {
  findLeg,
  readPassages,
  RIG_LABELS,
  rigColour,
  firstPattern,
  stateAt,
  Timeline,
  type KitePattern,
  type Leg,
  type PassageDesign,
  type PassageIndex,
  type PassageState,
  type RoutePassages,
  type RouteWinds,
} from "./passages";
import { loadJson } from "../load";
import { position, type Grid } from "../grid/grid";
import { excessColour, type NodeSearch } from "../grid/search";
import { figureColours } from "../paper";
import { NMI_PER_RADIAN, windowOutline, type WindowExtent } from "./routerView";
import { Select } from "../Select";
import type { Cameras } from "./scene";

const rigOrder: PassageDesign["rig"][] = ["none", "kite", "wings", "rotors"];

/** Routed passages of route `route`, or of the first route without one, on a globe, with the
 * ship and its rig, on one time cursor; a note where passages.json has none for `route`. */
export function PassageView({ route }: { route?: string }) {
  const index = usePassageIndex();
  const shown = route === undefined ? 0 : index?.routes.findIndex((entry) => entry.name === route) ?? -1;
  if (!index) return null;
  if (shown < 0) return <p className="text-ink-light">No routed passages were exported for this route.</p>;
  return <Passages index={index} route={shown} />;
}

/** The index of the routed passages, passages.json: undefined while it loads, null where the run has none. */
export function usePassageIndex(): PassageIndex | null | undefined {
  const [index, setIndex] = useState<PassageIndex | null>();
  useEffect(() => {
    loadJson<PassageIndex>("passages.json").then(setIndex).catch(() => setIndex(null));
  }, []);
  return index;
}

/**
 * The passages of route `name`, their kite patterns of `samples` points each, and its winds:
 * undefined while they load, winds null where they failed to, and whether its passages failed to.
 */
export function useRoutePassages(name: string, samples: number) {
  const [passages, setPassages] = useState<RoutePassages>();
  const [winds, setWinds] = useState<RouteWinds | null>();
  const [failed, setFailed] = useState(false);
  useEffect(() => {
    let current = true;
    setPassages(undefined);
    setWinds(undefined);
    setFailed(false);
    loadJson<RoutePassages>(`passages-${name}.json`)
      .then((loaded) => { if (current) setPassages(readPassages(loaded, samples)); })
      .catch(() => { if (current) setFailed(true); });
    loadJson<RouteWinds>(`winds-${name}.json`)
      .then((loaded) => { if (current) setWinds(loaded); })
      .catch(() => { if (current) setWinds(null); });
    return () => { current = false; };
  }, [name, samples]);
  return { passages, winds, failed };
}

function Passages({ index, route }: { index: PassageIndex; route: number }) {
  const [rig, setRig] = useState<PassageDesign["rig"]>("kite");
  const [size, setSize] = useState(0);
  const [departure, setDeparture] = useState(0);
  const [direction, setDirection] = useState<Leg["direction"]>("out");
  const { passages, winds, failed } = useRoutePassages(index.routes[route].name, index.pattern_samples);
  const timeline = useRef(Object.assign(new Timeline(), { loop: true })).current;
  useClock(timeline);

  const designs = useMemo(() => index.designs.map((design, k) => ({ ...design, index: k })), [index]);
  const sizes = designs.filter((design) => design.rig === rig);
  const design = sizes[Math.min(size, sizes.length - 1)];
  const baselineDesign = designs.find((candidate) => candidate.rig === "none");
  const leg = passages && design ? findLeg(passages, design.index, direction, departure) : undefined;
  const unsailed = passages !== undefined && !leg;
  const baseline = passages && baselineDesign && rig !== "none" ? findLeg(passages, baselineDesign.index, direction, departure) : undefined;
  const field = winds?.winds[departure] ?? undefined;

  useEffect(() => {
    timeline.duration = leg ? leg.duration : 1;
    if (!leg) timeline.playing = false;
    timeline.set(0);
  }, [leg, timeline]);

  return (
    <section className="space-y-6" aria-label="Routed passages">
      <header className="flex items-center gap-4">
        <span className="label">The routes</span>
        <span className="rule flex-1" />
      </header>
      <p className="max-w-3xl">
        Each passage is the one the router found on this route for a{" "}
        {index.designs[0].length.toLocaleString("en")} m ship with this rig.
        Its speed, thrust, fuel power and the rig's trim are recorded at every point it sailed. Drag the time cursor or press play.
      </p>
      <div className="grid gap-4 md:grid-cols-[minmax(0,2fr)_minmax(0,3fr)]">
        <div className="space-y-4">
          <div className="panel space-y-3">
            <div className="flex flex-wrap gap-2" role="radiogroup" aria-label="Rig">
              {rigOrder.filter((name) => designs.some((entry) => entry.rig === name)).map((name) => (
                <button key={name} role="radio" aria-checked={rig === name}
                  className={rig === name ? "button" : "button-outline"}
                  onClick={() => { setRig(name); setSize(0); }}>{RIG_LABELS[name]}</button>
              ))}
            </div>
            {rig !== "none" && (
              <Stepper label={`${RIG_LABELS[rig]} area`} value={design ? `${design.area.toLocaleString("en")} m²` : "–"}
                index={Math.min(size, sizes.length - 1)} last={sizes.length - 1} onChange={setSize} />
            )}
            <Stepper label="Departure" value={index.departures[departure].label}
              index={departure} last={index.departures.length - 1} onChange={setDeparture} />
            <Select label="Direction" value={direction} onChange={(value) => setDirection(value as Leg["direction"])}
              options={[["out", `Rotterdam → ${index.routes[route].label}`], ["back", `${index.routes[route].label} → Rotterdam`]]} />
            <Transport timeline={timeline} leg={leg} />
          </div>
          {!passages && !failed && <p>Loading the routed passages…</p>}
          {failed && <p>The passages of this route could not be loaded.</p>}
          {unsailed && <p>This ship could not sail this route at this departure.</p>}
          {leg && design && <ReadOut leg={leg} design={design} timeline={timeline} />}
        </div>
        <div className="space-y-4">
          <div className="grid gap-4 lg:grid-cols-2">
            <SceneFrame title="Passage" aspect="aspect-square" shown={leg !== undefined}>
              <GlobeCanvas leg={leg} baseline={baseline} rig={rig} field={field} timeline={timeline} />
            </SceneFrame>
            <SceneFrame title="Ship and rig" aspect="aspect-square" shown={leg !== undefined}
>
              {design && <ShipViews design={design} stateOf={(hours) => leg && stateAt(leg, hours)} firstPattern={leg && firstPattern(leg)} timeline={timeline} />}
            </SceneFrame>
          </div>
          {leg && <div className="panel"><Panels leg={leg} baseline={baseline} colour={rigColour(rig)} timeline={timeline} /></div>}
        </div>
      </div>
    </section>
  );
}

function Stepper({ label, value, index, last, onChange }: { label: string; value: string; index: number; last: number; onChange: (value: number) => void }) {
  return (
    <label className="grid gap-1">
      <span className="label">{label}</span>
      <input className="slider" type="range" min={0} max={last} step={1} value={index} onChange={(event) => onChange(Number(event.target.value))} />
      <span className="font-mono text-sm">{value}</span>
    </label>
  );
}

function Transport({ timeline, leg }: { timeline: Timeline; leg: Leg | undefined }) {
  const [hours, setHours] = useState(0);
  const [playing, setPlaying] = useState(false);
  const [rate, setRate] = useState(timeline.rate);
  useEffect(() => {
    const stop = timeline.subscribe(() => { setHours(timeline.hours); setPlaying(timeline.playing); });
    return () => { stop(); };
  }, [timeline]);
  const day = Math.floor(hours / 24);
  return (
    <div className="grid gap-1">
      <span className="label">Time</span>
      <input className="slider" type="range" min={0} max={leg ? leg.duration : 1} step={1} value={hours} disabled={!leg}
        onChange={(event) => timeline.set(Number(event.target.value))} />
      <div className="flex items-center justify-between gap-3">
        <button className="button" disabled={!leg} onClick={() => timeline.toggle()}>{playing ? "Pause" : "Play"}</button>
        <span className="font-mono text-sm">day {day}, {Math.floor(hours - day * 24)} h</span>
        <button className="button-outline" onClick={() => { timeline.rate = timeline.rate === 8 ? 24 : timeline.rate === 24 ? 2 : 8; setRate(timeline.rate); }}>{rate} h/s</button>
      </div>
    </div>
  );
}

/** A framed scene titled `title`, of the size `aspect` gives, hidden until `shown`, with an `action` beside its title. */
export function SceneFrame({ title, aspect, shown, action, children }: { title: string; aspect: string; shown: boolean; action?: React.ReactNode; children: React.ReactNode }) {
  return (
    <div className="panel relative h-full overflow-hidden p-0">
      <div className="absolute left-3 top-2 z-10 flex items-center gap-3">
        <span className="label rounded bg-paper px-1">{title}</span>
        {action}
      </div>
      <div className={`${aspect} w-full ${shown ? "" : "invisible"}`}>{children}</div>
    </div>
  );
}

/** What the globe draws of the router: the corridor it searched on `grid`, as `search` holds it, and the frame of its window of `extent`. */
export interface GlobeRouter {
  grid: Grid;
  search?: NodeSearch;
  extent?: WindowExtent;
}

/** The nodes of `router`'s corridor the search reached, coloured as the paper's figure of the router colours them. */
function corridorPoints({ grid, search }: GlobeRouter) {
  if (!search) return undefined;
  return search.level.flatMap((level, node) => {
    if (level === "unreached") return [];
    const [lon, lat] = position(grid, node);
    const colour = level === "pruned" ? figureColours.pruned : level === "unestimated" ? figureColours.unestimated
      : excessColour(search.excess[node], search.bottom, search.top);
    return [{ lat, lon, colour }];
  });
}

/** How a 3D view of the page is drawn: for a video while `recording`, starting from the view `cameras` keep, which it keeps current otherwise. */
interface SceneRecording {
  recording?: boolean;
  cameras?: Cameras;
}

/**
 * The globe of `leg` and its `baseline` in the wind `field`, the ship at the cursor of `timeline`, and where given the
 * corridor the `router` searched and its window.
 */
export function GlobeCanvas({ leg, baseline, rig, field, timeline, router, recording = false, cameras }: SceneRecording & {
  leg?: Leg; baseline?: Leg; rig: PassageDesign["rig"]; field?: RouteWinds["winds"][number]; timeline: Timeline; router?: GlobeRouter;
}) {
  const host = useRef<HTMLDivElement>(null);
  const scene = useRef<GlobeScene>(undefined);
  const routerNow = useRef(router);
  routerNow.current = router;
  const [moved, setMoved] = useState(false);
  useEffect(() => {
    scene.current = new GlobeScene(host.current!, recording);
    scene.current.onMoved = () => setMoved(true);
    const observer = new ResizeObserver(() => scene.current?.resize());
    observer.observe(host.current!);
    return () => { observer.disconnect(); scene.current?.dispose(); scene.current = undefined; };
  }, []);
  useEffect(() => {
    if (!leg) return;
    scene.current?.showLeg(leg, baseline, rigColour(rig));
    if (recording && cameras?.globe && scene.current) scene.current.cameraView = cameras.globe;
    setMoved(false);
    update();
  }, [leg, baseline, rig]);
  useEffect(() => { scene.current?.showWinds(field ?? undefined); update(); }, [field]);
  useEffect(() => {
    scene.current?.showCorridor(router && corridorPoints(router), router ? (0.8 * router.grid.stage_spacing) / NMI_PER_RADIAN : 0);
  }, [router?.grid, router?.search]);
  useEffect(update, [router?.extent]);
  useEffect(() => {
    let frame = 0;
    const loop = () => {
      scene.current?.render();
      if (cameras && !recording) cameras.globe = scene.current?.cameraView;
      frame = requestAnimationFrame(loop);
    };
    loop();
    const stop = timeline.subscribe(update);
    return () => { cancelAnimationFrame(frame); stop(); };
  }, [timeline, leg]);
  function update() {
    if (!leg || !scene.current) return;
    const state = stateAt(leg, timeline.hours);
    scene.current.update(state, leg.start + state.hours);
    const extent = routerNow.current?.extent;
    scene.current.showWindow(extent && windowOutline(leg, timeline.hours, extent));
  }
  return (
    <div className="relative h-full w-full">
      <div ref={host} className="h-full w-full" />
      {moved && <ResetView className="right-3 top-10" onClick={() => { scene.current?.resetView(); setMoved(false); }} />}
    </div>
  );
}

/** A button over a 3D view the viewer has turned, putting its camera back; at the top right unless `className` places it. */
function ResetView({ onClick, className = "right-3 top-2" }: { onClick: () => void; className?: string }) {
  return (
    <button className={`absolute z-10 ${className} rounded bg-paper px-1 font-mono text-[0.74rem] uppercase tracking-[0.2em] text-ink underline-offset-4 hover:underline`} onClick={onClick}>
      Reset view
    </button>
  );
}

/** Advances `timeline` with the animation frames while it is shown and `running`. */
export function useClock(timeline: Timeline, running = true) {
  useEffect(() => {
    if (!running) return;
    let frame = 0;
    let previous = performance.now();
    const loop = (now: number) => {
      timeline.tick(Math.min((now - previous) / 1000, 0.1));
      previous = now;
      frame = requestAnimationFrame(loop);
    };
    frame = requestAnimationFrame(loop);
    return () => cancelAnimationFrame(frame);
  }, [timeline, running]);
}

interface ShipViewsProps extends SceneRecording {
  design: PassageDesign;
  /** the rig's state at a time [h] since leaving, undefined where there is none */
  stateOf: (hours: number) => PassageState | undefined;
  /** the first cycle the kite flies, which the kite view shows faintly until it does */
  firstPattern?: KitePattern;
  timeline: Timeline;
}

/**
 * The ship and its rig close by and, for a kite, beside it or above it, whichever way the frame
 * is longer, the kite flying its pattern, at the cursor of `timeline`.
 */
export function ShipViews(props: ShipViewsProps) {
  const { design } = props;
  return (
    <div className="ship-views h-full w-full">
      <div className="ship-views-split flex h-full w-full flex-col-reverse">
        <div className="min-h-0 min-w-0 flex-1"><ShipCanvas {...props} view="ship" /></div>
        {design.rig === "kite" && (
          <div className="relative min-h-0 min-w-0 flex-1 border-ink">
            <ShipCanvas {...props} view="kite" />
            <p className="pointer-events-none absolute bottom-1.5 left-1.5 right-1.5 w-fit rounded bg-paper/80 px-1 text-[11px]">
              Kite {Math.round(design.tether_length!)} m out, each loop shown in {CYCLE_SECONDS} s
            </p>
          </div>
        )}
      </div>
    </div>
  );
}

/** The ship and rig of `design` framed as `view` asks, at the cursor of `timeline`. */
function ShipCanvas({ design, view, stateOf, firstPattern, timeline, recording = false, cameras }: ShipViewsProps & { view: ShipView }) {
  const host = useRef<HTMLDivElement>(null);
  const scene = useRef<ShipScene>(undefined);
  const state = useRef(stateOf);
  state.current = stateOf;
  const [moved, setMoved] = useState(false);
  useEffect(() => {
    scene.current = new ShipScene(host.current!, recording);
    scene.current.onMoved = () => setMoved(true);
    const observer = new ResizeObserver(() => scene.current?.resize());
    observer.observe(host.current!);
    return () => { observer.disconnect(); scene.current?.dispose(); scene.current = undefined; };
  }, []);
  useEffect(() => {
    scene.current?.showDesign(design, view);
    if (recording && cameras?.[view] && scene.current) scene.current.cameraView = cameras[view];
    setMoved(false);
  }, [design, view]);
  useEffect(() => { scene.current?.expectPattern(firstPattern); }, [design, view, firstPattern]);
  const stowed = useRef<HTMLParagraphElement>(null);
  const stowedWind = useRef<HTMLSpanElement>(null);
  useEffect(() => {
    let frame = 0;
    const loop = () => {
      const shown = state.current(timeline.hours);
      if (shown) scene.current?.update(shown, timeline.seconds);
      scene.current?.render();
      if (cameras && !recording) cameras[view] = scene.current?.cameraView;
      if (stowed.current && scene.current) {
        stowed.current.hidden = !scene.current.kiteStowed;
        if (shown) stowedWind.current!.textContent = `apparent wind ${shown.apparentWind.toFixed(0)} m/s`;
      }
      frame = requestAnimationFrame(loop);
    };
    frame = requestAnimationFrame(loop);
    return () => cancelAnimationFrame(frame);
  }, [timeline]);
  return (
    <div className="relative h-full w-full">
      <div ref={host} className="h-full w-full" />
      {moved && <ResetView onClick={() => { scene.current?.resetView(); setMoved(false); }} />}
      {view === "kite" && (
        <p ref={stowed} hidden className="pointer-events-none absolute left-1/2 top-1/4 -translate-x-1/2 whitespace-nowrap rounded bg-paper/85 px-1.5 text-center text-xs leading-snug">
          <span className="block text-sm font-semibold">Kite stowed</span>
          <span ref={stowedWind} />
        </p>
      )}
    </div>
  );
}

function ReadOut({ leg, design, timeline }: { leg: Leg; design: PassageDesign; timeline: Timeline }) {
  const [state, setState] = useState<PassageState>(() => stateAt(leg, timeline.hours));
  useEffect(() => {
    let timer = 0;
    const refresh = () => { timer = window.setTimeout(() => { setState(stateAt(leg, timeline.hours)); timer = 0; }, 120); };
    setState(stateAt(leg, timeline.hours));
    const stop = timeline.subscribe(() => { if (!timer) refresh(); });
    return () => { stop(); clearTimeout(timer); };
  }, [leg, timeline]);
  const wind = Math.hypot(state.windEast, state.windNorth);
  const rows: [string, string][] = [
    ["Position", `${state.lat.toFixed(1)}°, ${state.lon.toFixed(1)}°`],
    ["Speed", `${state.speed.toFixed(1)} kn`],
    ["Wind at 10 m", `${wind.toFixed(1)} m/s`],
    ["Rig thrust", `${state.thrust.toFixed(0)} kN`],
    ["Fuel power", `${state.power.toFixed(1)} MW`],
  ];
  if (design.rig === "wings") rows.push(["Sail chord", `${leg.columns.trim.chord?.[state.sample].toFixed(0)}° off the bow, lift ${state.lift?.toFixed(2)}`]);
  if (design.rig === "rotors") rows.push(["Spin ratio", `${Math.abs(state.spin ?? 0).toFixed(2)}`]);
  if (design.rig === "kite") rows.push(["Kite", state.flying ? (state.pattern ? (state.pattern.period === 0 ? "held still" : `flying, pattern ${state.pattern.period.toFixed(0)} s`) : "flying") : "stowed"]);
  return (
    <dl className="panel grid grid-cols-2 gap-x-4 gap-y-1 text-sm">
      {rows.map(([name, value]) => (
        <div key={name} className="contents">
          <dt>{name}</dt>
          <dd className="text-right font-mono">{value}</dd>
        </div>
      ))}
    </dl>
  );
}
