// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { useMemo, useState } from "react";
import type { Leg, PassageIndex } from "../passages/passages";
import { useRoutePassages } from "../passages/PassageView";
import { Missing, Section } from "./Section";
import { PETAL, windRose, type WindRose } from "./wind";

/** Apparent wind speed drawn in full ink [m/s]; weaker winds are drawn lighter. */
const STRONG = 12;

/** Opacity of a petal of mean apparent wind `speed` [m/s]: faint for a calm, full from `STRONG` up. */
const shade = (speed: number) => 0.1 + 0.9 * Math.min(speed / STRONG, 1) ** 1.5;

/** Where the apparent wind comes from on each route: a rose around the ship without a rig, over all its passages. */
export function WindRoses({ index }: { index?: PassageIndex | null }) {
  const [direction, setDirection] = useState<Leg["direction"]>();
  return (
    <Section id="wind" step="The wind on each route" title="Each route brings the wind from its own side"
      caption="Around the ship, where the wind it feels on deck comes from over every routed passage: the longer a petal, the more of the time it blows from there, the darker, the stronger. A rig earns most on a route that brings the wind from the angles it likes.">
      <DirectionSwitch direction={direction} onChange={setDirection} />
      {index ? (
        <div className="grid min-h-0 flex-1 grid-cols-2 content-center gap-x-4 gap-y-2 md:grid-cols-3 md:gap-x-10">
          {index.routes.map((route) => <RouteRose key={route.name} index={index} route={route} direction={direction} />)}
        </div>
      ) : <Missing>{index === null ? "This run exported no routed passages." : "Loading the passages…"}</Missing>}
      <Legend />
    </Section>
  );
}

/** A three-way switch between the outbound passages, the return passages and both. */
function DirectionSwitch({ direction, onChange }: { direction?: Leg["direction"]; onChange: (direction?: Leg["direction"]) => void }) {
  const choices = [["out", "Outbound"], ["back", "Return"], [undefined, "Round trip"]] as const;
  return (
    <div className="inline-flex self-start rounded-full border-2 border-ink p-0.5" role="radiogroup" aria-label="Passages">
      {choices.map(([name, text]) => (
        <button key={text} role="radio" aria-checked={direction === name}
          className={`rounded-full px-4 py-1 font-mono text-sm ${direction === name ? "bg-ink text-paper" : ""}`}
          onClick={() => onChange(name)}>{text}</button>
      ))}
    </div>
  );
}

function RouteRose({ index, route, direction }: { index: PassageIndex; route: { name: string; label: string }; direction?: Leg["direction"] }) {
  const { passages, failed } = useRoutePassages(route.name, index.pattern_samples);
  const rose = useMemo(() => (passages ? windRose(passages, index.designs, direction) : undefined), [passages, index, direction]);
  return (
    <figure className="flex min-h-0 flex-col items-center">
      <figcaption className="text-center text-xs md:text-sm">
        <span className="font-semibold">Rotterdam – {route.label}</span>
        {rose && Number.isFinite(rose.mean) && <span className="block font-mono text-ink-light md:inline"><span className="hidden md:inline"> · </span>{rose.mean.toFixed(0)} m/s</span>}
      </figcaption>
      {rose && Number.isFinite(rose.mean) ? <Rose rose={rose} /> : <p className="text-xs text-ink-light">{failed ? "No passages exported." : "Loading…"}</p>}
    </figure>
  );
}

const SIZE = 200;
const CENTRE = SIZE / 2;
const INNER = 22;
const OUTER = SIZE / 2 - 14;

/** The point at `radius` from the centre in the direction `angle` off the bow [deg], to starboard for positive angles. */
const point = (angle: number, radius: number) => {
  const radians = (angle * Math.PI) / 180;
  return `${(CENTRE + radius * Math.sin(radians)).toFixed(1)},${(CENTRE - radius * Math.cos(radians)).toFixed(1)}`;
};

/** One rose: a petal per bin of apparent wind angle around a ship seen from above, bow up. */
function Rose({ rose }: { rose: WindRose }) {
  const top = Math.max(...rose.share);
  return (
    <svg viewBox={`0 0 ${SIZE} ${SIZE}`} className="h-full max-h-[30svh] w-full md:max-h-[32svh]" role="img"
      aria-label={`Apparent wind around the ship, ${rose.mean.toFixed(0)} m/s on average`}>
      {[0.5, 1].map((share) => <circle key={share} cx={CENTRE} cy={CENTRE} r={INNER + share * (OUTER - INNER)} fill="none" stroke="var(--brand-mid)" strokeDasharray="2 4" />)}
      {rose.share.map((share, petal) => {
        if (!share) return null;
        const angle = petal * PETAL;
        const radius = INNER + ((OUTER - INNER) * share) / top;
        const half = PETAL * 0.42;
        return (
          <path key={petal} d={`M${point(angle - half, INNER)} L${point(angle - half, radius)} L${point(angle + half, radius)} L${point(angle + half, INNER)} Z`}
            fill="var(--brand-ink)" fillOpacity={shade(rose.speed[petal])} />
        );
      })}
      <path d={`M${CENTRE},${CENTRE - 16} q6,8 5,20 l-1,10 h-8 l-1,-10 q-1,-12 5,-20z`} fill="var(--brand-orange)" />
    </svg>
  );
}

/** What a petal's shade stands for. */
function Legend() {
  return (
    <p className="flex flex-wrap items-center justify-center gap-x-4 gap-y-1 text-xs text-ink-light">
      <span>Model output, the ship without a rig on every departure.</span>
      {[3, 6, 9, 12].map((speed) => (
        <span key={speed} className="flex items-center gap-1">
          <span className="inline-block h-3 w-3 rounded-sm bg-ink" style={{ opacity: shade(speed) }} />
          {speed} m/s
        </span>
      ))}
    </p>
  );
}
