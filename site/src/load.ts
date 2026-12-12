// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { useEffect, useState } from "react";

const files = new Map<string, Promise<unknown>>();

async function fetchJson(path: string) {
  const response = await fetch(path);
  if (!response.ok) throw new Error(`${path}: ${response.status}`);
  return response.json();
}

/** The JSON file the site serves at `path`, as `read` turns it: fetched and read once for the whole site, again only after a failure. */
export function loadJson<T>(path: string, read: (file: T) => T = (file) => file): Promise<T> {
  if (!files.has(path)) files.set(path, fetchJson(path).then(read).catch((error) => { files.delete(path); throw error; }));
  return files.get(path) as Promise<T>;
}

/** The file `loadJson` gives for `path` and `read`: undefined while it loads, null where it could not be loaded. */
export function useJson<T>(path: string, read?: (file: T) => T): T | null | undefined {
  const [file, setFile] = useState<T | null>();
  useEffect(() => {
    let current = true;
    setFile(undefined);
    loadJson(path, read).catch(() => null).then((loaded) => { if (current) setFile(loaded); });
    return () => { current = false; };
  }, [path]);
  return file;
}
