// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { useEffect, useState } from "react";
import { Commit } from "./Commit";
import { completed, type ExplorerData } from "./explorer";
import { Guarded } from "./Guarded";
import { loadJson } from "./load";
import { resultsRun } from "./paper";
import { usePassageIndex } from "./passages/PassageView";
import { Answer } from "./story/Answer";
import { ExplorerSection } from "./story/Explorer";
import { Expert } from "./story/Expert";
import { Passage } from "./story/Passage";
import { RestsOn } from "./story/RestsOn";
import { Rigs } from "./story/Rigs";
import { Situation } from "./story/Situation";
import { Title } from "./story/Title";
import { WindRoses } from "./story/WindRoses";
import { useOnePagePerGesture } from "./story/paging";
import { Worth } from "./story/Worth";

/** The pages of the story in order, by id, with what the side navigation calls each. */
const sections = [
  ["title", "The question"],
  ["situation", "The situation"],
  ["model", "The rigs"],
  ["wind", "The wind on each route"],
  ["passage", "One passage"],
  ["answer", "The answer"],
  ["worth", "What it is worth"],
  ["rests-on", "How sure"],
  ["explorer", "Try it"],
  ["method", "For the expert"],
] as const;

/** The companion site: the paper's story told in pages that turn one at a time, then the explorer and the method. */
export default function App() {
  const [data, setData] = useState<ExplorerData>();
  const index = usePassageIndex();
  useOnePagePerGesture();
  useEffect(() => {
    loadJson<ExplorerData>("explorer.json").then((loaded) => setData(completed(loaded))).catch(() => undefined);
  }, []);
  return (
    <main className="story">
      <Navigation />
      <Title />
      <Situation data={data} />
      <Guarded what="The rigs"><Rigs data={data} index={index} /></Guarded>
      <Guarded what="The wind on each route"><WindRoses index={index} /></Guarded>
      <Guarded what="The passage"><Passage index={index} /></Guarded>
      <Guarded what="The answer"><Answer data={data} /></Guarded>
      <Guarded what="What the rigs are worth"><Worth /></Guarded>
      <Guarded what="What the answer rests on"><RestsOn data={data} /></Guarded>
      <ExplorerSection data={data} />
      <Expert routes={data?.routes ?? index?.routes ?? []} />
      <Provenance data={data} />
    </main>
  );
}

/** A dot per section down the right edge, the one in view filled, each a link to its section. */
function Navigation() {
  const [current, setCurrent] = useState<string>(sections[0][0]);
  useEffect(() => {
    const observer = new IntersectionObserver((entries) => {
      for (const entry of entries) if (entry.isIntersecting) setCurrent(entry.target.id);
    }, { threshold: 0.5 });
    for (const [id] of sections) {
      const element = document.getElementById(id);
      if (element) observer.observe(element);
    }
    return () => observer.disconnect();
  }, []);
  return (
    <nav aria-label="Sections" className="fixed right-3 top-1/2 z-30 hidden -translate-y-1/2 flex-col gap-3 md:flex">
      {sections.map(([id, title]) => (
        <a key={id} href={`#${id}`} aria-current={current === id ? "true" : undefined}
          className="group flex items-center justify-end gap-2 font-mono text-xs">
          <span className="rounded bg-paper px-1 opacity-0 group-hover:opacity-100 group-focus-visible:opacity-100">{title}</span>
          <span className={`h-3 w-3 rounded-full border-2 border-ink ${current === id ? "bg-ink" : "bg-paper"}`} />
        </a>
      ))}
    </nav>
  );
}

/** Where the numbers come from: the run the paper's results name and the run the site's data come from. */
function Provenance({ data }: { data?: ExplorerData }) {
  const paper = resultsRun();
  return (
    <footer className="story-section border-t-2 border-ink px-4 py-6 font-mono text-xs text-ink-light md:px-12">
      {paper && <p>The paper's numbers: the {paper.fidelity} run at commit <Commit hash={paper.commit} />.</p>}
      {data && <p>The explorer's data: the {data.fidelity} run at commit <Commit hash={data.git_commit} />, {data.weather}.</p>}
      <p>Model output of <a className="underline" href="https://github.com/1-Bart-1/WindShipOpt.jl">WindShipOpt.jl</a>, open source; the paper holds the method and its sources.</p>
    </footer>
  );
}
