// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { useMemo, useRef, useState, type PointerEvent } from "react";
import { drives, shownRigs, type ExplorerData } from "../explorer";
import { formatted } from "../format";
import { areaText, RIG_LABELS, rigColour, rigNoun, Timeline, type PassageDesign, type PassageIndex, type PassageState } from "../passages/passages";
import { ShipViews, useClock, useRoutePassages } from "../passages/PassageView";
import { ANGLES, angleBin, DECK_WIND, drawnShare, rigPolars, strongestForce, type RigPolar } from "./rigs";
import { Missing, Section, useInView, usePhone } from "./Section";
import { ShipFromAbove } from "./ShipDrawing";

/** The question's model: the rigs it compares, drawn in 3D at a moment of their routed passages, and how hard each pulls the ship against the wind angle. */
export function Rigs({ data, index }: { data?: ExplorerData; index?: PassageIndex | null }) {
  return (
    <Section id="model" scrolls late step="The model" title="Every rig sized, every ship routed, one cost per tonne-km"
      caption="Each rig pulls hardest with the wind from its own angle, so the route decides as much as the rig. Turn the wind.">
      <ModelLine data={data} />
      {index ? <Polars index={index} /> : <Missing>{index === null ? "This run exported no routed passages to draw the rigs from." : "Loading the rigs…"}</Missing>}
    </Section>
  );
}

/** What the model sails, from the run's own counts. */
function ModelLine({ data }: { data?: ExplorerData }) {
  if (!data) return null;
  const rigs = shownRigs(data).map((rig) => rigNoun(rig as PassageDesign["rig"]));
  const steps = [
    `${data.classes.length} new cargo ships`, `${data.routes.length} routes`, `${data.departures} departures`,
    `${drives.length} fuels`, rigs.join(", "), "each rig sized", "each ship routed", "cost per tonne-km",
  ];
  return (
    <ol className="flex flex-wrap items-center gap-x-2 gap-y-1 font-mono text-xs md:text-sm" aria-label="What the model does">
      {steps.map((step, k) => (
        <li key={step} className="flex items-center gap-2">
          {k > 0 && <span aria-hidden className="text-orange">{k >= 5 ? "→" : "·"}</span>}
          <span className={k === steps.length - 1 ? "rounded-full bg-ink px-2 py-0.5 text-paper" : ""}>{step}</span>
        </li>
      ))}
    </ol>
  );
}

function Polars({ index }: { index: PassageIndex }) {
  const route = index.routes[0];
  const passages = useRoutePassages(route.name, index.pattern_samples);
  const polars = useMemo(() => (passages ? rigPolars(passages, index.designs) : null), [passages, index]);
  if (polars === null) return <Missing>Loading the rigs…</Missing>;
  if (!polars) return <Missing>This run's passages predate the rigs' net force and the wind on deck the rigs are drawn from.</Missing>;
  return <PolarView polars={polars} route={route.label} weather={index.weather} />;
}

function PolarView({ polars, route, weather }: { polars: RigPolar[]; route: string; weather: string }) {
  const [angle, setAngle] = useState(120);
  const [chosen, setChosen] = useState(0);
  const phone = usePhone();
  const box = useRef<HTMLDivElement>(null);
  const running = useInView(box);
  const bin = angleBin(angle);
  const shown = phone ? polars.filter((_, k) => k === chosen) : polars;
  return (
    <div ref={box} className="mt-4 grid min-h-0 flex-1 gap-6 md:grid-cols-[minmax(260px,2fr)_5fr]">
      <div className="flex flex-col gap-4">
        <Dial polars={polars} angle={angle} onChange={setAngle} />
        <Forces polars={polars} bin={bin} />
        <p className="text-xs text-ink-light">
          Model output: the median forward force each rig gives the ship at the size drawn, the size cheapest for this ship in the paper's size sweep and the same on every route, over every point of the routed
          passages to {route} with {DECK_WIND.centre - DECK_WIND.band} to {DECK_WIND.centre + DECK_WIND.band} m/s of wind
          on deck from that angle ({weather}), the kite counted only while it flies; below zero the rig holds
          the ship back. The rotors' force is less the thrust their spin power would give at the propeller; the model
          gives the kite's control pod and the wing sails no power draw.
        </p>
      </div>
      <div className="flex min-h-[60svh] flex-col gap-2 md:min-h-[320px]">
        {phone && (
          <div className="flex gap-2" role="radiogroup" aria-label="Rig">
            {polars.map((polar, k) => (
              <button key={polar.design.rig} role="radio" aria-checked={k === chosen} onClick={() => setChosen(k)}
                className={k === chosen ? "button" : "button-outline"}>{RIG_LABELS[polar.design.rig]}</button>
            ))}
          </div>
        )}
        <div className="grid min-h-0 flex-1 gap-3" style={{ gridTemplateColumns: `repeat(${shown.length}, minmax(0, 1fr))` }}>
          {shown.map((polar) => (
            <figure key={polar.design.rig} className="panel relative min-h-[260px] overflow-hidden p-0">
              <figcaption className="label absolute left-3 top-2 z-10 rounded bg-paper px-1">
                {RIG_LABELS[polar.design.rig]} · {areaText(polar.design)}
              </figcaption>
              <RigCanvas design={polar.design} state={polar.moment[bin]} running={running} />
              {!polar.moment[bin] && <p className="absolute inset-x-3 bottom-3 rounded bg-paper/80 px-2 text-sm">This rig seldom or never worked in {DECK_WIND.centre - DECK_WIND.band} to {DECK_WIND.centre + DECK_WIND.band} m/s of wind on deck from this angle on these passages.</p>}
            </figure>
          ))}
        </div>
      </div>
    </div>
  );
}

const DIAL = 300;
const CENTRE = DIAL / 2;
const RADIUS = DIAL / 2 - 22;

/** The point at `share` of the dial's radius in the direction `angle` off the bow [deg], to starboard where `side` is 1. */
const dialPoint = (angle: number, share: number, side = 1): [number, number] => {
  const radians = (angle * Math.PI) / 180;
  return [CENTRE + side * share * RADIUS * Math.sin(radians), CENTRE - share * RADIUS * Math.cos(radians)];
};

/** The outline of `polar`'s force around the ship, out to starboard and back to port, at `top` on the dial's rim, broken where it has no force. */
function outline(polar: RigPolar, top: number): string {
  const side = (sign: number) => ANGLES.map((angle, k) =>
    Number.isFinite(polar.force[k]) ? dialPoint(angle, drawnShare(polar.force[k], top), sign).join(",") : undefined);
  const points = [...side(1), ...side(-1).reverse()];
  return points.map((point, k) => (point ? `${points[k - 1] ? "L" : "M"}${point}` : "")).join(" ");
}

/** A top view of the ship with each rig's force drawn around it against the wind angle, and the wind turned by a drag or the slider. */
function Dial({ polars, angle, onChange }: { polars: RigPolar[]; angle: number; onChange: (angle: number) => void }) {
  const top = strongestForce(polars);
  const drag = (event: PointerEvent<SVGSVGElement>) => {
    if (event.buttons === 0 && event.type !== "pointerdown") return;
    const box = event.currentTarget.getBoundingClientRect();
    const x = ((event.clientX - box.left) / box.width) * DIAL - CENTRE;
    const y = ((event.clientY - box.top) / box.height) * DIAL - CENTRE;
    onChange(Math.round(Math.abs((Math.atan2(x, -y) * 180) / Math.PI)));
  };
  const [tipX, tipY] = dialPoint(angle, 1.08);
  const [tailX, tailY] = dialPoint(angle, 0.72);
  return (
    <div className="flex flex-col items-center gap-2">
      <svg viewBox={`0 0 ${DIAL} ${DIAL}`} className="w-full max-w-[300px] cursor-pointer touch-none select-none"
        onPointerDown={drag} onPointerMove={drag} role="img" aria-label="Each rig's force against the wind angle, around the ship">
        {[0.5, 1].map((share) => <circle key={share} cx={CENTRE} cy={CENTRE} r={share * RADIUS} fill="none" stroke="var(--brand-mid)" strokeDasharray="2 4" />)}
        <ShipFromAbove centre={CENTRE} length={72} />
        {polars.map((polar) => (
          <path key={polar.design.rig} fill="none" stroke={rigColour(polar.design.rig)} strokeWidth={2.5} strokeLinejoin="round"
            d={outline(polar, top)} />
        ))}
        <line x1={tailX} y1={tailY} x2={tipX} y2={tipY} stroke="var(--brand-rust)" strokeWidth={4} />
        <polygon points={`${tailX},${tailY} ${dialPoint(angle - 7, 0.84)} ${dialPoint(angle + 7, 0.84)}`} fill="var(--brand-rust)" />
        <text x={CENTRE} y={14} textAnchor="middle" className="fill-ink font-mono text-[11px]">ahead</text>
        <text x={CENTRE} y={DIAL - 4} textAnchor="middle" className="fill-ink font-mono text-[11px]">astern</text>
      </svg>
      <label className="grid w-full max-w-[300px] gap-1 text-sm">
        <span>Wind from <span className="font-mono">{angle}°</span> off the bow, as the ship feels it on deck</span>
        <input type="range" className="slider" min={0} max={180} step={5} value={angle} onChange={(event) => onChange(Number(event.target.value))} />
      </label>
    </div>
  );
}

/** Each rig's force at the wind angle of `bin`, as bars on one scale. */
function Forces({ polars, bin }: { polars: RigPolar[]; bin: number }) {
  const top = strongestForce(polars);
  return (
    <dl className="grid grid-cols-[auto_1fr_auto] items-center gap-x-3 gap-y-1 text-sm">
      {polars.map((polar) => {
        const force = polar.force[bin];
        return (
          <div key={polar.design.rig} className="contents">
            <dt>{RIG_LABELS[polar.design.rig]}</dt>
            <dd className="h-3 rounded-full bg-paper-deep">
              <div className="h-full rounded-full transition-[width] duration-300 motion-reduce:transition-none"
                style={{ width: `${100 * drawnShare(force, top)}%`, background: rigColour(polar.design.rig) }} />
            </dd>
            <dd className="text-right font-mono">{Number.isFinite(force) ? `${formatted(force, 0)} kN` : "–"}</dd>
          </div>
        );
      })}
    </dl>
  );
}

/** The ship and rig of `design` held at the recorded `state`, its rotors spinning and its kite flying while `running`. */
function RigCanvas({ design, state, running }: { design: PassageDesign; state?: PassageState; running: boolean }) {
  const clock = useRef(new Timeline()).current;
  useClock(clock, running);
  return <div className="absolute inset-0"><ShipViews design={design} stateOf={() => state} firstPattern={state?.pattern} timeline={clock} /></div>;
}
