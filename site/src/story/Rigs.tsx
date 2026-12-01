// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { useEffect, useMemo, useRef, useState, type PointerEvent } from "react";
import { drives, shownRigs, type ExplorerData } from "../explorer";
import { RIG_LABELS, rigColour, rigNoun, type PassageDesign, type PassageIndex, type PassageState } from "../passages/passages";
import { useRoutePassages } from "../passages/PassageView";
import { ShipScene } from "../passages/ShipScene";
import { ANGLES, angleBin, rigPolars, strongestPull, type RigPolar } from "./rigs";
import { Missing, Section, useInView, usePhone } from "./Section";

/** The question's model: the rigs it compares, drawn in 3D at a moment of their routed passages, and how hard each pulls against the wind angle. */
export function Rigs({ data, index }: { data?: ExplorerData; index?: PassageIndex | null }) {
  return (
    <Section id="model" step="The model" title="Every rig sized, every ship routed, one cost per tonne-km"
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
  const { passages } = useRoutePassages(route.name);
  const polars = useMemo(() => (passages ? rigPolars(passages, index.designs) : undefined), [passages, index]);
  if (!polars) return <Missing>Loading the rigs…</Missing>;
  return <PolarView polars={polars} route={route.label} weather={index.weather} />;
}

function PolarView({ polars, route, weather }: { polars: RigPolar[]; route: string; weather: string }) {
  const [angle, setAngle] = useState(120);
  const [chosen, setChosen] = useState(0);
  const phone = usePhone();
  const box = useRef<HTMLDivElement>(null);
  const running = useInView(box, 0.3);
  const bin = angleBin(angle);
  const shown = phone ? polars.filter((_, k) => k === chosen) : polars;
  return (
    <div ref={box} className="mt-4 grid min-h-0 flex-1 gap-6 md:grid-cols-[minmax(260px,2fr)_5fr]">
      <div className="flex flex-col gap-4">
        <Dial polars={polars} angle={angle} onChange={setAngle} />
        <Pulls polars={polars} bin={bin} />
        <p className="text-xs text-ink-light">
          Model output: each rig's median forward pull per m² scaled to 10 m/s of wind on deck, over every point of the
          routed passages to {route} with the wind from that angle ({weather}).
        </p>
      </div>
      <div className="flex min-h-[320px] flex-col gap-2">
        {phone && (
          <div className="flex gap-2" role="radiogroup" aria-label="Rig">
            {polars.map((polar, k) => (
              <button key={polar.design.rig} role="radio" aria-checked={k === chosen} onClick={() => setChosen(k)}
                className={k === chosen ? "button" : "button-outline"}>{RIG_LABELS[polar.design.rig]}</button>
            ))}
          </div>
        )}
        <div className={`grid min-h-0 flex-1 gap-3 ${phone ? "" : "grid-cols-3"}`}>
          {shown.map((polar) => (
            <figure key={polar.design.rig} className="panel relative min-h-[260px] overflow-hidden p-0">
              <figcaption className="label absolute left-3 top-2 z-10 rounded bg-paper px-1">
                {RIG_LABELS[polar.design.rig]} · {polar.design.area.toLocaleString("en")} m²
              </figcaption>
              <RigCanvas design={polar.design} state={polar.moment[bin]} running={running} />
              {!polar.moment[bin] && <p className="absolute inset-x-3 bottom-3 rounded bg-paper/80 px-2 text-sm">This rig never pulled with the wind from this angle on these passages.</p>}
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

/** The outline of `polar`'s pull around the ship, out to starboard and back to port, at `top` on the dial's rim. */
function outline(polar: RigPolar, top: number): string {
  const side = (sign: number) => ANGLES.flatMap((angle, k) =>
    Number.isFinite(polar.pull[k]) ? [dialPoint(angle, polar.pull[k] / top, sign).join(",")] : []);
  return [...side(1), ...side(-1).reverse()].join(" ");
}

/** A top view of the ship with each rig's pull drawn around it against the wind angle, and the wind turned by a drag or the slider. */
function Dial({ polars, angle, onChange }: { polars: RigPolar[]; angle: number; onChange: (angle: number) => void }) {
  const top = strongestPull(polars);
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
        onPointerDown={drag} onPointerMove={drag} role="img" aria-label="Each rig's pull against the wind angle, around the ship">
        {[0.5, 1].map((share) => <circle key={share} cx={CENTRE} cy={CENTRE} r={share * RADIUS} fill="none" stroke="var(--brand-mid)" strokeDasharray="2 4" />)}
        {polars.map((polar) => (
          <polygon key={polar.design.rig} fill="none" stroke={rigColour(polar.design.rig)} strokeWidth={2.5} strokeLinejoin="round"
            points={outline(polar, top)} />
        ))}
        <path d={`M${CENTRE},${CENTRE - 34} q10,14 9,40 l-1,28 h-16 l-1,-28 q-1,-26 9,-40z`} fill="var(--brand-ink)" />
        <line x1={tailX} y1={tailY} x2={tipX} y2={tipY} stroke="var(--brand-rust)" strokeWidth={4} />
        <polygon points={`${tailX},${tailY} ${dialPoint(angle - 7, 0.84)} ${dialPoint(angle + 7, 0.84)}`} fill="var(--brand-rust)" />
        <text x={CENTRE} y={14} textAnchor="middle" className="fill-ink font-mono text-[11px]">ahead</text>
        <text x={CENTRE} y={DIAL - 4} textAnchor="middle" className="fill-ink font-mono text-[11px]">astern</text>
      </svg>
      <label className="grid w-full max-w-[300px] gap-1 text-sm">
        <span>Wind from <span className="font-mono">{angle}°</span> off the bow, as the ship feels it</span>
        <input type="range" className="slider" min={0} max={180} step={5} value={angle} onChange={(event) => onChange(Number(event.target.value))} />
      </label>
    </div>
  );
}

/** Each rig's pull at the wind angle of `bin`, as bars on one scale. */
function Pulls({ polars, bin }: { polars: RigPolar[]; bin: number }) {
  const top = strongestPull(polars);
  return (
    <dl className="grid grid-cols-[auto_1fr_auto] items-center gap-x-3 gap-y-1 text-sm">
      {polars.map((polar) => {
        const pull = polar.pull[bin];
        return (
          <div key={polar.design.rig} className="contents">
            <dt>{RIG_LABELS[polar.design.rig]}</dt>
            <dd className="h-3 rounded-full bg-paper-deep">
              <div className="h-full rounded-full transition-[width] duration-300 motion-reduce:transition-none"
                style={{ width: `${Number.isFinite(pull) ? (100 * pull) / top : 0}%`, background: rigColour(polar.design.rig) }} />
            </dd>
            <dd className="text-right font-mono">{Number.isFinite(pull) ? `${Math.round(pull)} N/m²` : "–"}</dd>
          </div>
        );
      })}
    </dl>
  );
}

/** The ship and rig of `design` held at the recorded `state`, its rotors spinning and its kite flying while `running`. */
function RigCanvas({ design, state, running }: { design: PassageDesign; state?: PassageState; running: boolean }) {
  const host = useRef<HTMLDivElement>(null);
  const scene = useRef<ShipScene>(undefined);
  useEffect(() => {
    scene.current = new ShipScene(host.current!);
    const observer = new ResizeObserver(() => { scene.current?.resize(); scene.current?.render(); });
    observer.observe(host.current!);
    return () => { observer.disconnect(); scene.current?.dispose(); scene.current = undefined; };
  }, []);
  useEffect(() => { scene.current?.showDesign(design, false); }, [design]);
  useEffect(() => {
    if (state) scene.current?.update(state, 0);
    scene.current?.render();
    if (!running || !state) return;
    let frame = 0;
    let previous = performance.now();
    const loop = (now: number) => {
      scene.current?.update(state, Math.min((now - previous) / 1000, 0.1));
      previous = now;
      scene.current?.render();
      frame = requestAnimationFrame(loop);
    };
    frame = requestAnimationFrame(loop);
    return () => cancelAnimationFrame(frame);
  }, [state, running]);
  return <div ref={host} className="absolute inset-0" />;
}
