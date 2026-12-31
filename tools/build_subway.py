"""Build Crumbs' bundled subway overlay (subway.json) from MTA GTFS static data.

Usage: python3 -I build_subway.py <gtfs_dir> <out_json>
Keeps one direction (N) of every distinct shape, simplifies to ~8 m, and
merges routes that share a trunk color so the overlay draws ~10 colors.
Also emits parent stations (location_type=1) with names.
"""
import csv, json, math, sys, collections

gtfs, out = sys.argv[1], sys.argv[2]

routes = {r["route_id"]: r for r in csv.DictReader(open(f"{gtfs}/routes.txt"))}
shape_route = {}
for t in csv.DictReader(open(f"{gtfs}/trips.txt")):
    shape_route.setdefault(t["shape_id"], t["route_id"])

pts = collections.defaultdict(list)
for p in csv.DictReader(open(f"{gtfs}/shapes.txt")):
    pts[p["shape_id"]].append((int(p["shape_pt_sequence"]), float(p["shape_pt_lat"]), float(p["shape_pt_lon"])))


def dp(points, eps):
    if len(points) < 3:
        return points
    (y1, x1), (y2, x2) = points[0], points[-1]
    kx = math.cos(math.radians(y1)) * 111320; ky = 110540
    def dist(p):
        px, py = (p[1] - x1) * kx, (p[0] - y1) * ky
        dx, dy = (x2 - x1) * kx, (y2 - y1) * ky
        L = dx * dx + dy * dy
        if L == 0:
            return math.hypot(px, py)
        t = max(0, min(1, (px * dx + py * dy) / L))
        return math.hypot(px - t * dx, py - t * dy)
    i, dmax = 0, 0
    for k in range(1, len(points) - 1):
        d = dist(points[k])
        if d > dmax:
            i, dmax = k, d
    if dmax > eps:
        return dp(points[: i + 1], eps)[:-1] + dp(points[i:], eps)
    return [points[0], points[-1]]


lines = []
seen = set()
for sid, plist in pts.items():
    if ".N" not in sid and "..N" not in sid:
        continue
    rid = shape_route.get(sid) or sid.split(".")[0]
    r = routes.get(rid)
    if not r:
        continue
    plist.sort()
    coords = [(round(a, 5), round(b, 5)) for _, a, b in plist]
    key = (r["route_color"], coords[0], coords[-1], len(coords))
    if key in seen:
        continue
    seen.add(key)
    simp = dp(coords, 8.0)
    lines.append({"route": r["route_short_name"], "color": "#" + (r["route_color"] or "808183"), "coords": simp})

stations = []
for s in csv.DictReader(open(f"{gtfs}/stops.txt")):
    if s.get("location_type") == "1":
        stations.append({"name": s["stop_name"], "lat": round(float(s["stop_lat"]), 5), "lon": round(float(s["stop_lon"]), 5)})

json.dump({"lines": lines, "stations": stations}, open(out, "w"), separators=(",", ":"))
print(len(lines), "lines,", sum(len(l["coords"]) for l in lines), "points,", len(stations), "stations")
