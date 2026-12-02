// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { useState } from "react";
import { formatted } from "../format";
import { GridView } from "../grid/GridView";
import { Guarded } from "../Guarded";
import { moderateChange } from "../inputs";
import { PassageView } from "../passages/PassageView";
import { Select } from "../Select";
import { Section } from "./Section";

/** For the expert: the router's grid, every routed passage of every rig and size, and how far to trust a changed input. */
export function Expert({ routes }: { routes: { name: string; label: string }[] }) {
  const [route, setRoute] = useState(routes[0]?.name);
  return (
    <Section id="method" step="For the expert" scrolls title="The router, its grid and how far to trust a change"
      caption="The corridor each ship is routed through, every passage of every rig and size, and what recosting a changed input leaves out.">
      <div className="space-y-10">
        {routes.length > 1 && (
          <Select label="Route" value={route ?? ""} onChange={setRoute} options={routes.map((entry) => [entry.name, `Rotterdam – ${entry.label}`])} />
        )}
        {route && <Guarded what="The router's grid"><GridView route={route} /></Guarded>}
        <Guarded what="The routes"><PassageView route={route} /></Guarded>
        <Accuracy />
      </div>
    </Section>
  );
}

function Accuracy() {
  return (
    <section className="space-y-2 text-sm">
      <h3 className="text-lg font-semibold">How far to trust a change</h3>
      <p className="max-w-3xl text-ink">
        The explorer keeps each design's voyages as the paper's run routed them and recomputes their cost with the
        model's own cost formulas. The router chose each leg as the cheapest at the paper's inputs, so a moderate change
        of an input moves the cheapest cost, to first order, by just what recosting the same leg gives; routing again
        could save a little more, growing with the square of the change. The explorer therefore offers only inputs that
        change what a voyage costs, not what the ship or a rig can do, each over its range in the paper. Fuel and carbon
        prices also shift the speed the ship picks, so they move at most {formatted(100 * moderateChange, 0)} % from the
        paper's values.
      </p>
    </section>
  );
}
