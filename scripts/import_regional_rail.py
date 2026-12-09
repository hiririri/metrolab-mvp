"""Bundle IDFM geographic RER and tram polylines, station anchors and attribution."""
import argparse
import csv
import io
import zipfile
from statistics import median
from collections import defaultdict
import hashlib
import json
from pathlib import Path

from import_metro_geometry import project
from regional_segments import segments_for

BASE = "https://data.iledefrance-mobilites.fr/explore/dataset"
TRACES_URL = f"{BASE}/traces-du-reseau-ferre-idf/"
STATIONS_URL = f"{BASE}/emplacement-des-gares-idf/"
GTFS_URL = "https://eu.ftp.opendatasoft.com/stif/GTFS/IDFM-gtfs.zip"


def line_id(properties):
    mode, raw = properties["mode"], properties["indice_lig"]
    if mode == "RER" and raw in {"A", "B", "C", "D", "E"}:
        return f"RER {raw}"
    if mode == "TRAMWAY":
        number = {"3": "3a", "3bis": "3b"}.get(raw, raw)
        if number in {*map(str, range(1, 15)), "3a", "3b"}:
            return f"T{number}"
    return None


def time_seconds(value):
    hour, minute, second = map(int, value.split(":"))
    return hour * 3600 + minute * 60 + second


def route_pairs(archive, line_ids):
    def records(name):
        with archive.open(name + ".txt") as raw:
            yield from csv.DictReader(io.TextIOWrapper(raw, encoding="utf-8-sig"))

    routes = {}
    for route in records("routes"):
        mode, short = route["route_type"], route["route_short_name"]
        number = "RER " + short if mode in {"2", "109"} else short if mode in {"0", "900"} else None
        if number in line_ids:
            routes[route["route_id"]] = number
    trips = {trip["trip_id"]: routes[trip["route_id"]] for trip in records("trips") if trip["route_id"] in routes}
    stops = {stop["stop_id"]: (stop["parent_station"] or stop["stop_id"]).split(":")[-1]
             for stop in records("stops")}
    by_trip = defaultdict(list)
    with archive.open("stop_times.txt") as raw:
        table = csv.reader(io.TextIOWrapper(raw, encoding="utf-8-sig"))
        fieldnames = next(table)
        trip, stop, sequence, arrival, departure = map(fieldnames.index, ("trip_id", "stop_id", "stop_sequence", "arrival_time", "departure_time"))
        for row in table:
            if row[trip] in trips:
                by_trip[row[trip]].append((int(row[sequence]), stops[row[stop]], row[arrival], row[departure]))

    pairs = defaultdict(lambda: defaultdict(list))
    for trip, sequence in by_trip.items():
        sequence.sort()
        for (_, a, _, a_departure), (_, b, b_arrival, _) in zip(sequence, sequence[1:]):
            if a != b and a_departure and b_arrival:
                duration = time_seconds(b_arrival) - time_seconds(a_departure)
                if 0 < duration <= 1800:
                    pairs[trips[trip]][a, b].append(duration)
    return {line: {pair: median(durations) for pair, durations in edges.items()} for line, edges in pairs.items()}


def convert(traces, stations, archive):
    lines = {}
    for feature in sorted(traces["features"], key=lambda f: f["properties"]["objectid_1"]):
        properties = feature["properties"]
        number = line_id(properties)
        if number is None:
            continue
        line = lines.setdefault(number, dict(id=number, color=properties["colourweb_hexa"],
                                            paths=[], stations=[]))
        geometry = feature["geometry"]
        paths = [geometry["coordinates"]] if geometry["type"] == "LineString" else geometry["coordinates"]
        line["paths"].extend([project(point[:2]) for point in path] for path in paths if len(path) >= 2)

    seen = set()
    station_ids = defaultdict(dict)
    network_stations = {}
    for feature in sorted(stations["features"], key=lambda f: f["properties"]["id_gares"]):
        properties = feature["properties"]
        number = line_id(properties)
        if number not in lines or feature["geometry"]["type"] != "Point":
            continue
        name = (properties.get("nom_iv") or properties["nom_gares"]).replace("\u200b", "").strip()
        key = (number, name)
        if key in seen:
            continue
        seen.add(key)
        station_ids[number][name] = str(properties["id_ref_zdc"])
        identifier = "IDFM:" + station_ids[number][name]
        lon, lat = feature["geometry"]["coordinates"][:2]
        network_stations.setdefault(identifier, dict(id=identifier, name=name, lat=lat, lon=lon))
        major = properties.get("principal") == 1 or any(str(properties.get(field)) == "1" for field in ("terrer", "tertram"))
        lines[number]["stations"].append(dict(id=identifier, name=name, point=project((lon, lat)), major=major))
    pairs_by_line = route_pairs(archive, lines.keys())
    network_edges = []
    for line in lines.values():
        ids = station_ids[line["id"]]
        pairs = pairs_by_line[line["id"]]
        if not pairs:
            raise ValueError(f"No GTFS route pairs for {line['id']}")
        served = {station for pair in pairs for station in pair}
        line["segments"] = []
        for segment in segments_for(line):
            a, b = ids[segment["a"]], ids[segment["b"]]
            # Keep physical station intervals when the feed temporarily omits a station.
            if a not in served or b not in served or (a, b) in pairs or (b, a) in pairs:
                line["segments"].append(segment)
                for start, end in ((a, b), (b, a)):
                    if (start, end) in pairs:
                        network_edges.append(dict(a="IDFM:" + start, b="IDFM:" + end,
                                                  line=line["id"], seconds=pairs[start, end]))
    network = dict(stations=list(network_stations.values()), edges=network_edges)
    return list(lines.values()), network


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("traces", type=Path)
    parser.add_argument("stations", type=Path)
    parser.add_argument("gtfs", type=Path)
    parser.add_argument("--output", type=Path,
                        default=Path(__file__).resolve().parents[1] / "App/Resources/regional-rail.json")
    args = parser.parse_args()
    traces, stations = args.traces.read_bytes(), args.stations.read_bytes()
    with zipfile.ZipFile(args.gtfs) as archive:
        lines, network = convert(json.loads(traces), json.loads(stations), archive)
    resource = dict(lines=lines, network=network, source=dict(publisher="Île-de-France Mobilités", license="Licence Ouverte 2.0",
                   traces=TRACES_URL, stations=STATIONS_URL, gtfs=GTFS_URL, tracesSHA256=hashlib.sha256(traces).hexdigest(),
                   stationsSHA256=hashlib.sha256(stations).hexdigest()))
    args.output.write_text(json.dumps(resource, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8")
    print(f'{len(lines)} lines, {sum(len(line["segments"]) for line in lines)} mapped segments')
