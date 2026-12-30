# SPDX-FileCopyrightText: 2026 Bart van de Lint
# SPDX-License-Identifier: AGPL-3.0-or-later

"""
    input_extrema(f, start=assumptions; fixed=())

Lowest and highest of `f(inputs)` as the inputs it reads, but those named in `fixed`, run
over their ranges: from `start`, each input in turn goes to its best value on a grid of its
range and its base value, twice over, as one input's best value may hang on the others'.
"""
function input_extrema(f, start=assumptions; fixed=())
    _, names = inputs_read(() -> f(start))
    ranged = [(name, [entry.value; range(entry.low, entry.high; length=9)])
              for (name, entry) in start.entries
              if name in names && name ∉ fixed && entry.low < entry.high]
    return map((argmin, argmax)) do best
        chosen = foldl([ranged; ranged]; init=start) do inputs, (name, values)
            best(f, [with_value(inputs, name, value) for value in values])
        end
        f(chosen)
    end
end
