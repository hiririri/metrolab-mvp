import json
import math
import unittest
from pathlib import Path


RESOURCES = Path(__file__).resolve().parents[1] / "App" / "Resources"


class BundledGeometryTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        network = json.loads((RESOURCES / "metro.json").read_text())
        geometry = json.loads((RESOURCES / "metro-geometry.json").read_text())
        cls.network, cls.geometry = network, geometry
        cls.names = {station["id"]: station["name"] for station in network["stations"]}
        cls.mappings = {(edge["line"], cls.names[edge["a"]], cls.names[edge["b"]]): edge["paths"]
                        for edge in geometry["segments"]}

    def test_geographic_lines_and_edge_references(self):
        lines = {line["id"]: line["paths"] for line in self.geometry["lines"]}
        self.assertEqual(set(lines), {str(n) for n in range(1, 15)} | {"3bis", "7bis"})
        for paths in lines.values():
            self.assertTrue(paths)
            for path in paths:
                self.assertGreaterEqual(len(path), 2)
                self.assertTrue(all(len(p) == 2 and all(map(math.isfinite, p)) for p in path))
        self.assertEqual(set(self.geometry["stationPoints"]), set(self.names))
        self.assertEqual(self.geometry["source"]["networkSHA256"], self.network["source"]["sha256"])
        expected = {(e["line"], e["a"], e["b"]) for e in self.network["edges"]}
        mapped = set()
        for edge in self.geometry["segments"]:
            self.assertTrue(edge["paths"])
            self.assertTrue(all(0 <= i < len(lines[edge["line"]]) for i in edge["paths"]))
            mapped.add((edge["line"], edge["a"], edge["b"]))
        unresolved = {(e["line"], e["a"], e["b"]) for e in self.geometry["unresolved"]}
        self.assertFalse(mapped & unresolved)
        self.assertEqual(mapped | unresolved, expected)

    def test_shared_trunk_branches_and_direction(self):
        self.assertEqual(self.mappings["14", "Gare de Lyon", "Bercy"],
                         self.mappings["14", "Bercy", "Gare de Lyon"])
        self.assertNotEqual(self.mappings["7", "Maison Blanche", "Le Kremlin-Bicêtre"],
                            self.mappings["7", "Maison Blanche", "Porte d'Italie"])
        self.assertNotEqual(self.mappings["13", "La Fourche", "Guy Môquet"],
                            self.mappings["13", "La Fourche", "Brochant"])
        for line, a, b in [("7bis", "Botzaris", "Place des Fêtes"), ("10", "Mirabeau", "Javel")]:
            self.assertIn((line, a, b), self.mappings)
            self.assertNotIn((line, b, a), self.mappings)


class RegionalRailTests(unittest.TestCase):
    def test_official_lines_and_stations(self):
        data = json.loads((RESOURCES / "regional-rail.json").read_text())
        lines = {line["id"]: line for line in data["lines"]}
        expected = {f"RER {code}" for code in "ABCDE"}
        expected |= {f"T{i}" for i in range(1, 15) if i != 3} | {"T3a", "T3b"}
        self.assertEqual(len(lines), len(data["lines"]))
        self.assertEqual(set(lines), expected)
        for line in lines.values():
            self.assertTrue(line["paths"])
            self.assertTrue(line["stations"])
            names = [stop["name"] for stop in line["stations"]]
            self.assertEqual(len(names), len(set(names)))
            points = [p for path in line["paths"] for p in path] + [stop["point"] for stop in line["stations"]]
            self.assertTrue(all(len(p) == 2 and all(map(math.isfinite, p)) for p in points))
        self.assertIn("Porte de Saint-Ouen", {station["name"] for station in lines["T3b"]["stations"]})
        self.assertEqual(data["source"]["license"], "Licence Ouverte 2.0")


    def test_selectable_segments_cover_stations_and_respect_branches(self):
        data = json.loads((RESOURCES / "regional-rail.json").read_text())
        edges = {}
        for line in data["lines"]:
            station_names = {station["name"] for station in line["stations"]}
            pairs = {(segment["a"], segment["b"]) for segment in line["segments"]}
            self.assertEqual(len(pairs), len(line["segments"]))
            self.assertEqual({name for pair in pairs for name in pair}, station_names)
            for segment in line["segments"]:
                self.assertLess(segment["a"], segment["b"])
                self.assertGreaterEqual(len(segment["points"]), 2)
                self.assertTrue(all(len(p) == 2 and all(map(math.isfinite, p)) for p in segment["points"]))
            edges[line["id"]] = pairs
        self.assertIn(("Gare de Lyon", "Nation"), edges["RER A"])
        self.assertIn(("Aulnay-sous-Bois", "Sevran-Beaudottes"), edges["RER B"])
        self.assertIn(("Aulnay-sous-Bois", "Sevran-Livry"), edges["RER B"])
        self.assertNotIn(("Sevran-Beaudottes", "Sevran-Livry"), edges["RER B"])
        self.assertIn(("Porte de Saint-Ouen", "Épinettes - Pouchet"), edges["T3b"])
        self.assertIn(("Esbly", "Montry-Condé"), edges["T14"])


    def test_times_and_geometry_share_stable_station_identifiers(self):
        data = json.loads((RESOURCES / "regional-rail.json").read_text())
        lines = {line["id"]: line for line in data["lines"]}
        stations = {station["id"] for station in data["network"]["stations"]}
        segments = set()
        for line in lines.values():
            by_name = {s["name"]: s["id"] for s in line["stations"]}
            self.assertTrue(set(by_name.values()).issubset(stations))
            for s in line["segments"]:
                segments.add((line["id"], *sorted((by_name[s["a"]], by_name[s["b"]]))))
        edges = data["network"]["edges"]
        self.assertEqual(set(lines), {edge["line"] for edge in edges})
        self.assertEqual(len(edges), len({(e["line"], e["a"], e["b"]) for e in edges}))
        for e in edges:
            self.assertGreater(e["seconds"], 0)
            self.assertIn((e["line"], *sorted((e["a"], e["b"]))), segments)


if __name__ == "__main__":
    unittest.main()
