#!/usr/bin/env python3
"""Builds the bundled airport and runway tables.

Usage: python3 -I scripts/build_airports.py ourairports.csv openflights.dat runways.csv airports.tsv runways.tsv

ourairports.csv  https://davidmegginson.github.io/ourairports-data/airports.csv  (public domain)
runways.csv      https://davidmegginson.github.io/ourairports-data/runways.csv  (public domain)
openflights.dat  https://raw.githubusercontent.com/jpatokal/openflights/master/data/airports.dat  (ODbL)

OurAirports supplies the airports; OpenFlights supplies time zone names. An OpenFlights row is only
used when it is within 30 km, because codes get reassigned.
"""
import csv
import math
import sys

RANK = {"large_airport": "3", "medium_airport": "2", "small_airport": "1", "seaplane_base": "1"}


def distance_km(a, b):
    lat1, lon1, lat2, lon2 = map(math.radians, (*a, *b))
    h = math.sin((lat2 - lat1) / 2) ** 2 + math.cos(lat1) * math.cos(lat2) * math.sin((lon2 - lon1) / 2) ** 2
    return 12742 * math.asin(min(1, math.sqrt(h)))


def clean(text):
    return " ".join(text.split())


def main(ourairports, openflights, runways, out, runways_out):
    zones = {}
    with open(openflights, encoding="utf-8") as f:
        for r in csv.reader(f):
            iata, icao, zone = r[4], r[5], r[11]
            if "/" not in zone:
                continue
            for code in (icao, iata):
                if len(code) in (3, 4):
                    zones[code] = ((float(r[6]), float(r[7])), zone)
    rows = []
    idents = {}
    with open(ourairports, encoding="utf-8") as f:
        for r in csv.DictReader(f):
            iata = r["iata_code"].strip().upper()
            if len(iata) != 3 or r["type"] not in RANK:
                continue
            icao = (r["icao_code"] or r["gps_code"]).strip().upper()
            icao = icao if len(icao) == 4 else ""
            here = (float(r["latitude_deg"]), float(r["longitude_deg"]))
            zone = ""
            for code in (icao, iata):
                if code in zones and distance_km(here, zones[code][0]) < 30:
                    zone = zones[code][1]
                    break
            rank = RANK[r["type"]] + ("1" if r["scheduled_service"] == "yes" else "0")
            idents[r["ident"]] = iata
            rows.append((iata, icao, clean(r["name"]), clean(r["municipality"]), r["iso_country"],
                         f"{here[0]:.5f}", f"{here[1]:.5f}", zone, rank, r["elevation_ft"].strip()))
    rows.sort()
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        for row in rows:
            f.write("\t".join(row) + "\n")
    missing = sum(1 for r in rows if not r[7])
    print(f"{len(rows)} airports, {missing} without a time zone")
    strips = []
    with open(runways, encoding="utf-8") as f:
        for r in csv.DictReader(f):
            if r["airport_ident"] not in idents or r["closed"] == "1":
                continue
            name = "/".join(clean(end) for end in (r["le_ident"], r["he_ident"]) if end)
            strips.append((idents[r["airport_ident"]], name, r["length_ft"], r["width_ft"], clean(r["surface"]),
                           r["lighted"]))
    strips.sort()
    with open(runways_out, "w", encoding="utf-8", newline="\n") as f:
        for row in strips:
            f.write("\t".join(row) + "\n")
    print(f"{len(strips)} runways")


if __name__ == "__main__":
    main(*sys.argv[1:6])
