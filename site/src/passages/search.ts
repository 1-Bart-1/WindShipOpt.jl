// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

import { figureStyle } from "../paper";

/** Latitudes and longitudes [deg ×100] of places in the order sailed. */
export interface Places {
  lat: number[];
  lon: number[];
}

/** A track the router searched out from `guess`, what an hour is worth as a multiple of what it costs the ship. */
export interface SearchTrack extends Places {
  guess: number;
  /** how much more its passage costs than the one sailed [%], null where the track cannot be sailed */
  excess: number | null;
}

/** How the router found a passage, as passages_data.jl exports it. */
export interface LegSearch {
  /** the guess that led to the passage */
  won: number;
  /** the first track from each guess that found one */
  first: SearchTrack[];
  /** the tracks of the later searches from the guess that won, in order */
  later: SearchTrack[];
  /** the two edges of the sea that the search that found the passage covered */
  band: [Places, Places];
  /** the 10 m wind the passage met around it */
  met_wind: MetWinds;
}

/** The 10 m wind [0.1 m/s] the passage met at places around it. */
export interface MetWinds extends Places {
  east: number[];
  north: number[];
}

/** Least and greatest guess the colours tell apart, as in the paper's figure of the router. */
export const GUESS_RANGE = [1 / 4, 4] as const;

const guessMap = figureStyle.colour_maps.guess;

/** Red, green and blue of `#RRGGBB`. */
const channels = (hex: string) => [1, 3, 5].map((start) => parseInt(hex.slice(start, start + 2), 16));

/** The colour of a track found with `guess`, on a scale where each doubling is as wide. */
export function guessColour(guess: number): string {
  const [low, high] = GUESS_RANGE.map(Math.log2);
  const place = Math.min(Math.max((Math.log2(guess) - low) / (high - low), 0), 1) * (guessMap.length - 1);
  const before = Math.min(Math.floor(place), guessMap.length - 2);
  const [from, to] = [channels(guessMap[before]), channels(guessMap[before + 1])];
  return `rgb(${from.map((value, k) => Math.round(value + (place - before) * (to[k] - value))).join(", ")})`;
}

/** Longitude and latitude [deg] of each of `places`. */
export const placesOf = ({ lat, lon }: Places) => lat.map((each, k): [number, number] => [lon[k] / 100, each / 100]);

/** The outline of the sea between the two edges of `band`, longitude and latitude [deg]. */
export const bandOutline = ([low, high]: LegSearch["band"]) => [...placesOf(low), ...placesOf(high).reverse()];

/** `value` to one decimal, or whole where that is the same. */
const short = (value: number) => String(Math.round(10 * value) / 10);

/** In words, how `search` went from its first guess to the passage. */
export function searchWords({ won, first, later }: LegSearch): string {
  const start = first.find((track) => track.guess === won);
  const worth = won === 1 ? "exactly" : `${short(won)} times`;
  const guessed = `The search that led here guessed an hour to be worth ${worth} what it costs the ship.`;
  if (!start || start.excess === 0) return `${guessed} The first track it found was the cheapest.`;
  const lead = start.excess === null ? "No ship could sail its first track" : `Its first track cost ${short(start.excess)} % more than the passage found`;
  return `${guessed} ${lead}, in ${later.length} more ${later.length === 1 ? "search" : "searches"} near it.`;
}
