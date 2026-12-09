"""Generate App/Resources/metro.json from an IDFM GTFS archive."""
import argparse
import csv
import hashlib
import io
import json
import statistics
import zipfile
from collections import defaultdict
from pathlib import Path

LINES = (*map(str, range(1, 15)), "3bis", "7bis")
RESOURCES = Path(__file__).resolve().parent / "App" / "Resources"
GTFS_URL = "https://eu.ftp.opendatasoft.com/stif/GTFS/IDFM-gtfs.zip"


def seconds(value):
    h, m, s = map(int, value.split(":"))
    return h * 3600 + m * 60 + s


def convert(source):
    def rows(name):
        with source.open(name + ".txt") as raw:
            yield from csv.DictReader(io.TextIOWrapper(raw, encoding="utf-8-sig"))

    routes = {}
    for route in rows("routes"):
        label = route["route_short_name"].lower().replace(" ", "")
        label = {"3b": "3bis", "7b": "7bis"}.get(label, label)
        if route["route_type"] in {"1", "400", "401", "402"} and label in LINES:
            routes[route["route_id"]] = label
    trips = {t["trip_id"]: routes[t["route_id"]] for t in rows("trips") if t["route_id"] in routes}
    stops = {s["stop_id"]: s for s in rows("stops")}
    by_trip = defaultdict(list)
    # This file contains over ten million rows. Read only the columns we need.
    with source.open("stop_times.txt") as raw:
        table = csv.reader(io.TextIOWrapper(raw, encoding="utf-8-sig"))
        header = next(table)
        trip, seq, stop, arr, dep = map(header.index, ("trip_id", "stop_sequence", "stop_id", "arrival_time", "departure_time"))
        for r in table:
            if r[trip] in trips:
                by_trip[r[trip]].append((int(r[seq]), r[stop], r[arr], r[dep]))
    times = defaultdict(list)
    platforms = defaultdict(set)
    used = set()
    for trip, sequence in by_trip.items():
        sequence.sort()
        for first, second in zip(sequence, sequence[1:]):
            if not first[3] or not second[2]:
                continue
            a, b = [stops[x[1]].get("parent_station") or x[1] for x in (first, second)]
            duration = seconds(second[2]) - seconds(first[3])
            if a != b and 0 < duration <= 900:
                key = (a, b, trips[trip])
                times[key].append(duration)
                platforms[key].add((first[1], second[1]))
                used.update((a, b))
    if not times:
        raise ValueError("No metro edges. Inspect route_type and stop_times in this feed.")
    def coordinates(i):
        return [float(stops[i]["stop_lon"]), float(stops[i]["stop_lat"])]
    return {
        "stations": [dict(id=i, name=stops[i]["stop_name"], lon=coordinates(i)[0], lat=coordinates(i)[1])
                     for i in sorted(used)],
        "edges": [dict(a=a, b=b, line=line, seconds=statistics.median(values),
                       platforms=[[coordinates(i), coordinates(j)] for i,j in sorted(platforms[a,b,line])])
                  for (a,b,line), values in sorted(times.items())],
    }


def save(data, path):
    path.write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("--output", type=Path, default=RESOURCES / "metro.json")
    args = parser.parse_args()
    with zipfile.ZipFile(args.archive) as source:
        network = convert(source)
    with args.archive.open("rb") as source:
        digest = hashlib.sha256()
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    network["source"] = dict(publisher="Île-de-France Mobilités", url=GTFS_URL,
                             license="Licence Mobilité", sha256=digest.hexdigest())
    save(network, args.output)
    print(len(network["stations"]), "stations,", len(network["edges"]), "directed edges")
