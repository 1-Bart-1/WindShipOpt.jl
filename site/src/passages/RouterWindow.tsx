// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { useEffect, useMemo, useRef, useState } from "react";
import { geoPath, type GeoPermissibleObjects, type GeoProjection } from "d3-geo";
import { feature } from "topojson-client";
import { edgesFrom, formatCount, position, routesThrough, type Edge, type Grid, type GridData } from "../grid/grid";
import { firstPath, planColour, planNodes, PLANS, windsAt, type LegPlans, type PlanNodes } from "../grid/plans";
import { useJson } from "../load";
import { figureStyle } from "../paper";
import { stateAt, type Leg, type Timeline } from "./passages";
import { useTimeline } from "./PassageView";
import { windowProjection, type WindowExtent } from "./routerView";

const { colours, sizes, labels, router } = figureStyle;

/** Screen pixels of a printed point. */
const PX = 4 / 3;

type LandTopology = Parameters<typeof feature>[0] & { objects: { land: never } };

/** The colour of a picked node and the passages through it. */
const PICKED = colours.accent;

/** Radius [px] of a node of each plan, the largest first. */
const NODE_RADIUS = { ocean_plan: 3, wide_band: 2.2, narrow_band: 1.5 };

/** Stages and rows of the first plan between two wind arrows. */
const WIND_EVERY = 2;

/** The land at 1:50 million, loaded once it is first drawn. */
let land: Promise<GeoPermissibleObjects> | undefined;
const loadLand = () =>
  (land ??= import("world-atlas/land-50m.json").then(({ default: topology }) =>
    feature(topology as unknown as LandTopology, (topology as unknown as LandTopology).objects.land) as unknown as GeoPermissibleObjects));

/** grids.json: undefined while it loads, null where the run exported none. */
export const useGridData = () => useJson<GridData>("grids.json");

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

interface RouterWindowProps {
  /** the grid of the first plan */
  grid: Grid;
  leg: Leg;
  plans: LegPlans;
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
 * The router's plans around the ship as it sails `leg`, as in panel (b) of the paper's figure of the router: over the next
 * `WINDOW_HOURS` of the passage, the nodes of each plan, the first plan's path and the edges it could take, the passage and
 * the 10 m wind it met; while paused, a picked node of the first plan shows every passage that plan could take through it.
 */
export function RouterWindow({ grid, leg, plans, extent, timeline, playing, onAspect, ends }: RouterWindowProps) {
  const box = useRef<HTMLDivElement>(null);
  const { width, height } = useSize(box);
  const hours = useTimeline(timeline, () => timeline.hours);
  const [landShape, setLandShape] = useState<GeoPermissibleObjects>();
  const [picked, setPicked] = useState<number>();
  useEffect(() => { loadLand().then(setLandShape); }, []);
  useEffect(() => { if (width && height) onAspect(width / height); }, [width, height, onAspect]);
  useEffect(() => { if (playing) setPicked(undefined); }, [playing]);
  useEffect(() => setPicked(undefined), [leg]);

  const nodes = useMemo(() => planNodes(grid, plans), [grid, plans]);
  const path = useMemo(() => firstPath(grid, plans), [grid, plans]);
  const through = useMemo(() => (picked === undefined ? undefined : routesThrough(grid, picked)), [grid, picked]);

  const scale = Math.min(width / (2 * extent.halfWidth), height / (2 * extent.halfHeight));
  const ready = width > 0 && height > 0 && Number.isFinite(scale);
  const projection = ready ? windowProjection(leg, hours, scale, width, height).clipExtent([[0, 0], [width, height]]) : undefined;

  return (
    <figure className="flex h-full flex-col gap-1">
      <div ref={box} className="relative min-h-0 flex-1">
        {projection && (
          <WindowMap grid={grid} leg={leg} nodes={nodes} projection={projection} scale={scale} width={width} height={height}
            path={path} hours={hours} landShape={landShape} picked={picked} through={through?.edges}
            onPick={playing ? undefined : setPicked} />
        )}
      </div>
      <figcaption className="grid gap-1 text-[11px] leading-tight">
        <WindowLegend winds={Boolean(leg.wind)} />
        <PickedNode grid={grid} node={picked} count={through?.count} playing={playing} ends={ends} />
      </figcaption>
    </figure>
  );
}

interface WindowMapProps {
  grid: Grid;
  leg: Leg;
  nodes: PlanNodes[];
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

/** The map of the router's window: land, the nodes of each plan, the first plan's path and edges, the passage, the wind and the ship. */
function WindowMap({ grid, leg, nodes, projection, scale, width, height, path, hours, landShape, picked, through, onPick }: WindowMapProps) {
  const place = (node: number) => projection(position(grid, node));
  const inside = ([x, y]: [number, number], room = 0) => x >= -room && x <= width + room && y >= -room && y <= height + room;
  const dots = nodes.map(({ name, places }) => ({ name, points: places.map((each) => projection(each)).filter((point) => point && inside(point)) as [number, number][] }));
  const shown = [...grid.kind].flatMap((kind, node) => {
    const point = kind === "w" ? place(node) : null;
    return point && inside(point) ? [{ node, x: point[0], y: point[1] }] : [];
  });
  const visible = new Set(shown.map((entry) => entry.node));
  const segment = (edge: Edge) => {
    const [from, to] = [place(edge.from), place(edge.to)];
    return from && to ? `M${from[0]},${from[1]}L${to[0]},${to[1]}` : "";
  };
  const drawn = (edges: Edge[]) => edges.filter((edge) => visible.has(edge.from) || visible.has(edge.to)).map(segment).join("");
  const steps = path.slice(1).map((to, stage) => ({ from: path[stage], to }));
  const state = stateAt(leg, hours);
  const ship = projection([state.lon, state.lat]);

  const pick = (event: React.PointerEvent<SVGSVGElement>) => {
    if (!onPick) return;
    const frame = event.currentTarget.getBoundingClientRect();
    const [x, y] = [event.clientX - frame.left, event.clientY - frame.top];
    const nearest = shown.reduce((best, entry) => (Math.hypot(entry.x - x, entry.y - y) < Math.hypot(best.x - x, best.y - y) ? entry : best), shown[0]);
    if (nearest && Math.hypot(nearest.x - x, nearest.y - y) < 16) onPick(nearest.node);
  };

  return (
    <svg width={width} height={height} className={`absolute inset-0 border-2 ${onPick ? "cursor-pointer" : ""}`} style={{ borderColor: colours.accent }}
      onPointerDown={pick} role="img" aria-label="The router's plans over the next day of the passage: the nodes of each, the path of the first and the edges it could take, the passage and the wind it met">
      <rect width={width} height={height} fill="#ffffff" />
      {landShape && <path d={geoPath(projection)(landShape) ?? ""} fill="var(--brand-paper-deep)" stroke="var(--brand-ink)" strokeOpacity={0.4} strokeWidth={sizes.rule * PX} />}
      <path d={drawn(path.flatMap((node) => edgesFrom(grid, node)))} stroke={colours.guide} strokeWidth={sizes.dimension * PX} fill="none" />
      <path d={drawn(through ?? [])} stroke={PICKED} strokeOpacity={0.6} strokeWidth={sizes.dimension * PX} fill="none" />
      {dots.map(({ name, points }) => points.map(([x, y], k) => <circle key={`${name}${k}`} cx={x} cy={y} r={NODE_RADIUS[name]} fill={planColour(name)} />))}
      <path d={drawn(steps)} stroke={colours.ocean_plan} strokeWidth={sizes.line * PX} fill="none" />
      <Track leg={leg} projection={projection} />
      {leg.wind && <WindArrows grid={grid} leg={leg} place={place} length={(WIND_EVERY * grid.lateral_spacing * scale) / router.arrow_wind} inside={inside} />}
      {picked !== undefined && visible.has(picked) && (
        <circle cx={place(picked)![0]} cy={place(picked)![1]} r={NODE_RADIUS.ocean_plan + 3} fill="none" stroke={PICKED} strokeWidth={2 * sizes.line * PX} />
      )}
      {ship && <circle cx={ship[0]} cy={ship[1]} r={4} fill="var(--brand-ink)" stroke="#ffffff" strokeWidth={1.5} />}
    </svg>
  );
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

/** Arrows of the wind the passage met at every `WIND_EVERY`-th node of the first plan, each `length` px per m/s, those whose tip stays on the map. */
function WindArrows({ grid, leg, place, length, inside }: {
  grid: Grid;
  leg: Leg;
  place: (node: number) => [number, number] | null;
  length: number;
  inside: (point: [number, number]) => boolean;
}) {
  const head = sizes.arrow_length * PX;
  const half = (sizes.arrow_width * PX) / 2;
  const arrows = windsAt(grid, leg.wind!, WIND_EVERY).flatMap(({ node, east, north }) => {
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
function Swatch({ kind, colour }: { kind: "line" | "wide" | "thin" | "arrow"; colour: string }) {
  return (
    <svg width={18} height={10} className="mr-1 inline-block align-middle" aria-hidden>
      {kind === "line" && <line x1={1} x2={17} y1={5} y2={5} stroke={colour} strokeWidth={sizes.line * PX} />}
      {kind === "thin" && <line x1={1} x2={17} y1={5} y2={5} stroke={colour} strokeWidth={sizes.dimension * PX} />}
      {kind === "wide" && <line x1={1} x2={17} y1={5} y2={5} stroke={colour} strokeWidth={2 * sizes.line * PX} />}
      {kind === "arrow" && <path d="M1,5L12,5M17,5L12,2.5L12,7.5Z" stroke={colour} fill={colour} strokeWidth={sizes.rule * PX} />}
    </svg>
  );
}

/** What the map draws, each with its mark. */
function WindowLegend({ winds }: { winds: boolean }) {
  const entries: [string, React.ReactNode, boolean][] = [
    ...PLANS.map((name): [string, React.ReactNode, boolean] => [labels[name], (
      <svg width={12} height={10} className="mr-1 inline-block align-middle" aria-hidden><circle cx={6} cy={5} r={NODE_RADIUS[name]} fill={planColour(name)} /></svg>
    ), true]),
    [labels.first_path, <Swatch kind="line" colour={colours.ocean_plan} />, true],
    [labels.edges, <Swatch kind="thin" colour={colours.guide} />, true],
    [labels.passage, <Swatch kind="line" colour="#000000" />, true],
    [labels.flying, <Swatch kind="wide" colour={colours.kite} />, true],
    [labels.met_wind, <Swatch kind="arrow" colour={colours.wind} />, winds],
  ];
  return (
    <p className="flex flex-wrap gap-x-3 gap-y-0.5">
      {entries.filter(([, , shown]) => shown).map(([label, swatch]) => <span key={label} className="whitespace-nowrap">{swatch}{label}</span>)}
    </p>
  );
}

/** How many passages the first plan could take through the picked `node`, or how to pick one. */
function PickedNode({ grid, node, count, playing, ends }: { grid: Grid; node?: number; count?: number; playing: boolean; ends: [string, string] }) {
  if (node === undefined)
    return <p className="screen-only text-ink-light">{playing ? "Pause to pick a node." : "Click a node of the first plan to see every passage it could take through it."}</p>;
  const [lon, lat] = position(grid, node);
  const where = `${Math.abs(lat).toFixed(2)}° ${lat < 0 ? "S" : "N"}, ${Math.abs(lon).toFixed(2)}° ${lon < 0 ? "W" : "E"}`;
  return (
    <p>
      <span className="font-semibold">Node at {where}</span>: <PowerOfTen text={formatCount(count ?? 0)} /> passages from {ends[0]} to {ends[1]} the first plan could take through it, drawn in orange.
    </p>
  );
}

/** `text` with a power of ten written `10^n` set as a superscript. */
function PowerOfTen({ text }: { text: string }) {
  const [mantissa, exponent] = text.split("^");
  return exponent === undefined ? <>{text}</> : <>{mantissa}<sup>{exponent}</sup></>;
}
