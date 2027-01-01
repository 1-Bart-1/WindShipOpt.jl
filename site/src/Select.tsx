// SPDX-FileCopyrightText: 2026 Bart van de Lint
// SPDX-License-Identifier: AGPL-3.0-or-later

/** A drop-down named `label` of the `options`, each a value and its text, with `value` chosen. */
export function Select<Value extends string | number>({ label, value, options, onChange }: {
  label: string; value: Value; options: (readonly [Value, string])[]; onChange: (value: Value) => void;
}) {
  return (
    <label className="grid gap-1">
      <span className="label">{label}</span>
      <select className="rounded-[14px] border-2 border-ink bg-paper px-3 py-1.5" value={value}
        onChange={(event) => onChange(options[event.target.selectedIndex][0])}>
        {options.map(([key, text]) => <option key={key} value={key}>{text}</option>)}
      </select>
    </label>
  );
}
