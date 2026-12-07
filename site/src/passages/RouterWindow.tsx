// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { useEffect, useMemo, useRef, useState } from "react";
import { geoPath, type GeoPermissibleObjects, type GeoProjection } from "d3-geo";
import { feature } from "topojson-client";
import { formatCount, kindOf, optionsFrom, position, routesThrough, trackNodes, type Edge, type Grid, type GridData } from "../grid/grid";
import { EXCESS_CEILING, excessColour, windsAt, type NodeSearch } from "../grid/search";
import { loadJson } from "../load";
import { figureStyle } from "../paper";
import { stateAt, type Leg, type Timeline } from "./passages";
import { windowProjection, type WindowExtent } from "./routerView";

const { colours, sizes, labels } = figureStyle;

/** Screen pixels of a printed point. */
const PX = 4 / 3;

/** Wind [m/s] an arrow draws as long as the spacing of the arrows, as in the paper's figure. */
const ARROW_WIND = 15;

/** Colour-bar ticks [%], as in the paper's figure. */
const EXCESS_TICKS = [0, 1, 3, 6, 10, 15, 20, 30, 50];

type LandTopology = Parameters<typeof feature>[0] & { objects: { land: never } };

/** The land at 1:50 million, loaded once it is first drawn. */
let land: Promise<GeoPermissibleObjects> | undefined;
const loadLand = () =>
  (land ??= import("world-atlas/land-50m.json").then(({ default: topology }) =>
    feature(topology as unknown as LandTopology, (topology as unknown as LandTopology).objects.land) as unknown as GeoPermissibleObjects));

/** grids.json once loaded; undefined before and where the run exported none. */
export function useGridData() {
  const [data, setData] = useState<GridData>();
  useEffect(() => {
    loadJson<GridData>("grids.json").then(setData).catch(() => undefined);
  }, []);
  return data;
}

/** The size [px] of the element `box` refers to, kept up to date. */
function useSize(box: React.RefObject<HTMLElement | null>) {
  const [size, setSize] = useState({ width: 0, height: 0 });
  useEffect(() => {
    const observer = new ResizeObserver(([entry]) => setSize({ width: entry.contentRect.width, height: entry.contentRect.height }));
    observer.observe(box.current!);
    return () => observer.disconnect();
  }, [box]);
  return size;
}

/** The hours `timeline` stands at, kept up to date. */
function useHours(timeline: Timeline) {
  const [hours, setHours] = useState(timeline.hours);
  useEffect(() => {
    const follow = () => setHours(timeline.hours);
    follow();
    const stop = timeline.subscribe(follow);
    return () => { stop(); };
  }, [timeline]);
  return hours;
}

interface RouterWindowProps {
  grid: Grid;
  leg: Leg;
  /** what the router's search held at each node, where the run recorded it */
  search?: NodeSearch;
  extent: WindowExtent;
  timeline: Timeline;
  /** whether the replay runs; a node can be picked only while it does not */
  playing: boolean;
  /** told the width over the height of the map once it is laid out */
  onAspect: (aspect: number) => void;
  /** the route's ends in the order sailed, for the words on a picked node */
  ends: [string, string];
}

/**
 * The router's corridor around the ship as it sails `leg`, as in panel (b) of the paper's figure of the router: over the next
 * `WINDOW_HOURS` of the passage, every water node coloured by what the search found there, the edges allowed from each node of
 * the passage, the passage and the 10 m wind it met; while paused, a picked node shows every passage allowed through it.
 */
export function RouterWindow({ grid, leg, search, extent, timeline, playing, onAspect, ends }: RouterWindowProps) {
  const box = useRef<HTMLDivElement>(null);
  const { width, height } = useSize(box);
  const hours = useHours(timeline);
  const [landShape, setLandShape] = useState<GeoPermissibleObjects>();
  const [picked, setPicked] = useState<number>();
  useEffect(() => { loadLand().then(setLandShape); }, []);
  useEffect(() => { if (width && height) onAspect(width / height); }, [width, height, onAspect]);
  useEffect(() => { if (playing) setPicked(undefined); }, [playing]);
  useEffect(() => setPicked(undefined), [leg]);

  const points = useMemo(() => leg.columns.lat.map((lat, k) => [leg.columns.lon[k] / 100, lat / 100] as [number, number]), [leg]);
  const path = useMemo(() => trackNodes(grid, points), [grid, points]);
  const through = useMemo(() => (picked === undefined ? undefined : routesThrough(grid, picked)), [grid, picked]);

  const scale = Math.min(width / (2 * extent.halfWidth), height / (2 * extent.halfHeight));
  const ready = width > 0 && height > 0 && Number.isFinite(scale);
  const projection = ready ? windowProjection(leg, hours, scale, width, height).clipExtent([[0, 0], [width, height]]) : undefined;

  return (
    <figure className="flex h-full flex-col gap-1">
      <div ref={box} className="relative min-h-0 flex-1">
        {projection && (
          <WindowMap grid={grid} leg={leg} search={search} projection={projection} scale={scale} width={width} height={height}
            path={path} hours={hours} landShape={landShape} picked={picked} through={through?.edges}
            onPick={playing ? undefined : setPicked} />
        )}
      </div>
      <figcaption className="grid gap-1 text-[11px] leading-tight">
        <WindowLegend search={search} winds={Boolean(leg.wind)} />
        {search && <ExcessBar search={search} />}
        <PickedNode grid={grid} search={search} node={picked} count={through?.count} playing={playing} ends={ends} />
      </figcaption>
    </figure>
  );
}

interface WindowMapProps {
  grid: Grid;
  leg: Leg;
  search?: NodeSearch;
  projection: GeoProjection;
  scale: number;
  width: number;
  height: number;
  path: number[];
  hours: number;
  landShape?: GeoPermissibleObjects;
  picked?: number;
  through?: Edge[];
  onPick?: (node: number) => void;
}

/** The map of the router's window: land, nodes, the edges from the passage's nodes, the passage, the wind and the ship. */
function WindowMap({ grid, leg, search, projection, scale, width, height, path, hours, landShape, picked, through, onPick }: WindowMapProps) {
  const place = (node: number) => projection(position(grid, node));
  const inside = ([x, y]: [number, number], room = 0) => x >= -room && x <= width + room && y >= -room && y <= height + room;
  const stages = stagesInView(grid, path, projection, width, height);
  const nodes: { node: number; x: number; y: number }[] = [];
  for (let stage = stages[0]; stage <= stages[1]; stage++)
    for (let node = stage * grid.laterals; node < (stage + 1) * grid.laterals; node++) {
      if (kindOf(grid, node) !== "w") continue;
      const point = place(node);
      if (point && inside(point)) nodes.push({ node, x: point[0], y: point[1] });
    }
  const shown = new Set(nodes.map((entry) => entry.node));
  const segment = (edge: Edge) => {
    const [from, to] = [place(edge.from), place(edge.to)];
    return from && to ? `M${from[0]},${from[1]}L${to[0]},${to[1]}` : "";
  };
  const fans = path.filter((node) => shown.has(node)).flatMap((node) => optionsFrom(grid, node, leg.direction));
  const picks = (through ?? []).filter((edge) => shown.has(edge.from) || shown.has(edge.to));
  const dot = Math.min(0.4 * grid.lateral_spacing * scale, 4);
  const state = stateAt(leg, hours);
  const ship = projection([state.lon, state.lat]);

  const pick = (event: React.PointerEvent<SVGSVGElement>) => {
    if (!onPick) return;
    const frame = event.currentTarget.getBoundingClientRect();
    const [x, y] = [event.clientX - frame.left, event.clientY - frame.top];
    const nearest = nodes.reduce((best, entry) => (Math.hypot(entry.x - x, entry.y - y) < Math.hypot(best.x - x, best.y - y) ? entry : best), nodes[0]);
    if (nearest && Math.hypot(nearest.x - x, nearest.y - y) < 16) onPick(nearest.node);
  };

  return (
    <svg width={width} height={height} className={`absolute inset-0 border-2 ${onPick ? "cursor-pointer" : ""}`} style={{ borderColor: colours.accent }}
      onPointerDown={pick} role="img" aria-label="The router's corridor over the next day of the passage: its nodes coloured by what the search found, the edges allowed from the passage's nodes, the passage and the wind it met">
      <rect width={width} height={height} fill="#ffffff" />
      {landShape && <path d={geoPath(projection)(landShape) ?? ""} fill="var(--brand-paper-deep)" stroke="var(--brand-ink)" strokeOpacity={0.4} strokeWidth={sizes.rule * PX} />}
      <path d={fans.map(segment).join("")} stroke={colours.guide} strokeWidth={sizes.dimension * PX} fill="none" />
      <path d={picks.map(segment).join("")} stroke={colours.purple} strokeOpacity={0.6} strokeWidth={sizes.dimension * PX} fill="none" />
      {nodes.map(({ node, x, y }) => <NodeMark key={node} level={search?.level[node]} excess={search?.excess[node]} search={search} x={x} y={y} dot={dot} />)}
      <Track leg={leg} projection={projection} />
      {leg.wind && <WindArrows grid={grid} leg={leg} stages={stages} place={place} length={(leg.wind.rows * grid.lateral_spacing * scale) / ARROW_WIND} inside={inside} />}
      {picked !== undefined && shown.has(picked) && (
        <circle cx={place(picked)![0]} cy={place(picked)![1]} r={dot + 3} fill="none" stroke={colours.purple} strokeWidth={2 * sizes.line * PX} />
      )}
      {ship && <circle cx={ship[0]} cy={ship[1]} r={4} fill="var(--brand-ink)" stroke="#ffffff" strokeWidth={1.5} />}
    </svg>
  );
}

/** The first and last stage of `grid` with a node within the map, from the stages of the passage's nodes. */
function stagesInView(grid: Grid, path: number[], projection: GeoProjection, width: number, height: number): [number, number] {
  const near = path.filter((node) => {
    const point = projection(position(grid, node));
    return point && point[0] > -width && point[0] < 2 * width && point[1] > -height && point[1] < 2 * height;
  }).map((node) => Math.floor(node / grid.laterals));
  return near.length ? [Math.max(Math.min(...near) - 2, 0), Math.min(Math.max(...near) + 2, grid.stages - 1)] : [0, -1];
}

/** A node, as the paper's figure draws it: coloured by its excess where kept, dark where kept with no estimate, open where pruned, small where not reached. */
function NodeMark({ level, excess, search, x, y, dot }: { level?: string; excess?: number; search?: NodeSearch; x: number; y: number; dot: number }) {
  if (!search || level === "unreached") return <circle cx={x} cy={y} r={search ? dot / 2 : dot} fill={colours.unreached} />;
  if (level === "pruned") return <circle cx={x} cy={y} r={dot} fill="none" stroke={colours.pruned} strokeWidth={Math.max(sizes.node_outline * PX, 0.75)} />;
  const fill = level === "unestimated" ? colours.unestimated : excessColour(excess!, search.bottom, search.top);
  return <circle cx={x} cy={y} r={dot} fill={fill} />;
}

/** The passage, twice as wide in the kite's colour where the kite flies. */
function Track({ leg, projection }: { leg: Leg; projection: GeoProjection }) {
  const points = leg.columns.lat.map((lat, k) => projection([leg.columns.lon[k] / 100, lat / 100]));
  const line = (from: number, to: number) => points.slice(from, to + 1).filter(Boolean).map((point, k) => `${k ? "L" : "M"}${point![0]},${point![1]}`).join("");
  const flights = leg.columns.flying.flatMap((flying, k) => (flying > 0 && k + 1 < points.length ? [line(k, k + 1)] : []));
  return (
    <g fill="none" strokeLinejoin="round">
      <path d={line(0, points.length - 1)} stroke="#000000" strokeWidth={sizes.line * PX} />
      <path d={flights.join("")} stroke={colours.kite} strokeWidth={2 * sizes.line * PX} />
    </g>
  );
}

/** Arrows of the wind the passage met at the nodes of `stages`, each `length` px per m/s, those whose tip stays on the map. */
function WindArrows({ grid, leg, stages, place, length, inside }: {
  grid: Grid;
  leg: Leg;
  stages: [number, number];
  place: (node: number) => [number, number] | null;
  length: number;
  inside: (point: [number, number]) => boolean;
}) {
  const head = sizes.arrow_length * PX;
  const half = (sizes.arrow_width * PX) / 2;
  const arrows = windsAt(grid, leg.wind!, stages[0], stages[1]).flatMap(({ node, east, north }) => {
    const from = place(node);
    const speed = Math.hypot(east, north);
    if (!from || speed === 0) return [];
    const [dx, dy] = [east / speed, -north / speed];
    const tip: [number, number] = [from[0] + dx * speed * length, from[1] + dy * speed * length];
    if (!inside(from) || !inside(tip)) return [];
    const base = [tip[0] - dx * head, tip[1] - dy * head];
    return [`M${from[0]},${from[1]}L${base[0]},${base[1]}`, `M${tip[0]},${tip[1]}L${base[0] - dy * half},${base[1] + dx * half}L${base[0] + dy * half},${base[1] - dx * half}Z`];
  });
  return <path d={arrows.join("")} stroke={colours.wind} fill={colours.wind} strokeWidth={sizes.rule * PX} />;
}

/** A legend swatch of `kind`. */
function Swatch({ kind, colour }: { kind: "line" | "wide" | "dot" | "ring" | "small" | "arrow"; colour: string }) {
  return (
    <svg width={18} height={10} className="mr-1 inline-block align-middle" aria-hidden>
      {kind === "line" && <line x1={1} x2={17} y1={5} y2={5} stroke={colour} strokeWidth={sizes.line * PX} />}
      {kind === "wide" && <line x1={1} x2={17} y1={5} y2={5} stroke={colour} strokeWidth={2 * sizes.line * PX} />}
      {kind === "dot" && <circle cx={9} cy={5} r={3.5} fill={colour} />}
      {kind === "ring" && <circle cx={9} cy={5} r={3.5} fill="none" stroke={colour} />}
      {kind === "small" && <circle cx={9} cy={5} r={1.75} fill={colour} />}
      {kind === "arrow" && <path d="M1,5L12,5M17,5L12,2.5L12,7.5Z" stroke={colour} fill={colour} strokeWidth={sizes.rule * PX} />}
    </svg>
  );
}

/** What the map draws, each with its mark, of the kinds of node only those `search` holds. */
function WindowLegend({ search, winds }: { search?: NodeSearch; winds: boolean }) {
  const has = (level: string) => search?.level.includes(level as never) ?? false;
  const entries: [string, React.ReactNode, boolean][] = [
    [labels.passage, <Swatch kind="line" colour="#000000" />, true],
    [labels.flying, <Swatch kind="wide" colour={colours.kite} />, true],
    [labels.edges, <Swatch kind="line" colour={colours.guide} />, true],
    [labels.met_wind, <Swatch kind="arrow" colour={colours.wind} />, winds],
    [labels.unestimated, <Swatch kind="dot" colour={colours.unestimated} />, has("unestimated")],
    [labels.pruned, <Swatch kind="ring" colour={colours.pruned} />, has("pruned")],
    [labels.unreached, <Swatch kind="small" colour={colours.unreached} />, has("unreached")],
  ];
  return (
    <p className="flex flex-wrap gap-x-3 gap-y-0.5">
      {entries.filter(([, , shown]) => shown).map(([label, swatch]) => <span key={label} className="whitespace-nowrap">{swatch}{label}</span>)}
    </p>
  );
}

/** The colour bar of the excess, as in the paper's figure: the theme's map on a square-root scale with round ticks. */
function ExcessBar({ search }: { search: NodeSearch }) {
  const share = (value: number) => Math.sqrt((value - search.bottom) / (search.top - search.bottom));
  const ticks = EXCESS_TICKS.filter((tick) => tick >= search.bottom && tick <= search.top);
  return (
    <div className="grid grid-cols-[auto_minmax(0,1fr)] items-center gap-x-2">
      <span>{labels.excess}</span>
      <div className="relative mb-3 h-2.5" style={{ background: `linear-gradient(to right, ${figureStyle.colour_maps.excess.join(", ")})` }}>
        {ticks.map((tick) => (
          <span key={tick} className="absolute top-full -translate-x-1/2 font-mono text-[10px]" style={{ left: `${100 * share(tick)}%` }}>{tick}</span>
        ))}
      </div>
    </div>
  );
}

/** What the search found at the picked `node`, and how many passages the grid allows through it, or how to pick one. */
function PickedNode({ grid, search, node, count, playing, ends }: { grid: Grid; search?: NodeSearch; node?: number; count?: number; playing: boolean; ends: [string, string] }) {
  if (node === undefined)
    return <p className="screen-only text-ink-light">{playing ? "Pause to pick a node." : "Click a node to see every passage the router allowed through it."}</p>;
  const [lon, lat] = position(grid, node);
  const where = `${Math.abs(lat).toFixed(2)}° ${lat < 0 ? "S" : "N"}, ${Math.abs(lon).toFixed(2)}° ${lon < 0 ? "W" : "E"}`;
  const excess = search?.excess[node] ?? NaN;
  const found = !search ? "" : {
    unreached: "the search never reached it",
    pruned: "the search reached it but pruned it, every passage through it estimated above its limit",
    unestimated: "the search kept it but has no estimate of the cost onward",
    kept: `the router estimated the best passage through it to cost ${excess >= EXCESS_CEILING ? "at least " : ""}${excess.toFixed(1)} % more than the one it found`,
  }[search.level[node]];
  return (
    <p>
      <span className="font-semibold">Node at {where}</span>{found && `: ${found}`}. <PowerOfTen text={formatCount(count ?? 0)} /> passages from {ends[0]} to {ends[1]} through it, drawn in purple.
    </p>
  );
}

/** `text` with a power of ten written `10^n` set as a superscript. */
function PowerOfTen({ text }: { text: string }) {
  const [mantissa, exponent] = text.split("^");
  return exponent === undefined ? <>{text}</> : <>{mantissa}<sup>{exponent}</sup></>;
}
