# SPDX-FileCopyrightText: 2026 Bart van de Lint
# SPDX-License-Identifier: AGPL-3.0-or-later

# Table steps of the paper, written as LaTeX to paper/sections/: the inputs of
# data/assumptions.yaml and the development study, the ship classes from
# data/ship_classes.csv, the payback of each rig, the goals and what
# missing one costs, and the numbers the abstracts state. Included by paper.jl.

"""
    write_whole(write, path)

Write to `path` what `write(io)` prints, once it has printed all of it, so a step that
fails part way leaves the file it had.
"""
function write_whole(write, path)
    buffer = IOBuffer()
    write(buffer)
    Base.write(path, take!(buffer))
end

"""
    write_numbers(name, numbers, draft)

Write each `name => text` of `numbers` as a [`number_macro`](@ref) to paper/sections/`name`,
marked at draft fidelity when `draft` is true.
"""
write_numbers(name, numbers, draft) = write_whole(joinpath(sections, name)) do io
    for (macro_name, text) in numbers
        print(io, number_macro(macro_name, text, draft))
    end
end

"""
    whole_number(x)

Text of `x` rounded to a whole number, halves away from zero, never "-0".
"""
whole_number(x) = string(round(Int, x, RoundNearestTiesAway))

"`value` rounded as an estimate is written, to two significant digits"
rounded_estimate(value) = round(value; sigdigits=2)

"`value` as an estimate is written: to two significant digits, both shown"
function estimate_text(value)
    rounded = rounded_estimate(value)
    iszero(rounded) && return "0"
    return @sprintf("%.*f", max(0, 1 - floor(Int, log10(abs(rounded)))), rounded)
end

"`text` with its leading hyphen set as `minus`, by default the one the axes print"
typeset_minus(text, minus="−") = replace(text, r"^-" => minus)

"""
    whole_points(x)

Text of `x` [points] in whole points with the unit, "less than 1 point" below a half.
"""
function whole_points(x)
    points = whole_number(x)
    points == "0" && return "less than 1 point"
    return string(points, points in ("1", "-1") ? " point" : " points")
end

"""
    one_decimal(x)

Text of `x` rounded to one decimal, never "-0.0".
"""
one_decimal(x) = @sprintf("%.1f", round(x; digits=1) + 0.0)

"""
    two_digits(x)

`x` rounded to two significant digits, as LaTeX.
"""
function two_digits(x)
    x == 0 && return "0"
    rounded = round(x; sigdigits=2)
    decimals = max(0, 1 - floor(Int, log10(abs(rounded))))
    return @sprintf("\\num{%.*f}", decimals, rounded)
end

"""
    latex_escape(text)

`text` with the characters LaTeX treats specially escaped and powers set as superscripts.
"""
latex_escape(text) = replace(text, "\\" => "\\textbackslash{}", "&" => "\\&", "%" => "\\%",
    "\$" => "\\\$", "#" => "\\#", "_" => "\\_", "~" => "\\textasciitilde{}",
    ">=" => "\\ensuremath{\\geq}", "<=" => "\\ensuremath{\\leq}", ">" => "\\textgreater{}",
    "<" => "\\textless{}", r"\^(-?\d+(?:\.\d+)?)" => s"\\textsuperscript{\1}", "^" => "\\^{}")

"""
citation in a source note: a bracketed group of `@key, locator` parts, or a bare `@key`
with an optional locator in brackets after it, `@key [locator]`
"""
citation = r"\[(@[^\]]*)\]|@([A-Za-z0-9_-]+)(?: \[([^\]@]*)\])?"

"""
    cited_note(note)

Source `note` for LaTeX: the text typeset by [`latex_prose`](@ref), a bracketed group
`[@key, locator; @key]` set in parentheses as `\\citealp` citations and a bare `@key` as
`\\citet{key}`, or `\\citet[locator]{key}` as `@key [locator]`.
"""
function cited_note(note)
    parts = String[]
    start = 1
    for found in eachmatch(citation, note)
        push!(parts, latex_prose(note[start:prevind(note, found.offset)]))
        push!(parts, isnothing(found[1]) ? author_citation(found[2], found[3]) :
                     string("(", join(cite_part.(split(found[1], ";")), "; "), ")"))
        start = found.offset + ncodeunits(found.match)
    end
    push!(parts, latex_prose(note[start:end]))
    return join(parts)
end

"`\\citet` of `key`, with `locator` where it is not nothing"
author_citation(key, locator) = isnothing(locator) ? string("\\citet{", key, "}") :
                                string("\\citet[", latex_escape(locator), "]{", key, "}")

"""
    cite_part(part)

`\\citealp` of one `@key` or `@key, locator` part of a bracketed citation group.
"""
function cite_part(part)
    found = match(r"^\s*@([A-Za-z0-9_:-]+)\s*(?:,\s*(.*?))?\s*$", part)
    isnothing(found) && error("citation part \"$part\" is not `@key` or `@key, locator`")
    key, locator = found
    isnothing(locator) && return string("\\citealp{", key, "}")
    return string("\\citealp[", latex_escape(locator), "]{", key, "}")
end

"""
    latex_prose(text)

Plain-text source note `text` escaped and typeset: about for `~`, en dashes in ranges,
minus and times signs, [`prose_number`](@ref)s, subscripts, degrees Celsius, the paper's \$C_B\$ and
TEU, and page numbers and numbers with their unit unbroken.
"""
function latex_prose(text)
    text = replace(latex_escape(replace(text, "~" => "about ")),
        r"\d{1,3}(,\d{3})+(?!\d)|(?<![\w.,-])\d{5,}(?=\+|-\d{5,}\b)|(?<=\d-)\d{5,}\b" =>
            prose_number)
    return replace(text,
        r"(?<![\w-])(\d+(?:\.\d+)?)-(?=\d+(?:\.\d+)?(?![\w-]))" => s"\1--",
        r"(?<![\w-])([A-Z])-(?=[A-Z](?![\w-]))" => s"\1--",
        r"(^|[\s(=])-(?=\d)" => s"\1\\ensuremath{-}",
        r"(\d) - (?=\d)" => s"\1 \\ensuremath{-} ",
        r"(\w)\*(?=\w)" => s"\1\\ensuremath{\\times}",
        r"(\S) x (?=\d)" => s"\1 \\ensuremath{\\times} ",
        r"\b([A-Za-z])\\_([A-Za-z]+)\b" => s"\\ensuremath{\1_\\mathrm{\2}}",
        r"\bFn\b" => "\\ensuremath{F_n}",
        r"(\d) C(?![\w\\])" => s"\1\\,\\si{\\degreeCelsius}",
        r"(\d) \\%" => s"\1\\,\\%", r"\bp\. (?=\d)" => "p.~",
        r"\bCb\b" => "\\ensuremath{C_B}", r"\bteu\b" => "TEU",
        r"(\d\}?) (?=(m|t|kn|kW|MW|TEU|CEU|dwt|GT)\b)" => s"\1~")
end

"""
    prose_number(number)

`number`, written with thousands commas, as a source note prints it: in
[`digit_groups`](@ref), and in braces where it has four digits, so that it never reads
as a year.
"""
function prose_number(number)
    grouped = digit_groups(number)
    return occursin("\\,", grouped) ? grouped : string("\\num{", grouped, "}")
end

"a number written with thousands commas, regrouped as the paper's numbers are"
function digit_groups(number)
    digits = replace(number, "," => "")
    length(digits) <= 4 && return digits
    groups = Iterators.partition(reverse(digits), 3)
    return join(reverse([reverse(join(group)) for group in groups]), "\\,")
end

"""
    latex_number(value)

`value` as a siunitx number, whole numbers below a million without a decimal point.
"""
latex_number(value) = string("\\num{", isinteger(value) && abs(value) < 1e6 ? Int(value) :
    value, "}")

"""
    input_tables()

Write every input, sorted by name, to paper/sections/input_tables.tex as one longtable
with value, range, unit and source.
"""
function input_tables()
    ragged = ">{\\raggedright\\arraybackslash}"
    write_whole(joinpath(sections, "input_tables.tex")) do io
        println(io, "\\begin{longtable}{@{}", ragged, "p{3.4cm}rr", ragged, "p{1.4cm}",
            ragged, "p{5.8cm}@{}}")
        println(io, "\\caption{Every input: its base value, its range where data give ",
            "one, unit and source, with the appendix that derives it where one does. ",
            "\\textsuperscript{e}~The authors' estimate, with no range. The published ",
            "code gives the full reasoning behind each value.}\n\\label{tab:inputs}\\\\")
        println(io, input_header, "\n\\endfirsthead")
        println(io, "\\multicolumn{5}{@{}l}{\\cref{tab:inputs} (continued)}\\\\")
        println(io, input_header, "\n\\endhead\n\\bottomrule\n\\endfoot")
        for (name, entry) in sort!(collect(branch_assumptions(:inputs).entries); by=first)
            write_input_row(io, entry, name)
        end
        println(io, "\\end{longtable}")
    end
end

"header row of the input table"
input_header = "\\toprule\nInput & Value & Range & Unit & Source \\\\\n\\midrule"

"words of an input's name printed otherwise in the input table"
input_words = Dict("e" => "e-", "teu" => "TEU", "ceu" => "CEU", "usd" => "USD",
    "eur" => "EUR", "ets" => "EU ETS", "vlsfo" => "VLSFO", "holtrop" => "Holtrop",
    "froude" => "Froude", "uv" => "UV")

"""
    input_label(name)

Name of the input `name` as the input table prints it, in words rather than as a key, with
the rigid kite's prefix as "rigid kite" and the leading-edge inflatable kite's as
"LEI kite".
"""
function input_label(name)
    label = replace(join([get(input_words, word, word)
                          for word in split(string(name), "_")], " "), "e- " => "e-")
    return replace(label, r"^rigid " => "rigid kite ", r"^lei " => "LEI kite ")
end

"the appendix section, by its label, that derives each input which has one"
input_derivations = Dict(
    :waterline_length_ratio => "sec:det_ships",
    :propeller_diameter_ratio => "sec:det_ships", :part_load_penalty => "sec:det_ships",
    :source_sea_margin => "app:calm_calibration",
    :wing_abreast_loss => "sec:det_deck", :deck_length_fraction => "sec:det_deck",
    :rotor_abreast_loss => "sec:det_deck",
    (Symbol(unit, :_, name) => "app:size_laws" for unit in (:wing, :rotor, :suction)
     for name in (:mass_exponent, :reference_height))...,
    :rotor_unit_cost => "sec:val_cost", :rotor_cost_per_area => "sec:val_cost",
    :rigid_mass => "sec:det_rigid", :rigid_mass_exponent => "sec:det_rigid",
    :rigid_hover_power_per_mass => "sec:det_rigid",
    :rigid_drag => "sec:det_rigid", :rigid_min_turn_radius => "sec:det_rigid",
    :rigid_tether_length_ratio => "sec:det_rigid",
    :rigid_hover_max_wave_height => "sec:det_rigid",
    :rigid_structure_cost => "sec:det_rigid",
    :rigid_bought_mass_fraction => "sec:det_rigid",
    :rigid_tether_price => "sec:det_rigid",
    :rigid_tether_mass_per_force_length => "sec:det_rigid",
    :rigid_upkeep_per_area => "sec:det_rigid",
    (name => "sec:det_lei" for name in (:lei_flight_drag, :lei_tube_mass,
        :lei_tube_surface, :lei_max_force_per_area))...,
    :single_skin_glide_factor => "sec:det_single", :single_skin_line_ratio => "sec:det_single",
    :tether_stress => "sec:det_kite", :tether_length_ratio => "sec:det_kite",
    :kite_turn_loss_radius => "sec:det_kite", :control_unit_mass_per_force => "sec:det_kite",
    :kite_flight_drag => "sec:det_kite", :kite_landing_max_wind => "sec:det_kite",
    :kite_launch_sea_wind => "sec:det_kite", :kite_launch_max_wind => "sec:det_kite",
    :kite_max_wind => "sec:det_kite",
    :canopy_life => "sec:det_canopy_life",
    :canopy_rib_cloth_ratio => "app:canopy_cells",
    :canopy_chord_cells => "app:canopy_cells",
    (name => "sec:cloth_check" for name in (:canopy_skin_radius_ratio,
        :canopy_leading_edge_pressure_ratio, :canopy_cloth_uv_loss,
        :canopy_cloth_margin))...,
    :canopy_load_path_mass => "app:canopy_mass",
    :canopy_fabric_cost => "app:canopy_price",
    :kite_aspect_ratio => "app:kite_aspect",
    :kite_launch_min_wind => "sec:det_min_wind",
    :kite_launch_loss_probability => "app:launch_loss",
    :tether_lifetime => "app:tether_life",
    :cargo_per_teu => "app:cargo_units", :teu_tare_mass => "app:cargo_units",
    :empty_container_share => "app:cargo_units", :teu_volume => "app:cargo_units",
    :cargo_per_ceu => "app:cargo_units", :ceu_volume => "app:cargo_units")

"""
    write_input_row(io, entry, name)

One row of the input table: name, base value marked where it is an estimate, range where
it has one, unit and the source line, pointing to the appendix of
[`input_derivations`](@ref) that derives it where one does.
"""
function write_input_row(io, entry, name)
    unit = strip(entry.unit, '"')
    derivation = haskey(input_derivations, name) ?
                 string("; \\cref{", input_derivations[name], "}") : ""
    range = entry.low == entry.high ? "" :
            string(latex_number(entry.low), "--", latex_number(entry.high))
    mark = entry.estimate ? "\\textsuperscript{e}" : ""
    println(io, latex_escape(uppercasefirst(input_label(name))), " & ",
        latex_number(entry.value), mark, " & ", range, " & ",
        unit == "-" ? "--" : latex_escape(unit), " & ", cited_note(entry.source),
        derivation, " \\\\")
end

"""
    sensitivity_saving(table, ship, rig, input, bound; column="cost")

Saving [%] in `column` per tonne-km of `rig` on `ship` with `input` at `bound` in the
development study `table`, against the same ship without a rig at the same bound; `NaN`
where a trip is missing.
"""
function sensitivity_saving(table, ship, rig, input, bound; column="cost")
    with_rig = study_values(table, column, ship, rig, input, bound)
    bare = study_values(table, column, ship, "none", input, bound)
    (isempty(with_rig) || isempty(bare)) && return NaN
    return percent_saving(only(with_rig), only(bare))
end

"the values of `column` of `rig` on `ship` with `input` at `bound` in the development study"
study_values(table, column, ship, rig, input, bound) =
    table[column][rows(table, "ship" => ship, "rig" => rig, "input" => input,
        "bound" => bound)]

"""
    bound_changes(table, ship, rig, input; column="cost")

Change of the saving of `rig` on `ship` in `column`, in points against the base inputs,
with `input` at its low and at its high bound.
"""
function bound_changes(table, ship, rig, input; column="cost")
    base = sensitivity_saving(table, ship, rig, "none", "value"; column)
    return (sensitivity_saving(table, ship, rig, input, "low"; column) - base,
        sensitivity_saving(table, ship, rig, input, "high"; column) - base)
end

"""
    lever_rigs(entry)

The rigs whose saving an entry of [`development_inputs`](@ref) moves.
"""
lever_rigs(entry) = entry.rig in rig_names ? (entry.rig,) :
                    entry.rig == "soft kites" ? ("kite", "lei") :
                    entry.rig == "deck rigs" ? deck_rig_names : rig_names

"""
    lever_gain_loss(table, ship, entry; column="cost")

Largest rise and largest fall [points] of a saving in `column` on `ship` at either bound
of the development `entry`, over its rigs with both trips, zero where a side moves no rig
that way; `NaN` for both where no rig has both trips.
"""
function lever_gain_loss(table, ship, entry; column="cost")
    changes = [bound_changes(table, ship, rig, string(entry.input); column)
               for rig in lever_rigs(entry)]
    complete = filter(pair -> all(isfinite, pair), changes)
    isempty(complete) && return (NaN, NaN)
    return max(0.0, maximum(maximum, complete)), min(0.0, minimum(minimum, complete))
end

"a change in points with its sign, as LaTeX; no sign where it rounds to zero"
function signed_points(change)
    abs(change) < 0.05 && return "0.0"
    return typeset_minus(@sprintf("%+.1f", change), "\$-\$")
end

"""
    effect_cell((gain, loss); moved=false)

The LaTeX cell of a gain and a loss in points, dashes without trips; marked to be confirmed
in a draft run or where its input `moved` since the run.
"""
function effect_cell((gain, loss); moved=false)
    isnan(gain) && return "--"
    text = string(signed_points(gain), "/", signed_points(loss))
    return paper_run.fidelity == :final && !moved ? text : "\\tbd{$text}"
end

"heading of each group of the development table, by the rig of its inputs"
development_groups = ["soft kites" => "Both soft kites", "kite" => "Kite",
    "lei" => "LEI kite", "wings" => "Wing sails", "rotors" => "Rotors",
    "suction" => "Suction sails", "vtol" => "VTOL kite", "deck rigs" => "Deck rigs",
    "every rig" => "Every rig",
    "condition" => "Conditions"]

"""
    development_table()

Write [`development_inputs`](@ref) by rig to paper/sections/development_table.tex: value,
range, the gain and the loss of the cost saving on each ship, the largest gain and loss of
the CO2 saving, and the reason the input is in the study.
"""
function development_table()
    table = read_table(data_file("sensitivity.csv"))
    ships = unique(table["ship"])
    step = data_step("sensitivity.csv", "sensitivity")
    moved = Symbol.(union(changed_inputs(step, branch_assumptions(:sensitivity)),
        moved_ranges(step)))
    ragged = ">{\\raggedright\\arraybackslash}"
    write_whole(joinpath(sections, "development_table.tex")) do io
        println(io, "\\begin{longtable}{@{}", ragged, "p{2.5cm}", ragged, "p{2.6cm}rrrr",
            ragged, "p{3.4cm}@{}}")
        println(io, "\\caption{\\stale{sensitivity}{} The inputs of the development study ",
            "by the rig whose developer can change them: base value and range; the gain ",
            "of a rig's saving at the better end of the range and its loss at the worse ",
            "end, in percentage points, in cost per tonne-km on each ship and the largest ",
            "of each in CO\\textsubscript{2} per tonne-km over the ships; and why the input ",
            "is in the study. Each range comes from data, or for a goal (g) from what ",
            "is known today; inputs that are the authors' estimates have no range and ",
            "are not in the study. Values to two digits, and the gains and losses model ",
            "output, to a tenth of a point, in red where the study took another base ",
            "value or range of its input; ",
            "\\cref{tab:goals} gives what is known today against each goal. ",
            "\\savingerror}\n",
            "\\label{tab:development}\\\\")
        header = string("\\toprule\n & & \\multicolumn{3}{c}{Cost saving} & & \\\\\n",
            "\\cmidrule(lr){3-5}\nInput & Value (range) & ",
            join(short_ship.(ships), " & "),
            " & CO\\textsubscript{2} & Why \\\\\n\\midrule")
        println(io, header, "\n\\endfirsthead")
        println(io, "\\multicolumn{7}{@{}l}{\\cref{tab:development} (continued)}\\\\")
        println(io, header, "\n\\endhead\n\\bottomrule\n\\endfoot")
        for (rig, heading) in development_groups
            rig == first(first(development_groups)) || println(io, "\\addlinespace")
            println(io, "\\multicolumn{7}{@{}l}{\\textit{", heading, "}}\\\\*")
            for entry in filter(entry -> entry.rig == rig, development_inputs)
                write_lever_row(io, table, ships, entry, moved)
            end
        end
        println(io, "\\end{longtable}")
    end
end

"""
    write_lever_row(io, table, ships, entry, moved)

One row of the development table, its cells marked where an input it varies is one of
`moved`.
"""
function write_lever_row(io, table, ships, entry, moved)
    marked = !isdisjoint(input_members(entry.input), moved)
    carbons = [lever_gain_loss(table, ship, entry; column="carbon") for ship in ships]
    carbon = (maximum(first, carbons), minimum(last, carbons))
    cells = [effect_cell(lever_gain_loss(table, ship, entry); moved=marked)
             for ship in ships]
    println(io, uppercasefirst(entry.label), " & ", range_cell(entry.input), " & ",
        join(cells, " & "), " & ", effect_cell(carbon; moved=marked), " & ", entry.reason,
        " \\\\")
end

"""
    range_cell(input)

The development table's cell of the base value and range of `input` to two digits with its
unit, marked where it is a goal, that of every assumption one of [`joint_inputs`](@ref)
moves where they share it, else how many it moves.
"""
function range_cell(input)
    members = input_members(input)
    ranges = unique((entry.value, entry.low, entry.high, entry.unit)
                    for entry in getindex.(Ref(assumptions.entries), members))
    length(ranges) == 1 ||
        return string(length(members), " inputs, \\cref{tab:inputs}")
    input = first(members)
    assumption = assumptions.entries[input]
    unit = strip(assumption.unit, '"')
    estimates = latex_number.(rounded_estimate.((assumption.value, assumption.low,
        assumption.high)))
    goal = is_goal(assumption) ? "\\textsuperscript{g}" : ""
    return string(estimates[1], goal, " (", estimates[2], "--", estimates[3], ")",
        unit == "-" ? "" : string(" ", latex_escape(unit)))
end

"""
    share_costs(table, ship, rig)

The shares out of service [-] and costs per tonne-km of `rig` on `ship` in the availability
`table`, ascending in the share.
"""
function share_costs(table, ship, rig)
    picked = rows(table, "ship" => ship, "rig" => rig)
    order = sortperm(table["share"][picked])
    return table["share"][picked][order], table["cost"][picked][order]
end

"cost per tonne-km of `ship` without a rig in the goal_sizes.csv `table`"
bare_cost(table, ship) = only(table["cost"][rows(table, "ship" => ship, "rig" => "none")])

"cost per tonne-km at `share` of the (shares, costs) `curve` of [`share_costs`](@ref)"
curve_cost((shares, costs), share) = costs[findfirst(≈(share), shares)]

"value of the input `name` in years with its range, as a table cell"
years(name) = string(@sprintf("%.0f years", assumptions[name]), " ", input_range(name))

"the range from `low` to `high` as estimates, in brackets"
range_text(low, high) = string("(", estimate_text(low), " to ", estimate_text(high), ")")

"the range of the input `name`, `scale` times its bounds as estimates, in brackets"
input_range(name; scale=1) = range_text(scale * assumptions.entries[name].low,
    scale * assumptions.entries[name].high)

"the chance of a kite lost per launch at `bound` as one in so many launches, in LaTeX"
one_in_text(bound) = @sprintf("1 in \\num{%s}",
    estimate_text(1 / getfield(assumptions.entries[:kite_launch_loss_probability], bound)))

"share of time each rig is out of service at its goal, the same for all [-]"
out_of_service_goal() = only(unique(assumptions[Symbol(out_of_service_inputs[rig])]
                                    for rig in rig_names))

"""
    goal_rows()

The goals behind the results as (goal, rigs, value, what is known today), each value and
each value known today read from the input that holds it.
"""
function goal_rows()
    life = assumptions.entries[:canopy_life]
    canopy = @sprintf("\\num{%.0f} h (\\numrange{%.0f}{%.0f}) at %.0f g/m\$^2\$",
        life.value, life.low, life.high, assumptions[:canopy_cloth_weight])
    service = @sprintf("%.0f\\,\\%% (deck rigs %s)", 100out_of_service_goal(),
        input_range(:deck_rig_out_of_service; scale=100)[2:(end - 1)])
    loss = one_in_text(:value)
    crew = string("USD~", estimate_text(assumptions[:kite_cycle_crew_cost]), " per cycle")
    life_today = string("\\num{", estimate_text(life.today), "} h, our estimate: none ",
        "published for a ship kite; polyester sails last ", estimate_text(life.low), " to ",
        estimate_text(life.high), " h; small kites expected 100 to \\num{1000} h")
    service_today = @sprintf("kite %.0f\\,\\%%, our estimate, as none has a record; %s",
        100assumptions.entries[:kite_out_of_service].today,
        @sprintf("deck rigs %.0f\\,\\%%, one rotor operator's record",
            100assumptions.entries[:deck_rig_out_of_service].today))
    return [("Canopy life", "kite", canopy, life_today),
        ("Rig life", "wings, suction sails", years(:wing_lifetime),
            "wing sails' stated design life; about 2 years on record"),
        ("Rig life", "rotors", years(:rotor_lifetime),
            "stated design life; about 8 years on record"),
        ("Out of service", "all", service, service_today),
        ("Unit lost", "wings, rotors, suction sails", "none",
            "none reported, and no duty to report one"),
        ("Kite lost per launch", "kite", loss,
            "no loss count published; SkySails' flights show at best $(one_in_text(:today))"),
        ("Launch and landing crew", "kite", crew,
            "an estimate, not a goal: no source gives crew time per launch")]
end

"""
    rotor_prices()

Each price paid or quoted for one Flettner rotor in `data/rotor_prices.csv`: its `kind`,
`year`, `height` and `diameter` [m], `price` in `currency`, whether it includes installation
on the ship (`installed`) and a rotor that folds or tilts (`retractable`), the consumer
price index `hicp` of its year and its `source`.
"""
rotor_prices() = [(; row..., year=Int(row.year), installed=row.installed == "true",
                      retractable=row.retractable == "true")
                  for row in read_rows(joinpath(pkgdir(WindShipOpt), "data",
                      "rotor_prices.csv"))]

"`price` [USD] of a [`rotor_prices`](@ref) row in today's money, from euros and by the
price index"
function today_price(price, assumptions)
    rate = price.currency == "EUR" ? assumptions[:usd_per_eur] : 1.0
    return rate * price.price * assumptions[:hicp_today] / price.hicp
end

"""
    bottom_up_price(price, assumptions)

Price [USD] the model gives the one rotor on deck that the [`rotor_prices`](@ref) row
`price` is for, at the `rotor_built_units`-th unit its build-up gives: its
`rig_price_parts` times the market price factor, without installation where `price` leaves
it out and with the retractable rig premium where it folds or tilts.
"""
function bottom_up_price(price, inputs)
    assumptions = with_value(inputs, :production_unit, inputs[:rotor_built_units])
    # only its size and the loads its limits set enter its price, not where it stands
    rotor = WindShipOpt.RotorRig(; count=1, columns=1, price.height, price.diameter,
        foot_height=0.0, centre_position=0.0, column_offset=0.0,
        max_wind=assumptions[:rotor_max_wind],
        max_surface_speed=assumptions[:rotor_max_surface_speed],
        lift_factor=assumptions[:rotor_lift_factor], interference_factor=1.0)
    parts = WindShipOpt.rig_price_parts(rotor, assumptions)
    cost = price.installed ? sum(parts) : sum(parts) - parts.installation
    premium = price.retractable ? 1 + assumptions[:retractable_rig_premium] : 1.0
    return assumptions[:market_price_factor] * premium * cost
end

"""
    rotor_prices_table()

Write each rotor price of `data/rotor_prices.csv` to paper/sections/rotor_prices_table.tex:
its unit, price in today's money, bottom-up price of the same unit, the price over it, and
the source of the price.
"""
function rotor_prices_table()
    ragged = ">{\\raggedright\\arraybackslash}"
    write_whole(joinpath(sections, "rotor_prices_table.tex")) do io
        println(io, "\\begin{tabular}{@{}llrrr", ragged, "p{4.2cm}@{}}\n\\toprule")
        println(io, "Kind & Rotor & USD k & Build-up & Ratio & Source \\\\\n\\midrule")
        for price in rotor_prices()
            paid = today_price(price, assumptions)
            built = bottom_up_price(price, assumptions)
            println(io, price.kind, " ", price.year, " & ",
                @sprintf("%.0f\\,m \\texttimes{} %.0f\\,m", price.height, price.diameter),
                " & ", latex_number(round(paid / 1e3)), " & ",
                latex_number(round(built / 1e3)), @sprintf(" & %.2f & ", paid / built),
                price_citation(price), " \\\\")
        end
        println(io, "\\bottomrule\n\\end{tabular}")
    end
end

"citation of the source of `price` itself, the first citation group of its source note"
price_citation(price) = join(cite_part.(split(
    match(r"\[([^\]]*)\]", price.source).captures[1], ';')), "; ")

"""
    goals_table()

Write the [`goal_rows`](@ref) to paper/sections/goals_table.tex.
"""
function goals_table()
    write_whole(joinpath(sections, "goals_table.tex")) do io
        columns = join(">{\\raggedright\\arraybackslash}p{$(width)\\textwidth}"
                       for width in (0.17, 0.09, 0.27, 0.39))
        println(io, "\\begin{tabular}{@{}", columns, "@{}}\n\\toprule")
        println(io, "Goal & Rig & Value & Today \\\\\n\\midrule")
        println(io, join([join(row, " & ") for row in goal_rows()],
            " \\\\\\addlinespace\n"), " \\\\")
        println(io, "\\bottomrule\n\\end{tabular}")
    end
end

"canopy life [h] at which `rig` reaches `cost` on the (lives, costs) `curve`; kite only"
kite_life_at_cost(rig, curve, cost) =
    rig == "kite" ? WindShipOpt.life_at_cost(curve..., cost) : NaN

"canopy price [USD/m^2] at which `rig` reaches `cost` on the (prices, costs) `curve`; kite
only"
kite_price_at_cost(rig, curve, cost) =
    rig == "kite" ? WindShipOpt.input_at_cost(curve..., cost) : NaN

"""
    missed_goal_rows()

For each ship of the goal limits and each rig, best first at the goals, at the cheapest size
of goal_sizes.csv: the [`size_limits`](@ref) of that size against its rival, the cheapest
other rig, and where the rig stops paying and where it comes level with that rival the
canopy life [h], the canopy price [USD/m^2] and the share out of service [-], that share
also for all units failing together;
for the kite its saving [%] at half the canopy life goal and the life and price at which it
passes the rig ahead; the points of saving [%] its share out of service costs at the goal.
Raises an error where the sweeps differ in a rig's goal cost.
"""
function missed_goal_rows()
    sizes = read_table(data_file("goal_sizes.csv"))
    service = read_table(data_file("availability.csv"))
    lives = read_table(data_file("canopy_life.csv"))
    prices = read_table(data_file("canopy_price.csv"))
    result = []
    for ship in unique(sizes["ship"])
        bare = bare_cost(sizes, ship)
        rigs = last.(study_rigs(sizes))
        cheapest = Dict(rig => cheapest_size(sizes, ship, rig) for rig in rigs)
        goal = Dict(rig => sizes["cost"][cheapest[rig]] for rig in rigs)
        curves = Dict(rig => share_costs(service, ship, rig) for rig in rigs)
        picked = rows(lives, "ship" => ship)
        life_curve = lives["life"][picked], lives["cost"][picked]
        priced = rows(prices, "ship" => ship)
        price_curve = prices["price"][priced], prices["cost"][priced]
        WindShipOpt.check_goal_cost(ship, "out of service", goal, Dict(rig => curve_cost(
            curves[rig], assumptions[Symbol(out_of_service_inputs[rig])]) for rig in rigs))
        WindShipOpt.check_goal_cost(ship, "canopy life", Dict("kite" => goal["kite"]),
            Dict("kite" => curve_cost(life_curve, assumptions[:canopy_life])))
        WindShipOpt.check_goal_cost(ship, "canopy price", Dict("kite" => goal["kite"]),
            Dict("kite" => curve_cost(price_curve, reference_canopy_price(assumptions))))
        for (; rig, rival, rival_cost, ahead) in WindShipOpt.ranked_rivals(goal)
            curve = curves[rig]
            half_goal = assumptions[:canopy_life] / 2
            saving_short = rig == "kite" ?
                           percent_saving(curve_cost(life_curve, half_goal), bare) : NaN
            push!(result, (; size_limits(sizes, cheapest[rig], bare, rival, rival_cost)...,
                saving_short, service_points=percent_saving(curve[2][1], bare) -
                                             percent_saving(goal[rig], bare),
                life=(kite_life_at_cost(rig, life_curve, bare),
                    kite_life_at_cost(rig, life_curve, rival_cost)),
                passes=kite_life_at_cost(rig, life_curve, ahead),
                price=(kite_price_at_cost(rig, price_curve, bare),
                    kite_price_at_cost(rig, price_curve, rival_cost)),
                passes_price=kite_price_at_cost(rig, price_curve, ahead),
                share=(WindShipOpt.input_at_cost(curve..., bare),
                    WindShipOpt.input_at_cost(curve..., rival_cost)),
                whole_behind=WindShipOpt.input_at_cost([0.0, 1.0],
                    [curve[2][1], curve[2][end]], rival_cost)))
        end
    end
    return result
end

"""
    size_limits(table, row, bare, rival, rival_cost)

Of the trip in `row` of the goal_sizes.csv `table`: ship, rig, area [m^2], cost saving [%],
the `rival` rig and the points of saving [%] by which the rig leads it at `rival_cost`,
cost of one crash [USD], the crashes a year at which it stops paying for itself against the
cost per tonne-km `bare` and comes level with its rival, and flight hours a year.
"""
function size_limits(table, row, bare, rival, rival_cost)
    ship, rig, area, cost = table["ship"][row], table["rig"][row], table["area"][row],
    table["cost"][row]
    design = ShipDesign(Symbol(table["drive"][row]), study_hull(ship);
        rig_size(rig, area)...)
    built = Ship(design, assumptions; route=Symbol(table["route"][row]),
        courses=Float64[]).rig
    crash = WindShipOpt.crash_cost(built, assumptions)
    work, trips = yearly_trips(table, row, table["route"][row])
    return (; ship, rig, area, crash, saving=percent_saving(cost, bare), rival,
        lead=percent_saving(cost, bare) - percent_saving(rival_cost, bare),
        crashes=(crash_limit(cost, bare, work, crash),
            crash_limit(cost, rival_cost, work, crash)),
        flight_hours=table["flight_share"][row] * 24table["days"][row] * trips)
end

"""
    crash_limit(cost, target, work, crash)

Crashes a year of cost `crash` [USD] at which a rig at `cost` per tonne-km over `work`
tonne-km a year reaches `target`; `NaN` where it is already there.
"""
crash_limit(cost, target, work, crash) =
    cost < target ? WindShipOpt.events_to_cost(cost, target, work, crash) : NaN

"""
    goal_margins(row)

How far each limit of a [`missed_goal_rows`](@ref) row lies from its goal on the side that
leaves room, as fractions of the goal for canopy life and price and in shares for the time
out of service: positive where the goal can be missed by that much, negative where the goal
falls short of it.
"""
function goal_margins(row)
    life, price = assumptions[:canopy_life], reference_canopy_price(assumptions)
    share = assumptions[Symbol(out_of_service_inputs[row.rig])]
    return [(life .- row.life) ./ life...; (row.price .- price) ./ price...;
            (row.share .- share)...]
end

"""
    missed_goals_table()

Write the goals' limits (a) and the crashes a year (b) of the [`missed_goal_rows`](@ref) to
paper/sections/missed_goals_table.tex, savings and leads shaded by their sign and the limits
by their [`goal_margins`](@ref), and print what the text takes from them besides: the kite's
saving at half the life goal, the points each rig's outages cost, the life and price at
which the kite passes the rig ahead and the share at which all units failing together put a
rig level with its rival.
"""
function missed_goals_table()
    goal_rows = missed_goal_rows()
    saving_scale = column_scale(getproperty.(goal_rows, :saving))
    lead_scale = column_scale(getproperty.(goal_rows, :lead))
    margins = goal_margins.(goal_rows)
    margin_scales = [column_scale(getindex.(margins, k)) for k in 1:6]
    write_whole(joinpath(sections, "missed_goals_table.tex")) do io
        println(io, "\\setlength{\\tabcolsep}{4pt}")
        println(io, "\\textbf{(a)} Each rig at its best size\\par\\smallskip")
        println(io, "\\adjustbox{max width=\\textwidth}{%")
        println(io, "\\begin{tabular}{@{}llrrlrrrrrrr}")
        println(io, "\\toprule")
        println(io, " & & & & \\multicolumn{2}{c}{Against its rival} & ",
            "\\multicolumn{2}{c}{Canopy life [h] where} & ",
            "\\multicolumn{2}{c}{\\shortstack{Canopy price where\\\\",
            "{}[USD/m\\textsuperscript{2}]}} & ",
            "\\multicolumn{2}{c}{\\shortstack{Out of service where\\\\{}[\\%]}} \\\\")
        println(io, "\\cmidrule(lr){5-6}\\cmidrule(lr){7-8}\\cmidrule(lr){9-10}",
            "\\cmidrule(lr){11-12}")
        println(io, "Ship & Rig & Size [m\\textsuperscript{2}] & Cost saving [\\%] & ",
            "Rival & Lead [points] & ", join(fill("pays no more & level", 3), " & "),
            " \\\\")
        println(io, "\\midrule")
        for (row, margin) in zip(goal_rows, margins)
            shown = [round.([row.life...; row.price...]; sigdigits=2);
                     100 .* row.share...]
            limits = [shaded_cell(margin[k], margin_scales[k]; shown=shown[k],
                          format="%.0f") for k in 1:6]
            cells = [short_ship(row.ship); rig_label(row.rig); estimate_text(row.area);
                     shaded_cell(row.saving, saving_scale); rig_label(row.rival);
                     shaded_cell(row.lead, lead_scale; format="\\(%+.1f\\)"); limits]
            println(io, join(cells, " & "), " \\\\")
            @printf("%s, %s: %.1f %% at half the life goal, ", row.ship, rig_label(row.rig),
                row.saving_short)
            @printf("outages cost %.2f points, passes the next up at %s h, USD %s, ",
                row.service_points, dash_cell(row.passes, "%.0f"),
                dash_cell(row.passes_price, "%.0f"))
            @printf("all units level with the rival at %s %%\n",
                share_cell(row.whole_behind))
        end
        println(io, "\\bottomrule\n\\end{tabular}}\n\n\\bigskip")
        println(io, "\\textbf{(b)} Crashes a year, each rig at its best size",
            "\\par\\smallskip")
        println(io, "\\adjustbox{max width=\\textwidth}{%")
        println(io, "\\begin{tabular}{@{}llrrlrrrr}")
        println(io, "\\toprule")
        println(io, " & & & & & & \\multicolumn{2}{c}{Crashes a year where} & ",
            "Flight \\\\")
        println(io, "\\cmidrule(lr){7-8}")
        println(io, "Ship & Rig & Size [m\\textsuperscript{2}] & Cost saving [\\%] & ",
            "Rival & One [kUSD] & pays no more & level & [h/year] \\\\")
        println(io, "\\midrule")
        crash_scales = [column_scale(getindex.(getproperty.(goal_rows, :crashes), k))
                        for k in 1:2]
        for row in goal_rows
            flight = row.rig == "kite" ? @sprintf("%.0f", row.flight_hours) : "--"
            crashes = [shaded_cell(sqrt(row.crashes[k]), sqrt(crash_scales[k]);
                           shown=row.crashes[k], format="%.2g") for k in 1:2]
            crash = estimate_text(row.crash / 1e3)
            @printf(io, "%s & %s & %s & %s & %s & %s & %s & %s & %s \\\\\n",
                short_ship(row.ship), rig_label(row.rig), estimate_text(row.area),
                shaded_cell(row.saving, saving_scale), rig_label(row.rival), crash,
                crashes..., flight)
        end
        println(io, "\\bottomrule\n\\end{tabular}}")
    end
end


"`ship` without its type, for a table column"
short_ship(ship) = replace(ship, " bulk carrier" => "", " container ship" => "")

"the `k`th of the row `labels` where it starts a group of equal labels, else empty"
group_label(labels, k) = k == 1 || labels[k - 1] != labels[k] ? labels[k] : ""

"`value` in `format`, a dash where it is not finite, a minus sign where it is negative"
dash_cell(value, format) = isfinite(value) ?
    typeset_minus(Printf.format(Printf.Format(format), value), "\$-\$") : "--"

share_cell(share) = isnan(share) ? "--" : @sprintf("%.0f", 100share)

crash_cell(crashes) = isnan(crashes) ? "--" : @sprintf("%.2g", crashes)

"""
    class_dimension_table()

Write the main data, cargo and port inputs and wind areas of the ship classes to
class_table.tex in [`deck_order`](@ref) under a heading per [`deck_label`](@ref), a dagger
on estimates and ∞ for an infinite fixed-rig delay.
"""
function class_dimension_table()
    classes = sort(collect(values(ship_classes())); by=deck_order)
    notes = class_source_notes()
    write_whole(joinpath(sections, "class_table.tex")) do io
        println(io, "\\setlength{\\tabcolsep}{3pt}")
        println(io, "\\begin{tabular}{@{}l", "r"^6, "l", "r"^4, "@{}}")
        println(io, "\\toprule")
        println(io, "Class & \$L\$ & \$B\$ & \$T\$ & \$C_B\$ & Deadweight & Capacity & ",
            "Limit & Speed & Power & \$f_R\$ & Price \\\\")
        println(io, " & [m] & [m] & [m] & & [t] & & & [kn] & [MW] & & [MUSD] \\\\")
        println(io, "\\midrule")
        for (k, class) in enumerate(classes)
            write_deck_heading(io, classes, k, 12)
            write_class_design_row(io, class)
        end
        println(io, "\\bottomrule\n\\end{tabular}\n\n\\medskip")
        println(io, "\\begin{tabular}{@{}l", "r"^7, "@{}}")
        println(io, "\\toprule")
        estimate = "\$^\\dagger\$"
        println(io, "Class & Cargo value & Deck & Air draft$estimate & Lost$estimate & ",
            "Fixed-rig$estimate & \$A_\\mathrm{F}\$ & \$A_\\mathrm{L}\$ \\\\")
        println(io, " & [USD/t] & tiers & limit [m] & calls [\\%] & delay [h] & ",
            "[m\$^2\$] & [m\$^2\$] \\\\")
        println(io, "\\midrule")
        for (k, class) in enumerate(classes)
            write_deck_heading(io, classes, k, 8)
            write_class_cargo_row(io, class, estimated_fields(notes[class.name]))
        end
        println(io, "\\bottomrule\n\\end{tabular}")
    end
end

"""
    write_deck_heading(io, classes, k, columns)

A row across the `columns` columns of a table naming the [`deck_label`](@ref) of the `k`th
of `classes` where it starts a group of equal labels.
"""
function write_deck_heading(io, classes, k, columns)
    heading = group_label(deck_label.(classes), k)
    isempty(heading) ||
        println(io, "\\multicolumn{$columns}{@{}l}{\\textit{", uppercasefirst(heading),
            "}} \\\\")
end

"""
    write_class_design_row(io, class)

One row of the design part of the ship class table.
"""
function write_class_design_row(io, class)
    (; powertrain) = Ship(ShipDesign(:vlsfo, class), assumptions)
    engine_power = powertrain.installed_power - powertrain.hotel_load
    println(io, latex_escape(class.name), " & ", latex_number(class.length), " & ",
        dash_cell(class.beam, "\\num{%.1f}"), " & ", dash_cell(class.draft, "\\num{%.1f}"),
        " & ", dash_cell(class.block_coefficient, "\\num{%.2f}"), " & ",
        latex_number(class.deadweight), " & ", unit_capacity(class), " & ",
        limit_label(class), " & ", dash_cell(class.service_speed, "\\num{%.1f}"), " & ",
        dash_cell(engine_power / 1e6, "\\num{%.1f}"), " & ",
        dash_cell(Hull(class, assumptions).resistance_factor, "\\num{%.2f}"), " & ",
        dash_cell(class.newbuild_price / 1e6, "\\num{%.1f}"), " \\\\")
end

"""
    write_class_cargo_row(io, class, estimated)

One row of the cargo and operations part of the ship class table, the cargo value with
the range of the cargo value input where it is that input, else with a dagger where it is
among the `estimated` fields of the class's source note.
"""
function write_class_cargo_row(io, class, estimated)
    delay = isfinite(class.fixed_rig_port_hours) ?
            latex_number(class.fixed_rig_port_hours) : "\$\\infty\$"
    cargo_input = assumptions.entries[:cargo_value]
    mark = class.cargo_value == cargo_input.value ?
           " (\\numrange{$(Int(cargo_input.low))}{$(Int(cargo_input.high))})" :
           "cargo value" in estimated ? "\\rlap{\$^\\dagger\$}" : ""
    windage = WindShipOpt.Windage(class, assumptions)
    println(io, latex_escape(class.name), " & ", latex_number(class.cargo_value), mark,
        " & ", latex_number(class.deck_tiers), " & ", latex_number(class.air_draft_limit),
        " & ",
        latex_number(round(100class.restricted_call_share; digits=1)), " & ", delay, " & ",
        latex_number(round(Int, round(windage.frontal_area; sigdigits=3))), " & ",
        latex_number(round(Int, round(windage.lateral_area; sigdigits=3))), " \\\\")
end

"""
    class_source_notes()

Source note of each ship class by name, from the class file.
"""
function class_source_notes()
    table = read_table(joinpath(root, "data", "ship_classes.csv"))
    return Dict(zip(table["name"], table["source"]))
end

"""
    estimated_fields(note)

Names of the fields that the source `note` of a ship class gives as an estimate.
"""
function estimated_fields(note)
    fields = String[]
    for part in split(note, "; ")
        names, text = (split(part, ": "; limit=2)..., "")
        occursin("estimate", text) && append!(fields, strip.(split(names, r"[,/]")))
    end
    return fields
end

"""
    unit_capacity(class)

Cargo units of `class` with their unit, a dash for a ship that fills its deadweight.
"""
unit_capacity(class) = isfinite(class.unit_capacity) ?
    string(latex_number(class.unit_capacity), " ", uppercase(string(class.cargo_unit))) :
    "--"

"""
    limit_label(class)

"deadweight" where `class` without a rig fills its deadweight before its slots or decks,
"space" otherwise.
"""
limit_label(class) = string(WindShipOpt.cargo_limit(class, assumptions))

"""
    split_table()

Tabular of the cost saving of the cheapest size of each rig the class study holds with
each drive, the mean over the classes and routes, split by [`saving_split`](@ref) into
fuel, time and the rest, with the same saving with each goal at its value known today from
classes_today.csv, dashes where no run has it, and the share of round trips the rig
shortens and their median change, in split_table.tex.
"""
function split_table()
    table = compared_table()
    today = isnothing(latest_step("today")) ? fill(Dict(), length(drive_labels)) :
            fleet_savings.(fleet_cells.(Ref(read_classes(data_file("classes_today.csv"))),
                first.(drive_labels)))
    lines = []
    for ((drive, label), today_savings) in zip(drive_labels, today),
        (k, rig) in enumerate(last.(single_rigs(table)))

        splits = rig_splits(table, drive, rig)
        hours = getproperty.(splits, :hours)
        push!(lines, (; label=k == 1 ? label : "", rig, points=split_points(splits),
            today=get(today_savings, rig, NaN),
            shorter=100count(<(0), hours) / length(hours), trip=median(hours)))
    end
    cells = split_cells(lines)
    today_scale = column_scale([line.today for line in lines])
    trip_scale = column_scale([line.trip for line in lines])
    write_whole(joinpath(sections, "split_table.tex")) do io
        println(io, "\\begin{tabular}{@{}llrrrrrrr}\n\\toprule")
        println(io, " & & Saving & Fuel & Time & Rig and other & Today & Shorter & ",
            "Round trip \\\\")
        println(io, "Drive & Rig & [\\%] & [points] & [points] & [points] & [\\%] & ",
            "[\\%] & [\\%] \\\\\n\\midrule")
        for (line, shaded) in zip(lines, cells)
            @printf(io, "%s & %s & %s & %s & %.0f & %s \\\\\n", line.label, line.rig,
                shaded, shaded_cell(line.today, today_scale), line.shorter,
                shaded_cell(-line.trip, trip_scale; shown=line.trip))
        end
        println(io, "\\bottomrule\n\\end{tabular}")
    end
end

"""
    shaded_cell(value, scale; shown=value, format="%.1f")

Table cell of `shown` in `format`, a dash where it is not finite, on a background of the
paper's gain colour where `value` is positive and its loss colour where negative, up
to 40 % deep the larger `value` is against `scale`; plain where `value` is zero
or not finite.
"""
function shaded_cell(value, scale; shown=value, format="%.1f")
    text = dash_cell(shown, format)
    isfinite(value) && value != 0 || return text
    depth = round(Int, 40 * min(abs(value) / scale, 1))
    return @sprintf("\\cellcolor{%s!%d}%s", value > 0 ? "gain" : "loss", depth, text)
end

"largest finite `abs` of `values`, the scale of a shaded column; 1 where none is finite"
column_scale(values) = maximum(abs, filter(isfinite, values); init=0.0) |>
                       scale -> scale > 0 ? scale : 1.0

"""
    split_points(splits)

Mean over `splits` of the saving and its parts in points: `[saving, fuel, time, rest]`.
"""
function split_points(splits)
    saving, fuel, time = (mean(getproperty.(splits, part))
                          for part in (:saving, :fuel, :time))
    return [saving, fuel, time, saving - fuel - time]
end

"""
    split_numbers(table)

Name and text, per rig of the class table `table` on e-ammonia, of the time points of the
[`split_points`](@ref) of its [`rig_splits`](@ref), and the rigs and fuels on which the fuel
saved falls short of the rig's own cost, "no rig" where it never does.
"""
function split_numbers(table)
    numbers = Pair{String, String}[]
    short = String[]
    for (drive, word) in drive_words, (_, rig) in single_rigs(table)
        _, fuel, time, rest = split_points(rig_splits(table, drive, rig))
        drive == "ammonia" &&
            push!(numbers, "SplitTime$word$(macro_word(rig))" => whole_number(time))
        fuel + rest < 0 && push!(short, "$(rig_name(rig, false)) on $(fuel_names[drive])")
    end
    push!(numbers, "FuelShort" => isempty(short) ? "no rig" : listed(short))
    return numbers
end

"""
    split_cells(lines)

The four shaded split columns of each of `lines`, joined for a table row, every column
against its own largest value.
"""
function split_cells(lines)
    scales = [column_scale([line.points[k] for line in lines]) for k in 1:4]
    return [join(shaded_cell.(line.points, scales), " & ") for line in lines]
end

"""
    rig_splits(table, drive, rig)

The [`saving_split`](@ref) of every class and route of `table` that has a trip of `rig`
on `drive`.
"""
function rig_splits(table, drive, rig)
    return filter(!isnothing, [saving_split(table, class, route, drive, rig)
                               for class in class_order(table)
                               for route in unique(table["route"])])
end

"""
    saving_split(table, class, route, drive, rig)

Cost saving [%] of the cheapest size of `rig` against the same class without a rig on one
drive and route, the part of it from fuel and the part from time, the crew, capital and
cargo interest of the ship without a rig over the hours the rig takes off the round trip,
each in points of that ship's cost, and the change in round-trip hours [%]; `nothing`
where a trip is missing.
"""
function saving_split(table, class, route, drive, rig)
    bare = rows(table, "class" => class, "drive" => drive, "route" => route,
        "rig" => "none")
    cheapest = cheapest_row(table, class, route, drive, rig)
    (isempty(bare) || isnothing(cheapest)) && return nothing
    bare = only(bare)
    reference = table["cost"][bare]
    time_cost = sum(table[part][bare] for part in ("crew_cost", "capital_cost",
        "interest_cost"))
    hours = table["hours"][cheapest] / table["hours"][bare]
    fuel = table["fuel_cost"][bare] - table["fuel_cost"][cheapest]
    return (saving=percent_saving(table["cost"][cheapest], reference),
        fuel=100fuel / reference, time=100time_cost * (1 - hours) / reference,
        hours=100(hours - 1))
end

"""
    drive_header(first_column, rigs)

Header row of one group of columns of `rigs` per drive, the first group starting at table
column `first_column`, with a rule under each group.
"""
function drive_header(first_column, rigs)
    starts = first_column .+ length(rigs) .* (0:(length(drive_labels) - 1))
    return string(join((rig_group(label, rigs) for (_, label) in drive_labels), " & "),
        " \\\\\n", join(rig_rule.(starts, Ref(rigs))))
end

"header cell `title` over one column per rig of `rigs`"
rig_group(title, rigs) = "\\multicolumn{$(length(rigs))}{c}{$title}"

"rule under one column per rig of `rigs`, from table column `start`"
rig_rule(start, rigs) = "\\cmidrule(lr){$start-$(start + length(rigs) - 1)}"

"header cells of `rigs` in every drive group"
rig_header(rigs) = string(join(repeat(collect(rigs), length(drive_labels)), " & "), " \\\\")

"""
    mean_savings(table, columns, classes, drive, rig; routes=unique(table["route"]))

Mean over `classes` and `routes` of the class table `table` of the saving [%] in each of
`columns` of the cheapest size of `rig` on `drive`, over the cases where all are known;
`NaN` for each where none is.
"""
function mean_savings(table, columns, classes, drive, rig; routes=unique(table["route"]))
    savings = [[cheapest_saving(table, column, class, drive, route, rig)
                for column in columns]
               for class in classes for route in routes]
    known = filter(saving -> all(isfinite, saving), savings)
    return isempty(known) ? fill(NaN, length(columns)) : mean(known)
end

"""
    cheapest_saving(table, column, class, drive, route, rig)

Saving [%] in `column` ("cost" or "fuel") of the cheapest size of `rig` against the same
class without a rig on one drive and route; `NaN` where a trip is missing.
"""
function cheapest_saving(table, column, class, drive, route, rig)
    bare = rows(table, "class" => class, "drive" => drive, "route" => route,
        "rig" => "none")
    cheapest = cheapest_row(table, class, route, drive, rig)
    (isempty(bare) || isnothing(cheapest)) && return NaN
    return percent_saving(table[column][cheapest], only(table[column][bare]))
end

"""
    payback_table()

Tabular of the discounted payback time [years] of the cheapest size of each rig on each
ship class, the median over the routes, with each drive, in payback_table.tex; a dash
where the rig does not pay back within its life, blank where it was not routed.
"""
function payback_table()
    table = compared_table()
    rigs = last.(study_rigs(table))
    medians = Dict(class => [routed_on(table, rig, (class,), drive) ?
                             median_payback([payback_years(table, class, drive, route, rig)
                                             for route in unique(table["route"])]) : missing
                             for (drive, _) in drive_labels for rig in rigs]
                   for class in class_order(table))
    scale = column_scale(1 ./ collect(skipmissing(reduce(vcat, values(medians)))))
    write_whole(joinpath(sections, "payback_table.tex")) do io
        println(io, "\\begin{tabular}{@{}l", "r"^(length(rigs) * length(drive_labels)), "}")
        println(io, "\\toprule\n & ", drive_header(2, rigs))
        println(io, "Class & ", rig_header(rigs))
        println(io, "\\midrule")
        for class in class_order(table)
            cells = [payback_cell(years, scale) for years in medians[class]]
            println(io, latex_escape(class), " & ", join(cells, " & "), " \\\\")
        end
        println(io, "\\bottomrule\n\\end{tabular}")
    end
end

"table cell of payback `years`, shaded on `scale`; a stale marker where it is unpriced"
payback_cell(::Missing, scale) = ""
payback_cell(years, scale) = isnan(years) ? "\\stale{classes}{}" :
    shaded_cell(1 / years, scale; shown=payback_shown(years),
        format=payback_shown(years) < 2 ? "%.1f" : "%.0f")

"payback `years` as the table gives it: to the half year below two years, else whole"
payback_shown(years) = years < 2 ? round(2years) / 2 : round(years)

"""
    payback_numbers(table)

Name and text, per drive and rig of the class table `table`, of the [`payback_text`](@ref)
of the median payback over the routes of each class.
"""
function payback_numbers(table)
    return ["Payback$word$(macro_word(rig))" =>
                payback_text([median_payback([payback_years(table, class, drive, route, rig)
                                              for route in unique(table["route"])])
                              for class in class_order(table)])
            for (drive, word) in drive_words for (_, rig) in single_rigs(table)]
end

"""
    payback_text(years)

Text of the range of payback `years` that are finite, and of how many classes never pay
back where some do not; a stale marker where one is unpriced (`NaN`).
"""
function payback_text(years)
    any(isnan, years) && return "\\stale{classes}{}"
    never = count(isinf, years)
    never == length(years) && return "never"
    text = value_range(filter(isfinite, years), two_digits) * " years"
    never == 0 && return text
    return "$text, and on $never $(never == 1 ? "class" : "classes") never"
end

"""
    median_payback(years)

Median of the payback `years` over the routes, `Inf` where half of them never pay back,
`NaN` where one is unpriced.
"""
median_payback(years) = median(years)

"""
    yearly_trips(table, row, route)

Transport work [tonne-km] and round trips of the trip in `row` of `table`, on `route`, over
a year's trading hours.
"""
function yearly_trips(table, row, route)
    trips = 8760assumptions[:availability] / table["hours"][row]
    per_tonne = WindShipOpt.tonne_km_per_tonne(corridors(Symbol(route))..., assumptions)
    return table["cargo"][row] * per_tonne * trips, trips
end

"input of each rig holding its life [years], the kite's for the kite over rotors"
lifetime_inputs = Dict("kite" => :kite_lifetime, "wings" => :wing_lifetime,
    "rotors" => :rotor_lifetime, "suction" => :wing_lifetime, "vtol" => :kite_lifetime,
    "lei" => :kite_lifetime, pair_rig => :kite_lifetime)

"""
    payback_years(table, class, drive, route, rig)

Years until the yearly cash saving of the cheapest size of `rig`, before its own capital
charges and at the transport work of the rig ship, repays the rig's price at the
discount rate; `Inf` where it never does within the rig's life, `NaN` where today's model
fits no such rig on the hull ([`rig_price`](@ref)).
"""
function payback_years(table, class, drive, route, rig)
    bare = rows(table, "class" => class, "drive" => drive, "route" => route,
        "rig" => "none")
    best = cheapest_row(table, class, route, drive, rig)
    (isempty(bare) || isnothing(best)) && return Inf
    priced = rig_price(table, best)
    isnothing(priced) && return NaN
    price, ship = priced
    rate = assumptions[:discount_rate]
    lifetime = assumptions[lifetime_inputs[rig]]
    charges = WindShipOpt.capital_recovery(rate, lifetime) *
              (price - WindShipOpt.worn_part_price(ship.rig, assumptions))
    saving = (only(table["cost"][bare]) - table["cost"][best]) *
             first(yearly_trips(table, best, route)) + charges
    saving > rate * price || return Inf
    years = -log(1 - rate * price / saving) / log(1 + rate)
    return years <= lifetime ? years : Inf
end

"""
    rig_price(table, row)

Price [USD] of the rig of `row` of class table `table`, the capital of its ship less that
of the same ship without a rig, and that rig ship with any kite flying no course;
`nothing` where today's model fits the rig of `row` on no hull of its class.
"""
function rig_price(table, row)
    class, drive = ship_classes()[table["class"][row]], Symbol(table["drive"][row])
    ship = Ship(ShipDesign(drive, class; row_size(table, row)...), assumptions;
        courses=Float64[])
    isnothing(ship) && return nothing
    retractable = table["retractable"][row] == "true"
    bare = Ship(ShipDesign(drive, class), assumptions)
    price = ShipCosts(ship, assumptions; retractable).capital -
            ShipCosts(bare, assumptions).capital
    return price, ship
end

"what the fleet market of a rig sums over its cells: scale to the unit shown, name, unit"
market_columns = (ships=(1, "Ships", ""), units=(1, "Rig units", ""),
    area=(1e-6, "Area", "[km\\textsuperscript{2}]"), sales=(1e-9, "Sales", "[USD bn]"))

"what a [`cell_market`](@ref) holds"
market_measures = (keys(market_columns)..., :saved, :fuel, :carbon)

"what a rig saves a ship a year: scale to the unit shown, name, unit, text of a cell"
type_saving_columns = (saved=(1e-3, "Cost", "[USD 1000]", two_digits),
    share=(1, "Cost", "[\\%]", one_decimal), fuel=(1e-3, "Fuel", "[t]", two_digits),
    carbon=(1e-6, "CO\\textsubscript{2}", "[t]", two_digits))

"""
    cell_saving(table, cell, rig)

Yearly saving of the best size of `rig` fitted to every ship of a [`fleet_cells`](@ref)
cell of class table `table`: in cost [USD], fuel [kg] and tank-to-wake CO2 [g] over the
cell's transport work.
"""
function cell_saving(table, cell, rig)
    (; work, bare) = cell
    row = cell.best[rig]
    fuel = WindShipOpt.Drive(Symbol(table["drive"][row]), assumptions).fuel
    return (; saved=cell_saved(cell, rig),
        fuel=work * (table["fuel"][bare] - table["fuel"][row]) * 1e6 / fuel.heating_value,
        carbon=work * (table["carbon"][bare] - table["carbon"][row]))
end

"""
    cell_market(table, cell, rig)

Each of the [`market_measures`](@ref) of the best size of `rig` fitted to every ship of a
[`fleet_cells`](@ref) cell of class table `table`: ships, rig units, rig area [m^2] and rig
sales [USD], then its [`cell_saving`](@ref).
"""
function cell_market(table, cell, rig)
    (; ships) = cell
    row = cell.best[rig]
    price, _ = rig_price(table, row)
    return (; ships, units=ships * table["units"][row], area=ships * table["area"][row],
        sales=ships * price, cell_saving(table, cell, rig)...)
end

"""
    yearly_market(table, cell, rig)

What the makers of `rig` sell a year [USD] to every ship of a [`fleet_cells`](@ref) cell of
class table `table` fitted with its best size: the rig without the parts wear replaces,
sold once per rig life (`once`), and its maintenance, lost units and the parts its flight
hours and launches wear out (`recurring`), also on each departure's flight hours
(`departures`).
"""
function yearly_market(table, cell, rig)
    row = cell.best[rig]
    price, ship = rig_price(table, row)
    _, trips = yearly_trips(table, row, cell.route)
    once = (price - WindShipOpt.worn_part_price(ship.rig, assumptions)) /
           assumptions[lifetime_inputs[rig]]
    standing = WindShipOpt.rig_maintenance(ship.rig, price, assumptions) +
               WindShipOpt.yearly_crash_cost(ship.rig, assumptions) +
               trips * table["launches"][row] *
               WindShipOpt.cycle_wear_cost(ship.rig, assumptions)
    flown(share) = trips * share * 24table["days"][row] *
                   WindShipOpt.wear_cost(ship.rig, assumptions)
    recurring(share) = cell.ships * (standing + flown(share))
    return (; once=cell.ships * once, recurring=recurring(table["flight_share"][row]),
        departures=recurring.(table["departure_flight_shares"][row]))
end

"""
    rig_markets(table, margins)

Per rig of the [`fleet_margins`](@ref) `margins` over cells of class table `table`, the
[`market_sum`](@ref) of its [`yearly_market`](@ref) over the cells it is fitted to.
"""
rig_markets(table, margins) =
    Dict(rig => market_sum([yearly_market(table, cell, rig) for (cell, _) in own])
         for (rig, (; own)) in margins)

"""
    market_sum(markets)

The `once` and `recurring` sales [USD a year] of [`yearly_market`](@ref)s `markets` summed,
with the jackknife `error` over their shared departures of the recurring sales.
"""
function market_sum(markets)
    recurring(departures) = sum(sum(market.departures[departures]) / length(departures)
                                for market in markets)
    return (; once=sum(market.once for market in markets),
        recurring=sum(market.recurring for market in markets),
        error=jackknife_error(recurring, length(first(markets).departures)))
end

"""
    type_savings(table, drive)

Each kind of ship of `ship_types`, its word and label, with the [`kind_savings`](@ref) of
each rig in the class table `table` on `drive` over the kind's [`fleet_cells`](@ref) and
the [`fleet_leaders`](@ref) of their shares as its `leaders`.
"""
function type_savings(table, drive)
    classes = ship_classes()
    cells = fleet_cells(table, drive)
    savings = []
    for (word, label, types) in ship_types
        own = filter(cell -> classes[cell.class].type in types, cells)
        rigs = kind_savings(table, own)
        leaders = fleet_leaders(Dict(rig => saving.share for (rig, saving) in rigs), own)
        push!(savings, (; word, label, rigs, leaders))
    end
    return savings
end

"""
    kind_savings(table, cells)

Each rig of the class table `table` routed on all fleet `cells` with its yearly
[`saving_per_ship`](@ref) over them and its cost saving `share` [%], the mean over the
cells of [`fleet_savings`](@ref).
"""
function kind_savings(table, cells)
    shares = fleet_savings(cells)
    return Dict(rig => (; saving_per_ship(table, cells, rig)..., share)
                for (rig, share) in shares)
end

"""
    saving_per_ship(table, cells, rig)

The [`cell_saving`](@ref) of `rig` summed over `cells` of class table `table`, per ship of
those cells: the cost `saved` [USD], `fuel` [kg] and `carbon` [g].
"""
function saving_per_ship(table, cells, rig)
    (; saved, fuel, carbon) = mapreduce(cell -> cell_saving(table, cell, rig),
        (one, other) -> map(+, one, other), cells)
    ships = sum(cell.ships for cell in cells)
    return (; saved=saved / ships, fuel=fuel / ships, carbon=carbon / ships)
end

"""
    cell_markets(table, drive)

The [`fleet_cells`](@ref) of class table `table` on `drive` that fit a rig, each with the
ship `type` of its class, its [`fleet_leaders`](@ref) and the [`cell_market`](@ref) of
each leader and, as `"any"`, of the one that saves most.
"""
function cell_markets(table, drive)
    classes = ship_classes()
    markets = []
    for cell in fleet_cells(table, drive)
        leaders = fleet_leaders(cell.savings, [cell])
        isempty(leaders) && continue
        sums = Dict(rig => cell_market(table, cell, rig) for rig in leaders)
        sums["any"] = sums[argmax(rig -> cell.savings[rig], leaders)]
        push!(markets, (; classes[cell.class].type, leaders, sums))
    end
    return markets
end

"""
    fleet_market(markets)

Low and high sums of the [`market_measures`](@ref) of each rig, and of `"any"`, over the
[`cell_markets`](@ref) `markets` that rig leads: low over those it alone leads, high
over all.
"""
function fleet_market(markets)
    no_market = NamedTuple{market_measures}(zeros(length(market_measures)))
    market = Dict(rig => (low=no_market, high=no_market) for rig in (class_rigs..., "any"))
    for (; leaders, sums) in markets, (rig, cell) in sums
        (; low, high) = market[rig]
        market[rig] = (low=length(leaders) == 1 ? map(+, low, cell) : low,
            high=map(+, high, cell))
    end
    return market
end

"""
    market_range(range, measure)

Low to high of `measure` of a [`fleet_market`](@ref) `range`, in the unit of its
[`market_columns`](@ref) to two digits; one number where they agree, a dash where both
are zero.
"""
function market_range(range, measure)
    scale = first(market_columns[measure])
    low, high = two_digits.(scale .* (range.low[measure], range.high[measure]))
    high == "0" && return "--"
    return low == high ? high : "$low--$high"
end

"""
    market_table()

Tabulars of what each rig saves a ship of each type a year, in type_saving_table.tex, and
of the rig sales of each rig's [`fleet_market`](@ref) on each drive, low to high, in total
in market_sales_table.tex and by ship type in market_sales_type_table.tex.
"""
function market_table()
    table = compared_table()
    write_type_savings(table)
    markets = Dict(drive => cell_markets(table, drive) for (drive, _) in drive_labels)
    write_market_sales(markets, last.(study_rigs(table)))
    write_market_types(markets)
end

"""
    table_header(io, labels, columns, measures, repeats=1)

Header rows of a tabular: `labels` and the names of `measures` of `columns` (scale, name,
unit), `repeats` times over, then the units under them.
"""
function table_header(io, labels, columns, measures, repeats=1)
    names, units = ([columns[measure][k] for measure in measures] for k in (2, 3))
    println(io, join([labels; repeat(names, repeats)], " & "), " \\\\")
    println(io, join([fill("", length(labels)); repeat(units, repeats)], " & "), " \\\\")
end

"""
    write_type_savings(table)

Tabular of the [`type_savings`](@ref) of class table `table` on each drive in the unit of
the [`type_saving_columns`](@ref), the `leaders` of each type in bold:
type_saving_table.tex.
"""
function write_type_savings(table)
    measures = keys(type_saving_columns)
    write_whole(joinpath(sections, "type_saving_table.tex")) do io
        println(io, "\\begin{tabular}{@{}lll", "r"^length(measures), "@{}}\n\\toprule")
        table_header(io, ["Fuel", "Ship type", "Rig"], type_saving_columns, measures)
        for (drive, drive_label) in drive_labels
            println(io, "\\midrule")
            for (k, (; label, rigs, leaders)) in enumerate(type_savings(table, drive))
                k > 1 && println(io, "\\addlinespace")
                for (j, rig) in enumerate(rig for (_, rig) in study_rigs(table)
                                          if haskey(rigs, rig))
                    cells = [text(scale * rigs[rig][measure])
                        for (measure, (scale, _, _, text)) in pairs(type_saving_columns)]
                    name = rig in leaders ? "\\textbf{$rig}" : rig
                    println(io, k == j == 1 ? drive_label : "", " & ", j == 1 ? label : "",
                        " & ", name, " & ", join(cells, " & "), " \\\\")
                end
            end
        end
        println(io, "\\bottomrule\n\\end{tabular}")
    end
end

"""
    write_market_sales(markets, rigs)

Tabular of the ships, rig units, rig area and sales of the [`fleet_market`](@ref) of each
of `rigs` and the best rig over the [`cell_markets`](@ref) `markets` of each drive:
market_sales_table.tex.
"""
function write_market_sales(markets, rigs)
    measures = (:ships, :units, :area, :sales)
    write_whole(joinpath(sections, "market_sales_table.tex")) do io
        println(io, "\\begin{tabular}{@{}ll", "r"^length(measures), "@{}}\n\\toprule")
        table_header(io, ["Fuel", "Rig"], market_columns, measures)
        for (drive, label) in drive_labels
            market = fleet_market(markets[drive])
            println(io, "\\midrule")
            for (k, rig) in enumerate((rigs..., "any"))
                cells = [market_range(market[rig], measure) for measure in measures]
                println(io, k == 1 ? label : "", " & ", rig == "any" ? "best rig" : rig,
                    " & ", join(cells, " & "), " \\\\")
            end
        end
        println(io, "\\bottomrule\n\\end{tabular}")
    end
end

"the rigs with a [`fleet_market`](@ref) on some drive of [`cell_markets`](@ref) `markets`"
marketed_rigs(markets) = [rig for rig in class_rigs
    if any(market -> fleet_market(market)[rig].high.ships > 0, values(markets))]

"""
    write_market_types(markets)

Tabular of the ships and sales of the [`fleet_market`](@ref) of each of the
[`marketed_rigs`](@ref) over the [`cell_markets`](@ref) of each ship type in `markets`, by
drive: market_sales_type_table.tex.
"""
function write_market_types(markets)
    measures = (:ships, :sales)
    types = unique(class.type for class in values(ship_classes()))
    rigs = marketed_rigs(markets)
    width = length(measures)
    write_whole(joinpath(sections, "market_sales_type_table.tex")) do io
        println(io, "\\begin{tabular}{@{}ll", "r"^(width * length(rigs)),
            "@{}}\n\\toprule")
        heads = ("\\multicolumn{$width}{c}{$rig}" for rig in rigs)
        println(io, " & & ", join(heads, " & "), " \\\\")
        println(io, join(("\\cmidrule(lr){$(width * k - width + 3)-$(width * k + 2)}"
                          for k in eachindex(rigs))))
        table_header(io, ["Fuel", "Ship type"], market_columns, measures, length(rigs))
        for (drive, label) in drive_labels
            println(io, "\\midrule")
            for (k, type) in enumerate(sort(types))
                market = fleet_market(filter(cell -> cell.type == type, markets[drive]))
                cells = [market_range(market[rig], measure)
                         for rig in rigs for measure in measures]
                println(io, k == 1 ? label : "", " & ", type, " & ", join(cells, " & "),
                    " \\\\")
            end
        end
        println(io, "\\bottomrule\n\\end{tabular}")
    end
end

"true wind angle bands of flight.csv as the table of where the rigs work names them"
flight_bands = [(0, "0--30"), (30, "30--60"), (60, "60--90"), (90, "90--120"),
    (120, "120--150"), (150, "150--180")]

"""
    flight_table()

Where the kite works over the study of routes.csv, by band of true wind angle: share of the
time, share of it in which the kite could pull, is up and pulls, its mean thrust while
up and lowest apparent wind angle, how much of each speed band it flies and its speed
against the ship without a rig, with the lowest apparent angles of the deck rigs:
flight_table.tex.
"""
function flight_table()
    table = read_table(data_file("flight.csv"))
    write_whole(joinpath(sections, "flight_table.tex")) do io
        println(io, "\\begin{tabular}{@{}lrrrrrrrrrrrrrrrr@{}}\n\\toprule")
        println(io, "True wind & Time & Could & Up & Pulls & Thrust & ",
            "\\multicolumn{3}{c}{Could at speed [\\%]} & ",
            "\\multicolumn{3}{c}{Up at speed [\\%]} & \\multicolumn{2}{c}{Speed [kn]} & ",
            "\\multicolumn{3}{c}{Lowest AWA ",
            "[\\si{\\degree}]} \\\\")
        println(io, "\\cmidrule(lr){7-9}\\cmidrule(lr){10-12}\\cmidrule(lr){13-14}",
            "\\cmidrule(lr){15-17}")
        println(io, "angle [\\si{\\degree}] & [\\%] & [\\%] & [\\%] & [\\%] & [kN] & ",
            "<10 & 10--12 & >12 & <10 & 10--12 & >12 & no rig & kite & kite & wings & ",
            "rotors \\\\\n\\midrule")
        foreach(band -> write_flight_row(io, table, band), flight_bands)
        println(io, "\\bottomrule\n\\end{tabular}")
    end
end

"""
    flight_numbers_file()

Write as `\\NumFlight...` macros to paper/sections/flight_numbers.tex, of flight.csv, how
many cases have a kite, the share of their hours it is up [%] and the share of its hours up
in which it gives no thrust [%].
"""
function flight_numbers_file()
    table = read_table(data_file("flight.csv"))
    kite = rows(table, "rig" => "kite")
    total(column) = sum(table[column][kite])
    cases = unique(zip((table[column][kite] for column in ("route", "drive", "length"))...))
    numbers = ["FlightCases" => string(length(cases)),
        "FlightUpShare" => whole_number(100total("flying") / total("hours")),
        "FlightIdleShare" => one_decimal(100(1 - total("pulling") / total("flying")))]
    write_numbers("flight_numbers.tex", numbers, paper_run.fidelity != :final)
end

"""
    force_limit_table()

At each force limit of the force limit step, the cheapest kite's area [m^2] and saving [%]
on each ship, their mean saving and the standard error of its fall from the best:
force_limit_table.tex.
"""
function force_limit_table()
    savings = force_limit_savings(data_file)
    errors = chosen_force_limit(savings).errors
    ships = [ship for (ship, _, _) in study_ships()]
    write_whole(joinpath(sections, "force_limit_table.tex")) do io
        println(io, "\\begin{tabular}{@{}r", "rr"^length(ships), "rr@{}}\n\\toprule")
        println(io, "Force limit & ", join(("\\multicolumn{2}{c}{$ship}" for ship in ships),
            " & "), " & \\multicolumn{2}{c}{Mean} \\\\")
        rules = ("\\cmidrule(lr){$(2k)-$(2k + 1)}" for k in 1:(length(ships) + 1))
        println(io, join(rules))
        println(io, "[kN/m\\textsuperscript{2}] & ",
            join(fill("Area [m\\textsuperscript{2}] & Saving [\\%]", length(ships)), " & "),
            " & Saving [\\%] & Fall's error \\\\\n\\midrule")
        for (entry, error) in zip(savings, errors)
            cells = [@sprintf("\\num{%.0f} & %.1f", entry.areas[ship], entry.savings[ship])
                     for ship in ships]
            @printf(io, "%.2f & %s & %.1f & %.1f \\\\\n", entry.limit, join(cells, " & "),
                entry.saving, error)
        end
        println(io, "\\bottomrule\n\\end{tabular}")
    end
end

"""
    force_limit_numbers_file()

Write as `\\NumForceLimit...` macros to paper/sections/force_limit_numbers.tex the force
limit [kN/m^2] the force limit step chose, the ends of its range and how far the mean saving
moves over the limits compared [whole points]. Where no run has taken that step, they are the
limit the steps take instead ([`step_assumptions`](@ref)), the ends of its input's range and
`--`, marked as draft results.
"""
function force_limit_numbers_file()
    chosen = !isnothing(latest_step(:force_limit))
    if chosen
        savings = force_limit_savings(data_file)
        choice = chosen_force_limit(savings)
        mean_savings = [entry.saving for entry in savings]
        spread = @sprintf("%.0f", maximum(mean_savings) - minimum(mean_savings))
    else
        entry = Assumptions().entries[:kite_max_force_per_area]
        choice = (; entry.value, entry.low, entry.high)
        spread = "--"
    end
    numbers = ["ForceLimit" => @sprintf("%.2f", choice.value),
        "ForceLimitLow" => @sprintf("%.2f", choice.low),
        "ForceLimitHigh" => @sprintf("%.2f", choice.high), "ForceLimitSpread" => spread]
    draft = !chosen || paper_run.fidelity != :final
    write_numbers("force_limit_numbers.tex", numbers, draft)
end

"""
    kite_share(table, column, angle, speeds)

Share [%] of the kite's hours in true wind angle band `angle` at the ship speed bands
`speeds` counted in `column` of flight.csv, `--` where it has no such hours.
"""
function kite_share(table, column, angle, speeds)
    found = [i for i in rows(table, "rig" => "kite", "angle" => angle)
             if table["speed"][i] in speeds]
    isempty(found) && return "--"
    return @sprintf("%.0f", 100sum(table[column][found]) / sum(table["hours"][found]))
end

"mean thrust [kN] of the kite while up on rows `kite` of flight.csv `table`, in LaTeX; `--`
where it was never up"
function mean_thrust(table, kite)
    flying = sum(table["flying"][kite])
    iszero(flying) && return "--"
    return @sprintf("\\(%d\\)", round(Int, sum(table["thrust_hours"][kite]) / flying))
end

"""
    write_flight_row(io, table, band)

One row of [`flight_table`](@ref) for `band`, a pair of the lower angle and its label.
"""
function write_flight_row(io, table, (angle, label))
    kite = rows(table, "rig" => "kite", "angle" => angle)
    bare = rows(table, "rig" => "none", "angle" => angle)
    kite_hours = sum(table["hours"][kite])
    share(column) = @sprintf("%.0f", 100sum(table[column][kite]) / kite_hours)
    lowest(rig) = @sprintf("%.0f",
        minimum(table["lowest_angle"][rows(table, "rig" => rig, "angle" => angle)]))
    cells = (@sprintf("%.0f", 100kite_hours /
                              sum(table["hours"][rows(table, "rig" => "kite")])),
        share("available"), share("flying"), share("pulling"),
        mean_thrust(table, kite),
        (kite_share(table, column, angle, speeds)
         for speeds in ((8,), (10,), (12, 14)), column in ("available", "flying"))...,
        @sprintf("%.1f", sum(table["distance"][bare]) / sum(table["hours"][bare])),
        @sprintf("%.1f", sum(table["distance"][kite]) / kite_hours),
        lowest("kite"), lowest("wings"), lowest("rotors"))
    println(io, label, " & ", join(cells, " & "), " \\\\")
end

"share of `rig`'s cost saving kept on `plan` with its error [%], in LaTeX"
function kept_cell(table, rig, plan)
    found = only(rows(table, "rig" => rig, "plan" => plan))
    return @sprintf("\\(%.0f \\pm %.0f\\)", 100table["kept"][found],
        100table["kept_error"][found])
end

"""
    forecast_ratios(table, rig, plan, departures=forecast_departures(table, rig))

Cost of `rig` over that of the ship without a rig on `plan`, per departure of `departures`
of forecast table `table`.
"""
function forecast_ratios(table, rig, plan, departures=forecast_departures(table, rig))
    cost(name) = Dict(table["departure"][row] => table["cost"][row]
                      for row in rows(table, "rig" => name, "plan" => plan))
    rigged, bare = cost(rig), cost("none")
    return Float64[rigged[departure] / bare[departure] for departure in departures]
end

"""
    forecast_departures(table, rigs...)

Departures of forecast table `table` on which the ship without a rig and with each of `rigs`
has a feasible round trip on every plan, as a departure without one is no row of the table.
"""
function forecast_departures(table, rigs...)
    held(rig, plan) = table["departure"][rows(table, "rig" => rig, "plan" => plan)]
    return sort(intersect((held(rig, plan)
                           for rig in ("none", rigs...), plan in unique(table["plan"]))...))
end

"""
    forecast_saving(table, rig, plan, departures)

Mean over `departures` of forecast table `table` of the cost saving [%] of `rig` on `plan`
by [`forecast_ratios`](@ref).
"""
forecast_saving(table, rig, plan, departures) =
    100 * (1 - mean(forecast_ratios(table, rig, plan, departures)))

"""
    forecast_lead_cell(table, plan)

Mean over the [`forecast_departures`](@ref) of both rigs of forecast table `table` of the
kite's cost saving on `plan` less the rotors' [points], signed, with its
[`jackknife_error`](@ref), as a LaTeX cell.
"""
function forecast_lead_cell(table, plan)
    paired = forecast_departures(table, "rotors", "kite")
    leads = 100 .* (forecast_ratios(table, "rotors", plan, paired) .-
                    forecast_ratios(table, "kite", plan, paired))
    spread = jackknife_error(departures -> mean(leads[departures]), length(leads))
    return @sprintf("\\(%+d \\pm %.0f\\)", round(Int, mean(leads)), spread)
end

"""
    routing_value_numbers_file()

Write the [`routing_value_numbers`](@ref) of the routing value study as `\\Num...` macros to
paper/sections/routing_value_numbers.tex.
"""
function routing_value_numbers_file()
    table = read_table(study_file(:routing_value, "routing_value.csv"))
    departures = read_table(study_file(:routing_value, "routing_value_departures.csv"))
    write_numbers("routing_value_numbers.tex", routing_value_numbers(table, departures),
        study_draft(:routing_value))
end

"""
    error_cell(value, standard_error; finest)

LaTeX of `value` with its `standard_error`, the error to two significant digits and to
`finest` decimals at the finest, and the value to the same place; no error where it rounds
to 0 there.
"""
function error_cell(value, standard_error; finest)
    magnitude = standard_error > 0 ?
                floor(Int, log10(round(standard_error; sigdigits=2))) : 0
    digits = min(finest, 1 - magnitude)
    places = max(digits, 0)
    iszero(round(standard_error; digits)) &&
        return @sprintf("\\(%.*f\\)", places, round(value; digits))
    format = Printf.Format("\\(%.$(places)f \\pm %.$(places)f\\)")
    return Printf.format(format, round(value; digits) + 0.0,
        round(standard_error; digits) + 0.0)
end

"""
    today_routing_numbers_file()

Write to paper/sections/today_routing_numbers.tex, from the today routing study, by how many
points routing anew with each goal at its value known today raises the cost saving of the
kite, of the rotors and the kite's lead over the rotors against costing so the routes found
at the goals, each with its standard error over the departures, and how many departures.
"""
function today_routing_numbers_file()
    table = read_table(study_file(:today_routing, "today_routing.csv"))
    gains = Dict(rig => rerouting_gains(table, rig) for rig in ("kite", "rotors"))
    error_text(gains) = error_cell(mean(gains), std(gains) / sqrt(length(gains)); finest=2)
    numbers = ["TodayRoutingKite" => error_text(gains["kite"]),
        "TodayRoutingRotors" => error_text(gains["rotors"]),
        "TodayRoutingGap" => error_text(gains["kite"] .- gains["rotors"]),
        "TodayRoutingDepartures" => string(length(gains["kite"]))]
    write_numbers("today_routing_numbers.tex", numbers, study_draft(:today_routing))
end

"""
    rerouting_gains(table, rig)

Points [%] of cost saving that routing anew at today's values gains `rig` on each departure
of the today routing `table` over costing at them the route found at the goals, in date
order.
"""
function rerouting_gains(table, rig)
    by_day(rig, column) = Dict(table["departure"][row] => table[column][row]
                               for row in rows(table, "rig" => rig))
    saving(column) = let bare = by_day("none", column)
        Dict(day => percent_saving(cost, bare[day]) for (day, cost) in by_day(rig, column))
    end
    recosted, rerouted = saving("recosted"), saving("rerouted")
    return [rerouted[day] - recosted[day] for day in sort(collect(keys(rerouted)))]
end

"""
    routing_value_numbers(table, departures)

Name and text of the [`routing_saving`](@ref)s in whole per cent that the paper quotes, all
but the last against the routed ship's mean speed: of the 140 m ship without a rig and the
range over the reference rigs on it, the range over the classes on each drive at the fleet's
mean operating speed; and the number of departures sampled and of those the 140 m ship is
compared over, from the routing value `table` and its `departures`.
"""
function routing_value_numbers(table, departures)
    classes = filter(!=("140 m"), unique(table["ship"]))
    sailed = rows(departures, "ship" => "140 m")
    savings = []
    for (drive, name) in ("vlsfo" => "Oil", "ammonia" => "Ammonia")
        saving(ship, rig, speed) = routing_saving(table, ship, drive, rig, speed)
        rigs = [saving("140 m", rig, "same_time") for rig in rig_names]
        fleet = [saving(ship, "none", "operating") for ship in classes]
        push!(savings, "RoutingAlone$name" => saving("140 m", "none", "same_time"),
            "RoutingRig$(name)Low" => minimum(rigs),
            "RoutingRig$(name)High" => maximum(rigs),
            "RoutingFleet$(name)Low" => minimum(fleet),
            "RoutingFleet$(name)High" => maximum(fleet))
    end
    return [[name => typeset_minus(whole_number(value), "\\ensuremath{-}")
             for (name, value) in savings];
        "RoutingSampled" => string(length(unique(departures["departure"])));
        "RoutingDepartures" => string(length(unique(departures["departure"][sailed])))]
end

"""
    routing_saving(table, ship, drive, rig, speed)

Saving [%] in cost per tonne-kilometre of `ship` on `drive` with `rig`, routed, against the
same ship without a rig on the shortest route at held speed `speed`, from the routing value
`table`.
"""
function routing_saving(table, ship, drive, rig, speed)
    case = ("ship" => ship, "drive" => drive)
    routed = only(rows(table, case..., "rig" => rig, "course" => "routed"))
    unrouted = only(rows(table, case..., "rig" => "none", "course" => "shortest",
        "speed" => speed))
    return 100(1 - table["cost"][routed] / table["cost"][unrouted])
end

"""
    fuel_method_numbers()

What re-pricing the routes of the base e-ammonia price, rather than routing each price,
does to the savings of the fuel method study, and how the size best at the base price
fares at the others, as `\\Num...` macros: fuel_method_numbers.tex.
"""
function fuel_method_numbers()
    table = read_table(study_file(:fuel_method, "fuel_method.csv"))
    shift = maximum(abs.(table["repriced"] .- table["routed"]))
    gap_shift = 0.0
    for ship in unique(table["ship"]), price in unique(table["price"])
        case = rows(table, "ship" => ship, "price" => price)
        moved = table["repriced"][case] .- table["routed"][case]
        gap_shift = max(gap_shift, maximum(moved) - minimum(moved))
    end
    short = table["routed"] .- table["kept"]
    missed_rigs = sort(unique(table["rig"][findall(>(0), short)]))
    numbers = ["FuelRepricedShift" => whole_number(shift),
        "FuelRepricedGapShift" => whole_number(gap_shift),
        "FuelKeptBest" => string(count(<=(0), short)),
        "FuelKeptCases" => string(length(short)),
        "FuelKeptShort" => whole_number(maximum(short)),
        "FuelKeptShortRigs" => join(rig_label.(missed_rigs), " and ")]
    write_numbers("fuel_method_numbers.tex", numbers, study_draft(:fuel_method))
end

"""
What each ship of [`measured_ships`](@ref) and the Beluga SkySails are reported to save at
sea, by citation key: the fuel saving [%] and the fuel saved per day at sea [t].
"""
measured_reports = Dict("lr2025trlady" => ("9.1", "1.9"),
    "norsepower2019pelican" => ("8.2", "--"), "gcaptain2024pyxis" => ("14", "3"),
    "mol2024shofu" => ("5--8", "--"), "verkehrsrundschau2008beluga" => ("2.5", "0.5"))

"""
    measured_voyage(table, source)

Fuel saving [%] per departure and fuel saved per day at sea [t] per departure of the ship of
`source` in the measured savings `table`, in date order.
"""
function measured_voyage(table, source)
    energy(rig) = Dict(table["departure"][row] => table["fuel_energy"][row]
                       for row in rows(table, "source" => source) if
                       (table["rig"][row] == "none") == (rig == :bare))
    bare, rigged = energy(:bare), energy(:rigged)
    days = table["days"][first(rows(table, "source" => source))]
    departures = sort(collect(keys(rigged)))
    savings = [percent_saving(rigged[day], bare[day]) for day in departures]
    tonnes = [(bare[day] - rigged[day]) / days / assumptions[:vlsfo_heating_value]
              for day in departures]
    return savings, tonnes
end

"""
    beluga_voyage(table, area)

Fuel saving [%], fuel saved per day at sea [t] and share of the hours at sea the kite flies
[-] of the ship with `area` [m^2] of kite in the Beluga crossing `table`
([`beluga_crossing_data`](@ref)), per departure in date order.
"""
function beluga_voyage(table, area)
    row(kite_area, departure) = only(rows(table, "area" => kite_area,
        "departure" => departure))
    departures = sort(table["departure"][rows(table, "area" => area)])
    bare = [table["fuel_energy"][row(0.0, day)] for day in departures]
    kite = [row(area, day) for day in departures]
    energy, hours = table["fuel_energy"][kite], table["hours"][kite]
    savings = percent_saving.(energy, bare)
    tonnes = 24(bare - energy) ./ hours ./ assumptions[:vlsfo_heating_value]
    return savings, tonnes, table["flight_hours"][kite] ./ hours
end

"""
    measured_table()

Our model beside rigs measured at sea: the fuel saving of each of [`measured_ships`](@ref)
and of the Beluga SkySails' kite on the nearest of our ships at fixed speed and course,
with its standard error over the departures: measured_table.tex.
"""
function measured_table()
    voyages = read_table(study_file(:measured_savings, "measured_savings.csv"))
    error_text(values) = error_cell(mean(values), std(values) / sqrt(length(values));
        finest=1)
    write_whole(joinpath(sections, "measured_table.tex")) do io
        println(io, "\\begin{tabular}{@{}lllrrrr@{}}\n\\toprule")
        println(io, "Ship & Our ship & Rig & \\multicolumn{2}{c}{Measured} & ",
            "\\multicolumn{2}{c}{Ours} \\\\")
        println(io, "\\cmidrule(lr){4-5}\\cmidrule(lr){6-7}")
        println(io, " & & [\\si{m^2}] & [\\%] & [t/d] & [\\%] & [t/d] \\\\\n\\midrule")
        for (source, name, ship, rig, area, _) in measured_ships
            savings, tonnes = measured_voyage(voyages, source)
            percent, per_day = measured_reports[source]
            println(io, join(("$name \\citep{$source}", ship,
                    @sprintf("%s %.0f", rig, area), percent, per_day,
                    error_text(savings), error_text(tonnes)), " & "), " \\\\")
        end
        beluga = read_table(study_file(:measured_savings, "beluga.csv"))
        percent, per_day = measured_reports["verkehrsrundschau2008beluga"]
        for area in beluga_crossing.areas
            savings, tonnes, _ = beluga_voyage(beluga, area)
            println(io, join(("Beluga SkySails \\citep{verkehrsrundschau2008beluga}",
                    @sprintf("%.0f m VLSFO ship", beluga_crossing.length),
                    @sprintf("kite %.0f", area), percent, per_day,
                    error_text(savings), error_text(tonnes)), " & "), " \\\\")
        end
        println(io, "\\bottomrule\n\\end{tabular}")
    end
end

"""
    beluga_means()

Mean fuel saved per day at sea [t] and mean share of the hours at sea the kite flies [%]
on the Beluga crossing, per kite area of [`beluga_crossing`](@ref).
"""
function beluga_means()
    table = read_table(study_file(:measured_savings, "beluga.csv"))
    return map(beluga_crossing.areas) do area
        _, tonnes, shares = beluga_voyage(table, area)
        (tonnes=mean(tonnes), share=100mean(shares))
    end
end

"""
    measured_numbers_file()

Write to paper/sections/measured_numbers.tex, from the measured savings study, by how much
our rotor's thrust departs from the Copenhagen's measured [%] at small apparent wind angles
at most, abeam and aft, the range of points by which our fuel saving exceeds that measured
with rotors, by how many it falls short of the Pyxis Ocean's, and the range of the shares
of the hours at sea [%] the kite flies and of the fuel it saves per day at sea [t] on the
Beluga crossing.
"""
function measured_numbers_file()
    copenhagen = read_table(study_file(:measured_savings, "copenhagen.csv"))
    voyages = read_table(study_file(:measured_savings, "measured_savings.csv"))
    excess = 100(copenhagen["thrust_model"] ./ copenhagen["thrust_measured"] .- 1)
    by_angle = Dict(zip(copenhagen["true_angle"], excess))
    bow = maximum(abs, excess[copenhagen["apparent_angle"] .< 50])
    rotor_gaps = [mean(first(measured_voyage(voyages, source))) -
                  parse(Float64, first(measured_reports[source]))
                  for (source, _, _, rig) in measured_ships if rig == "rotors"]
    pyxis_gap = parse(Float64, first(measured_reports["gcaptain2024pyxis"])) -
                mean(first(measured_voyage(voyages, "gcaptain2024pyxis")))
    belugas = beluga_means()
    numbers = ["CopenhagenThrustBow" => @sprintf("%.0f", bow),
        "CopenhagenThrustBeam" => @sprintf("%.0f", by_angle[102.0]),
        "CopenhagenThrustAft" => @sprintf("%.0f", by_angle[142.0]),
        "MeasuredRotorGap" => value_range(rotor_gaps, whole_number),
        "MeasuredPyxisGap" => @sprintf("%.0f", pyxis_gap),
        "BelugaTonnes" => value_range(getfield.(belugas, :tonnes), one_decimal),
        "BelugaFlightShare" => value_range(getfield.(belugas, :share), whole_number)]
    write_numbers("measured_numbers.tex", numbers, study_draft(:measured_savings))
end

"word of `rig` in the names of the number macros, each part capitalised: KiteRotors"
macro_word(rig) = join(uppercasefirst.(split(rig, '+')))

"word of each drive in the names of the number macros"
drive_words = ["vlsfo" => "Oil", "ammonia" => "Ammonia"]

"""
    numbers_file()

Write the numbers the paper and its extended abstract state as LaTeX macros `\\Num...` to
paper/sections/numbers.tex by [`number_macro`](@ref), the results marked at draft fidelity:
the goals, the [`reference_size_numbers`](@ref), the `highlight_limit` the paper build
checks, the run the results come from ([`step_run_words`](@ref)), the
[`trailing_text`](@ref) and [`trailing_summary`](@ref) of the class study, and of its
[`compared_table`](@ref) the
[`kite_rotor_numbers`](@ref), [`class_range_numbers`](@ref),
[`bulk_kite_numbers`](@ref), [`rig_lead_numbers`](@ref),
[`split_numbers`](@ref), [`payback_numbers`](@ref), [`premium_numbers`](@ref),
[`unit_cost_numbers`](@ref), [`fleet_share_numbers`](@ref) and [`market_numbers`](@ref),
the class study's [`margin_numbers`](@ref) over every rig, the
[`design_premium_numbers`](@ref) of the design study, the [`forecast_numbers`](@ref), the
[`side_force_numbers`](@ref) and the [`combination_numbers`](@ref).
"""
function numbers_file()
    every_rig = class_table()
    classes = compared_table(every_rig)
    every_cell = all_fleet_cells(every_rig)
    results = ["Trailing" => trailing_text(every_cell);
               "TrailingSummary" => trailing_summary(every_cell);
               kite_rotor_numbers(classes);
               class_range_numbers(classes); bulk_kite_numbers(classes);
               rig_lead_numbers(classes);
               split_numbers(classes); payback_numbers(classes);
               premium_numbers(classes); unit_cost_numbers(classes);
               design_premium_numbers(read_table(data_file("designs.csv")));
               fleet_share_numbers(classes); market_numbers(classes);
               margin_numbers(every_rig); forecast_numbers(); side_force_numbers();
               combination_numbers()]
    draft = paper_run.fidelity != :final
    write_whole(joinpath(sections, "numbers.tex")) do io
        for (name, text) in [goal_numbers(); reference_size_numbers()]
            print(io, number_macro(name, text, false))
        end
        print(io, number_macro("HighlightLimit", string(highlight_limit), false))
        results_run = step_run_words("classes", "classes.csv")
        print(io, number_macro("ResultsRun", results_run, false))
        for (name, text) in results
            print(io, number_macro(name, text, draft))
        end
    end
end

"""
    today_numbers_file()

Write the [`today_numbers`](@ref) of classes_today.csv as LaTeX macros `\\NumToday...` to
paper/sections/today_numbers.tex, marked at draft fidelity.
"""
function today_numbers_file()
    numbers = today_numbers(read_classes(data_file("classes_today.csv")))
    write_numbers("today_numbers.tex", numbers, paper_run.fidelity != :final)
end

"""
    today_numbers(table)

Name and text, of the class table `table` costed with each goal at its value known today,
of the mean over the classes and routes of the cost saving [%] on e-ammonia of the best
size of the kite and of the rotors, and per drive of the share [%] of the yearly cost of
carrying the fleet's cargo that the rig lowering each ship's cost most saves, fitted
wherever it saves.
"""
function today_numbers(table)
    numbers = Pair{String, String}[]
    for (drive, word) in drive_words
        cells = fleet_cells(table, drive)
        if drive == "ammonia"
            savings = fleet_savings(cells)
            push!(numbers, ("Saving$word$(macro_word(rig))" => whole_number(savings[rig])
                            for rig in ("kite", "rotors"))...)
        end
        saved = sum(cell.bill * max(0.0, maximum(values(cell.savings))) / 100
                    for cell in cells)
        bill = sum(cell.bill for cell in cells)
        push!(numbers, "FleetSavedShare$word" => whole_number(100saved / bill))
    end
    return ["Today" * name => text for (name, text) in numbers]
end

"""
    reference_size_numbers()

Name and text of the area [m^2] of each of the [`reference_rigs`](@ref).
"""
reference_size_numbers() = ["ReferenceArea" * macro_word(rig) => whole_number(area)
                            for (rig, area) in reference_rigs]

"""
    goal_numbers()

Name and text of the goals the abstracts state: canopy life, and the canopy price of the
reference kite and of the kite of [`large_kite_area`](@ref); the largest of the
[`kite_gap_biases`](@ref); and of the `DRAFT_SPREAD` of a draft result
[points].
"""
function goal_numbers()
    return ["CanopyLifeGoal" => @sprintf("\\num{%.0f}", assumptions[:canopy_life]),
        "CanopyPrice" => estimate_text(reference_canopy_price(assumptions)),
        "CanopyPriceLargeKite" => estimate_text(WindShipOpt.canopy_price(assumptions,
            large_kite_area, assumptions[:kite_aspect_ratio])),
        "KiteGapBias" => one_decimal(maximum(maximum ∘ values, values(kite_gap_biases))),
        ("DraftSpread" * uppercasefirst(string(part)) => one_decimal(spread)
         for (part, spread) in pairs(DRAFT_SPREAD))...]
end

"projected area [m^2] of the kite of the largest container ships in the canopy examples"
large_kite_area = 16000.0

"projected area [m^2] of the small single-skin kite in the single-skin example"
small_single_skin_area = 100.0

"cloth margin of the cloth check's stronger case, about what the SkySails kite's cloth held"
strong_cloth_margin = 6.0

"tether force limit per projected area [kN/m^2] of the surveyed kites [@faggiani2018]"
survey_force_per_area = 0.45

"cost [EUR] per flat m^2 of the surveyed kite's bridle [@joshi2024refeconomic, p. 7]"
survey_bridle_cost = 8.0

"`value` as a number of its own digits, as an input is written"
input_text(value) = @sprintf("%g", value)

"`value` in `\\num`, to three significant digits"
three_digits(value) = latex_number(round(value; sigdigits=3))

"`value` to two decimals"
two_decimals(value) = @sprintf("%.2f", value)

"`inputs` with as many cells as keep the cloth of a kite of mean `chord` [m] light"
narrow_cells(inputs, chord) = with_value(inputs, :canopy_chord_cells,
    max(inputs[:canopy_chord_cells],
        chord * inputs[:canopy_chord_cells] / WindShipOpt.light_cloth_chord(inputs)))

"""
    worked_kite_numbers(inputs)

Name and text of what the paper works out by hand at `inputs` for the reference kite of the
[`reference_rigs`](@ref) and the kite of [`large_kite_area`](@ref): the
[`hardware_numbers`](@ref), [`canopy_numbers`](@ref), [`cloth_check_numbers`](@ref) and
[`survey_numbers`](@ref).
"""
function worked_kite_numbers(inputs)
    area, aspect_ratio = reference_kite_shape(inputs)
    return [hardware_numbers(inputs, area, aspect_ratio);
        canopy_numbers(inputs, area, aspect_ratio);
        cloth_check_numbers(inputs, area, aspect_ratio); survey_numbers(inputs)]
end

"""
    hardware_numbers(inputs, area, aspect_ratio)

Name and text at `inputs` of the terms, price and parts' shares of the hardware of a kite of
projected `area` [m^2] and `aspect_ratio`, of its deck mass and of its tether.
"""
function hardware_numbers(inputs, area, aspect_ratio)
    force = 1e3inputs[:kite_max_force_per_area] * area
    parts = WindShipOpt.kite_price_parts(area, force, nothing, inputs)
    masses = WindShipOpt.kite_deck_masses(area, force, inputs)
    winch = WindShipOpt.made_cost(inputs, :winch_cost_per_mass) * masses.winch
    share(part) = whole_number(100part / (sum(parts) - parts.installation))
    model, _, tether_diameter = WindShipOpt.kite_model(area, aspect_ratio, inputs)
    tether = WindShipOpt.rope_mass(tether_diameter, model.tether_length, inputs)
    mast = inputs.entries[:launch_mast_mass_per_size]
    return ["KiteForcePerArea" => input_text(inputs[:kite_max_force_per_area]),
        "KiteForce" => whole_number(1e-3force), "KiteForceNewton" => three_digits(force),
        "MarketFactor" => input_text(inputs[:market_price_factor]),
        "InstalledFactor" => input_text(1 + inputs[:installation_fraction]),
        "WinchCost" => input_text(inputs[:winch_cost_per_mass]),
        "WinchMadeCost" =>
            two_decimals(WindShipOpt.made_cost(inputs, :winch_cost_per_mass)),
        "WinchMassPerForce" => input_text(inputs[:winch_mass_per_force]),
        "SteelCost" => input_text(inputs[:welded_steel_cost_per_mass]),
        "MastMassPerSize" => input_text(1e3inputs[:launch_mast_mass_per_size]),
        "MastMassPerSizeLow" => input_text(mast.low),
        "MastMassPerSizeHigh" => input_text(mast.high),
        "AvionicsCost" => latex_number(inputs[:kite_avionics_cost]),
        "DriveCostPerKilowatt" =>
            input_text(WindShipOpt.drive_cost_per_power(inputs)),
        "DriveCost" => input_text(1e-3WindShipOpt.drive_cost_per_power(inputs)),
        "ControlPowerPerForce" => input_text(inputs[:control_unit_power_per_force]),
        "ControlMassPerForce" => input_text(inputs[:control_unit_mass_per_force]),
        "ControlsCost" => latex_number(inputs[:kite_controls_cost]),
        "KiteHardwarePrice" => three_digits(inputs[:market_price_factor] * sum(parts)),
        "KiteDeckMass" => whole_number(1e-3sum(masses)),
        "KiteWinchShare" => share(winch), "KiteMastShare" => share(parts.deck - winch),
        "KiteControlUnitShare" => share(parts.control_unit),
        "TetherLengthRatio" => input_text(inputs[:tether_length_ratio]),
        "KiteTetherLength" => whole_number(model.tether_length),
        "TetherDensity" => input_text(inputs[:tether_rope_density]),
        "TetherStress" => @sprintf("\\num{%g}", inputs[:tether_stress]),
        "TetherPrice" => input_text(inputs[:tether_price]),
        "KiteTetherMass" => one_decimal(1e-3tether),
        "KiteTetherCost" => three_digits(inputs[:tether_price] * tether)]
end

"""
    canopy_numbers(inputs, area, aspect_ratio)

Name and text at `inputs` of the cloth, mass and price of the ram-air canopy of a kite of
projected `area` [m^2] and `aspect_ratio` and of the kite of [`large_kite_area`](@ref), of
narrower cells on the latter, and of the single-skin canopy.
"""
function canopy_numbers(inputs, area, aspect_ratio)
    chord(area) = WindShipOpt.mean_chord(area, aspect_ratio)
    light_chord = WindShipOpt.light_cloth_chord(inputs)
    mass(area, inputs=inputs) =
        two_decimals(WindShipOpt.Canopy(inputs, area, aspect_ratio).mass_per_area)
    price(area, inputs=inputs) = WindShipOpt.canopy_price(inputs, area, aspect_ratio)
    costs = WindShipOpt.canopy_cost_parts(inputs, area, aspect_ratio)
    priced(cost) = whole_number(inputs[:market_price_factor] * cost)
    single(area) = WindShipOpt.Canopy(inputs, area, aspect_ratio, WindShipOpt.SingleSkin())
    large = large_kite_area
    narrow = narrow_cells(inputs, chord(large))
    return ["LightClothChord" => whole_number(light_chord),
        "LightClothArea" => whole_number(rounded_estimate(aspect_ratio * light_chord^2)),
        "ClothAreaRatio" => one_decimal(WindShipOpt.cloth_area_ratio(inputs)),
        "ClothWeight" => input_text(inputs[:canopy_cloth_weight]),
        "KiteCanopyMass" => mass(area),
        "KiteLoadPathMass" => two_decimals(WindShipOpt.load_path_mass(inputs, area,
            aspect_ratio, inputs[:kite_max_force_per_area])),
        "KiteCanopyPrice" => whole_number(price(area)),
        "KiteCanopyCloth" => priced(costs.cloth),
        "KiteCanopySewing" => priced(costs.sewing),
        "KiteCanopyLoadPath" => priced(costs.lines + costs.tapes),
        "KiteCanopyLines" => priced(costs.lines),
        "LargeKiteArea" => whole_number(large),
        "LargeKiteClothWeight" =>
            whole_number(WindShipOpt.cloth_weight(inputs, chord(large))),
        "LargeKiteCanopyMass" => mass(large),
        "LargeKiteCanopyPrice" => whole_number(price(large)),
        "LargeKiteNarrowCellsMass" => mass(large, narrow),
        "LargeKiteNarrowCellsPrice" => whole_number(price(large, narrow) - price(large)),
        "SingleSkinLineRatio" => input_text(inputs[:single_skin_line_ratio]),
        "SmallSingleSkinArea" => whole_number(small_single_skin_area),
        "SmallSingleSkinMass" => two_decimals(single(small_single_skin_area).mass_per_area),
        "KiteSingleSkinMass" => two_decimals(single(area).mass_per_area),
        "KiteSingleSkinPrice" => priced(single(area).cost_per_area),
        "KiteCellWidth" => one_decimal(chord(area) / inputs[:canopy_chord_cells]),
        "LargeKiteCellWidth" => one_decimal(chord(large) / inputs[:canopy_chord_cells])]
end

"""
    cloth_check_numbers(inputs, area, aspect_ratio)

Name and text at `inputs` of the strength margin of the cloth of a kite of projected `area`
[m^2] and `aspect_ratio`: the radius its skin bulges to, its peak tension and the margins of
new and aged cloth, and where and how much heavier the cloth grows at
[`strong_cloth_margin`](@ref).
"""
function cloth_check_numbers(inputs, area, aspect_ratio)
    chord = WindShipOpt.mean_chord(area, aspect_ratio)
    cell_width = chord / inputs[:canopy_chord_cells]
    tension = WindShipOpt.skin_tension(inputs, cell_width)
    weight = inputs[:canopy_cloth_weight]
    strong = with_value(inputs, :canopy_cloth_margin, strong_cloth_margin)
    strong_chord = WindShipOpt.light_cloth_chord(strong)
    price(inputs) = WindShipOpt.canopy_price(inputs, area, aspect_ratio)
    return ["KiteSkinRadius" => one_decimal(inputs[:canopy_skin_radius_ratio] * cell_width),
        "KiteSkinTension" => one_decimal(1e-3tension),
        "KiteNewClothMargin" =>
            whole_number(inputs[:canopy_cloth_specific_strength] * weight / tension),
        "KiteAgedClothMargin" =>
            one_decimal(WindShipOpt.aged_strength(inputs, weight) / tension),
        "StrongClothMargin" => input_text(strong_cloth_margin),
        "StrongLightClothChord" => whole_number(strong_chord),
        "StrongLightClothArea" =>
            whole_number(rounded_estimate(aspect_ratio * strong_chord^2)),
        "KiteStrongClothWeight" => whole_number(WindShipOpt.cloth_weight(strong, chord)),
        "KiteStrongCanopyMass" => two_decimals(
            WindShipOpt.Canopy(strong, area, aspect_ratio).mass_per_area),
        "KiteStrongPriceRise" => whole_number(100(price(strong) / price(inputs) - 1))]
end

"`inputs` with the surveyed kites' [`survey_force_per_area`](@ref)"
surveyed(inputs) = with_value(inputs, :kite_max_force_per_area, survey_force_per_area)

"cost [USD/m^2] per projected m^2 of the surveyed fabric and of the surveyed bridle"
survey_costs(inputs) = map(cost -> inputs[:usd_per_eur] *
    WindShipOpt.SURVEY_FLAT_AREA_RATIO * cost,
    (fabric=inputs[:canopy_fabric_cost], bridle=survey_bridle_cost))

"""
    survey_numbers(inputs)

Name and text of the check of the canopy's build-up at `inputs` against the survey: the
surveyed kite's area and force limit per area, the survey's bridle, its kite's build-up at
the survey's stage over the survey, and the bridle over its lines as rope.
"""
function survey_numbers(inputs)
    area, aspect_ratio = inputs[:canopy_survey_area], inputs[:kite_aspect_ratio]
    sewn = with_value(surveyed(inputs), :canopy_sewing_wage_ratio, 1.0)
    at_survey_stage = with_value(sewn, :production_unit, inputs[:survey_series_units])
    (; fabric, bridle) = survey_costs(inputs)
    costs = WindShipOpt.canopy_cost_parts(at_survey_stage, area, aspect_ratio)
    return ["SurveyKiteArea" => input_text(area),
        "SurveyForcePerArea" => input_text(survey_force_per_area),
        "SurveyBridleCost" => whole_number(bridle),
        "SurveyBuildUpRatio" => two_decimals(sum(costs) / (fabric + bridle)),
        "SurveyBridleRatio" => one_decimal(bridle / costs.lines)]
end

"`change` as a whole number with its sign in maths, 0 where it rounds to zero"
function signed_whole(change)
    rounded = round(Int, change)
    return iszero(rounded) ? "0" : @sprintf("\$%+d\$", rounded)
end

"cell width [m] of the SkySails kite, the narrowest cells of the canopy variants"
skysails_cell_width = 0.5

"""
    canopy_variants(inputs, area, aspect_ratio)

Name and inputs of each variant of the cells of the canopy of a kite of projected `area`
[m^2] and `aspect_ratio` at `inputs`: the base, the ends of the range of its cells to the
chord, cells narrow enough to keep the cloth's base weight, the SkySails kite's cells and
no rib cloth.
"""
function canopy_variants(inputs, area, aspect_ratio)
    cells = inputs.entries[:canopy_chord_cells]
    chord = WindShipOpt.mean_chord(area, aspect_ratio)
    with_cells(count) = with_value(inputs, :canopy_chord_cells, count)
    return ["Base, $(input_text(cells.value)) cells to the chord" => inputs,
        "$(input_text(cells.high)) cells to the chord" => with_cells(cells.high),
        "$(input_text(cells.low)) cells to the chord" => with_cells(cells.low),
        "Narrower cells, not heavier cloth" => narrow_cells(inputs, chord),
        "Cells of \\SI{$(input_text(skysails_cell_width))}{m}, as on the SkySails kite" =>
            with_cells(chord / skysails_cell_width),
        "No ribs" => with_value(inputs, :canopy_rib_cloth_ratio, 0.0)]
end

"""
    canopy_variants_tabular(inputs)

LaTeX tabular of the price change and the mass of the canopy of the reference kite and of
the kite of [`large_kite_area`](@ref) in each of the [`canopy_variants`](@ref) at `inputs`,
the base mass with its range over the inputs it reads at their force limit.
"""
function canopy_variants_tabular(inputs)
    area, aspect_ratio = reference_kite_shape(inputs)
    areas = (area, large_kite_area)
    price(inputs, area) = WindShipOpt.canopy_price(inputs, area, aspect_ratio)
    mass(inputs, area) = WindShipOpt.Canopy(inputs, area, aspect_ratio).mass_per_area
    variants = [canopy_variants(inputs, area, aspect_ratio) for area in areas]
    return sprint() do io
        println(io, "\\begin{tabular}{@{}lrrrr@{}}\n\\toprule")
        println(io, " & ", join(("\\multicolumn{2}{c}{\\SI{$(whole_number(area))}{m^2}}"
                                 for area in areas), " & "), " \\\\")
        println(io, "\\cmidrule(lr){2-3}\\cmidrule(l){4-5}")
        println(io, "Variant", " & Price change [USD/m\$^2\$] & Mass [kg/m\$^2\$]"^2,
            " \\\\\n\\midrule")
        for (row, (name, _)) in enumerate(first(variants))
            cells = map(zip(areas, variants)) do (area, kinds)
                variant = last(kinds[row])
                text = two_decimals(mass(variant, area))
                if row == 1
                    low, high = input_extrema(inputs -> mass(inputs, area), variant;
                        fixed=(:kite_max_force_per_area,))
                    text *= " ($(two_decimals(low))--$(two_decimals(high)))"
                end
                change = price(variant, area) - price(inputs, area)
                string(signed_whole(change), " & ", text)
            end
            println(io, name, " & ", join(cells, " & "), " \\\\")
        end
        println(io, "\\bottomrule\n\\end{tabular}")
    end
end

"""
    canopy_price_tabular(inputs)

LaTeX tabular of the survey's canopy cost beside the [`canopy_cost_parts`](@ref), cost and
price at `inputs` of the surveyed kite at its own force limit per area and of the reference
kite and the kite of [`large_kite_area`](@ref).
"""
function canopy_price_tabular(inputs)
    area, aspect_ratio = reference_kite_shape(inputs)
    sizes = [(inputs[:canopy_survey_area], surveyed(inputs)), (area, inputs),
        (large_kite_area, inputs)]
    columns = map(sizes) do (area, sized)
        costs = WindShipOpt.canopy_cost_parts(sized, area, aspect_ratio)
        [costs.cloth, costs.sewing, costs.lines, costs.tapes, sum(costs),
            inputs[:market_price_factor] * sum(costs)]
    end
    (; fabric, bridle) = survey_costs(inputs)
    survey = [fabric, nothing, bridle, nothing, fabric + bridle, nothing]
    rows = ["Cloth, \\SI{\\NumClothAreaRatio}{m^2} at its weight",
        "Sewing and reinforcements", "Bridle lines, Dyneema", "Tapes, polyester", "Cost",
        "Price at a market factor of \\NumMarketFactor"]
    cell(cost) = isnothing(cost) ? "" : whole_number(cost)
    return sprint() do io
        println(io, "\\begin{tabular}{@{}lrrrr@{}}\n\\toprule")
        println(io, " & Survey & ", join(("\\SI{$(whole_number(area))}{m^2}"
                                          for (area, _) in sizes), " & "), " \\\\")
        println(io, "\\midrule")
        for (row, name) in enumerate(rows)
            println(io, name, " & ", join(cell.([survey[row]; getindex.(columns, row)]),
                " & "), " \\\\")
        end
        println(io, "\\bottomrule\n\\end{tabular}")
    end
end

"""
    worked_examples()

Write the paper's worked examples at the input file's values to paper/sections: the
[`worked_kite_numbers`](@ref) to worked_numbers.tex, the [`canopy_price_tabular`](@ref) to
canopy_price_table.tex and the [`canopy_variants_tabular`](@ref) to
canopy_variants_table.tex.
"""
function worked_examples()
    inputs = Assumptions()
    write_numbers("worked_numbers.tex", worked_kite_numbers(inputs), false)
    for (name, tabular) in ("canopy_price_table.tex" => canopy_price_tabular,
        "canopy_variants_table.tex" => canopy_variants_tabular)
        write_whole(io -> print(io, tabular(inputs)), joinpath(sections, name))
    end
end

"mean cost saving [%] over fleet `cells` of each rig routed on all of them, by rig"
fleet_savings(cells) = Dict(rig => mean(cell.savings[rig] for cell in cells)
                            for rig in keys(first(cells).savings)
                            if all(cell -> haskey(cell.savings, rig), cells))

"""
    kite_rotor_numbers(classes)

Name and text, per drive, of the median over the [`fleet_cells`](@ref) of the bulk
carriers and tankers in the class table `classes` of the rotors' lead over the kite
[points].
"""
function kite_rotor_numbers(classes)
    types = [type for (word, _, kinds) in ship_types if word in ("BulkCarrier", "Tanker")
             for type in kinds]
    ships = ship_classes()
    numbers = Pair{String, String}[]
    for (drive, word) in drive_words
        cells = filter(cell -> ships[cell.class].type in types, fleet_cells(classes, drive))
        lead = median(cell.savings["rotors"] - cell.savings["kite"] for cell in cells)
        push!(numbers, "RotorLeadBulkTanker$word" => whole_number(lead))
    end
    return numbers
end

"""
    class_range_numbers(table)

Name and text, from the class table `table`, per deck rig of the most units of any cheapest
size.
"""
function class_range_numbers(table)
    classes = class_order(table)
    numbers = Pair{String, String}[]
    for rig in filter(in(table["rig"]), deck_rig_names)
        cheapest = filter(!isnothing, [cheapest_row(table, class, route, drive, rig)
                                       for class in classes
                                       for route in unique(table["route"])
                                       for (drive, _) in drive_words])
        push!(numbers, "MostUnits$(macro_word(rig))" =>
            whole_number(maximum(table["units"][cheapest])))
    end
    return numbers
end

"""
    unit_cost_numbers(table)

Name and text, from the class table `table`, of the range over the container ships and the
routes of the cost per TEU-kilometre [US cents] of the ship without a rig on VLSFO, and of
that range per car-kilometre for the car carrier.
"""
function unit_cost_numbers(table)
    classes = read_table(joinpath(root, "data", "ship_classes.csv"))
    numbers = Pair{String, String}[]
    for (unit, name) in (("TEU", "TeuKm"), ("CEU", "CarKm"))
        cents = Float64[]
        for i in rows(classes, "cargo_unit" => unit), route in unique(table["route"])
            bare = cheapest_row(table, classes["name"][i], route, "vlsfo", "none")
            isnothing(bare) && continue
            push!(cents,
                100table["cost"][bare] * table["cargo"][bare] / classes["unit_capacity"][i])
        end
        push!(numbers, "CostPer$name" => value_range(cents, two_digits))
    end
    return numbers
end

"""
    fleet_share_numbers(table)

Name and text, per drive of the class table `table`, of the share [%] of the yearly cost of
carrying the fleet's cargo that each of its [`single_rigs`](@ref) leads on, the total of
that cost [billion USD] and, on VLSFO, the tank-to-wake CO2 that carrying it without a rig
emits [million t a year]; and the shares of the IMO transport work and of shipping's CO2 in
the IMO inventory the classes' size bins carry.
"""
function fleet_share_numbers(table)
    numbers = Pair{String, String}[]
    for (drive, word) in drive_words
        cells = fleet_cells(table, drive)
        split = fleet_split(cells)
        bill = fleet_total(split, :bill)
        emitted = sum(cell.work * table["carbon"][cell.bare] for cell in cells)
        push!(numbers, "FleetBill$word" => whole_number(bill / 1e9))
        drive == "vlsfo" && push!(numbers, "FleetEmitted$word" => two_digits(1e-12emitted))
        for (_, rig) in single_rigs(table)
            push!(numbers, "FleetShare$(word)$(macro_word(rig))" =>
                whole_number(100split[rig].bill / bill))
        end
    end
    _, work_share = fleet_work()
    fuel_share = read_table(joinpath(pkgdir(WindShipOpt), "data",
        "ship_classes.csv"))["fuel_share"]
    push!(numbers, "FleetWorkShare" => whole_number(100work_share),
        "FleetFuelShare" => whole_number(100sum(fuel_share)))
    return numbers
end

"""
    market_numbers(table)

Name and text, per drive of the class table `table`, of the [`market_range`](@ref) of the
sales of the [`fleet_market`](@ref) of each of the [`single_rigs`](@ref); and of what the
best rig fitted wherever one clearly saves saves the fleet a year: the cost [billion USD],
its share [%] of the yearly cost of carrying the fleet's cargo and, on VLSFO, the CO2
[million t].
"""
function market_numbers(table)
    numbers = Pair{String, String}[]
    for (drive, word) in drive_words
        market = fleet_market(cell_markets(table, drive))
        for (_, rig) in single_rigs(table)
            push!(numbers, "Market$word$(macro_word(rig))Sales" =>
                market_range(market[rig], :sales))
        end
        (; saved, carbon) = market["any"].high
        bill = sum(cell.bill for cell in fleet_cells(table, drive))
        push!(numbers, "FleetSaved$word" => two_digits(1e-9saved),
            "FleetSavedShare$word" => whole_number(100saved / bill))
        drive == "vlsfo" && push!(numbers, "FleetCarbon$word" => two_digits(1e-12carbon))
    end
    return numbers
end

"""
    margin_numbers(table)

Name and text, per drive of the class table `table` and per one of its
[`single_rigs`](@ref) leading somewhere in its [`fleet_margins`](@ref) there: the rig's
margin over the next best with its error [billion USD a year] and in tank-to-wake CO2 on
VLSFO, in fuel elsewhere [million t a year]; what its makers sell a year there, its
[`rig_markets`](@ref) entry, with the error of the recurring part [billion USD a year],
and the share [%] that recurs; and the share [%] of the saving against no rig of every rig
leading somewhere, the pair included, that their margins make up.
"""
function margin_numbers(table)
    numbers = Pair{String, String}[]
    for (drive, word) in drive_words
        margins = fleet_margins(fleet_cells(table, drive))
        markets = rig_markets(table, margins)
        measure, measure_word, scale = drive == "vlsfo" ?
                                       (:carbon, "Carbon", 1e-12) : (:fuel, "Fuel", 1e-9)
        for (_, rig) in single_rigs(table)
            haskey(margins, rig) || continue
            (; own, margin, margin_error) = margins[rig]
            name = word * macro_word(rig)
            kept = sum(getfield(cell_margin(table, cell, rig, next), measure)
                       for (cell, next) in own)
            (; once, recurring, error) = markets[rig]
            push!(numbers,
                "Margin$name" => error_cell(1e-9margin, 1e-9margin_error; finest=1),
                "Margin$measure_word$name" => two_digits(scale * kept),
                "Makers$name" => error_cell(1e-9(once + recurring), 1e-9error; finest=1),
                "MakersRecurringShare$name" =>
                    whole_number(100recurring / (once + recurring)))
        end
        margin, saved = (sum(getfield(entry, measure) for entry in values(margins))
                         for measure in (:margin, :saved))
        push!(numbers, "MarginTotalShare$word" => whole_number(100margin / saved))
    end
    return numbers
end

"""
    cell_margin(table, cell, rig, next)

The [`cell_saving`](@ref) of `rig` on a fleet `cell` of class table `table` less that of
the rig `next`, none for `"none"`.
"""
function cell_margin(table, cell, rig, next)
    saving = cell_saving(table, cell, rig)
    next == "none" && return saving
    return map(-, saving, cell_saving(table, cell, next))
end

"""
    forecast_numbers()

Name and text of the forecast result re-planned live: per rig the share of its cost saving
kept [%] with its error by [`kept_cell`](@ref); the departures on which every rig found a
passage; and the [`forecast_lead_cell`](@ref) live and with perfect foresight.
"""
function forecast_numbers()
    kept = read_table(data_file("forecast_result_kept.csv"))
    result = read_table(data_file("forecast_result.csv"))
    rigs = last.(study_rigs(result))
    return [["ForecastKept" * macro_word(rig) => kept_cell(kept, rig, "live")
             for rig in rigs];
            "ForecastDepartures" =>
                string(length(forecast_departures(result, rigs...)));
            "ForecastLeadLive" => forecast_lead_cell(result, "live");
            "ForecastLeadPerfect" => forecast_lead_cell(result, "false")]
end

"""
    combination_numbers()

Name and text of the kite-and-rotors study by [`pair_leads`](@ref): the run it comes from,
its number of cases, the cases where the pair clearly leads both rigs alone, the largest
gain over the better of them and the range of the gains elsewhere, in whole points.
"""
function combination_numbers()
    cells = pair_leads(read_table(data_file("combination_pairs.csv")),
        read_table(data_file("combination_departures.csv")))
    leading = filter(cell -> cell.leads, cells)
    others = [cell.gain for cell in cells if !cell.leads]
    best = argmax(cell -> cell.gain, cells)
    words(cell) =
        "the $(cell.ship) to $(route_label(cell.route)) on $(fuel_names[cell.drive])"
    return ["CombinationRun" => step_run_words("combination_data", "combination_pairs.csv"),
        "CombinationCases" => string(length(cells)),
        "CombinationLeading" => isempty(leading) ? "none" : listed(words.(leading)),
        "CombinationBestGain" => whole_points(best.gain),
        "CombinationOtherGains" =>
            isempty(others) ? "--" : value_range(others, whole_number)]
end

"rigs whose side force, leeway and loss on a weak hull the text quotes"
side_force_rigs = ("kite", "wings", "rotors")

"names of the e-ammonia ships of the model-part study"
part_study_ammonia_ships() =
    [name for (name, design) in study_ships() if design.drive == :ammonia]

"cost saving [%] of `rig` on `ship` with model part `part` off, in model-part table `parts`"
function part_saving(parts, ship, rig, part)
    cost(name) =
        only(parts["cost"][rows(parts, "ship" => ship, "rig" => name, "part" => part)])
    return percent_saving(cost(rig), cost("none"))
end

"""
    weak_hull_losses(rig)

Points of cost saving the hull's side-force slope at its low bound takes from `rig` on each
e-ammonia ship of the model-part study.
"""
function weak_hull_losses(rig)
    parts = read_table(study_file(:model_parts, "model_parts.csv"))
    return [part_saving(parts, ship, rig, "none") -
            part_saving(parts, ship, rig, "weak_hull")
            for ship in part_study_ammonia_ships()]
end

"""
    side_force_numbers()

Name and text, per rig of `side_force_rigs`, from the model-part study, over its e-ammonia
ships: the share of the cost saving with a side force free of leeway and rudder drag that
this drag takes [%], and the points the hull's side-force slope at its low bound takes from
the saving.
"""
function side_force_numbers()
    parts = read_table(study_file(:model_parts, "model_parts.csv"))
    numbers = Pair{String, String}[]
    for rig in side_force_rigs
        name = macro_word(rig)
        taken = [100(1 - part_saving(parts, ship, rig, "none") /
                         part_saving(parts, ship, rig, "side_force"))
                 for ship in part_study_ammonia_ships()]
        push!(numbers, "SideForce$name" => value_range(taken, whole_number),
            "WeakHull$name" => value_range(weak_hull_losses(rig), whole_number))
    end
    return numbers
end

"""
    bulk_kite_numbers(table)

Name and text of the [`mean_savings`](@ref) of the kite on VLSFO in cost and in tank-to-wake
CO2 [%] over the classes of the class table `table` whose cargo is in tonnes.
"""
function bulk_kite_numbers(table)
    classes = ship_classes()
    names = filter(name -> classes[name].cargo_unit == :tonne, class_order(table))
    cost, carbon = mean_savings(table, ("cost", "carbon"), names, "vlsfo", "kite")
    return ["SavingOilBulkKite" => whole_number(cost),
        "CarbonBulkKite" => whole_number(carbon)]
end

"kinds of ship the paper recommends a rig for: word in number macros, label, ship types"
ship_types = (("Container", "Container ships", ("container",)),
    ("CarCarrier", "Car carriers", ("vehicle carrier",)),
    ("BulkCarrier", "Bulk carriers", ("bulk carrier",)),
    ("Tanker", "Tankers", ("oil product tanker", "crude oil tanker")),
    ("GeneralCargo", "General cargo ships", ("general cargo",)))

"""
    rig_lead(cells)

Of the mean cost saving [%] of each rig over fleet `cells`: the rig saving most, its
rival, the one level with it where there is one and else the next, the margin between
them [points] with its [`gap_error`](@ref), the `verdict` of the [`fleet_leaders`](@ref),
`"leads"`, `"level"` or `"none"` where no rig clearly saves, and the lead of the kite over
the rotors [points].
"""
function rig_lead(cells)
    savings = fleet_savings(cells)
    ranked = sort(collect(keys(savings)); by=rig -> -savings[rig])
    leaders = sort(fleet_leaders(savings, cells); by=rig -> -savings[rig])
    rig, rival = first(ranked), length(leaders) > 1 ? leaders[2] : ranked[2]
    margin = savings[rig] - savings[rival]
    verdict = isempty(leaders) ? "none" : length(leaders) > 1 ? "level" : "leads"
    return (; rig, rival, margin, error=first(gap_error(cells, ones(length(cells)), rig,
            rival)), verdict, kite_lead=savings["kite"] - savings["rotors"])
end

"""
    priced_kite(area, class)

Kite of `area` [m^2] for a ship of `class` built for what it costs, flying no course.
"""
function priced_kite(area, class)
    return KiteRig(area, design_aspect_ratio, Hull(class, assumptions), assumptions;
        courses=Float64[])
end

"""
    kite_goal_points(table, class, route, drive)

Points of cost saving, with the cheapest kite and its flying held, that its canopy costs per
unit of inverse canopy life and that one kite lost a year costs; `nothing` without the trip.
"""
function kite_goal_points(table, class, route, drive)
    bare = rows(table, "class" => class, "drive" => drive, "route" => route,
        "rig" => "none")
    row = cheapest_row(table, class, route, drive, "kite")
    (isempty(bare) || isnothing(row)) && return nothing
    rig = priced_kite(table["area"][row], ship_classes()[class])
    work, trips = yearly_trips(table, row, route)
    points_per_usd = 100 / (work * only(table["cost"][bare]))
    hours = trips * (table["flight_share"][row] * 24table["days"][row] +
                     table["launches"][row] * assumptions[:kite_cycle_canopy_hours])
    return (canopy=first(WindShipOpt.consumable_costs(rig, assumptions)) * hours *
                   points_per_usd,
        crash=WindShipOpt.crash_cost(rig, assumptions) * points_per_usd)
end

"""
    kite_limits(table, classes, drive, lead)

[`WindShipOpt.lead_limits`](@ref) of the kite's `lead` over the rotors on `classes`, the
costs of its goals the mean over their routes of [`kite_goal_points`](@ref).
"""
function kite_limits(table, classes, drive, lead)
    points = filter(!isnothing, [kite_goal_points(table, class, route, drive)
                                 for class in classes for route in unique(table["route"])])
    return WindShipOpt.lead_limits(lead, assumptions[:canopy_life],
        mean(point.canopy for point in points), mean(point.crash for point in points))
end

"""
    rig_lead_rows(table)

For each of `ship_types` and drive of the class table `table`: its words and label, its
name in the text among `ship_places`, the [`rig_lead`](@ref), its [`kind_savings`](@ref)
as `per_ship`, and the canopy life [h] and kites lost a year of
[`kite_limits`](@ref).
"""
function rig_lead_rows(table)
    classes = ship_classes()
    cells = Dict(drive => fleet_cells(table, drive) for (drive, _) in drive_words)
    return [begin
                names = [name for name in class_order(table) if classes[name].type in types]
                own = filter(cell -> cell.class in names, cells[drive])
                lead = rig_lead(own)
                per_ship = kind_savings(table, own)
                (; word, label, name=lowercase(label), where=ship_places, drive,
                    drive_word, lead..., per_ship,
                    kite_limits(table, names, drive, lead.kite_lead)...)
            end
            for (word, label, types) in ship_types for (drive, drive_word) in drive_words]
end

"""
    life_limit_text(life)

Text of the canopy life [h] `life`, to the hundred; a dash where the kite has no lead.
"""
life_limit_text(life) = isnan(life) ? "--" : @sprintf("\\num{%.0f}", 100round(life / 100))

"""
    rig_lead_numbers(table)

Name and text, from the [`rig_lead_rows`](@ref) of the class table `table`, of the
[`verdict_text`](@ref) on car carriers, the [`advice_text`](@ref), per drive the
[`highlight_text`](@ref) and the [`answer_ranges`](@ref), their CO2 on VLSFO alone, and on
container ships on VLSFO where the kite falls behind the rotors.
"""
function rig_lead_numbers(table)
    rows = rig_lead_rows(table)
    numbers = ["Advice" => advice_text(rows)]
    for (drive, word) in drive_words
        push!(numbers, "HighlightAdvice$word" => highlight_text(rows, drive))
        own = filter(row -> row.drive == drive, rows)
        answers = answer_ranges(own)
        drive == "ammonia" && filter!(answer -> first(answer) != "Carbon", answers)
        push!(numbers, ("Answer$name$word" => text for (name, text) in answers)...)
    end
    push!(numbers,
        "VerdictCarCarrier" => verdict_text(filter(row -> row.word == "CarCarrier", rows)))
    for row in rows
        (row.word, row.drive) == ("Container", "vlsfo") || continue
        name = row.drive_word * row.word
        push!(numbers, "KiteLifeLimit$name" => life_limit_text(row.life),
            "KiteLossLimit$name" => crash_cell(row.losses))
    end
    return numbers
end

"name of each drive in the text"
fuel_names = Dict("vlsfo" => "fuel oil", "ammonia" => "e-ammonia")

"most characters a highlight of the paper may have"
highlight_limit = 85

"names of the rigs in the text, with the verb a rig leads by"
rig_subjects = Dict("kite" => ("the kite", "leads"), "wings" => ("the wing sails", "lead"),
    "rotors" => ("the rotors", "lead"), "suction" => ("the suction sails", "lead"),
    "vtol" => ("the VTOL kite", "leads"), "lei" => ("the LEI kite", "leads"),
    pair_rig => ("the kite and rotors", "lead"))

"""
    trailing_reasons()

Why each rig the Results explain trails the others where it leads nowhere, by rig, at the
inputs in use.
"""
trailing_reasons() = Dict("wings" => "a square metre of wing sail pulls about a fifth as \
        hard as one of rotor, so on the deck they can take they save less fuel\
        \\inpaper{ (\\cref{sec:res_forces})}",
    "suction" => "a suction sail's highest lift coefficient, \
        \\given{$(assumptions[:suction_max_lift_coefficient])}, is about half a rotor's, \
        so a square metre of it pulls half to two thirds as hard as one of rotor, and its \
        fan takes back part of what that saves\\inpaper{ (\\cref{sec:deck_rigs})}",
    "vtol" => "its wing weighs many times a soft kite of its area and grows heavier with \
        its span to the power \\given{$(assumptions[:rigid_mass_exponent])}, so its best \
        size is far smaller than the ram-air kite's and pulls far less\
        \\inpaper{ (\\cref{sec:rigid_kite})}",
    "lei" => "its tubes' mass grows with \$A^{3/2}\$, so it is heavier and pulls less per \
        square metre than the ram-air kite at every size, the more so the larger it grows\
        \\inpaper{ (\\cref{sec:lei_kite})}")

"""
    trailing_summary(cells)

Sentence naming the [`trailing_rigs`](@ref) of fleet `cells`, or saying there are none.
"""
function trailing_summary(cells)
    subjects = [rig_subjects[rig] for (; rig) in trailing_rigs(cells)]
    isempty(subjects) && return "No rig trails the leader on every class, route and fuel"
    singular = length(subjects) == 1 && endswith(last(only(subjects)), "s")
    trail = singular ? "trails" : "trail"
    return "$(uppercasefirst(listed(first.(subjects)))) $trail the leader on every class, \
            route and fuel"
end

"""
    trailing_text(cells)

Sentence on each of the [`trailing_rigs`](@ref) of fleet `cells`: its highest cost saving,
its smallest gap to the best rig and its [`trailing_reasons`](@ref) entry. Errors naming a
trailing rig without one.
"""
function trailing_text(cells)
    trailing = trailing_rigs(cells)
    isempty(trailing) && return "Every rig leads, or is level with the leader, somewhere."
    reasons = trailing_reasons()
    sentences = map(trailing) do (; rig, saving, gap)
        subject, verb = rig_subjects[rig]
        haskey(reasons, rig) ||
            error("no reason in `trailing_reasons` why $subject trail the others")
        saves, comes = endswith(verb, "s") ? ("saves", "comes") : ("save", "come")
        return "$(uppercasefirst(subject)) $saves at most $(whole_number(saving))\\,\\% \
                of the cost and $comes no closer to the best rig than \
                $(whole_points(gap)): $(reasons[rig])."
    end
    return join(sentences, " ")
end

"""
    listed(items)

`items` joined by commas and a final "and".
"""
listed(items) = join(items, ", ", " and ")

"""
    grouped(keys, items)

Each distinct key of `keys` in order of first appearance, paired with its `items`.
"""
function grouped(keys, items)
    groups = Pair{eltype(keys), Vector{eltype(items)}}[]
    for (key, item) in zip(keys, items)
        at = findfirst(group -> first(group) == key, groups)
        isnothing(at) ? push!(groups, key => [item]) : push!(last(groups[at]), item)
    end
    return groups
end

"the kind of place of a ship type in the text: the preposition before its name, the words
for all of them and how many there are"
ship_places = (preposition="on", every="on every ship type", total=length(ship_types))

"""
    place_list(names, scope, where)

Text naming the places `names` of the kind `where` with its preposition: its `every` where
they are all of its `total` and `scope` holds more than one.
"""
function place_list(names, scope, where)
    length(scope) > 1 && length(names) == where.total && return where.every
    return "$(where.preposition) " * listed(names)
end

"""
    ship_list(labels, scope)

Text naming the ship types of `labels` among `scope` by [`place_list`](@ref).
"""
ship_list(labels, scope) = place_list(lowercase.(labels), scope, ship_places)

"""
    places(rows, scope)

Where rig lead `rows` hold among the rig lead rows of `scope`, which share one kind of
place: their places and fuels, each named only where `scope` holds more than one.
"""
function places(rows, scope)
    names = unique(row.name for row in scope)
    drives = unique(row.drive for row in scope)
    where = first(scope).where
    on = [Set(row.drive for row in rows if row.name == name) for name in names]
    texts = String[]
    for (fuels, held) in grouped(on, names)
        isempty(fuels) && continue
        at = length(names) > 1 ? place_list(held, names, where) : ""
        fuel = length(drives) == 1 ? "" :
               length(fuels) == length(drives) ? "on both fuels" :
               "on " * fuel_names[only(fuels)]
        push!(texts, strip(at * " " * fuel))
    end
    return listed(texts)
end

"""
    points_range(margins)

Text of `margins` [points] in whole points: one value, or the range they span.
"""
function points_range(margins)
    reads_alike(margins, whole_number) && return whole_points(first(margins))
    return value_range(margins, whole_number) * " points"
end

"""
    verdict_key(row)

What a rig lead `row` says, margin aside: its verdict, with the best rig and its rival
where one leads, and the two in the order of `class_rigs` where they are level.
"""
function verdict_key(row)
    row.verdict == "none" && return (row.verdict,)
    row.verdict == "leads" && return (row.verdict, row.rig, row.rival)
    return (row.verdict, rig_pair(row)...)
end

"the best rig of a [`rig_lead`](@ref) `lead` and its rival, in the order of `class_rigs`"
rig_pair(lead) = sort([lead.rig, lead.rival]; by=rig -> findfirst(==(rig), class_rigs))

"""
    verdict_phrase(key, margins, where)

Text of a [`verdict_key`](@ref) `key` holding with `margins` [points] at the
[`places`](@ref) `where`: the best rig leading its rival by their margin, the two level
and how far apart, or no rig clearly saving.
"""
function verdict_phrase(key, margins, where)
    first(key) == "none" && return strip("no rig clearly saves " * where)
    (rig, verb), (rival, _) = rig_subjects[key[2]], rig_subjects[key[3]]
    margin = points_range(margins)
    first(key) == "leads" && return strip("$rig $verb $rival by $margin $where")
    apart = (reads_alike(margins, whole_number) ? "" : "at most ") *
            whole_points(maximum(margins))
    return "$rig and $rival are level, $apart apart" * (isempty(where) ? "" : ", $where")
end

"""
    verdict_text(rows)

Text of the verdicts of rig lead `rows` of [`rig_lead_rows`](@ref), each kind of
[`verdict_phrase`](@ref) once with the [`places`](@ref) it holds, e-ammonia first.
"""
function verdict_text(rows)
    rows = sort(rows; by=row -> row.drive != "ammonia")
    parts = [verdict_phrase(key, [row.margin for row in held], places(held, rows))
             for (key, held) in grouped(verdict_key.(rows), rows)]
    length(parts) > 2 && return join(parts, "; ", "; and ")
    return join(parts, ", and ")
end

"""
    rig_name(rig, short)

Name of `rig` in the text, without its article where `short`.
"""
rig_name(rig, short) = short ? rig_short_names[rig] : first(rig_subjects[rig])

"names of the rigs in the shortest text"
rig_short_names = Dict("kite" => "kite", "wings" => "wing sails", "rotors" => "rotors",
    "suction" => "suction sails", "vtol" => "VTOL kite", "lei" => "LEI kite",
    pair_rig => "kite + rotors")

"""
    advice(lead; short=false)

Rig to use by a [`rig_lead`](@ref) `lead`: the rig that leads, either of two level, in
the order of `class_rigs`, or no rig; `short` names a rig without its article and two level
without "either".
"""
function advice(lead; short=false)
    lead.verdict == "none" && return "no rig"
    lead.verdict == "leads" && return rig_name(lead.rig, short)
    return (short ? "" : "either ") * join(rig_name.(rig_pair(lead), short), " or ")
end

"""
    advice_text(rows)

Text of the [`advice`](@ref) of rig lead `rows` of [`rig_lead_rows`](@ref) by
[`fuel_advice_text`](@ref), one sentence per fuel, e-ammonia first, or one for both fuels
where they advise alike.
"""
function advice_text(rows)
    drives = sort(unique(row.drive for row in rows); by=drive -> drive != "ammonia")
    texts = [fuel_advice_text(filter(row -> row.drive == drive, rows)) for drive in drives]
    length(drives) > 1 && allequal(texts) && return "On both fuels, $(first(texts))."
    return join(["On $(fuel_names[drive]), $text." for (drive, text) in zip(drives, texts)],
        " ")
end

"`is` or `are`, as the last rig the [`advice`](@ref) of a [`rig_lead`](@ref) `lead` names"
advice_verb(lead) = last(rig_subjects[last(advised_rigs(lead))]) == "leads" ? "is" : "are"

"""
    fuel_advice_text(rows; short=false)

Text of the best rig on each ship type of rig lead `rows` of one drive by its
[`advice`](@ref), rig first, ship types given the same rig named together, the most ship
types last as the other ship types; `short` names the rigs without their articles and the
last ship types "elsewhere", with no verb.
"""
function fuel_advice_text(rows; short=false)
    labels = [row.label for row in rows]
    groups = sort(grouped(advice.(rows; short), rows); by=group -> length(last(group)))
    texts = String[]
    named = short
    for (i, (rig, held)) in enumerate(groups)
        names = [row.label for row in held]
        last_group = length(groups) > 1 && i == length(groups)
        where = last_group && short ? "elsewhere" :
                last_group && length(names) > 1 ? "on the other ship types" :
                ship_list(names, labels)
        if !short && first(held).verdict == "none"
            push!(texts, "no rig clearly saves $where")
        elseif !named
            push!(texts, "$rig $(advice_verb(first(held))) the best rig $where")
            named = true
        else
            push!(texts, "$rig $where")
        end
    end
    short && return join(texts, ", ")
    return length(texts) > 2 ? join(texts, ", ", ", and ") : join(texts, " and ")
end

"whether every one of `values` reads alike by `format`"
reads_alike(values, format) = allequal(format.(values))

"""
    value_range(values, format)

Text of `values` by `format`, a negative one with a minus sign: one value where they
[`reads_alike`](@ref), else the range they span.
"""
function value_range(values, format)
    low, high = typeset_minus.(format.(extrema(values)), "\$-\$")
    return reads_alike(values, format) ? low : "$low to $high"
end

"""
    advised_savings(row)

The `per_ship` savings of the rigs rig lead `row` of [`rig_lead_rows`](@ref) advises: the
rig that leads, both where two are level, none where no rig clearly saves.
"""
function advised_savings(row)
    row.verdict == "none" && return []
    return [row.per_ship[rig] for rig in advised_rigs(row)]
end

"""
    answer_ranges(rows)

Name and text, over the [`advised_savings`](@ref) of rig lead `rows` of one drive, of the
range of their shares [%] of the cost and of their tonnes of CO2 a ship a year, and of the
fewest and most million US dollars they save a ship a year with the ship types saving them.
"""
function answer_ranges(rows)
    saved = [merge((; ships=row.name), saving) for row in rows
             for saving in advised_savings(row)]
    low, high = argmin(saving -> saving.saved, saved), argmax(saving -> saving.saved, saved)
    return ["Shares" => value_range(getproperty.(saved, :share), whole_number),
        "Carbon" => value_range(1e-6getproperty.(saved, :carbon), two_digits),
        "MoneyLow" => two_digits(1e-6low.saved), "MoneyLowShips" => low.ships,
        "MoneyHigh" => two_digits(1e-6high.saved), "MoneyHighShips" => high.ships]
end

"the rig that leads in a [`rig_lead`](@ref) `lead`, or the two that are level"
advised_rigs(lead) = lead.verdict == "leads" ? [lead.rig] : rig_pair(lead)

"""
    highlight_text(rows, drive)

Highlight of the advice of rig lead `rows` on `drive`: its [`advice_text`](@ref), else its
[`fuel_advice_text`](@ref) in short, else the number of ship types per rig, else the rigs
best on some ship type, whichever first has at most `highlight_limit` characters; the
shortest, with a warning, where none has.
"""
function highlight_text(rows, drive)
    own = filter(row -> row.drive == drive, rows)
    fuel = fuel_names[drive]
    groups = last.(grouped(advice.(own), own))
    counts = ["$(advice(first(held); short=true)) on $(length(held))" for held in groups]
    counts[1] *= length(first(groups)) == 1 ? " ship type" : " ship types"
    best = Set(rig for row in own if row.verdict != "none" for rig in advised_rigs(row))
    options = [rig_short_names[rig] for rig in class_rigs if rig in best]
    any(row -> row.verdict == "none", own) && push!(options, "none")
    sentences = [advice_text(own), "On $fuel: $(fuel_advice_text(own; short=true)).",
        "On $fuel: $(join(counts, ", ")).",
        "On $fuel the best rig depends on the ship type: $(join(options, ", ", " or "))."]
    fits = findfirst(sentence -> length(sentence) <= highlight_limit, sentences)
    isnothing(fits) || return sentences[fits]
    shortest = argmin(length, sentences)
    @warn "No highlight of the advice fits $highlight_limit characters" shortest
    return shortest
end

"""
    rig_margin_table()

Tabular per kind of ship and drive of the best rig, the next, the margin between their
cost savings with its error and whether the best leads or the two are level, and where
the kite falls behind the rotors, in rig_margin_table.tex.
"""
function rig_margin_table()
    write_whole(joinpath(sections, "rig_margin_table.tex")) do io
        println(io, "\\begin{tabular}{@{}llllrlrr@{}}\n\\toprule")
        println(io, " & & & & & & \\multicolumn{2}{c}{Kite behind rotors at} \\\\")
        println(io, "\\cmidrule(l){7-8}")
        println(io, "Ship type & Fuel & Best & Next & Margin [points] & Verdict & ",
            "Canopy life [h] & Kites lost [per year] \\\\\n\\midrule")
        rows_of_types = rig_lead_rows(compared_table())
        for (k, row) in enumerate(rows_of_types)
            println(io, join([group_label(getproperty.(rows_of_types, :label), k),
                    Dict(drive_labels)[row.drive], row.rig, row.rival,
                    @sprintf("\\(%.1f \\pm %.1f\\)", row.margin, row.error),
                    row.verdict, life_limit_text(row.life),
                    crash_cell(row.losses)], " & "), " \\\\")
        end
        println(io, "\\bottomrule\n\\end{tabular}")
    end
end

"""
    premium_numbers(table)

Name and text of the mean over the classes and routes of the class table `table` of how
much more [%] the e-ammonia ship costs than the same ship on VLSFO without a rig, without
a rig and with the rig that saves it most.
"""
function premium_numbers(table)
    without, with = Float64[], Float64[]
    for class in class_order(table), route in unique(table["route"])
        fossil = rows(table, "class" => class, "drive" => "vlsfo", "route" => route,
            "rig" => "none")
        bare = rows(table, "class" => class, "drive" => "ammonia", "route" => route,
            "rig" => "none")
        (isempty(fossil) || isempty(bare)) && continue
        rigged = filter(!isnothing, [cheapest_row(table, class, route, "ammonia", rig)
                                     for rig in class_rigs])
        reference = only(table["cost"][fossil])
        push!(without, -percent_saving(only(table["cost"][bare]), reference))
        push!(with, -percent_saving(minimum(table["cost"][rigged]), reference))
    end
    return ["PremiumNoRig" => whole_number(mean(without)),
        "PremiumBestRig" => whole_number(mean(with))]
end

"""
    buoy_records(station, year)

Hourly-or-finer records of `station` in `year` from NDBC's standard meteorological
archive ([`buoy_file`](@ref)): (hours after the weather's time zero, wind speed [m/s] at
the anemometer, significant wave height [m]), with `NaN` where the buoy gives none.
"""
function buoy_records(station, year)
    records = NTuple{3, Float64}[]
    for line in eachline(pipeline(`gzip -dc $(buoy_file(station, year))`))
        startswith(line, '#') && continue
        fields = split(line)
        time = DateTime(parse.(Int, fields[1:5])...)
        wind, height = parse(Float64, fields[7]), parse(Float64, fields[9])
        push!(records, (Dates.value(time - weather_origin) / 3.6e6,
            wind < 99 ? wind : NaN, height < 99 ? height : NaN))
    end
    return records
end

"""
    buoy_pairs(station, lat, lon, anemometer)

For each record of `station` over [`buoy_years`](@ref): the buoy's 10 m wind [m/s], by the
model's wind profile from its `anemometer` height [m], and wave height [m], beside the
ERA5 wind and wave height the model samples at (`lat`, `lon`) at that time.
"""
function buoy_pairs(station, lat, lon, anemometer)
    shear = (10 / anemometer)^assumptions[:wind_shear_exponent]
    winds, heights = NTuple{2, Float64}[], NTuple{2, Float64}[]
    for year in buoy_years, (time, wind, height) in buoy_records(station, year)
        isnan(wind) || push!(winds, (shear * wind,
            hypot(WindShipOpt.wind(weather, lat, lon, time)...)))
        isnan(height) ||
            push!(heights, (height, first(WindShipOpt.waves(weather, lat, lon, time))))
    end
    return winds, heights
end

"""
    pair_statistics(pairs, strong)

Of (measured, ERA5) `pairs`: ERA5's bias, its mean square over the measured less one [%],
and its mean over the measured less one [%] where the measured value is at least `strong`.
"""
function pair_statistics(pairs, strong)
    measured, era5 = first.(pairs), last.(pairs)
    high = measured .>= strong
    return (; bias=mean(era5 - measured),
        square_bias=100(mean(abs2, era5) / mean(abs2, measured) - 1),
        strong_bias=100(mean(era5[high]) / mean(measured[high]) - 1))
end

"10 m wind [m/s] from which [`pair_statistics`](@ref) counts a wind as strong"
strong_wind = 12.0

"wave height [m] from which [`pair_statistics`](@ref) counts a sea as high"
strong_waves = 3.0

"""
    buoy_shortfall(statistics, quantity, field)

Lowest and highest shortfall of ERA5, the negative of `field` of the
[`pair_statistics`](@ref) of `quantity` (:wind or :wave), over the buoys of `statistics`.
"""
buoy_shortfall(statistics, quantity, field) =
    extrema(-getfield(getfield(row, quantity), field) for row in statistics)

"""
    tank_gaps(hull)

Our resistance over the measured less one [%] at each speed of the towing-tank model `hull`
of data/tank_tests.csv ([`tank_coefficient`](@ref)).
"""
function tank_gaps(hull)
    tests = read_rows(joinpath(root, "data", "tank_tests.csv"))
    return [100(1e3tank_coefficient(test, test.speed) / test.total_coefficient - 1)
            for test in tests if test.hull == hull]
end

"""
    gap_range(gaps)

Range of `gaps` [%], signed, in LaTeX, to whole per cent and to a tenth below one.
"""
gap_range(gaps) = join(unique(@sprintf("\\(%+.*f\\)", abs(gap) < 1 ? 1 : 0, gap)
                              for gap in extrema(gaps)), " to ")

"design load [kN] of each SkySails kite of data/kite_masses.csv"
skysails_forces = ("SkySails 160 kN" => 160.0, "SkySails 320 kN" => 320.0)

"projected aspect ratio of the SkySails kite [@folkersma2020, Table 1]"
skysails_aspect_ratio = 1.86

"""
    skysails_canopy_masses(aspect_ratio)

Mass [kg] of the ram-air canopy with its lines, of `aspect_ratio`, at the projected area and
design load of each of [`skysails_forces`](@ref), each with the kite's published mass [kg]
in data/kite_masses.csv, which has its lines but not its control pod.
"""
function skysails_canopy_masses(aspect_ratio)
    published = read_rows(joinpath(root, "data", "kite_masses.csv"))
    return map(skysails_forces) do (name, force)
        kite = only(filter(row -> row.name == name, published))
        inputs = with_value(assumptions, :kite_max_force_per_area, force / kite.area)
        model = WindShipOpt.Canopy(inputs, kite.area, aspect_ratio).mass_per_area * kite.area
        return (; model, built=kite.mass_low)
    end
end

"""
    skysails_mass_numbers()

Name and text of the [`skysails_canopy_masses`](@ref) at the base and at the SkySails
kite's own aspect ratio [kg], their gaps to the built masses [%], signed, and how many
times the model's and the built mass grow from the first kite to the second.
"""
function skysails_mass_numbers()
    base = skysails_canopy_masses(assumptions[:kite_aspect_ratio])
    own = skysails_canopy_masses(skysails_aspect_ratio)
    masses(kites) = join((whole_number(kite.model) for kite in kites), " and ")
    gaps(kites) = join((@sprintf("\\(%+.0f\\)", 100(kite.model / kite.built - 1))
                        for kite in kites), " and ")
    step(field) = @sprintf("%.2f", getfield(base[2], field) / getfield(base[1], field))
    return ["SkySailsCanopyMass" => masses(base), "SkySailsCanopyGap" => gaps(base),
        "SkySailsCanopyMassOwn" => masses(own), "SkySailsCanopyGapOwn" => gaps(own),
        "SkySailsStepModel" => step(:model), "SkySailsStepBuilt" => step(:built)]
end

"""
    wing_mass_gaps()

Our mass, by the size law of wing sails, over the built one less one [%] of each wing sail
of data/deck_unit_masses.csv.
"""
function wing_mass_gaps()
    built = read_rows(joinpath(pkgdir(WindShipOpt), "data", "deck_unit_masses.csv"))
    mass_per_area(height) = assumptions[:wing_mass_per_area] *
                            max(height / assumptions[:wing_reference_height], 1.0)^
                            (assumptions[:wing_mass_exponent] - 2)
    return [100(mass_per_area(wing.height) * wing.height * wing.width / wing.mass - 1)
            for wing in built if wing.unit == "wing"]
end

"""
flat `area` [m^2], retail `price` without VAT [USD] of a series sport kite
[@varuste2026soul21] and the gross `margin` of US specialty retail [@damodaran2026margins]
"""
sport_kite = (area=21.0, price=2390.0, margin=0.42)

"""
least and most projected area [m^2] and price [USD] of a parafoil bought with its guidance
unit [@army2014ma7804; @army2016ma7804]
"""
guided_parafoil = (areas=(265.0, 337.0), prices=(85e3, 95e3))

"price [USD] of our ram-air canopy of projected `area` [m^2]"
canopy_total(area) =
    area * WindShipOpt.canopy_price(assumptions, area, assumptions[:kite_aspect_ratio])

"our canopy's price over that of the [`sport_kite`](@ref) at its maker less one [%]"
function sport_kite_gap()
    ours = canopy_total(sport_kite.area / assumptions[:canopy_flat_area_ratio])
    return 100(ours / (sport_kite.price * (1 - sport_kite.margin)) - 1)
end

"""
    parafoil_gaps()

Price of our canopy with its control unit over that of the [`guided_parafoil`](@ref) less
one [%], at each of its areas and prices.
"""
function parafoil_gaps()
    function price(area)
        force = 1e3assumptions[:kite_max_force_per_area] * area
        return canopy_total(area) + assumptions[:market_price_factor] *
                                    WindShipOpt.control_unit_cost(force, assumptions)
    end
    return [100(price(area) / paid - 1)
            for area in guided_parafoil.areas for paid in guided_parafoil.prices]
end

"""
    built_rig_numbers()

Name and text of the ranges of the [`wing_mass_gaps`](@ref), the [`sport_kite_gap`](@ref)
and the [`parafoil_gaps`](@ref).
"""
built_rig_numbers() = ["WingMassGap" => gap_range(wing_mass_gaps()),
    "SportKitePriceGap" => gap_range(sport_kite_gap()),
    "ParafoilPriceGap" => gap_range(parafoil_gaps())]

"""
    validation_numbers_file()

Write to paper/sections/validation_numbers.tex the ranges over the [`buoys`](@ref) of
ERA5's shortfall in mean wind [m/s], mean square wind and strong wind [%], its largest bias
in mean wave height [m] and its shortfall in high waves [%], the range of
[`tank_gaps`](@ref) of each towing-tank model, the [`skysails_mass_numbers`](@ref) and the
[`built_rig_numbers`](@ref).
"""
function validation_numbers_file()
    statistics = map(buoys) do (station, lat, lon, anemometer)
        winds, heights = buoy_pairs(station, lat, lon, anemometer)
        (wind=pair_statistics(winds, strong_wind),
            wave=pair_statistics(heights, strong_waves))
    end
    wave_bias = maximum(abs(row.wave.bias) for row in statistics)
    numbers = [
        "EraWindBias" => value_range(buoy_shortfall(statistics, :wind, :bias), one_decimal),
        "EraWindSquare" =>
            value_range(buoy_shortfall(statistics, :wind, :square_bias), whole_number),
        "EraStrongWind" =>
            value_range(buoy_shortfall(statistics, :wind, :strong_bias), whole_number),
        "EraWaveBias" => @sprintf("%.2f", wave_bias),
        "EraHighWaves" =>
            value_range(buoy_shortfall(statistics, :wave, :strong_bias), whole_number),
        "TankGapKcs" => gap_range(tank_gaps("KCS")),
        "TankGapTanker" => gap_range(tank_gaps("Panamax tanker")),
        "TankGapJbc" => gap_range(tank_gaps("Japan Bulk Carrier"))]
    write_numbers("validation_numbers.tex",
        [numbers; skysails_mass_numbers(); built_rig_numbers()], false)
end

"""
    evidence_parts

Each part of the model in data/checks.csv in the order the model computes it, with its
heading in the validation table and its label in the evidence map.
"""
evidence_parts = ["weather" => ("Weather", "weather"), "router" => ("Router", "router"),
    "ship" => ("Ship", "hull"), "engine" => ("Engine", "engine"),
    "forces" => ("Rigs", "rig forces"), "mass" => ("Mass", "rig mass"),
    "price" => ("Cost", "rig price"), "life" => ("Goals", "life and availability"),
    "cost" => ("Cost", "cost shares"), "sea" => ("At sea", "whole ship at sea")]

"heading in the validation table of the `part` of the model of [`evidence_parts`](@ref)"
evidence_heading(part) = first(Dict(evidence_parts)[part])

"the evidence levels of data/checks.csv, best first, by what a part is checked against"
evidence_levels = ["full-scale data", "tank or tunnel", "CFD", "first principles"]

"""
    same_scale

Largest ratio of the median size a rig is used at to the largest size a check reached at
which the check still counts at the scale used.
"""
same_scale = 2.0

"""
    evidence_rows()

Rows of data/checks.csv: the `part` and `rigs` of the model each covers, what is
`compared` with what is `measured`, its evidence `level` and its `gap`, the `sizes` (low,
high) [m^2 per unit] the measurement covers, and the assumptions it bears on; `level`
`nothing` for a goal or estimate, which is not a check.
"""
function evidence_rows()
    path = joinpath(pkgdir(WindShipOpt), "data", "checks.csv")
    return map(read_rows(path)) do row
        level = tryparse(Int, string(row.level))
        sizes = tryparse.(Float64, string.((row.size_low, row.size_high)))
        return (; row.part, rigs=split(row.rig, ';'), row.compared, row.measured, level,
            row.gap, sizes=any(isnothing, sizes) ? nothing : sizes,
            inputs=Symbol.(filter(!isempty, split(string(row.inputs), ';'))))
    end
end

"whether the assumption `entry` is a development goal"
is_goal(entry) = startswith(entry.source, "Development goal")

"""
    evidence_kind(input)

"goal" where the assumption `input` is a development goal, "estimate" where it is the
authors' estimate; error otherwise, as only a goal or an estimate stands in data/checks.csv
without a check.
"""
function evidence_kind(input)
    entry = assumptions.entries[input]
    is_goal(entry) && return "goal"
    entry.estimate && return "estimate"
    error("$input stands in data/checks.csv without a check, but is no goal or estimate")
end

"""
    used_unit_sizes(classes, rig)

Area per unit [m^2] of `rig` in the design the results use of each class, route and drive of
the classes.csv `classes`, the cheapest; empty where the run has none.
"""
function used_unit_sizes(classes, rig)
    cases = unique(zip(classes["class"], classes["route"], classes["drive"]))
    picked = Int[row for row in (cheapest_row(classes, case..., rig) for case in cases)
                 if !isnothing(row)]
    return classes["area"][picked] ./ max.(classes["units"][picked], 1)
end

"""
    reaches_scale(check, used)

Whether `check` counts at the scale of the sizes `used` [m^2 per unit]: always where it
does not depend on size, else where the median of `used` is at most [`same_scale`](@ref)
times the largest size it covers; never where `used` is empty.
"""
reaches_scale(check, used) = isnothing(check.sizes) ||
    (!isempty(used) && median(used) <= same_scale * last(check.sizes))

"""
    check_levels(checks, used)

The evidence level of each check among the rows `checks` at the sizes `used` [m^2 per
unit]: its own where it [`reaches_scale`](@ref), else that of first principles alone.
"""
check_levels(checks, used) =
    [reaches_scale(check, used) ? check.level : length(evidence_levels)
     for check in checks if !isnothing(check.level)]

"""
    cell_effect(table, checks, rigs)

Largest change [points] of the cost saving of any of `rigs` on any ship of the
sensitivity.csv `table` when an input of the development study that one of `checks` bears
on goes to an end of its range; `NaN` where none was run.
"""
function cell_effect(table, checks, rigs)
    names = [string(entry.input) for check in checks for input in check.inputs
             for entry in development_inputs if input in input_members(entry.input)]
    changes = [abs(change) for name in names for rig in rigs
               for ship in unique(table["ship"])
               for change in bound_changes(table, ship, rig, name) if isfinite(change)]
    return isempty(changes) ? NaN : maximum(changes)
end

"the sizes (low, high) [m^2 per unit] a check covers as a validation table cell"
size_cell(sizes) = isnothing(sizes) ? "" :
                   join(unique(@sprintf("\\num{%.0f}", size) for size in sizes), "--")

"""
    validation_table()

Write each check of data/checks.csv by part to paper/sections/validation_table.tex: what is
compared, the measurement and its source, the sizes it covers, its evidence level and the
gap.
"""
function validation_table()
    checks = filter(row -> !isnothing(row.level), evidence_rows())
    ragged = ">{\\raggedright\\arraybackslash}"
    write_whole(joinpath(sections, "validation_table.tex")) do io
        println(io, "\\begin{tabular}{@{}l", ragged, "p{3.5cm}", ragged, "p{5.9cm}rc",
            ragged, "p{4.2cm}@{}}\n\\toprule\n",
            "Part & Compared & Measured & Sizes & Level & Gap \\\\\n\\midrule")
        groups = [filter(row -> evidence_heading(row.part) == heading, checks)
                  for heading in unique(first.(last.(evidence_parts)))]
        for (group, members) in enumerate(filter(!isempty, groups))
            group == 1 || println(io, "\\addlinespace")
            heading = evidence_heading(first(members).part)
            for (k, row) in enumerate(members)
                println(io, k == 1 ? heading : "", " & ", row.compared, " & ", row.measured,
                    " & ", size_cell(row.sizes), " & ", row.level, " & ",
                    isempty(row.gap) ? "--" : row.gap, " \\\\")
            end
        end
        println(io, "\\bottomrule\n\\end{tabular}")
    end
end

"""
    design_premium_numbers(designs)

Name and text of the [`value_range`](@ref) over the ship lengths of designs.csv `designs`,
on the route to Guadeloupe, of how much more [%] the e-ammonia ship costs than the same
ship on VLSFO without a rig, and of how much more it costs with the better of kite and
rotors, at the lengths where both were run.
"""
function design_premium_numbers(designs)
    lengths = sort(unique(designs["length"]))
    premium(column) = [fuel_premium(designs, "ammonia", length, column)
                       for length in lengths]
    range(premiums) = value_range(filter(isfinite, premiums), whole_number)
    return ["DesignPremium" => range(premium(nothing)), "DesignPremiumBestRig" =>
        range(min.(premium("kite_area"), premium("rotor_area")))]
end

"mean rows of `table` for `ship` with kite and `sea` setting, cost saving per tonne-km [%]"
function sea_effect_saving(table, ship, sea)
    savings = [100 * (1 - table["cost"][kite] / table["cost"][bare])
               for route in unique(table["route"])
               for bare in sea_effect_rows(table, ship, route, "none", "none")
               for kite in sea_effect_rows(table, ship, route, "kite", sea)]
    return mean(savings)
end

"row numbers of `table` for `ship` on `route` with `rig` and `sea` setting"
sea_effect_rows(table, ship, route, rig, sea) =
    findall(i -> table["ship"][i] == ship && table["route"][i] == route &&
                 table["rig"][i] == rig && table["sea"][i] == sea, eachindex(table["ship"]))

"""
    recosting_numbers(table)

Name and text from the recosting_bias.csv `table`: the largest mean points of cost saving
routing anew gained a rig over recosting at the measured end of a recosted input, the
largest spread of that gain over the departures as a standard deviation, and the
departures; the highest canopy price [USD/m^2] and the kite's mean cost saving [%] there,
routed anew and recosted; and the shortest canopy life [h] of the missed-goal sweep with the
kite's error there, that of the canopy price that costs as much per flight hour.
"""
function recosting_numbers(table)
    gaps = [recosting_gap(table, change, rig)
            for change in setdiff(unique(table["change"]), ["base"])
            for rig in setdiff(unique(table["rig"]), ["none"])]
    filter!(!isempty, gaps)
    shortest = first(canopy_lives)
    hourly_rise = assumptions[:canopy_life] / shortest - 1
    price_saving(kind) = typeset_minus(whole_number(mean(
        recosting_savings(table, "canopy_price", "kite", kind))), "\$-\$")
    return ["RecostingLargest" => one_decimal(maximum(mean, gaps)),
        "RecostingSpread" =>
            one_decimal(maximum(gap -> length(gap) > 1 ? std(gap) : 0.0, gaps)),
        "RecostingDepartures" => string(length(unique(table["departure"]))),
        "RecostingPrice" => two_digits(maximum(canopy_prices())),
        "RecostingPriceRerouted" => price_saving("rerouted"),
        "RecostingPriceRecosted" => price_saving("recosted"),
        "RecostingShortestLife" => @sprintf("%.0f", shortest),
        "RecostingCanopyLife" =>
            one_decimal(recosting_error(table, "canopy_price", hourly_rise, "kite"))]
end

"""
    recosting_numbers_file()

Write the [`recosting_numbers`](@ref) of the recosting bias step as `\\Num...` macros to
paper/sections/recosting_numbers.tex.
"""
recosting_numbers_file() = write_numbers("recosting_numbers.tex",
    recosting_numbers(read_table(data_file("recosting_bias.csv"))),
    paper_run.fidelity != :final)
