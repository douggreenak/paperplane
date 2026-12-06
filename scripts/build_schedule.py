#!/usr/bin/env python3
"""Builds the bundled table of usual flight schedules from the US Department of Transportation's on-time performance
data (Bureau of Transportation Statistics, public domain).

    python3 -I scripts/build_schedule.py <folder holding the monthly zip files>

The monthly files are the ones described in build_ontime.py. The table says when each flight number usually leaves
and how long it is scheduled to take, from the last 35 days the files cover. It is what a flight did lately, not what
the airline has published for the date asked about.

Output rows, tab separated: carrier, flight number, origin, destination, scheduled departure HHMM on the origin's clock,
scheduled minutes in the air and on the ground, weekdays it ran (ISO digits, 1 Monday to 7 Sunday), times it ran.
A flight that ran fewer than 4 times in the window is left out.
"""

import collections
import csv
import datetime
import io
import pathlib
import sys
import zipfile

OUTPUT = pathlib.Path(__file__).resolve().parent.parent / "Packages/PaperplaneKit/Sources/PaperplaneCore/Resources/schedule.tsv"
WINDOW_DAYS = 35
MINIMUM = 4


def rows(folder):
    for archive in sorted(pathlib.Path(folder).glob("*.zip")):
        with zipfile.ZipFile(archive) as z:
            names = [i for i in z.infolist() if i.filename.lower().endswith(".csv")]
            if len(names) != 1:
                sys.exit(f"{archive}: expected one csv")
            yield from csv.DictReader(io.TextIOWrapper(z.open(names[0]), "latin-1", newline=""))


def main(folder):
    seen = []
    for r in rows(folder):
        if r["Duplicate"] == "Y":
            continue
        carrier, flight = r["IATA_Code_Marketing_Airline"].strip(), r["Flight_Number_Marketing_Airline"].strip()
        origin, dest = r["Origin"].strip(), r["Dest"].strip()
        dep, elapsed = r["CRSDepTime"].strip(), r["CRSElapsedTime"].strip()
        if not (carrier and flight.isdigit() and len(origin) == 3 and len(dest) == 3 and dep.isdigit() and elapsed):
            continue
        day = datetime.date.fromisoformat(r["FlightDate"])
        seen.append((day, carrier, str(int(flight)), origin, dest, int(dep) % 2400, round(float(elapsed))))
    last = max(s[0] for s in seen)
    first = last - datetime.timedelta(days=WINDOW_DAYS - 1)
    groups = collections.defaultdict(list)
    for day, carrier, flight, origin, dest, dep, elapsed in seen:
        if day >= first:
            groups[(carrier, flight, origin, dest)].append((day, dep, elapsed))
    out = []
    for key, items in groups.items():
        if len(items) < MINIMUM:
            continue
        (dep, elapsed), _ = collections.Counter((d, e) for _, d, e in items).most_common(1)[0]
        weekdays = collections.Counter(day.isoweekday() for day, _, _ in items)
        days = "".join(str(d) for d in sorted(weekdays) if weekdays[d] >= 2) or "".join(str(d) for d in sorted(weekdays))
        out.append(key + (f"{dep:04d}", str(elapsed), days, str(len(items))))
    out.sort()
    with OUTPUT.open("w", encoding="utf-8", newline="") as f:
        f.write(f"#period\t{first.isoformat()}\t{last.isoformat()}\n")
        for row in out:
            f.write("\t".join(row) + "\n")
    print(len(out), "rows,", OUTPUT.stat().st_size, "bytes")


if len(sys.argv) != 2:
    sys.exit(__doc__)
main(sys.argv[1])
