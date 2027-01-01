// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { useEffect, useRef, useState } from "react";
import { geoPath, type GeoPermissibleObjects, type GeoProjection } from "d3-geo";
import { feature } from "topojson-client";
import { figureStyle } from "../paper";
import { stateAt, type Leg, type Timeline } from "./passages";
import { useTimeline } from "./PassageView";
import { windowProjection, type WindowExtent } from "./routerView";
import { bandOutline, guessColour, placesOf, searchWords, type LegSearch, type MetWinds } from "./search";

const { colours, sizes, labels, router } = figureStyle;

/** Screen pixels of a printed point. */
const PX = 4 / 3;

type LandTopology = Parameters<typeof feature>[0] & { objects: { land: never } };

/** Distance [nmi] between the places passages_data.jl gives the met wind at, `near_wind.spacing`. */
const WIND_SPACING = 90;

/** Opacity of the sea the last search covered. */
const BAND_OPACITY = 0.3;

/** The land at 1:50 million, loaded once it is first drawn. */
let land: Promise<GeoPermissibleObjects> | undefined;
const loadLand = () =>
  (land ??= import("world-atlas/land-50m.json").then(({ default: topology }) =>
    feature(topology as unknown as LandTopology, (topology as unknown as LandTopology).objects.land) as unknown as GeoPermissibleObjects));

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
  leg: Leg;
  search: LegSearch;
  extent: WindowExtent;
  timeline: Timeline;
  /** told the width over the height of the map once it is laid out */
  onAspect: (aspect: number) => void;
}

/**
 * The router's search around the ship as it sails `leg`, as in panel (c) of the paper's figure of the router: over the next
 * `WINDOW_HOURS` of the passage, the first track found from the guess that won, those of the later searches, the sea the
 * search that found the passage covered, the passage and the 10 m wind it met.
 */
export function RouterWindow({ leg, search, extent, timeline, onAspect }: RouterWindowProps) {
  const box = useRef<HTMLDivElement>(null);
  const { width, height } = useSize(box);
  const hours = useTimeline(timeline, () => timeline.hours);
  const [landShape, setLandShape] = useState<GeoPermissibleObjects>();
  useEffect(() => { loadLand().then(setLandShape); }, []);
  useEffect(() => { if (width && height) onAspect(width / height); }, [width, height, onAspect]);

  const scale = Math.min(width / (2 * extent.halfWidth), height / (2 * extent.halfHeight));
  const ready = width > 0 && height > 0 && Number.isFinite(scale);
  const projection = ready ? windowProjection(leg, hours, scale, width, height).clipExtent([[0, 0], [width, height]]) : undefined;

  return (
    <figure className="flex h-full flex-col gap-1">
      <div ref={box} className="relative min-h-0 flex-1">
        {projection && (
          <WindowMap leg={leg} search={search} projection={projection} scale={scale} width={width} height={height} hours={hours} landShape={landShape} />
        )}
      </div>
      <figcaption className="grid gap-1 text-[11px] leading-tight">
        <WindowLegend guess={search.won} winds={Boolean(leg.met_wind)} />
        <p>{searchWords(search)}</p>
      </figcaption>
    </figure>
  );
}

interface WindowMapProps {
  leg: Leg;
  search: LegSearch;
  projection: GeoProjection;
  scale: number;
  width: number;
  height: number;
  hours: number;
  landShape?: GeoPermissibleObjects;
}

/** The path [px] through `places`, longitude and latitude [deg], under `projection`. */
const pathThrough = (projection: GeoProjection, places: [number, number][]) =>
  places.map((place) => projection(place)).filter((point) => point !== null).map(([x, y], k) => `${k ? "L" : "M"}${x},${y}`).join("");

/** The map of the router's window: land, the sea searched, the tracks found, the passage, the wind and the ship. */
function WindowMap({ leg, search, projection, scale, width, height, hours, landShape }: WindowMapProps) {
  const inside = ([x, y]: [number, number]) => x >= 0 && x <= width && y >= 0 && y <= height;
  const first = search.first.find((track) => track.guess === search.won);
  const colour = guessColour(search.won);
  const state = stateAt(leg, hours);
  const ship = projection([state.lon, state.lat]);

  return (
    <svg width={width} height={height} className="absolute inset-0 border-2" style={{ borderColor: colours.accent }}
      role="img" aria-label="The router's search over the next day of the passage: the first track, those of the later searches, the sea the last covered, the passage and the wind it met">
      <rect width={width} height={height} fill="#ffffff" />
      <path d={`${pathThrough(projection, bandOutline(search.band))}Z`} fill={colours.accent} fillOpacity={BAND_OPACITY} />
      {landShape && <path d={geoPath(projection)(landShape) ?? ""} fill="var(--brand-paper-deep)" stroke="var(--brand-ink)" strokeOpacity={0.4} strokeWidth={sizes.rule * PX} />}
      {leg.met_wind && <WindArrows wind={leg.met_wind} projection={projection} length={(WIND_SPACING * scale) / router.arrow_wind} inside={inside} />}
      <g fill="none" stroke={colour} strokeLinejoin="round">
        {search.later.map((track, k) => <path key={k} d={pathThrough(projection, placesOf(track))} strokeWidth={sizes.dimension * PX} />)}
        {first && <path d={pathThrough(projection, placesOf(first))} strokeWidth={2 * sizes.line * PX} />}
      </g>
      <Track leg={leg} projection={projection} />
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

/** Arrows of the `wind` the passage met, each `length` px per m/s, those whose tip stays on the map. */
function WindArrows({ wind, projection, length, inside }: {
  wind: MetWinds;
  projection: GeoProjection;
  length: number;
  inside: (point: [number, number]) => boolean;
}) {
  const head = sizes.arrow_length * PX;
  const half = (sizes.arrow_width * PX) / 2;
  const arrows = placesOf(wind).flatMap((place, k) => {
    const from = projection(place);
    const [east, north] = [wind.east[k] / 10, wind.north[k] / 10];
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

/** What the map draws, each with its mark, the tracks in the colour of `guess`. */
function WindowLegend({ guess, winds }: { guess: number; winds: boolean }) {
  const colour = guessColour(guess);
  const entries: [string, React.ReactNode, boolean][] = [
    [labels.first_track, <Swatch kind="wide" colour={colour} />, true],
    ["tracks of the later searches", <Swatch kind="thin" colour={colour} />, true],
    ["sea the last search covered", <span className="mr-1 inline-block h-2.5 w-4 align-middle" style={{ background: colours.accent, opacity: BAND_OPACITY }} />, true],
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
