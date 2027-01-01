// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { afterEach, describe, expect, it, vi } from "vitest";
import { recordVideo, VIDEO_RATE, videoFrames } from "./video";

describe("a video's frames", () => {
  it("show the animation from its start to its end, then hold the end", () => {
    expect(videoFrames(10, 2)).toBe(10 * VIDEO_RATE + 1 + 2 * VIDEO_RATE);
    expect((videoFrames(10.01, 0) - 1) / VIDEO_RATE).toBeGreaterThanOrEqual(10.01);
  });
});

const { cancel, createContext, destroyContext } = vi.hoisted(() => ({ cancel: vi.fn(), createContext: vi.fn(), destroyContext: vi.fn() }));
vi.mock("mediabunny", () => ({
  BufferTarget: class {}, CanvasSource: class {}, Mp4OutputFormat: class {}, getFirstEncodableVideoCodec: async () => "avc",
  Output: class { addVideoTrack() {} async start() {} cancel = cancel; },
}));
vi.mock("modern-screenshot", () => ({ createContext, destroyContext, domToCanvas: vi.fn() }));

describe("a video that fails part way", () => {
  afterEach(() => { vi.unstubAllGlobals(); vi.resetAllMocks(); });
  const record = (show: () => Promise<void>) => {
    vi.stubGlobal("document", { createElement: () => ({ getContext: () => ({}) }) });
    return recordVideo({} as HTMLElement, 1, show, () => undefined, new AbortController().signal);
  };

  it("closes its encoder and frees the page it draws, and says why", async () => {
    createContext.mockResolvedValue("page");
    await expect(record(() => Promise.reject(new Error("lost")))).rejects.toThrow("lost");
    expect(cancel).toHaveBeenCalledOnce();
    expect(destroyContext).toHaveBeenCalledExactlyOnceWith("page");
  });

  it("closes its encoder where the page cannot be read at all", async () => {
    createContext.mockRejectedValue(new Error("unreadable"));
    await expect(record(async () => undefined)).rejects.toThrow("unreadable");
    expect(cancel).toHaveBeenCalledOnce();
    expect(destroyContext).not.toHaveBeenCalled();
  });
});
