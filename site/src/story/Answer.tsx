// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { useMemo, useRef, useState } from "react";
import { bestDesigns, bestRig, deckGroups, driveLabels, evaluated, outcomes, pricedDrives, shownRigs, type ExplorerData, type Outcome } from "../explorer";
import { formatted } from "../format";
import { paperText } from "../paper";
import { RIG_LABELS, rigColour, type PassageDesign } from "../passages/passages";
import { FuelSwitch, Missing, Section, useInView } from "./Section";

/** The paper's one-line advice for each fuel, by drive. */
const advice: Record<string, string> = { vlsfo: "HighlightAdviceOil", ammonia: "HighlightAdviceAmmonia" };

/** The answer: the paper's advice, over a map of the cheapest rig per ship and route that fills in as it comes into view. */
export function Answer({ data }: { data?: ExplorerData }) {
  const [drive, setDrive] = useState("ammonia");
  return (
    <Section id="answer" step="The answer" title="The deck decides"
      caption={<>{paperText(advice[drive])} <span className="text-ink-light">If each rig reaches its development goals.</span></>}>
      <FuelSwitch drive={drive} onChange={setDrive} />
      {!data ? <Missing>The map comes with the explorer's data, which this site was built without.</Missing>
        : pricedDrives(data).includes(drive as never) ? <WinnerMap data={data} drive={drive} />
        : <Missing>The run this site is built from priced no ship on {driveLabels[drive]}; it predates the paper's fuels.</Missing>}
    </Section>
  );
}

function WinnerMap({ data, drive }: { data: ExplorerData; drive: string }) {
  const all = useMemo(() => outcomes(data, evaluated(data, {})), [data]);
  const [chosen, setChosen] = useState<[number, number]>();
  const picked = chosen ?? largestSaving(data, all, drive);
  const box = useRef<HTMLDivElement>(null);
  const shown = useInView(box, 0.25);
  const rigs = shownRigs(data);
  return (
    <div ref={box} className="mt-3 grid min-h-0 flex-1 gap-6 lg:grid-cols-[3fr_2fr]">
      <div className="space-y-3 overflow-x-auto">
        <table className="w-full border-separate border-spacing-0.5 text-xs">
          <thead>
            <tr>
              <th />
              {data.routes.map((route) => <th key={route.name} className="px-0.5 text-left text-[10px] font-normal leading-tight md:text-xs">{route.label}</th>)}
            </tr>
          </thead>
          {deckGroups(data).map((group) => (
            <tbody key={group.title}>
              <tr><th colSpan={data.routes.length + 1} className="label pt-2 text-left">{group.title}</th></tr>
              {group.classes.map((ship) => (
                <tr key={ship}>
                  <th className="w-24 pr-1 text-right text-[10px] font-normal leading-tight md:w-auto md:whitespace-nowrap md:text-xs">{data.classes[ship].name}</th>
                  {data.routes.map((route, j) => {
                    const best = bestDesigns(all, ship, j, drive);
                    const winner = bestRig(best);
                    const saving = winner ? best.get(winner)!.saving : NaN;
                    const pays = winner !== undefined && saving > 0;
                    const isPicked = picked?.[0] === ship && picked[1] === j;
                    return (
                      <td key={route.name} className="p-0">
                        <button onClick={() => setChosen([ship, j])} aria-pressed={isPicked}
                          aria-label={`${data.classes[ship].name} to ${route.label}: ${pays ? `${RIG_LABELS[winner as PassageDesign["rig"]]} saves ${formatted(saving)} %` : "no rig pays"}`}
                          className={`h-6 w-full rounded md:h-7 md:min-w-10 font-mono text-white transition-opacity duration-500 motion-reduce:transition-none ${isPicked ? "ring-2 ring-ink ring-offset-1" : ""}`}
                          style={{
                            background: pays ? rigColour(winner as PassageDesign["rig"]) : "var(--brand-mid)",
                            opacity: shown ? (pays ? 0.45 + (0.55 * Math.min(saving, 30)) / 30 : 0.5) : 0,
                            transitionDelay: `${shown ? 18 * (ship * data.routes.length + j) : 0}ms`,
                          }}>
                          {Number.isFinite(saving) ? Math.round(saving) : "–"}
                        </button>
                      </td>
                    );
                  })}
                </tr>
              ))}
            </tbody>
          ))}
        </table>
        <ul className="flex flex-wrap gap-x-4 gap-y-1 text-sm">
          {rigs.map((rig) => (
            <li key={rig}><span className="mr-1 inline-block h-3 w-3 rounded-sm align-middle" style={{ background: rigColour(rig as PassageDesign["rig"]) }} />{RIG_LABELS[rig as PassageDesign["rig"]]}</li>
          ))}
          <li><span className="mr-1 inline-block h-3 w-3 rounded-sm bg-mid align-middle" />no rig pays</li>
        </ul>
        <p className="text-xs text-ink-light">
          Model output at the paper's inputs on {driveLabels[drive]}: the rig whose best size costs least per tonne-km, and
          its saving in %. The paper calls two rigs level where a lead does not clear its error over the {data.departures}{" "}
          departures; this map shows the cheaper without that test. Pick a cell to see every rig there.
        </p>
      </div>
      {picked && <OneShip data={data} best={bestDesigns(all, picked[0], picked[1], drive)} ship={picked[0]} route={picked[1]} drive={drive} />}
    </div>
  );
}

/** The ship and route where the best rig saves most on `drive`, the one the map opens on. */
function largestSaving(data: ExplorerData, all: Outcome[], drive: string): [number, number] | undefined {
  let found: [number, number] | undefined;
  let most = -Infinity;
  data.classes.forEach((_, ship) => data.routes.forEach((_, route) => {
    const best = bestDesigns(all, ship, route, drive);
    const winner = bestRig(best);
    const saving = winner ? best.get(winner)!.saving : NaN;
    if (saving > most) [most, found] = [saving, [ship, route]];
  }));
  return found;
}

/** What every rig saves at its best size on one ship and route. */
function OneShip({ data, best, ship, route, drive }: { data: ExplorerData; best: Map<string, Outcome>; ship: number; route: number; drive: string }) {
  const rigs = shownRigs(data);
  const top = Math.max(...rigs.map((rig) => best.get(rig)?.saving ?? 0), 1);
  return (
    <figure className="panel space-y-3 self-start">
      <figcaption>
        <span className="font-semibold">{data.classes[ship].name}</span>, Rotterdam to {data.routes[route].label} on {driveLabels[drive]}
      </figcaption>
      <dl className="grid grid-cols-[auto_1fr_auto] items-center gap-x-3 gap-y-2 text-sm">
        {rigs.map((rig) => {
          const outcome = best.get(rig);
          return (
            <div key={rig} className="contents">
              <dt>{RIG_LABELS[rig as PassageDesign["rig"]]}</dt>
              <dd className="h-3 rounded-full bg-paper-deep">
                <div className="h-full rounded-full" style={{ width: `${(100 * Math.max(outcome?.saving ?? 0, 0)) / top}%`, background: rigColour(rig as PassageDesign["rig"]) }} />
              </dd>
              <dd className="text-right font-mono">{outcome ? `${formatted(outcome.saving)} %` : "–"}</dd>
              <dd className="col-span-3 -mt-1 text-xs text-ink-light">
                {outcome ? `${formatted(outcome.design.area, 0)} m² in ${outcome.design.units} unit${outcome.design.units === 1 ? "" : "s"}` : "no feasible design"}
              </dd>
            </div>
          );
        })}
      </dl>
      <p className="text-xs text-ink-light">Saving in cost per tonne-km against the same ship without a rig; model output.</p>
    </figure>
  );
}
