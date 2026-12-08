# SPDX-FileCopyrightText: 2026 Bart van de Lint
# SPDX-License-Identifier: AGPL-3.0-or-later

# Download the yearly records of the NOAA National Data Buoy Center buoys the paper checks
# ERA5 against into output/ndbc/, each file once, so a run drawing that check on a machine
# without internet finds them.
using Downloads

"""
NOAA National Data Buoy Center moored buoys near the routes: station, latitude and longitude
[deg] and anemometer height above the sea [m].
"""
buoys = [("41049", 27.505, -62.271, 4.1),
    ("41047", 27.557, -71.480, 4.1),
    ("41044", 21.582, -58.630, 3.8),
    ("41043", 21.083, -64.853, 4.1),
    ("41040", 14.568, -53.037, 4.1),
    ("42002", 25.950, -93.780, 4.1)]

"years of the ERA5 series the routes sail in"
buoy_years = 2017:2019

"""
    buoy_file(station, year)

Path of the standard meteorological archive of `station` in `year`, downloaded from NDBC
into output/ndbc/ where it is not there yet.
"""
function buoy_file(station, year)
    file = joinpath(mkpath(joinpath(@__DIR__, "..", "output", "ndbc")),
        "$(station)h$(year).txt.gz")
    isfile(file) || Downloads.download("https://www.ndbc.noaa.gov/data/historical/" *
                                       "stdmet/$(station)h$(year).txt.gz", file)
    return file
end

if abspath(PROGRAM_FILE) == @__FILE__
    for (station, _...) in buoys, year in buoy_years
        buoy_file(station, year)
    end
end
