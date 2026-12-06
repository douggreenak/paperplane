#!/usr/bin/env python3
"""Builds the bundled on-time table from the US Department of Transportation's on-time performance data
(Bureau of Transportation Statistics, public domain).

    python3 -I scripts/build_ontime.py <folder holding the monthly zip files> <first month YYYY-MM> <last month YYYY-MM>

The monthly files are "On-Time Marketing Carrier On-Time Performance (Beginning January 2018)" from
https://www.transtats.bts.gov (Airline On-Time Performance Data, download "Marketing Carrier"). Each is a zip holding one
CSV of every flight of US marketing carriers inside, into and out of the United States. Duplicates are skipped.

Output rows, tab separated: kind, carrier, flight number, origin, destination, scheduled, cancelled, diverted,
arrived, arrived 15 or more minutes late, departed, departed 15 or more minutes late, total minutes late of the
late arrivals. Kinds: F a flight number on a route, A an airline, P departures from an airport, Q arrivals at an
airport. Flights that ran fewer than 100 times in the period are left out of F rows.
"""

import collections
import csv
import io
import pathlib
import sys
import zipfile

OUTPUT = pathlib.Path(__file__).resolve().parent.parent / "Packages/PaperplaneKit/Sources/PaperplaneCore/Resources/ontime.tsv"
MINIMUM = 100


def number(value):
    try:
        return float(value)
    except ValueError:
        return 0.0


def main(folder, first, last):
    totals = collections.defaultdict(lambda: [0] * 9)

    def add(key, row):
        t = totals[key]
        for i, v in enumerate(row):
            t[i] += v

    for archive in sorted(pathlib.Path(folder).glob("*.zip")):
        with zipfile.ZipFile(archive) as z:
            names = [i for i in z.infolist() if i.filename.lower().endswith(".csv")]
            if len(names) != 1:
                sys.exit(f"{archive}: expected one csv")
            reader = csv.DictReader(io.TextIOWrapper(z.open(names[0]), "latin-1", newline=""))
            for r in reader:
                if r["Duplicate"] == "Y":
                    continue
                carrier, flight = r["IATA_Code_Marketing_Airline"].strip(), r["Flight_Number_Marketing_Airline"].strip()
                origin, dest = r["Origin"].strip(), r["Dest"].strip()
                if not (carrier and flight.isdigit() and len(origin) == 3 and len(dest) == 3):
                    continue
                cancelled = number(r["Cancelled"]) == 1
                diverted = number(r["Diverted"]) == 1
                arrived = (not cancelled) and (not diverted) and r["ArrDelayMinutes"] != ""
                late = arrived and number(r["ArrDel15"]) == 1
                departed = (not cancelled) and r["DepDel15"] != ""
                depart_late = departed and number(r["DepDel15"]) == 1
                row = [1, cancelled, diverted, arrived, late, departed, depart_late, number(r["ArrDelayMinutes"]) if late else 0]
                row = [int(v) if not isinstance(v, float) else round(v) for v in row] + [0]
                add(("F", carrier, str(int(flight)), origin, dest), row)
                add(("A", carrier, "", "", ""), row)
                add(("P", "", "", origin, ""), row)
                add(("Q", "", "", "", dest), row)

    rows = [
        (key, t)
        for key, t in totals.items()
        if key[0] != "F" or t[0] >= MINIMUM
    ]
    rows.sort(key=lambda item: item[0])
    with OUTPUT.open("w", encoding="utf-8", newline="") as out:
        out.write(f"#period\t{first}\t{last}\n")
        for (kind, carrier, flight, origin, dest), t in rows:
            out.write("\t".join([kind, carrier, flight, origin, dest] + [str(v) for v in t[:8]]) + "\n")
    print(len(rows), "rows,", OUTPUT.stat().st_size, "bytes")


if len(sys.argv) != 4:
    sys.exit(__doc__)
main(*sys.argv[1:])
