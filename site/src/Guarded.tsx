// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { Component, type ReactNode } from "react";

/** `children`, or a note naming `what` could not be drawn where they throw, as on data older than the code. */
export class Guarded extends Component<{ what: string; children: ReactNode }, { error?: Error }> {
  state: { error?: Error } = {};

  static getDerivedStateFromError(error: Error) {
    return { error };
  }

  render() {
    if (!this.state.error) return this.props.children;
    return (
      <p className="rounded-[14px] bg-mustard/30 px-3 py-2 text-sm">
        {this.props.what} could not be drawn from this run's data, which may be older than the site: {this.state.error.message}
      </p>
    );
  }
}
