"""Split published rail geometry at station anchors and trace adjacent-station paths."""
from collections import defaultdict
from heapq import heappop, heappush
from math import dist


def nearest_piece(point, edges):
    best = None
    for a, b in edges:
        dx, dy = b[0] - a[0], b[1] - a[1]
        fraction = max(0, min(1, ((point[0] - a[0]) * dx + (point[1] - a[1]) * dy) / (dx * dx + dy * dy)))
        snapped = (round(a[0] + fraction * dx, 1), round(a[1] + fraction * dy, 1))
        distance = dist(point, snapped)
        if best is None or distance < best[0]:
            best = (distance, (a, b), fraction, snapped)
    return best


def segments_for(line):
    edges = {}
    endpoints = []
    for path in line["paths"]:
        path = list(map(tuple, path))
        for index in (0, -1):
            point = path[index]
            canonical = next((node for node in endpoints if dist(node, point) <= 8), point)
            path[index] = canonical
            endpoints.append(canonical)
        for a, b in zip(path, path[1:]):
            if a != b:
                edges[tuple(sorted((a, b)))] = [(0, min(a, b)), (1, max(a, b))]

    stations_at = defaultdict(list)
    for station in line["stations"]:
        match = nearest_piece(station["point"], edges)
        if match is None or match[0] > 180:
            continue
        _, edge, fraction, snapped = match
        edges[edge].append((fraction, snapped))
        stations_at[snapped].append(station["name"])

    graph = defaultdict(dict)
    for points in edges.values():
        ordered = [point for _, point in sorted(set(points))]
        for a, b in zip(ordered, ordered[1:]):
            if a != b:
                graph[a][b] = graph[b][a] = dist(a, b)

    routes = {}
    for start, names in stations_at.items():
        distances = {start: 0}
        predecessors = {}
        pending = [(0, start)]
        while pending:
            distance, node = heappop(pending)
            if distance != distances[node]:
                continue
            if node != start and node in stations_at:
                path = [node]
                while path[-1] != start:
                    path.append(predecessors[path[-1]])
                for a in names:
                    for b in stations_at[node]:
                        key = tuple(sorted((a, b)))
                        direction = path[::-1] if a == key[0] else path
                        previous = routes.get(key)
                        if previous is None or distance < previous[0]:
                            routes[key] = (distance, direction)
                continue
            for neighbor, weight in graph[node].items():
                candidate = distance + weight
                if candidate < distances.get(neighbor, float("inf")):
                    distances[neighbor] = candidate
                    predecessors[neighbor] = node
                    heappush(pending, (candidate, neighbor))
    return [dict(a=a, b=b, points=path) for (a, b), (_, path) in sorted(routes.items())]
