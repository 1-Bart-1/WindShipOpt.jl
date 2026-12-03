// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { useEffect, useRef, useState } from "react";
import { flushSync } from "react-dom";
import { PASSAGE_RATE } from "../passages/caption";
import { Timeline, type PassageIndex } from "../passages/passages";
import { recordVideo, saveFile, VIDEO_FRAME, VIDEO_RATE, videoFrames } from "../passages/video";
import { PassageFigure, Provenance, type PassageFigureProps } from "./PassageFigure";

/** Seconds a video holds the passage's end. */
const HOLD_SECONDS = 2;

/** Resolves once the browser has drawn the next frame. */
const nextFrame = () => new Promise<void>((resolve) => requestAnimationFrame(() => resolve()));

/**
 * The passage of `figure` recorded from departure to arrival as a video titled by `words`, shown as it records over the page,
 * saved as the file `name` once done; `onClose` is told when it is saved, cancelled or failed and closed.
 */
export function PassageVideo({ index, figure, words, name, onClose }: {
  index: PassageIndex;
  figure: Omit<PassageFigureProps, "timeline" | "playing" | "wide" | "recording">;
  words: { title: string; caption: string };
  name: string;
  onClose: () => void;
}) {
  const timeline = useRef(Object.assign(new Timeline(), { rate: PASSAGE_RATE, duration: figure.leg.duration })).current;
  const frame = useRef<HTMLDivElement>(null);
  const area = useRef<HTMLDivElement>(null);
  const scale = useFit(area);
  const [share, setShare] = useState(0);
  const [failure, setFailure] = useState<string>();

  useEffect(() => {
    const abort = new AbortController();
    const count = videoFrames(figure.leg.duration / PASSAGE_RATE, HOLD_SECONDS);
    const show = async (k: number) => {
      flushSync(() => {
        if (k > 0) return timeline.tick(1 / VIDEO_RATE);
        timeline.playing = true;
        timeline.set(0);
      });
      await nextFrame();
    };
    const record = async () => {
      await document.fonts.ready;
      await nextFrame();
      await nextFrame();
      const video = await recordVideo(frame.current!, count, show, setShare, abort.signal);
      if (!video) return;
      saveFile(video, name);
      onClose();
    };
    record().catch((error: Error) => setFailure(error.message));
    return () => abort.abort();
  }, []);

  return (
    <div className="fixed inset-0 z-50 flex flex-col bg-paper-deep/95" role="dialog" aria-label="Saving the passage as a video">
      <div ref={area} className="relative min-h-0 flex-1 overflow-hidden">
        <div className="pointer-events-none absolute left-1/2 top-1/2" style={{ ...VIDEO_FRAME, transform: `translate(-50%, -50%) scale(${scale})` }}>
          <div ref={frame} className="flex flex-col gap-3 bg-paper p-6 text-ink" style={VIDEO_FRAME}>
            <header className="space-y-1">
              <h1 className="text-[40px] leading-[0.95]">{words.title}</h1>
              <p className="text-[17px] leading-snug">{words.caption}</p>
            </header>
            <PassageFigure {...figure} timeline={timeline} playing wide recording />
            <Provenance index={index} />
          </div>
        </div>
      </div>
      <div className="flex flex-wrap items-center gap-4 border-t-2 border-ink bg-paper px-4 py-3 text-sm">
        {failure ? (
          <p className="flex-1">The video could not be made: {failure}.</p>
        ) : (
          <>
            <span className="label">Recording {Math.round(100 * share)} %</span>
            <span className="h-2.5 min-w-[120px] flex-1 rounded-full bg-paper-deep">
              <span className="block h-full rounded-full bg-ink" style={{ width: `${100 * share}%` }} />
            </span>
          </>
        )}
        <button className="button-outline" onClick={onClose}>{failure ? "Close" : "Cancel"}</button>
        <p className="basis-full font-mono text-xs text-ink-light">
          A 1920 × 1080 MP4 at {VIDEO_RATE} frames per second, drawn one frame at a time; keep this tab open until it is saved.
        </p>
      </div>
    </div>
  );
}

/** The scale that fits a video's frame into the element `area`, kept current. */
function useFit(area: React.RefObject<HTMLDivElement | null>) {
  const [scale, setScale] = useState(1);
  useEffect(() => {
    const element = area.current!;
    const observer = new ResizeObserver(() =>
      setScale(Math.min(element.clientWidth / VIDEO_FRAME.width, element.clientHeight / VIDEO_FRAME.height)));
    observer.observe(element);
    return () => observer.disconnect();
  }, [area]);
  return scale;
}
