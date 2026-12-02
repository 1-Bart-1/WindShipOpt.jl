// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { useMemo, useState } from "react";
import { bestDesigns, deckGroups, evaluated, inputOrigin, inputValues, outcomes, shownRigs, type ExplorerData, type Input } from "../explorer";
import { formatted } from "../format";
import { differs, inputGroups, inputRange, paperCargoFactor, todayInputs, type InputControl } from "../inputs";
import { paperText } from "../paper";
import { RIG_LABELS, rigColour, type PassageDesign } from "../passages/passages";
import { Slider } from "./Explorer";
import { FuelSwitch, Missing, Section, useDrive } from "./Section";

/** The inputs the kite's place on container ships rests on most, as the paper names them, and each fuel's price. */
const keyInputs = ["canopy_life", "kite_launch_loss_probability", "kite_out_of_service"];
const fuelPrice: Record<string, string> = { vlsfo: "vlsfo_price", ammonia: "e_ammonia_price" };

const controlOf = (name: string): InputControl | undefined =>
  inputGroups.flatMap((group) => group.controls).find((control) => control.name === name);

/** What the answer rests on: the goals beside what is known today, and the few inputs that move it most. */
export function RestsOn({ data }: { data?: ExplorerData }) {
  return (
    <Section id="rests-on" scrolls step="How sure" title="Goals development can still reach"
      caption={<>Every saving is what a rig saves if it reaches its goals, not a forecast. On fuel oil the kite falls behind the rotors on container ships if its canopy lasts less than {paperText("KiteLifeLimitOilContainer")} flight hours.</>}>
      {data ? <Goals data={data} /> : <Missing>The goals come with the explorer's data, which this site was built without.</Missing>}
    </Section>
  );
}

function Goals({ data }: { data: ExplorerData }) {
  const [drive, setDrive, offered] = useDrive(data);
  const [changes, setChanges] = useState<Record<string, number>>({});
  const goals = Object.keys(todayInputs(data)).filter((name) => controlOf(name));
  const sliders = [...keyInputs, fuelPrice[drive]].filter((name) => data.inputs[name] && controlOf(name));
  return (
    <div className="grid flex-1 gap-8 md:grid-cols-2">
      <figure className="space-y-3">
        <figcaption className="label">Each goal on its range, beside what is known today</figcaption>
        {goals.map((name) => <GoalRow key={name} input={data.inputs[name]} control={controlOf(name)!} />)}
        <p className="flex gap-4 text-xs text-ink-light">
          <span><span className="mr-1 inline-block h-3 w-3 rounded-full bg-teal align-middle" />goal, the paper's value</span>
          <span><span className="mr-1 inline-block h-3 w-3 rounded-full border-2 border-rust align-middle" />known today</span>
        </p>
      </figure>
      <div className="space-y-4">
        <div className="flex flex-wrap items-center gap-3">
          <FuelSwitch drive={drive} onChange={setDrive} offered={offered} />
          <button className="button-outline" onClick={() => setChanges(todayInputs(data))}>Goals at what is known today</button>
          <button className="button-outline" disabled={!Object.keys(changes).length} onClick={() => setChanges({})}>Back to the goals</button>
        </div>
        <DeckSavings data={data} changes={changes} drive={drive} />
        {sliders.map((name) => {
          const control = controlOf(name)!;
          const input = data.inputs[name];
          return (
            <Slider key={name} control={control} range={inputRange(input, control)} value={changes[name] ?? input.value}
              base={input.value} onChange={(value) => setChanges({ ...changes, [name]: value })}
              onReset={() => setChanges(Object.fromEntries(Object.entries(changes).filter(([key]) => key !== name)))} />
          );
        })}
        <button className="button" onClick={() => document.getElementById("explorer")?.scrollIntoView({ behavior: "smooth" })}>Every input, on any ship and route →</button>
      </div>
    </div>
  );
}

/** One goal on the scale of its range: the paper's value and the value known today. */
function GoalRow({ input, control }: { input: Input; control: InputControl }) {
  const [low, high] = inputRange(input, control);
  const at = (value: number) => `${(100 * (value - low)) / (high - low || 1)}%`;
  const shown = (value: number) => `${formatted(value * control.scale, 3)} ${control.unit}`;
  const origin = inputOrigin(input);
  return (
    <div className="space-y-1 text-sm">
      <p className="flex flex-wrap justify-between gap-x-2">
        <span>{control.label}</span>
        <span className="font-mono text-xs">goal {shown(input.value)} · today {shown(input.today)}</span>
      </p>
      <div className="relative mx-2 h-4">
        <div className="absolute inset-x-0 top-1/2 h-1 -translate-y-1/2 rounded-full bg-paper-deep" />
        <div className="absolute top-1/2 h-1 -translate-y-1/2 bg-ink/40" style={{ left: at(Math.min(input.value, input.today)), width: `calc(${at(Math.max(input.value, input.today))} - ${at(Math.min(input.value, input.today))})` }} />
        <span className="absolute top-1/2 h-3.5 w-3.5 -translate-x-1/2 -translate-y-1/2 rounded-full border-2 border-rust bg-paper" style={{ left: at(input.today) }} />
        <span className="absolute top-1/2 h-3.5 w-3.5 -translate-x-1/2 -translate-y-1/2 rounded-full bg-teal" style={{ left: at(input.value) }} />
      </div>
      {origin && <p className="text-xs text-ink-light">{origin}</p>}
    </div>
  );
}

/** Each rig's saving at its best size, averaged over the ships with a free deck and those with cargo on deck and over every route. */
function DeckSavings({ data, changes, drive }: { data: ExplorerData; changes: Record<string, number>; drive: string }) {
  const all = useMemo(() => outcomes(data, evaluated(data, inputValues(data, changes, paperCargoFactor))), [data, changes]);
  const rigs = shownRigs(data);
  const groups = deckGroups(data).map(({ title, classes }) => {
    const mean = (rig: string) => {
      const savings = classes.flatMap((ship) => data.routes.map((_, route) => bestDesigns(all, ship, route, drive).get(rig)?.saving ?? NaN)).filter(Number.isFinite);
      return savings.length ? savings.reduce((sum, value) => sum + value, 0) / savings.length : NaN;
    };
    return { title, savings: rigs.map((rig) => ({ rig, saving: mean(rig) })) };
  });
  const top = Math.max(...groups.flatMap((group) => group.savings.map(({ saving }) => (Number.isFinite(saving) ? saving : 0))), 1);
  const changed = Object.entries(changes).some(([name, value]) => differs(value, data.inputs[name].value));
  return (
    <figure className="panel space-y-3">
      <figcaption className="text-sm">Mean saving of each rig's best size over every route{changed ? ", at the inputs set below" : ", at the goals"}</figcaption>
      <div className="grid gap-4 lg:grid-cols-2">
        {groups.map((group) => (
          <dl key={group.title} className="space-y-1 text-sm">
            <dt className="label">{group.title}</dt>
            {group.savings.map(({ rig, saving }) => (
              <dd key={rig} className="grid grid-cols-[6.5rem_1fr_2.5rem] items-center gap-2">
                <span className="truncate">{RIG_LABELS[rig as PassageDesign["rig"]]}</span>
                <span className="h-3 rounded-full bg-paper-deep">
                  <span className="block h-full rounded-full transition-[width] duration-300 motion-reduce:transition-none"
                    style={{ width: `${(100 * Math.max(saving, 0)) / top || 0}%`, background: rigColour(rig as PassageDesign["rig"]) }} />
                </span>
                <span className="text-right font-mono">{formatted(saving, 0)} %</span>
              </dd>
            ))}
          </dl>
        ))}
      </div>
      <p className="text-xs text-ink-light">Model output, recosted on the routes found at the goals.</p>
    </figure>
  );
}
