// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { useId, useMemo, useState } from "react";
import { Commit, siteCommit } from "../Commit";
import {
  bestDesigns,
  bestRig,
  cargoInput,
  driveLabels,
  drives,
  evaluated,
  inputValues,
  outcomes,
  shownRigs,
  type ExplorerData,
  type Outcome,
} from "../explorer";
import { formatted } from "../format";
import { Guarded } from "../Guarded";
import {
  changedCount,
  differs,
  inputGroups,
  inputRange,
  offeredControls,
  paperCargoFactor,
  resetInputs,
  todayInputs,
  type InputControl,
} from "../inputs";
import { rigColour, RIG_LABELS, type PassageDesign } from "../passages/passages";
import { Missing, Section } from "./Section";

/** Every input the reader may change, on one ship and route, behind a button that opens it. */
export function ExplorerSection({ data, open, onOpen }: { data?: ExplorerData; open: boolean; onOpen: () => void }) {
  return (
    <Section id="explorer" step="What if" title="Test any input" tall
      caption="Change the paper's inputs and see what each rig saves at its best size on one ship and route, recosted on the paper's routes.">
      {!data ? <Missing>The explorer's data were not exported with the run this site is built from.</Missing>
        : open ? <Guarded what="The explorer"><Explorer data={data} /></Guarded>
          : <button className="button self-start text-base" onClick={onOpen}>Open the explorer</button>}
    </Section>
  );
}

function Explorer({ data }: { data: ExplorerData }) {
  const [ship, setShip] = useState(0);
  const [route, setRoute] = useState(0);
  const [drive, setDrive] = useState<string>("ammonia");
  const [changes, setChanges] = useState<Record<string, number>>({});
  const [cargoFactor, setCargoFactor] = useState(paperCargoFactor);
  const values = useMemo(
    () => evaluated(data, inputValues(data, changes, cargoFactor)),
    [data, changes, cargoFactor],
  );
  const best = bestDesigns(useMemo(() => outcomes(data, values), [data, values]), ship, route, drive);
  const changed = changedCount(data, changes, cargoFactor);
  const change = (name: string, value: number) => setChanges({ ...changes, [name]: value });
  const reset = (names: string[]) => setChanges(resetInputs(changes, names));
  const cargo = data.inputs[cargoInput(data.classes[ship].name)];

  return (
    <div className="space-y-8">
      <p className="text-sm text-ink-light">
        Results read: if each rig reaches these goals, it saves this much. Set the goals to what is known today to see what
        each rig saves now, on the routes found at the goals. Routing again would at most save a little more.
      </p>
      <div className="flex flex-wrap gap-4">
        <Choice label="Ship" value={ship} onChange={setShip}
          options={data.classes.map((entry, k) => [k, `${entry.name} (${formatted(entry.deadweight, 0)} t)`])} />
        <Choice label="Route from Rotterdam to" value={route} onChange={setRoute}
          options={data.routes.map((entry, k) => [k, entry.label])} />
        <Choice label="Fuel" value={drive} onChange={setDrive}
          options={drives.map((name) => [name, driveLabels[name]])} />
      </div>

      <Guarded what="The results"><Results best={best} drive={drive} rigs={shownRigs(data)} /></Guarded>

      <section className="space-y-4" aria-label="Inputs">
        <div className="sticky top-0 z-20 -mx-2 flex flex-wrap items-center gap-x-4 gap-y-2 bg-paper px-2 py-2">
          <span className="label">The inputs</span>
          <span className="text-sm text-ink-light">
            {changed === 0 ? "all at the paper's values" : `${changed} changed from the paper's values`}
          </span>
          <span className="rule hidden flex-1 sm:block" />
          <button className="button"
            onClick={() => { setChanges(todayInputs(data)); setCargoFactor(paperCargoFactor); }}>
            Goals at what is known today
          </button>
          <button className="button" disabled={changed === 0}
            onClick={() => { setChanges({}); setCargoFactor(paperCargoFactor); }}>
            Back to the paper's inputs
          </button>
        </div>
        <div className="grid gap-6 md:grid-cols-2">
          {inputGroups.map((group) => (
            <fieldset key={group.title} className="space-y-3 rounded-[14px] border-2 border-ink bg-paper p-5">
              <legend className="px-1 font-semibold">{group.title}</legend>
              {group.title === "Kite canopy, tether and launch" && (
                <p className="text-sm text-ink">
                  Canopy price {formatted(values[data.canopy_price.node], 0)} USD/m².
                </p>
              )}
              {offeredControls(data, group.controls).map((control) => (
                <Slider key={control.name} control={control}
                  range={inputRange(data.inputs[control.name], control)}
                  value={changes[control.name] ?? data.inputs[control.name].value}
                  base={data.inputs[control.name].value} onChange={(value) => change(control.name, value)}
                  onReset={() => reset([control.name])} />
              ))}
              {group.title === "Money and time" && cargo && (
                <Slider
                  control={{ name: "cargo", label: `Cargo value (base ${formatted(cargo.value, 0)} USD/t)`, unit: "% of base", scale: 100, step: 5 }}
                  range={[cargo.low / cargo.value, cargo.high / cargo.value]}
                  value={cargoFactor} base={paperCargoFactor} onChange={setCargoFactor}
                  onReset={() => setCargoFactor(paperCargoFactor)} />
              )}
            </fieldset>
          ))}
        </div>
      </section>
      <p className={`rounded-[14px] px-3 py-2 text-sm text-ink ${data.fidelity === "final" ? "bg-ink/5" : "bg-mustard/30"}`}>
        The numbers come from the {data.fidelity} run at commit <Commit hash={data.git_commit} />.
        {data.fidelity !== "final" && " Draft results: coarser routing than a final run's."}
        {siteCommit && siteCommit !== data.git_commit && (
          <> The site is built at commit <Commit hash={siteCommit} />; what this run's data lacks is left out.</>
        )}
      </p>
    </div>
  );
}

function Choice<T extends string | number>(props: {
  label: string;
  value: T;
  onChange: (value: T) => void;
  options: [T, string][];
}) {
  return (
    <label className="flex flex-col text-sm">
      <span className="text-ink">{props.label}</span>
      <select className="rounded-[14px] border border-ink bg-paper px-2 py-1" value={String(props.value)}
        onChange={(event) => {
          const chosen = props.options.find(([value]) => String(value) === event.target.value);
          if (chosen) props.onChange(chosen[0]);
        }}>
        {props.options.map(([value, text]) => <option key={String(value)} value={String(value)}>{text}</option>)}
      </select>
    </label>
  );
}

/** A slider of one input over `range`, marked where it differs from the paper's value `base`, with a reset. */
export function Slider(props: {
  control: InputControl;
  /** lowest and highest value [model units] */
  range: [number, number];
  value: number;
  base: number;
  onChange: (value: number) => void;
  onReset: () => void;
}) {
  const { control } = props;
  const id = useId();
  const moved = differs(props.value, props.base);
  return (
    <div className={`border-l-4 pl-2 text-sm ${moved ? "border-orange" : "border-transparent"}`}>
      <div className="flex flex-wrap items-baseline justify-between gap-x-2">
        <label htmlFor={id}>{control.label}</label>
        <span className="flex items-baseline gap-2">
          {moved && <span className="text-xs text-ink-light">paper {formatted(props.base * control.scale, 3)}</span>}
          <span className={moved ? "font-semibold" : "text-ink-light"}>
            {formatted(props.value * control.scale, 3)} {control.unit}
          </span>
          <button className={`px-1 leading-none ${moved ? "" : "invisible"}`} onClick={props.onReset}
            title="Back to the paper's value" aria-label={`Reset ${control.label} to the paper's value`}>
            ↺
          </button>
        </span>
      </div>
      <input id={id} type="range" className="w-full" min={props.range[0] * control.scale} max={props.range[1] * control.scale}
        step={control.step}
        value={props.value * control.scale}
        onChange={(event) => props.onChange(Number(event.target.value) / control.scale)} />
    </div>
  );
}

function Results({ best, drive, rigs }: { best: Map<string, Outcome>; drive: string; rigs: readonly string[] }) {
  const winner = bestRig(best);
  const bare = best.get("none");
  const ownFuel = drive !== "ammonia" && drive !== "vlsfo";
  return (
    <section className="overflow-x-auto rounded-[14px] border-2 border-ink bg-paper p-5">
      <table className="w-full text-sm [&_td+td]:pl-2 [&_th+th]:pl-2">
        <thead className="text-left text-ink">
          <tr>
            <th className="py-1">Rig</th>
            <th>Best size</th>
            <th className="text-right">Cost [USD per 1000 t·km]</th>
            {ownFuel && <th className="text-right">Saves against the same ship on {driveLabels[drive]}</th>}
            <th className="text-right">{ownFuel ? "on" : "Saves against the same ship on"} e-ammonia</th>
            <th className="text-right">on fuel oil</th>
          </tr>
        </thead>
        <tbody>
          {bare && (
            <tr className="border-t border-ink/20">
              <td className="py-1">No rig</td>
              <td />
              <td className="text-right">{formatted(1000 * bare.cost, 3)}</td>
              {ownFuel && <td className="text-right">–</td>}
              <td className="text-right">{formatted(bare.ammoniaSaving)}&nbsp;%</td>
              <td className="text-right">{formatted(bare.vlsfoSaving)}&nbsp;%</td>
            </tr>
          )}
          {rigs.map((rig) => {
            const outcome = best.get(rig);
            const wins = rig === winner && outcome && outcome.saving > 0;
            return (
              <tr key={rig} className={`border-t border-ink/20 ${wins ? "bg-teal/15 font-semibold" : ""}`}>
                <td className="py-1">
                  <span className="mr-2 inline-block h-3 w-3 rounded-sm" style={{ background: rigColour(rig as PassageDesign["rig"]) }} />
                  {RIG_LABELS[rig as PassageDesign["rig"]]}{wins ? " — best" : ""}
                </td>
                {outcome ? (
                  <>
                    <td>{formatted(outcome.design.area, 0)} m² in {outcome.design.units} unit{outcome.design.units === 1 ? "" : "s"}</td>
                    <td className="text-right">{formatted(1000 * outcome.cost, 3)}</td>
                    {ownFuel && <td className="text-right">{formatted(outcome.saving)}&nbsp;%</td>}
                    <td className="text-right">{formatted(outcome.ammoniaSaving)}&nbsp;%</td>
                    <td className="text-right">{formatted(outcome.vlsfoSaving)}&nbsp;%</td>
                  </>
                ) : (
                  <td colSpan={ownFuel ? 5 : 4} className="text-ink-light">no feasible design</td>
                )}
              </tr>
            );
          })}
        </tbody>
      </table>
      <p className="mt-2 text-xs text-ink-light">
        Each rig at the size that costs least at these inputs, among the sizes the study routed. A saving is the
        drop in cost per tonne-km against the ship without a rig.
      </p>
    </section>
  );
}
