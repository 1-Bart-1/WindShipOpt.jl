// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { fuelBills, inputOrigin, pricedDrives, type Drive, type ExplorerData, type FuelBill, type Input } from "../explorer";
import { paperInputs } from "../paper";
import { Section } from "./Section";
import { ShipDrawing } from "./ShipDrawing";

/** The spread of CO₂ cuts published studies predict for wind rigs [%], from the review of Huang et al. (2025). */
const publishedCuts = { low: 2, high: 48, source: "Huang et al. 2025, a review of 48 studies" };

/** The fuels a ship without a rig burns today and on the way to zero emissions: its price input and label. */
const fuels = [["vlsfo_price", "Fuel oil (VLSFO), today"], ["e_ammonia_price", "e-ammonia, a zero-emission fuel"]] as const;

/** Lowest and highest of `values`, rounded to `digits` decimals and written as a range. */
function range(values: number[], digits = 0): string {
  const [low, high] = [Math.min(...values), Math.max(...values)].map((value) => value.toFixed(digits));
  return low === high ? low : `${low} to ${high}`;
}

/** The fuel bill of the ship without a rig on each fuel `data` prices, by fuel. */
function bills(data?: ExplorerData): Partial<Record<Drive, FuelBill[]>> {
  if (!data) return {};
  return Object.fromEntries(pricedDrives(data).map((drive) => [drive, fuelBills(data, drive)]));
}

/** How many times its fuel bill on fuel oil a ship without a rig pays on e-ammonia, on each class and route priced on both. */
function billRatios({ vlsfo, ammonia }: Partial<Record<Drive, FuelBill[]>>): number[] {
  if (!vlsfo || !ammonia) return [];
  return ammonia.flatMap(({ design, fuel }) => {
    const oil = vlsfo.find((bill) => bill.design.class === design.class && bill.design.route === design.route);
    return oil ? [fuel / oil.fuel] : [];
  });
}

/** The situation: a ship without a rig, what its fuel costs now and on e-ammonia, its share of the bill, and how far apart published savings lie. */
export function Situation({ data }: { data?: ExplorerData }) {
  const prices = fuels.map(([name, label]) => ({ label, input: paperInputs[name] as Input }));
  const [oil, ammonia] = prices.map(({ input }) => input.value);
  const fuelBill = bills(data);
  const ratios = billRatios(fuelBill);
  return (
    <Section id="situation" step="The situation" grows
      title={`Zero-emission fuel makes a ship's fuel bill ${ratios.length ? `${range(ratios, 1)} times ` : ""}larger`}
      caption={<>To reach net zero, ships turn to fuels without fossil carbon such as e-ammonia, at about {Math.round(ammonia / oil)} times
        the price of fuel oil for the same energy, and less where fuel oil pays the EU's carbon price. On it a ship sails slower
        and burns less, so its fuel bill grows less than the price. Wind can pay part of that bill.</>}>
      <div className="grid min-h-0 flex-1 content-center gap-6 md:grid-cols-[3fr_2fr] md:gap-12">
        <figure className="flex min-h-0 flex-col gap-3">
          <ShipDrawing rig="none" className="mx-auto mb-2 max-h-[22svh] w-full max-w-xl md:mb-4 md:max-h-[34svh]" />
          <figcaption className="label">What its fuel costs, per gigajoule of energy</figcaption>
          <FuelBars prices={prices} />
          <FuelShares bills={fuelBill} />
        </figure>
        <PublishedCuts />
      </div>
    </Section>
  );
}

/** One bar per fuel on a common scale, its paper value written large and its range drawn as a whisker. */
function FuelBars({ prices }: { prices: { label: string; input: Input }[] }) {
  const top = Math.max(...prices.map(({ input }) => input.high));
  const at = (value: number) => `${(100 * value) / top}%`;
  return (
    <dl className="grid grid-cols-[auto_1fr] items-center gap-x-4 gap-y-3">
      {prices.map(({ label, input }, k) => (
        <div key={label} className="contents">
          <dd className="w-24 text-right font-display text-4xl leading-none md:w-36 md:text-6xl">
            {Math.round(input.value)}<span className="text-sm md:text-lg"> USD</span>
          </dd>
          <div className="space-y-1">
            <div className="relative h-5 md:h-7">
              <div className={`absolute inset-y-0 left-0 rounded-r-md ${k ? "bg-orange" : "bg-ink"}`} style={{ width: at(input.value) }} />
              <div className="absolute top-1/2 h-0.5 -translate-y-1/2 bg-ink" style={{ left: at(input.low), width: `calc(${at(input.high)} - ${at(input.low)})` }} />
              <div className="absolute inset-y-1 w-0.5 bg-ink" style={{ left: at(input.high) }} />
            </div>
            <dt className="text-xs md:text-sm">
              {label}, {Math.round(input.low)} to {Math.round(input.high)}
              {inputOrigin(input) && <span className="text-ink-light"> · {inputOrigin(input)}</span>}
            </dt>
          </div>
        </div>
      ))}
    </dl>
  );
}

/** What share of the cost of carrying cargo on a ship without a rig goes on fuel, on each fuel the run priced. */
function FuelShares({ bills }: { bills: Partial<Record<Drive, FuelBill[]>> }) {
  const text = (each?: FuelBill[]) => each && `${range(each.map(({ cost, fuel }) => (100 * fuel) / cost))} %`;
  const [oil, ammonia] = [text(bills.vlsfo), text(bills.ammonia)];
  if (!oil && !ammonia) return null;
  return (
    <p className="text-sm md:text-base">
      Fuel is {oil && <><strong>{oil}</strong> of the cost of carrying the cargo on fuel oil</>}
      {oil && ammonia && " and "}
      {ammonia && <><strong>{ammonia}</strong> on e-ammonia</>}, over the ships and routes compared.{" "}
      <span className="text-ink-light">Model output.</span>
    </p>
  );
}

/** The spread of CO₂ cuts published studies predict, as one range on a scale from nothing to half. */
function PublishedCuts() {
  const { low, high, source } = publishedCuts;
  return (
    <figure className="space-y-3 self-center">
      <figcaption className="label">What published studies predict a wind rig cuts from a ship's CO₂</figcaption>
      <div className="relative h-10 rounded-full bg-paper-deep md:h-12" role="img" aria-label={`${low} to ${high} % of a ship's CO₂`}>
        <div className="absolute inset-y-2 rounded-full bg-ink-light" style={{ left: `${low * 2}%`, width: `${(high - low) * 2}%` }} />
        <span className="absolute -bottom-6 whitespace-nowrap font-mono text-sm" style={{ left: `${low * 2}%` }}>{low} %</span>
        <span className="absolute -bottom-6 -translate-x-full whitespace-nowrap font-mono text-sm" style={{ left: `${high * 2}%` }}>{high} %</span>
      </div>
      <p className="pt-6 text-sm">
        Nearly all predicted, with few rigs measured at sea, and counted in fuel or CO₂ rather than money, on different ships,
        routes and methods. A shipowner cannot tell from them which rig to fit to which ship, or what it would save.
      </p>
      <p className="text-xs text-ink-light">{source}.</p>
    </figure>
  );
}
