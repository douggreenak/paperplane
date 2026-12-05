#!/usr/bin/env python3
"""Builds the bundled airline table from Wikidata (CC0).

    python3 -I scripts/build_airlines.py

Columns: ICAO, IATA, name, radio callsign, country, hub IATA codes, website, number of Wikipedia editions.
Airlines marked as dissolved are left out. Where several share an ICAO code, the one with more Wikipedia
editions is kept.
"""

import csv
import io
import pathlib
import re
import urllib.parse
import urllib.request

QUERY = """
SELECT ?item ?icao (SAMPLE(?i) AS ?iata) (SAMPLE(?n) AS ?name) (SAMPLE(?c) AS ?callsign)
       (SAMPLE(?cn) AS ?country) (GROUP_CONCAT(DISTINCT ?hub; separator=",") AS ?hubs)
       (SAMPLE(?w) AS ?website) (SAMPLE(?l) AS ?links)
WHERE {
  ?item wdt:P31/wdt:P279* wd:Q46970; wdt:P230 ?icao; wikibase:sitelinks ?l.
  FILTER NOT EXISTS { ?item wdt:P576 [] }
  FILTER NOT EXISTS { ?item wdt:P582 [] }
  ?item rdfs:label ?n FILTER(LANG(?n) = "en")
  OPTIONAL { ?item wdt:P229 ?i }
  OPTIONAL { ?item wdt:P432 ?c }
  OPTIONAL { ?item wdt:P17 ?cc. ?cc rdfs:label ?cn FILTER(LANG(?cn) = "en") }
  OPTIONAL { ?item wdt:P113 ?h. ?h wdt:P238 ?hub }
  OPTIONAL { ?item wdt:P856 ?w }
}
GROUP BY ?item ?icao
"""

OUTPUT = pathlib.Path(__file__).resolve().parent.parent / "Packages/PaperplaneKit/Sources/PaperplaneCore/Resources/airlines.tsv"


def clean(value):
    return " ".join((value or "").split())


def main():
    url = "https://query.wikidata.org/sparql?" + urllib.parse.urlencode({"query": QUERY})
    request = urllib.request.Request(url, headers={"User-Agent": "Paperplane", "Accept": "text/csv"})
    with urllib.request.urlopen(request, timeout=120) as response:
        text = response.read().decode("utf-8")

    best = {}
    for row in csv.DictReader(io.StringIO(text)):
        icao = clean(row["icao"]).upper()
        name = clean(row["name"])
        if not re.fullmatch(r"[A-Z]{3}", icao) or not name:
            continue
        iata = clean(row["iata"]).upper()
        iata = iata if re.fullmatch(r"[A-Z0-9]{2}", iata) else ""
        hubs = sorted({h for h in row["hubs"].upper().split(",") if re.fullmatch(r"[A-Z]{3}", h)})
        website = clean(row["website"])
        website = website if website.startswith(("http://", "https://")) else ""
        links = int(row["links"] or 0)
        fields = [icao, iata, name, clean(row["callsign"]).upper(), clean(row["country"]), ",".join(hubs), website, str(links)]
        key = (-links, row["item"])
        if icao not in best or key < best[icao][0]:
            best[icao] = (key, fields)

    lines = ["\t".join(best[icao][1]) for icao in sorted(best)]
    OUTPUT.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"{len(lines)} airlines")


if __name__ == "__main__":
    main()
