// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { afterEach, expect, test, vi } from "vitest";
import { loadJson } from "./load";

afterEach(() => vi.unstubAllGlobals());

test("a file is fetched and read once however many pages show it, and fetched again after a failure", async () => {
  const fetched = vi.fn().mockResolvedValueOnce({ ok: false, status: 404 }).mockResolvedValue({ ok: true, json: async () => ({ size: 1 }) });
  vi.stubGlobal("fetch", fetched);
  const read = vi.fn((file: { size: number }) => ({ size: file.size + 1 }));
  await expect(loadJson("route.json", read)).rejects.toThrow("404");
  const pages = await Promise.all([loadJson("route.json", read), loadJson("route.json", read)]);
  expect(pages).toEqual([{ size: 2 }, { size: 2 }]);
  expect(fetched).toHaveBeenCalledTimes(2);
  expect(read).toHaveBeenCalledOnce();
});
