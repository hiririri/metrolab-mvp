"""python3 import_gtfs.py idfm.zip"""
import csv
import io
import json
import statistics
import sys
import zipfile
from collections import defaultdict
from pathlib import Path

def seconds(value):
    h, m, s = map(int, value.split(":"))
    return h * 3600 + m * 60 + s

def convert(source):
    def rows(name):
        with source.open(name + ".txt") as raw:
            yield from csv.DictReader(io.TextIOWrapper(raw, encoding="utf-8-sig"))
    routes = {r["route_id"]: r["route_short_name"] for r in rows("routes")
              if r["route_type"] in {"1", "400", "401", "402"}}
    trips = {t["trip_id"]: routes[t["route_id"]] for t in rows("trips") if t["route_id"] in routes}
    stops = {s["stop_id"]: s for s in rows("stops")}
    by_trip = defaultdict(list)
    for t in rows("stop_times"):
        if t["trip_id"] in trips and t["arrival_time"] and t["departure_time"]:
            by_trip[t["trip_id"]].append((int(t["stop_sequence"]), t["stop_id"], seconds(t["arrival_time"]), seconds(t["departure_time"])))
    times = defaultdict(list)
    used = set()
    for trip, sequence in by_trip.items():
        sequence.sort()
        for first, second in zip(sequence, sequence[1:]):
            a, b = [stops[x[1]].get("parent_station") or x[1] for x in (first, second)]
            duration = second[2] - first[3]
            if a != b and 0 < duration <= 900:
                times[a, b, trips[trip]].append(duration)
                used.update((a, b))
    if not times:
        raise ValueError("No metro edges. Inspect route_type and stop_times in this feed.")
    return {"stations": [dict(id=i, name=stops[i]["stop_name"], lat=float(stops[i]["stop_lat"]), lon=float(stops[i]["stop_lon"])) for i in sorted(used)],
            "edges": [dict(a=a, b=b, line=line, seconds=statistics.median(values)) for (a, b, line), values in sorted(times.items())]}

if __name__ == "__main__":
    with zipfile.ZipFile(sys.argv[1]) as source:
        network = convert(source)
    target = Path(__file__).parent / "App" / "metro.json"
    target.write_text(json.dumps(network, ensure_ascii=False), encoding="utf-8")
    print(len(network["stations"]), "stations,", len(network["edges"]), "directed edges")
