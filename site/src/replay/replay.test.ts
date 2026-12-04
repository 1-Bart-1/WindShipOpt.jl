// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { describe, expect, it } from "vitest";
import type { Leg, PassageDesign, PassageIndex } from "../passages/passages";
import { passageCaption, readSettings, settingsQuery, startHours } from "./replay";

describe("the replay's address", () => {
  it("gives back the settings it was written from", () => {
    const settings = { route: "caribbean", rig: "rotors", departure: 3, direction: "back", frame: "square", rate: 48, autoplay: true, fromDeparture: true, title: "Kites → west" } as const;
    expect(readSettings(settingsQuery(settings))).toEqual(settings);
  });

  it("falls back to the defaults for values it does not offer", () => {
    expect(readSettings("?rig=sails&departure=-1&rate=7&frame=portrait&direction=up")).toEqual({
      route: undefined, rig: "kite", departure: 0, direction: "out", frame: "wide", rate: 24, autoplay: false, fromDeparture: false, title: undefined,
    });
  });
});

describe("the replay's caption", () => {
  const index = { departures: [{ hours: 0, label: "2018-02-15" }], drive: "ammonia" } as unknown as PassageIndex;
  const kite = { rig: "kite", area: 3200, length: 140 } as PassageDesign;

  it("names the ship, its fuel, the kite, where and when it leaves, and the fuel energy the kite saves", () => {
    expect(passageCaption(index, kite, "Guadeloupe", 0, "back", 23.4)).toEqual({
      title: "Guadeloupe → Rotterdam with a towing kite",
      caption: "A 140 m cargo ship on e-ammonia with a 3,200 m² towing kite leaves Guadeloupe on 2018-02-15; the towing kite saves 23 % of the fuel energy the ship burns on this passage without it.",
    });
  });

  it("names the units of a deck rig and their area in all", () => {
    const rotors = { rig: "rotors", area: 800, length: 140, count: 5 } as PassageDesign;
    expect(passageCaption(index, rotors, "Guadeloupe", 0, "out", 31.2)).toEqual({
      title: "Rotterdam → Guadeloupe with Flettner rotors",
      caption: "A 140 m cargo ship on e-ammonia with 5 Flettner rotors of 800 m² in all leaves Rotterdam on 2018-02-15; the Flettner rotors save 31 % of the fuel energy the ship burns on this passage without it.",
    });
  });

  it("names a deck rig of one unit in the singular", () => {
    const wing = { rig: "wings", area: 500, length: 140, count: 1 } as PassageDesign;
    expect(passageCaption(index, wing, "Guadeloupe", 0, "out", 4.4)).toEqual({
      title: "Rotterdam → Guadeloupe with a wing sail",
      caption: "A 140 m cargo ship on e-ammonia with a 500 m² wing sail leaves Rotterdam on 2018-02-15; the wing sail saves 4 % of the fuel energy the ship burns on this passage without it.",
    });
  });

  it("names a fitted area to the square metre", () => {
    const wings = { rig: "wings", area: 2441.40625, length: 140, count: 3 } as PassageDesign;
    expect(passageCaption(index, wings, "Guadeloupe", 0, "out", undefined).caption)
      .toBe("A 140 m cargo ship on e-ammonia with 3 wing sails of 2,441 m² in all leaves Rotterdam on 2018-02-15.");
  });

  it("leaves out what a run older than the page did not record", () => {
    const older = { departures: index.departures } as PassageIndex;
    expect(passageCaption(older, kite, "Guadeloupe", 0, "out", undefined).caption)
      .toBe("A 140 m cargo ship with a 3,200 m² towing kite leaves Rotterdam on 2018-02-15.");
  });
});

describe("where a replay starts", () => {
  const leg = { columns: { t: [0, 100, 300], lat: [0, 0, 0], lon: [0, 0, 0], event: [0, 0, 1] } } as unknown as Leg;
  const settings = readSettings("");

  it("starts a kite's half a day before its first launch, or at departure where asked", () => {
    expect(startHours(leg, settings)).toBe(18);
    expect(startHours(leg, { ...settings, fromDeparture: true })).toBe(0);
  });

  it("starts at departure for a deck rig or a kite never launched", () => {
    expect(startHours(leg, { ...settings, rig: "wings" })).toBe(0);
    expect(startHours({ columns: { ...leg.columns, event: [0, 0, 0] } } as unknown as Leg, settings)).toBe(0);
  });
});
