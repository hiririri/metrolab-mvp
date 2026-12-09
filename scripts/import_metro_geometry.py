"""Generate offline track geometry from the IDFM rail LineString export and metro.json."""
import argparse
import hashlib
import json
import math
from collections import defaultdict
from pathlib import Path

RESOURCES = Path(__file__).resolve().parents[1] / "App" / "Resources"
TRACE_URL = "https://data.iledefrance-mobilites.fr/api/explore/v2.1/catalog/datasets/traces-du-reseau-ferre-idf/exports/geojson?where=mode%3D%22METRO%22"


def project(lon_lat):
    """Paris-centered equirectangular projection in metres, north at top."""
    lon, lat = lon_lat
    return (round((lon - 2.35) * 111195 * math.cos(math.radians(48.85)), 1),
            round((48.85 - lat) * 111195, 1))


class Tracks:
    def __init__(self, features):
        self.nodes = []
        self.links = defaultdict(list)
        self.paths = []
        for feature in features:
            path = list(map(project, feature["geometry"]["coordinates"]))
            a, b = [self.endpoint(p) for p in (path[0], path[-1])]
            index = len(self.paths)
            self.paths.append(path)
            self.links[a].append((b, index))
            self.links[b].append((a, index))

    def endpoint(self, p):
        # Trace pieces from different features can have sub-metre rounding differences.
        for node in self.nodes:
            if math.dist(node, p) <= 2:
                return node
        self.nodes.append(p)
        return p

    def anchor(self, p):
        distance, node = min((math.dist(p, node), node) for node in self.nodes)
        return node if distance <= 200 else None

    def match(self, start, end, station_nodes):
        paths = []

        def walk(node, visited, indices):
            for nxt, index in self.links[node]:
                if nxt in visited:
                    continue
                route = indices + [index]
                if nxt == end:
                    paths.append(tuple(route))
                elif nxt not in station_nodes:
                    walk(nxt, visited | {nxt}, route)
        walk(start, {start}, [])
        return paths


def convert(network, geojson):
    by_line = defaultdict(list)
    for edge in network["edges"]:
        by_line[edge["line"]].append(edge)
    features = defaultdict(list)
    for f in geojson["features"]:
        properties = f["properties"]
        line = properties["indice_lig"]
        if properties["mode"] == "METRO" and line in by_line:
            features[line].append(f)

    lines, segments, unresolved = [], [], []
    for line, edges in sorted(by_line.items()):
        records = sorted(features[line], key=lambda f: f["properties"]["objectid_1"])
        if not records:
            raise ValueError(f"No métro traces for line {line}")
        tracks = Tracks(records)
        lines.append(dict(id=line, color="#" + records[0]["properties"]["colourweb_hexa"], paths=tracks.paths))
        pairs = {}
        station_nodes = set()
        for edge in edges:
            endpoints = [(tracks.anchor(project(a)), tracks.anchor(project(b))) for a,b in edge["platforms"]]
            pairs[edge["a"],edge["b"]] = endpoints
            station_nodes.update(node for pair in endpoints for node in pair if node is not None)
        for (a,b), endpoints in pairs.items():
            candidates = set()
            for start,end in endpoints:
                if start is not None and end is not None:
                    candidates.update(tracks.match(start, end, station_nodes))
            if len(candidates) == 1:
                segments.append(dict(line=line, a=a, b=b, paths=list(candidates.pop())))
            else:
                unresolved.append(dict(line=line, a=a, b=b, reason="ambiguous" if candidates else "missing"))
    return dict(lines=lines, segments=segments, unresolved=unresolved,
                stationPoints={s["id"]:project([s["lon"],s["lat"]]) for s in network["stations"]})


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("traces", type=Path, help=TRACE_URL)
    parser.add_argument("--network", type=Path, default=RESOURCES / "metro.json")
    parser.add_argument("--output", type=Path, default=RESOURCES / "metro-geometry.json")
    args = parser.parse_args()
    network = json.loads(args.network.read_text())
    raw = args.traces.read_bytes()
    geometry = convert(network, json.loads(raw))
    geometry["source"] = dict(publisher="Île-de-France Mobilités", url=TRACE_URL,
                              license="Licence Ouverte 2.0", sha256=hashlib.sha256(raw).hexdigest(),
                              networkSHA256=network.get("source", {}).get("sha256"))
    args.output.write_text(json.dumps(geometry, ensure_ascii=False, separators=(",", ":")) + "\n")
    print(len(geometry["segments"]), "mapped directed edges,", len(geometry["unresolved"]), "unresolved")
