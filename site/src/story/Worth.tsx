// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { paperRange, paperText, paperValue } from "../paper";
import { RIG_LABELS, rigColour } from "../passages/passages";
import { FuelSwitch, Section, useDrive } from "./Section";

/** The part of the paper's macro names that names each drive's fuel. */
const fuelName: Record<string, string> = { vlsfo: "Oil", ammonia: "Ammonia" };

/** The rigs the paper's fleet numbers name, by the part of the macro name that names each. */
const fleetRigs = [["rotors", "Rotors"], ["kite", "Kite"]] as const;

/** What the rigs are worth to shipping, as the paper's fleet totals state it, on either fuel. */
export function Worth() {
  const [drive, setDrive] = useDrive();
  const fuel = fuelName[drive];
  return (
    <Section id="worth" scrolls step="What it is worth" title="Billions of dollars a year saved on carrying cargo"
      caption="Fitted wherever it clearly saves, on the ships of the thirteen classes, weighted by the transport work they stand for.">
      <FuelSwitch drive={drive} onChange={setDrive} />
      <div className="mt-4 grid flex-1 gap-8 md:grid-cols-2">
        <Totals fuel={fuel} />
        <div className="space-y-6">
          <Leaders fuel={fuel} />
          <Margins fuel={fuel} />
        </div>
      </div>
      <p className="mt-4 text-xs text-ink-light">
        The paper's model output for {paperText("ResultsRun")}, if each rig reaches its goals, with perfect foresight of the
        weather. Margins and markets are marked in the paper for its next run.
      </p>
    </Section>
  );
}

/** What the rigs save these ships a year against the same ships without a rig, in money and, on fuel oil, in CO₂. */
function Totals({ fuel }: { fuel: string }) {
  const burnt = fuel === "Oil" ? "fuel oil" : "e-ammonia";
  return (
    <div className="flex flex-col justify-center gap-6">
      <p>
        <span className="block font-display text-5xl leading-none md:text-8xl">USD {paperText(`FleetSaved${fuel}`)} bn</span>
        <span className="text-lg">
          saved a year by fitting the best rig wherever one clearly saves, against the same ships without a rig. That is{" "}
          {paperText(`FleetSavedShare${fuel}`)} % of the USD {paperText(`FleetBill${fuel}`)} bn a year it costs these ships to carry
          their cargo on {burnt}.
        </span>
      </p>
      {fuel === "Oil" ? (
        <p>
          <span className="block font-display text-4xl leading-none md:text-6xl">{paperText("FleetCarbonOil")} Mt CO₂</span>
          <span className="text-lg">less a year, of the {paperText("FleetEmittedOil")} Mt these ships emit without a rig on fuel oil.</span>
        </p>
      ) : (
        <p className="text-lg">
          On e-ammonia these ships emit almost no CO₂, only from the fuel oil that ignites the ammonia. So here a rig saves money
          and fuel, not CO₂.
        </p>
      )}
    </div>
  );
}

/** The share of the yearly cargo cost on ships where each rig leads, the rest level or with no rig that clearly saves. */
function Leaders({ fuel }: { fuel: string }) {
  const shares = fleetRigs.map(([rig, name]) => ({ rig, share: paperValue(`FleetShare${fuel}${name}`).value }));
  const rest = 100 - shares.reduce((sum, { share }) => sum + share, 0);
  return (
    <figure className="space-y-2">
      <figcaption className="label">Where each rig leads, by share of the cargo cost</figcaption>
      <div className="flex h-10 overflow-hidden rounded-[10px] border-2 border-ink font-mono text-sm text-white">
        {shares.map(({ rig, share }) => (
          <div key={rig} className="flex items-center justify-center transition-[width] duration-500 motion-reduce:transition-none" style={{ width: `${share}%`, background: rigColour(rig) }}>{share} %</div>
        ))}
        <div className="flex flex-1 items-center justify-center bg-mid">{Math.round(rest)} %</div>
      </div>
      <p className="flex flex-wrap gap-x-4 text-sm">
        {shares.map(({ rig }) => <span key={rig}><span className="mr-1 inline-block h-3 w-3 rounded-sm align-middle" style={{ background: rigColour(rig) }} />{RIG_LABELS[rig]}</span>)}
        <span><span className="mr-1 inline-block h-3 w-3 rounded-sm bg-mid align-middle" />level, or no rig clearly saves</span>
      </p>
    </figure>
  );
}

/** Each rig's margin over the next-best rig a year with its error, and the sales of rigs over the ships it wins, each on its own scale. */
function Margins({ fuel }: { fuel: string }) {
  const margins = fleetRigs.map(([rig, name]) => ({ rig, name, ...paperValue(`Margin${fuel}${name}`) }));
  const markets = fleetRigs.map(([rig, name]) => ({ rig, name, range: paperRange(`Market${fuel}${name}Sales`) }));
  const marginTop = Math.max(...margins.map(({ value, error }) => value + (error || 0)));
  const marketTop = Math.max(...markets.map(({ range }) => range[1]));
  return (
    <>
      <RigBars title="Margin over the next-best rig, USD bn a year" rows={margins.map(({ rig, name, value, error }) => ({
        rig, text: paperText(`Margin${fuel}${name}`), bar: [0, value / marginTop], whisker: [(value - error) / marginTop, (value + error) / marginTop],
      }))} />
      <RigBars title="Rig sales over the ships each rig wins, USD bn" rows={markets.map(({ rig, name, range }) => ({
        rig, text: paperText(`Market${fuel}${name}Sales`), bar: [range[0] / marketTop, range[1] / marketTop],
      }))} />
    </>
  );
}

/** One bar per rig from and to the shares `bar` of the width, with an error whisker where given, and its value as text. */
function RigBars({ title, rows }: { title: string; rows: { rig: "kite" | "rotors"; text: string; bar: number[]; whisker?: number[] }[] }) {
  const at = (share: number) => `${100 * share}%`;
  return (
    <figure className="space-y-2">
      <figcaption className="label">{title}</figcaption>
      <dl className="grid grid-cols-[7.5rem_1fr_auto] items-center gap-x-3 gap-y-1 text-sm">
        {rows.map(({ rig, text, bar, whisker }) => (
          <div key={rig} className="contents">
            <dt>{RIG_LABELS[rig]}</dt>
            <dd className="relative h-4">
              <div className="absolute inset-y-0 rounded-full" style={{ left: at(bar[0]), width: at(bar[1] - bar[0]), background: rigColour(rig) }} />
              {whisker && whisker.every(Number.isFinite) && <div className="absolute top-1/2 h-0.5 bg-ink" style={{ left: at(whisker[0]), width: at(whisker[1] - whisker[0]) }} />}
            </dd>
            <dd className="font-mono text-xs">{text}</dd>
          </div>
        ))}
      </dl>
    </figure>
  );
}
