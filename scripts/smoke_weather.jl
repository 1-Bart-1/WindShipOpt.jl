# SPDX-FileCopyrightText: 2026 Bart van de Lint
# SPDX-License-Identifier: AGPL-3.0-or-later

# Write a stand-in for the weather a paper run reads into era5/atlantic_wide/, for a smoke
# run on a machine without the ERA5 archive, such as CI: the synthetic weather in ERA5's
# format on its wind grid from 1 January 2017 for `smoke_weather_days`, with waves the wind
# raises and none on land, the wind aloft by a power law, daily forecasts of the same
# weather with an error growing with lead time for `smoke_forecast_days`, their bias and
# blend weights, and monthly climate means. It reads like the archive, so the run takes
# every path a real one does.
using Dates
using TOML
using WindShipOpt

"days of weather from its time zero, 1 January 2017"
smoke_weather_days = 300

"days of daily forecasts from the last day of 2016"
smoke_forecast_days = 75

"share [-] of the synthetic weather's wind the stand-in blows, short of the gales in which a
rotor ship cannot hold its lowest speed"
smoke_wind_scale = 0.8

"latitudes and longitudes [deg] of every field, ERA5's wind grid"
smoke_grid = (lats=collect(-34.5:1.5:55.5), lons=collect(-99.0:1.5:9.0))

"heights [m] of the wind aloft"
aloft_heights = 100:100:1200

"""
    write_fields(directory, values, steps, grid)

Fields `values(name, step)` of `steps` stored times each, a (lon, lat) matrix per time,
written to `directory` with `grid` as its `grid.toml`, in the type of the first matrix.
"""
function write_fields(directory, values, steps, grid)
    mkpath(directory)
    open(io -> TOML.print(io, grid), joinpath(directory, "grid.toml"), "w")
    for name in grid["variables"]
        extension = eltype(values(name, 1)) == Float16 ? "f16" : "f32"
        open(joinpath(directory, "$name.$extension"), "w") do io
            foreach(step -> write(io, values(name, step)), 1:steps)
        end
    end
end

"""
    sea_state(east, north)

Waves the 10 m wind (`east`, `north`) [m/s] raises: the direction they come from [deg],
their significant height [m] and peak period [s].
"""
function sea_state(east, north)
    speed = hypot(east, north)
    return (direction=mod(rad2deg(atan(-east, -north)), 360.0), height=0.5 + 0.01speed^2,
        period=4.0 + 0.4speed)
end

"""
    field_value(name, east, north)

Value of ERA5's variable `name` for the 10 m wind (`east`, `north`) [m/s]: a wind
component, a speed aloft or a [`sea_state`](@ref) quantity.
"""
function field_value(name, east, north)
    name == "u10" && return east
    name == "v10" && return north
    name == "speed" && return hypot(east, north)
    startswith(name, "speed_") &&
        return hypot(east, north) * (parse(Int, name[7:end]) / 10)^(1 / 7)
    state = sea_state(east, north)
    name == "direction_east" && return sind(state.direction)
    name == "direction_north" && return cosd(state.direction)
    return getproperty(state, Symbol(name))
end

"""
    synthetic_field(weather, name, time; error=0.0)

Matrix over the (lon, lat) cells of `smoke_grid` of the variable `name` of `weather` at
`time` [h], its wind scaled by `smoke_wind_scale`, with `error` [m/s] added to the east
wind; waves are NaN on land.
"""
function synthetic_field(weather, name, time; error=0.0)
    mask = north_atlantic_mask()
    return [begin
                east, north = smoke_wind_scale .* wind(weather, lat, lon, time)
                wave = name in ("direction", "height", "period") ||
                       startswith(name, "direction_")
                wave && WindShipOpt.is_land(mask, lat, lon) ? NaN :
                field_value(name, east + error, north)
            end
            for lon in smoke_grid.lons, lat in smoke_grid.lats]
end

"""
    write_smoke_weather(directory)

Write the stand-in archive to `directory`: the reanalysis groups wind, aloft and waves,
the climate means and the forecast archive with its bias and blend weights.
"""
function write_smoke_weather(directory)
    weather, start = SyntheticWeather(), "2017-01-01T00:00:00"
    for (group, names, step_hours) in (("wind", ["u10", "v10"], 6),
        ("aloft", ["speed_$height" for height in aloft_heights], 6),
        ("waves", ["direction", "height", "period"], 12))
        write_fields(joinpath(directory, group),
            (name, step) -> Float32.(synthetic_field(weather, name,
                step_hours * (step - 1))), 24smoke_weather_days ÷ step_hours,
            Dict("lats" => smoke_grid.lats, "lons" => smoke_grid.lons,
                "step_hours" => step_hours,
                "first_time" => start, "variables" => names,
                "heights" => collect(aloft_heights)))
    end
    era5 = ERA5Weather(directory)
    climate = write_smoke_climate(joinpath(directory, "climate"), weather, era5)
    forecast = joinpath(directory, "forecast")
    write_smoke_forecasts(forecast, weather)
    write_forecast_bias(forecast, era5)
    write_forecast_weights(forecast, era5, climate)
end

"""
    write_smoke_climate(directory, weather, era5)

Monthly means of `weather` over five days of each month, as ERA5's climate means; returns
their [`Climatology`](@ref) on the time axis of `era5`.
"""
function write_smoke_climate(directory, weather, era5)
    hours(month) = [24.0 * (Dates.dayofyear(Date(2017, month, day)) - 1)
                    for day in 1:6:25]
    mean_field(name, month) =
        Float32.(sum(synthetic_field(weather, name, time) for time in hours(month)) ./
                 length(hours(month)))
    for (group, names) in (("wind", ["speed", "u10", "v10"]),
        ("waves", ["direction_east", "direction_north", "height", "period"]))
        write_fields(joinpath(directory, group), mean_field, 12,
            Dict("lats" => smoke_grid.lats, "lons" => smoke_grid.lons,
                "variables" => names))
    end
    return Climatology(directory, era5.origin)
end

"""
    write_smoke_forecasts(directory, weather)

Daily forecasts of `weather` from the last day of 2016 for `smoke_forecast_days`, as
GEFS's archive holds them, each with an east wind error of 1 m/s per 4 days of lead, its
sign alternating from issue to issue.
"""
function write_smoke_forecasts(directory, weather)
    for (group, names, leads) in (("wind", ["u10", "v10"], 6:6:384),
        ("waves", ["direction_east", "direction_north", "height", "period"], 12:12:384))
        function field(name, index)
            issue, lead = divrem(index - 1, length(leads)) .+ (0, 1)
            error = (-1)^issue * leads[lead] / 96
            return Float16.(synthetic_field(weather, name, 24.0 * (issue - 1) + leads[lead];
                error))
        end
        write_fields(joinpath(directory, group), field, smoke_forecast_days * length(leads),
            Dict("lats" => smoke_grid.lats, "lons" => smoke_grid.lons,
                "first_issue" => "2016-12-31T00:00:00", "issue_hours" => 24,
                "first_lead_hours" => first(leads), "step_hours" => step(leads),
                "leads" => length(leads), "variables" => names))
    end
end

if abspath(PROGRAM_FILE) == @__FILE__
    directory = joinpath(@__DIR__, "..", "era5", "atlantic_wide")
    ispath(directory) && error("$directory exists; the stand-in never replaces weather")
    write_smoke_weather(directory)
end
