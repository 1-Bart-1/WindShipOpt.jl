// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

declare const __SITE_COMMIT__: string | undefined;

/** The commit the site is built at, where git could tell. */
export const siteCommit = __SITE_COMMIT__;

/** The first seven characters of commit `hash`, linked to that commit on GitHub. */
export function Commit({ hash }: { hash: string }) {
  return (
    <a className="underline" href={`https://github.com/1-Bart-1/WindShipOpt.jl/commit/${hash}`}>
      {hash.slice(0, 7)}
    </a>
  );
}
