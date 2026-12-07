# One cost basis for every rig: build-up × market factor, at one stage of production

Every rig is priced by one rule: its build-up, what its hardware costs a maker in series production that makes each part as cheaply as it sensibly can, times `market_price_factor` for the maker's overhead and margin. Installation at the yard on a newbuild adds `installation_fraction`, 15 % of the build-up of the hardware on the ship, its supports and cameras included (EMSA 2023, Table 7). A rig's build-up is a handful of parts, each from the strongest source at the level it gives: where a source gives a part's cost to make in series, it starts there; otherwise from its materials and bought-in parts at purchase prices and its labour. Rope and the VTOL kite's electrified tether are bought finished from their makers and take no factor. Currencies convert at `usd_per_eur`, 1.16. Each input's line from source to value is its `reason` in `assumptions.yaml`; this file holds what no single reason does: the evidence for the factor (§1), the shared rates and build-ups behind several inputs (§2), the stage of production every price is brought to (§3), and the check of each price against one figure that does not enter it (§4). No price paid or quoted for a whole rig enters a build-up, and the few kites ever sold are not used, not even as a check (`rig_prices_notes.md` §3).

## 1. Market price factor

Market price = manufacturing cost × F, where manufacturing cost is direct materials, bought-in parts and direct labour. F = k_ind / (1 − GM): k_ind turns direct cost into full production cost (production overhead, tooling, equipment, buildings, maintenance and the capital in them), and 1/(1 − GM) turns that cost of goods sold into a selling price, the gross margin paying for engineering, R&D, sales, general costs and profit.

The build-ups are manufacturing costs, never supplier prices. The NREL Cost and Scaling Model's per-kg figures (blade 14.6, tower 2.9 USD/kg) are supplier prices: Fingersh et al. (2006, p. 11) built the blade figure as "the sum of the material costs and labor costs, divided by (1 - 0.28)", the 28 % covering "profit, overhead, and other costs". A factor on top of them would count overhead and profit twice, so the structural parts in §2 are built up from materials and labour, and a bought-in part enters at its purchase price, which carries its supplier's margin for every rig alike.

### 1.1 Direct cost to full production cost (k_ind)

| Source                                                                                            | Direct (materials + labour)   | Full production cost, no profit                                                                                         | k_ind | URL                                                            |
| ------------------------------------------------------------------------------------------------- | ----------------------------- | ----------------------------------------------------------------------------------------------------------------------- | ----- | -------------------------------------------------------------- |
| NREL blade cost model (Bortolotti et al. 2019, NREL/TP-5000-73585), WindPACT 33 m blade, Table 23 | 24,578 + 13,728 = 38,306 USD  | 52,146 USD (adds labour overhead 30 % of labour, utilities, equipment, tooling, building, maintenance, cost of capital) | 1.36  | https://docs.nlr.gov/docs/fy19osti/73585.pdf (read 2026-10-31) |
| Same, IEA 3.4 MW blade, Table 26                                                                  | 73,639 + 38,314 = 111,953 USD | 154,090 USD                                                                                                             | 1.38  | same                                                           |
| Fingersh et al. 2006 (NREL/TP-500-40566), blade price from the TPI study                          | material + labour             | supplier price = (material + labour)/(1 − 0.28), profit included                                                        | 1.39  | https://docs.nlr.gov/docs/fy07osti/40566.pdf (read 2026-10-31) |

k_ind = 1.37. The Fingersh 1.39 includes supplier profit, so a blade supplier works at about 1.37 before profit.

### 1.2 Production cost to selling price (gross margin)

| Company / dataset                                                                                | Year               | Gross margin                           | Price ÷ COGS                   | Source (read 2026-10-31)                                                                                                                                         |
| ------------------------------------------------------------------------------------------------ | ------------------ | -------------------------------------- | ------------------------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Vestas                                                                                           | 2024 / 2025        | 11.9 % / 13.3 %                        | 1.14 / 1.15                    | Vestas annual report announcements, https://www.vestas.com/en/media/company-news/2026/vestas-annual-report-2025---generating-value-amidst-gro-c4302973 (snippet) |
| Nordex: price ÷ bought-in materials and services only (staff, about 10 % of sales, comes on top) | 2024 / 2025        | 25 % / 24 % materials share subtracted | 1.34 / 1.32                    | Nordex Annual Integrated Reports 2024 and 2025, https://www.nordex-online.com/wp-content/uploads/sites/2/2026/02/Annual-Integrated-Report-2025_ENG.pdf           |
| Samsung Heavy Industries                                                                         | 2025               | 12.9 %                                 | 1.15                           | https://stockanalysis.com/quote/krx/010140/financials (aggregator)                                                                                               |
| Anemoi Marine Technologies (rotor sails; UK group accounts)                                      | 2023 / 2024 / 2025 | 22.9 % / 20.8 % / 35.9 %               | 1.30 / 1.26 / 1.56             | Companies House 09821734, https://find-and-update.company-information.service.gov.uk/company/09821734/filing-history; operating loss −30 % of sales in 2025      |
| Alfa Laval group (Marine division: adjusted EBITA 18.4 %)                                        | 2024               | 34.7 %                                 | 1.53                           | Q3 2025 report, https://mb.cision.com/Main/905/4257427/3747406.pdf                                                                                               |
| Wärtsilä: price ÷ (materials and services + all staff)                                           | 2025               | —                                      | 1.30 (operating margin 12.1 %) | https://mb.cision.com/Main/15003/4302186/3915057.pdf                                                                                                             |
| Damodaran Europe: Shipbuilding & Marine / Electrical Equipment / Machinery                       | Jan 2026           | 27.3 % / 31.7 % / 44.7 %               | 1.37 / 1.46 / 1.81             | https://pages.stern.nyu.edu/~adamodar/pc/datasets/marginEurope.xls                                                                                               |
| Damodaran US: Shipbuilding & Marine / Machinery                                                  | Jan 2026           | 27.1 % / 37.5 %                        | 1.37 / 1.60                    | https://pages.stern.nyu.edu/~adamodar/New_Home_Page/datafile/margin.html                                                                                         |
| Wind OEM warranty spend                                                                          | 2004 / 2007        | 3.5 % / 4.75 % of sales                | —                              | Bolinger & Wiser, LBNL-5119E, https://eta-publications.lbl.gov/sites/default/files/lbnl-5119e.pdf                                                                |

No published ratio of manufacturing cost to price was found: Ulrich & Eppinger, Boothroyd & Dewhurst and the "price = 2–3 × manufacturing cost" rule all came up empty online, and no kite, canopy or sail maker publishes a cost structure.

### 1.3 The factor

F = 1.37 / (1 − 0.30) = 1.96, taken as 2.0. A gross margin of 30 % is that of low-volume marine equipment: Anemoi 21–36 %, Damodaran's Shipbuilding & Marine and Electrical Equipment 27–32 %, Alfa Laval 35 %. A mature, high-volume maker such as Vestas or Samsung Heavy makes 13 %; European machinery makes 45 %, about what a maker of wind propulsion would need to repay the development it now loses money on (Anemoi's operating margin −30 %). Two things are not in F: the margin of the Chinese contract builders that Anemoi and Norsepower use sits inside the Western maker's cost of goods, and no dealer margin is added, as these rigs are sold direct. The one sewn product made in volume whose accounts we read, airbags, sells at 1.6 over direct cost (Autoliv 2009: materials 51.8 %, direct labour 9.0 %, gross margin 16.6 %, https://www.sec.gov/Archives/edgar/data/0001034670/000119312510035083/dex13.htm); the canopy keeps F = 2 with every other part.

## 2. Build-ups

### 2.1 Shared rates

The rates behind every build-up of steel and composite. The model reads none of them directly, only `welded_steel_cost_per_mass` and the rotor and wing sail inputs built from them below; a range is given where it sets an input's bounds.

| Rate                                        | Value                 | Source                                                                                                                                                                                                                                         |
| ------------------------------------------- | --------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Labour, with benefits                       | 26 USD/h              | NREL blade cost model default, 20 USD/h + 30.4 % benefits (Bortolotti et al. 2019, sec. 4.1)                                                                                                                                                  |
| Steel plate                                 | 0.75 (0.68–1.00) USD/kg | WISDEM IEA-15MW reference turbine steel 0.7 USD/kg (https://raw.githubusercontent.com/WISDEM/WISDEM/master/examples/02_reference_turbines/IEA-15-240-RWT.yaml); AH36 shipbuilding plate 683–760 USD/t (BBN, in `rig_costs_notes.md`); high our estimate for European plate |
| Plate bought per kg of steel built           | 1.21                  | Offcuts and waste in WISDEM's `cylinder_member.py` (Farkas & Jarmai cost model)                                                                                                                                                                |
| Paint, two coats                            | 60 (40–80) USD/m²      | WISDEM default 30 USD/m² a coat; bounds our estimate. 12.7 m²/t on a rotor tower (computed), 17 m²/t on 15 mm plate painted both sides                                                                                                         |
| Labour, tubular steel                       | 10 (5–20) h/t          | Farkas & Jarmai cutting, rolling and welding as in WISDEM, 5.1 h/t for a 2.5 m × 20 mm × 25 m tube; doubled for flanges, doors and internals (our estimate)                                                                                   |
| Labour, stiffened steel (foundations)       | 40 h/t                | Our estimate for simple, repeated structures, below the about 100 h/t of UK shipyard steelwork (Newcastle University, https://research.ncl.ac.uk/spd/visitors.htm, undated, snippet)                                                           |
| Composite material                          | 5.5 USD/kg            | NREL blade model: 5.67 USD/kg (WindPACT) and 5.15 USD/kg (IEA 3.4 MW), glass and epoxy with core, adhesive, paint and waste                                                                                                                   |
| Labour, composite                           | 150 h/t               | NREL blade model 103–121 h/t for highly automated blade infusion (13,728 USD / 26.1 USD/h / 4.34 t; 38,314 / 26.1 / 14.3 t), raised for smaller skins and panels (our estimate)                                                               |
| Bearings and slewing drives (bought in)     | 8.3 USD/kg            | WISDEM CSM yaw system supplier price (https://wisdem.readthedocs.io/en/master/wisdem/nrelcsm/theory.html)                                                                                                                                     |

From these: welded tubular steel 1.93 (1.46–2.75) USD/kg, which is `welded_steel_cost_per_mass`; stiffened steel 0.75 × 1.21 + 60 × 0.017 + 40 × 0.026 = 2.97 USD/kg; composite 5.5 + 0.150 × 26 = 9.4 USD/kg.

### 2.2 Rotor

The masses are Norsepower's 2025 brochure values (https://www.norsepower.com/app/uploads/2025/04/Norsepower-Brochure-91.pdf). The split is our estimate, as in `rig_costs_notes.md`: composite rotor and end disc at about 30 kg/m² of cylinder area, bearings and drive 8 % of the mass without foundation, the rest the steel tower. The motor with its converter is at the 255 USD/kW of every electric drive in the model, `motor_cost_per_power` + `converter_cost_per_power`.

| Component [kUSD]                 | 20×4 m (80 m²) | 30×5 m (150 m²) | 35×5 m (175 m²) | Rate        |
| -------------------------------- | -------------- | --------------- | --------------- | ----------- |
| Composite rotor and disc         | 7.5 t → 70.5   | 14 t → 131.6    | 16 t → 150.4    | 9.4 USD/kg  |
| Steel tower                      | 19.2 t → 37.0  | 32.0 t → 61.7   | 35.5 t → 68.5   | 1.93 USD/kg |
| Foundation                       | 13 t → 38.6    | 17 t → 50.4     | 24 t → 71.2     | 2.97 USD/kg |
| Bearings and drive mechanics     | 2.3 t → 19.3   | 4.0 t → 33.2    | 4.5 t → 37.2    | 8.3 USD/kg  |
| Motor and converter              | 80 kW → 20.4   | 115 kW → 29.3   | 175 kW → 44.6   | 255 USD/kW  |
| Controls                         | 30.0           | 30.0            | 30.0            | our estimate |
| Assembly, balancing and test     | 500 h → 13.0   | 13.0            | 13.0            | 26 USD/h    |
| **Manufacturing cost**           | **228.8**      | **349.2**       | **414.9**       |             |

A least-squares line through the three gives 73.5 kUSD + 1,908 USD per m² of height × diameter: `rotor_unit_cost` 73,000 and `rotor_cost_per_area` 1,910.

### 2.3 Wing sail and suction sail

A hard sail of 0.13 t/m² with its foundation (EMSA 2023, Table 4) is taken as 30 % tubular steel, 30 % stiffened steel, 30 % composite and 10 % slewing parts, our estimate: 130 × (0.3 × 1.93 + 0.3 × 2.97 + 0.3 × 9.4 + 0.1 × 8.3) = 665 USD/m². The wing built on most ships weighs 0.27 t/m², the extra 0.14 t/m² being mast and foundation steel at 1.93 USD/kg: (665 + 140 × 1.93) / 270 = 3.46 USD/kg, `wing_cost_per_mass`. A suction sail is priced at the same cost per kg on its own `suction_mass_per_area`, with its fans at 255 USD/kW of `suction_fan_power_per_area`. `wing_unit_cost` holds the controls, hydraulic power pack and assembly; tilting, folding or rails are in `retractable_rig_premium` alone, not in any unit cost.

### 2.4 Kite hardware

Each part is priced by what it carries and what it is made of, from the masses of the one ship kite system built in numbers. The winch and tow point hold the full tether force but reel only at launch and landing, so they are mooring machinery: `winch_mass_per_force` at `winch_cost_per_mass`, the survey's steel winch. The launch mast and docking head carry the kite only at launch and landing, never the tether's force in flight, so they grow with the kite's span as √A, `launch_mast_mass_per_size`, and are welded steel. The control unit is the avionics, `kite_avionics_cost`, its steering drive at 255 USD/kW of `control_unit_power_per_force`, and a welded steel housing of `control_unit_mass_per_force`. The ship-side controls are `kite_controls_cost`, the controls a rotor carries. The VTOL kite's station is the same deck system at its own force and area, with a converter at `converter_cost_per_power` for the ship's supply to its hover; its airframe is priced in `rigid_kite_notes.md`.

### 2.5 Canopy and tether

The canopy is its cloth, its sewing and its load path. The cloth is bought at retail less a full-roll discount, `canopy_cloth_base_price` × `canopy_cloth_series_ratio`, plus `canopy_cloth_price_per_weight` per g/m². The sewing is the survey's `canopy_fabric_cost` less the cloth in it, falling as the square root of `canopy_survey_area` over a larger kite's area, since seam per m² follows cell width, at `canopy_sewing_wage_ratio` of the surveyed European wage. The load path is `canopy_line_share` of Dyneema line at `tether_price` and the rest polyester tape at `webbing_price`. At the 1,000th unit and aspect ratio 3 this makes 46 USD per projected m² at 200 m², 53 at 800 m², 59 at 1,600 m² and 69 at 3,200 m², rising to 92 at 8,000 m² with the heavier cloth of larger cells and a longer load path; twice that at the market factor. The tether is Dyneema rope at `tether_price`, the EUR 80/kg a rope maker charges in series (Joshi et al. 2025, p. 703), without the factor: with it, 186 USD/kg would be above retail Dyneema reels at 145–150 USD/kg.

## 3. One stage of production

Every rig is priced at its `production_unit`-th unit, the 1,000th, as the paper asks what a rig saves in full production. A part the maker makes itself costs less with each unit built, by `learning_rate`, 12 % per doubling (Rubin 2015, onshore wind), so a part whose source gives its cost at the nth unit costs g = (1,000 / n)^log₂(0.88) times as much:

| Made part                                         | Source's units                         | g at the 1,000th |
| ------------------------------------------------- | -------------------------------------- | ---------------- |
| Rotor surface, wing and suction sail structure    | `rotor_built_units`, 32 Norsepower rotors | 0.53             |
| Kite winch, VTOL kite structure, canopy sewing    | `survey_series_units`, the survey's 50    | 0.58             |

Bought parts and finished products enter at their purchase price with no learning: motors, converters, avionics, rope, tape, cloth and cameras. So do the welded steel of supports, masts and control units and the fixed unit costs, our estimates of what a series maker pays. The survey is the IEA Wind Task 48 survey of ten makers, suppliers and universities, costs in a series of 50 or more without overhead or margin (Joshi et al. 2024, pp. 2 and 7).

## 4. One check per price

Each price input is set against one figure that does not enter it, as our value over the reference (the paper's `tab:price_checks`, with sources). A bought part is compared at the 1,000th unit with a distributor's price less the 31 % gross margin of US distributors (Damodaran 2026); a maker's price is brought to a cost at F = 2; the rotor, wing sail and suction sail references are prices of the first few dozen units, so they are compared with the build-up at its own stage, before g.

| Input                       | Reference                                                                       | Ratio     |
| --------------------------- | ------------------------------------------------------------------------------- | --------- |
| Welded steel                | WISDEM tower supplier price                                                     | 1.33      |
| Winch                       | Pullmaster M50, 222 kN                                                          | 0.71      |
| Electric motor              | Marathon 75 kW industrial motor                                                 | 1.16      |
| Converter                   | AutomationDirect GS4 75 kW open-frame drive                                     | 1.80      |
| Wing sail                   | EMSA 2023 asset cost of hard sails at their masses (Tables 4, 7)                | 0.68–0.73 |
| Suction sail                | EMSA 2023 asset cost of suction sails at their masses (Tables 4, 7)             | 0.44–0.89 |
| Rotor                       | four prices paid or quoted (the paper's `tab:rotor_prices`)                     | 0.8–1.0   |
| Canopy and control unit     | JPADS 10K guided parafoil, bought 2012–15                                       | 1.01–1.21 |
| Canopy, 21 m² of cloth      | Flysurfer Soul 21 retail less the 42 % margin of US specialty retail            | 1.03      |
| Kite avionics               | Veronte 4x flight computer, maker's list                                        | 1.20      |
| VTOL kite airframe per kg   | JS3 RES sailplane new, built about 30 a year                                    | 0.62      |
| Ship-side controls          | wind turbine controls (Fingersh et al. 2006, p. 19)                             | 0.83      |
| Market factor               | US machinery sales over cost of goods sold (Damodaran 2026)                     | 1.11      |

Three lie outside 0.67–1.5, each for a stated reason. The converter's reference is a land drive in an open frame with no braking unit, where the rigs need enclosed, braking drives approved for use at sea. The sailplane is built to aviation rules a few hundred units into its series; brought to the 1,000th unit it gives 0.83. EMSA's large suction sail costs half as much again per m² as its small one, from the two makers it interviewed (EMSA 2023, p. 46), while our suction sails are priced in series as every rig is. Installation, the electrified tether and the cameras have no second figure.
