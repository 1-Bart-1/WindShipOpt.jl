// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { createElement } from "react";
import { renderToStaticMarkup } from "react-dom/server";
import { expect, test } from "vitest";
import { Section } from "./Section";

test("a late page shows its title but builds what carries it only once it comes into view", () => {
  const page = (late: boolean) => renderToStaticMarkup(createElement(Section, { id: "page", step: "1", title: "Title", late, children: "carried" }));
  expect(page(true)).toContain("Title");
  expect(page(true)).not.toContain("carried");
  expect(page(false)).toContain("carried");
});
