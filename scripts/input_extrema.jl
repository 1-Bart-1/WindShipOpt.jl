# SPDX-FileCopyrightText: 2026 Bart van de Lint
# SPDX-License-Identifier: AGPL-3.0-or-later

"""
    input_extrema(f)

Lowest and highest of `f(inputs)` as the inputs it reads run over their ranges: from
`assumptions`, each input in turn goes to its best value on a grid of its range and its base
value, twice over, as one input's best value may hang on the others'.
"""
function input_extrema(f)
    _, names = inputs_read(() -> f(assumptions))
    ranged = [(name, [entry.value; range(entry.low, entry.high; length=9)])
              for (name, entry) in assumptions.entries
              if name in names && entry.low < entry.high]
    return map((argmin, argmax)) do best
        chosen = foldl([ranged; ranged]; init=assumptions) do inputs, (name, values)
            best(f, [with_value(inputs, name, value) for value in values])
        end
        f(chosen)
    end
end
