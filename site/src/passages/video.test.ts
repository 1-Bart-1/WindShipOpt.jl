// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { describe, expect, it } from "vitest";
import { VIDEO_RATE, videoFrames } from "./video";

describe("a video's frames", () => {
  it("show the animation from its start to its end, then hold the end", () => {
    expect(videoFrames(10, 2)).toBe(10 * VIDEO_RATE + 1 + 2 * VIDEO_RATE);
    expect((videoFrames(10.01, 0) - 1) / VIDEO_RATE).toBeGreaterThanOrEqual(10.01);
  });
});
