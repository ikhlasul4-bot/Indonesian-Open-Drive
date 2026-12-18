#!/usr/bin/env python3
"""Generates data/world/world_layout.json: the road graph, places, landmarks and
challenge definitions of the fictional island "Pulau Arunika".

The game reads only the JSON. To expand the map, add nodes/edges here (or edit
the JSON directly) — streaming, terrain and traffic adapt automatically.

Coordinates are metres: +x east, +z south. Indonesia drives on the LEFT.
"""
import json, math, os

nodes = {}      # id -> dict
edges = []      # list of dicts
places = []     # named settlements (for signage, region hints)
landmarks = []  # discoverable points
pois = []       # hand-placed structures (gas stations, toll plaza, rest area...)
challenges = []

def node(nid, x, z, **kw):
    nodes[nid] = dict(id=nid, x=float(x), z=float(z), **kw)
    return nid

def edge(a, b, cls, pts=(), **kw):
    edges.append(dict(a=a, b=b, cls=cls, pts=[[float(p[0]), float(p[1])] for p in pts], **kw))

# ------------------------------------------------------------------ city: Kota Arunika
CX = [1900, 2140, 2380, 2620, 2860, 3100]
CZ = [-1100, -860, -620, -380, -140, 100]
ART_X = 2380
ART_Z = -620
for i, x in enumerate(CX):
    for j, z in enumerate(CZ):
        sig = (x == ART_X or z == ART_Z) and not (i in (0, 5) and j in (0, 5))
        if (x, z) in [(2860, -140), (2140, -380), (2860, -860)]:
            sig = True
        node(f"C{i}{j}", x, z, signal=sig, region="city")
for i, x in enumerate(CX):
    for j, z in enumerate(CZ):
        if i + 1 < len(CX):
            cls = "urban_arterial" if z == ART_Z else "urban"
            edge(f"C{i}{j}", f"C{i+1}{j}", cls)
        if j + 1 < len(CZ):
            cls = "urban_arterial" if x == ART_X else "urban"
            edge(f"C{i}{j}", f"C{i}{j+1}", cls)

# ------------------------------------------------------------------ suburbs: Griya Permai / Sukasari
SX = [1060, 1300, 1540]
SZ = [-860, -620, -380, -140, 100]
for i, x in enumerate(SX):
    for j, z in enumerate(SZ):
        node(f"S{i}{j}", x, z, signal=(z == -620 and x == 1540), region="suburb")
for i, x in enumerate(SX):
    for j, z in enumerate(SZ):
        if i + 1 < len(SX):
            edge(f"S{i}{j}", f"S{i+1}{j}", "suburban_main" if z == -620 else "suburban")
        if j + 1 < len(SZ):
            edge(f"S{i}{j}", f"S{i}{j+1}", "suburban")
for j, z in enumerate(SZ):
    edge(f"S2{j}", f"C0{j}", "suburban_main" if z in (-620, 100) else "suburban")
# housing estate cul-de-sac style lanes (loops)
node("S_g1", 1180, -740, region="suburb")
node("S_g2", 1420, -500, region="suburb")
edge("S00", "S_g1", "suburban", [(1100, -800)])
edge("S_g1", "S11", "suburban", [(1240, -700)])
edge("S11", "S_g2", "suburban", [(1360, -560)])
edge("S_g2", "S22", "suburban", [(1480, -440)])

# ------------------------------------------------------------------ toll road: Tol Lintas Arunika
HZ = -1650
node("H_W", -3200, HZ, region="highway")
node("HX_M", -2400, HZ - 10, region="highway")       # mountain interchange
node("HX_V", -1000, HZ + 30, region="highway")       # village interchange
node("H_REST", 220, HZ + 10, region="highway")       # rest area junction
node("HX_S", 760, HZ, region="highway")              # suburb interchange
node("H_TOLL", 1500, HZ, region="highway", toll=True)
node("H_E", 2150, HZ, region="highway")
edge("H_W", "HX_M", "highway", [(-2800, HZ + 20)])
edge("HX_M", "HX_V", "highway", [(-1900, HZ - 60), (-1450, HZ - 20)])
edge("HX_V", "H_REST", "highway", [(-600, HZ + 60), (-200, HZ + 40)])
edge("H_REST", "HX_S", "highway", [(500, HZ - 10)])
edge("HX_S", "H_TOLL", "highway", [(1100, HZ)])
edge("H_TOLL", "H_E", "highway", [(1850, HZ)])
edge("H_E", "C20", "urban_arterial", [(2300, -1560), (2380, -1380), (2380, -1220)])
# rest area loop (parking + fuel + mosque) south of the toll road
node("REST_LOT", 220, HZ + 110, region="highway")
edge("H_REST", "REST_LOT", "ramp")
# suburb exit
edge("HX_S", "S00", "ramp", [(800, -1450), (900, -1200), (1000, -980)])

# ------------------------------------------------------------------ mountains: Pegunungan Seruni
node("MV", -2620, -3020, region="mountain")          # Desa Kabut (mountain village)
node("MV_VIEW", -2080, -3420, region="mountain")     # Puncak Seruni viewpoint
node("MV_W", -3150, -2350, region="mountain")
mt_up = [(-2380, -1860), (-2280, -1990), (-2120, -2060), (-2090, -2110), (-2150, -2150),
         (-2420, -2210), (-2470, -2250), (-2440, -2300), (-2180, -2380), (-2130, -2430),
         (-2170, -2480), (-2400, -2560), (-2460, -2620), (-2430, -2680), (-2300, -2760),
         (-2420, -2880), (-2560, -2960)]
edge("HX_M", "MV", "mountain", mt_up)
edge("MV", "MV_VIEW", "mountain", [(-2500, -3120), (-2330, -3150), (-2290, -3200), (-2340, -3260),
                                    (-2480, -3330), (-2420, -3400), (-2250, -3430)])
edge("MV", "MV_W", "mountain", [(-2800, -2950), (-2980, -2850), (-3150, -2700), (-3220, -2520)])
edge("MV_W", "H_W", "mountain", [(-3080, -2150), (-3220, -1950), (-3240, -1800)])
# mountain village lanes
node("MV_N", -2700, -3150, region="mountain")
edge("MV", "MV_N", "village", [(-2650, -3090)])
edge("MV_N", "MV_W", "village", [(-2850, -3120), (-3000, -2900), (-3120, -2560)])

# ------------------------------------------------------------------ villages & rice fields
node("V1", -1000, -820, region="village", place="Sukamaju")
node("V2", 120, -640, region="village", place="Wates")
node("V3", -900, 220, region="village", place="Karanganyar")
node("V4", 470, 160, region="village", place="Tegalsari")
node("V5", -2450, -120, region="village", place="Sidodadi")
node("W_RUR", -3150, -1150, region="rice")
edge("HX_V", "V1", "rural", [(-1040, -1380), (-960, -1120), (-1010, -960)])
edge("V1", "V2", "rural", [(-700, -700), (-350, -760), (-100, -690)])
edge("V2", "S01", "rural", [(450, -600), (800, -640)])
edge("V1", "V3", "rural", [(-1060, -500), (-940, -200), (-920, 50)])
edge("V3", "V4", "rural", [(-500, 330), (-100, 240), (200, 260)])
edge("V4", "S04", "rural", [(750, 120), (950, 100)])
edge("V2", "V4", "rural", [(180, -350), (330, -120), (420, 20)])
edge("V3", "V5", "rural", [(-1350, 260), (-1800, 120), (-2200, -20)])
edge("V5", "W_RUR", "rural", [(-2700, -300), (-3000, -650), (-3150, -900)])
edge("W_RUR", "H_W", "rural", [(-3190, -1400)])
# coast loop (Pantai Lestari)
node("CO_W", -620, 1460, region="rice")
node("CO_E", 520, 1500, region="rice")
edge("V3", "CO_W", "rural", [(-860, 600), (-760, 1000), (-700, 1300)])
edge("CO_W", "CO_E", "rural", [(-300, 1580), (0, 1600), (300, 1580)])
edge("CO_E", "V4", "rural", [(600, 1200), (560, 800), (500, 450)])
# village lanes (gang) forming small loops
def village_loop(prefix, cx, cz, conn_a, conn_b, offs):
    a = node(prefix + "a", cx + offs[0][0], cz + offs[0][1], region="village")
    b = node(prefix + "b", cx + offs[1][0], cz + offs[1][1], region="village")
    edge(conn_a, a, "village", [((nodes[conn_a]["x"] + nodes[a]["x"]) / 2 + 15, (nodes[conn_a]["z"] + nodes[a]["z"]) / 2)])
    edge(a, b, "village", [((nodes[a]["x"] + nodes[b]["x"]) / 2, (nodes[a]["z"] + nodes[b]["z"]) / 2 - 20)])
    edge(b, conn_b, "village", [((nodes[b]["x"] + nodes[conn_b]["x"]) / 2, (nodes[b]["z"] + nodes[conn_b]["z"]) / 2 + 10)])
village_loop("V1L", -1000, -820, "V1", "V1", [(-170, -110), (-190, 90)])
village_loop("V2L", 120, -640, "V2", "V2", [(60, -170), (190, -60)])
village_loop("V3L", -900, 220, "V3", "V3", [(-150, 150), (60, 170)])
village_loop("V4L", 470, 160, "V4", "V4", [(150, 120), (170, -90)])
village_loop("V5L", -2450, -120, "V5", "V5", [(-60, 170), (140, 110)])

places += [
    dict(id="arunika", name="Kota Arunika", x=2500, z=-500, radius=800, region="city"),
    dict(id="griya", name="Griya Permai", x=1300, z=-380, radius=450, region="suburb"),
    dict(id="sukamaju", name="Sukamaju", x=-1000, z=-820, radius=260, region="village"),
    dict(id="wates", name="Wates", x=120, z=-640, radius=240, region="village"),
    dict(id="karanganyar", name="Karanganyar", x=-900, z=220, radius=260, region="village"),
    dict(id="tegalsari", name="Tegalsari", x=470, z=160, radius=240, region="village"),
    dict(id="sidodadi", name="Sidodadi", x=-2450, z=-120, radius=240, region="village"),
    dict(id="kabut", name="Desa Kabut", x=-2640, z=-3040, radius=260, region="mountain"),
]

# ------------------------------------------------------------------ hand-placed POIs
pois += [
    dict(type="toll_plaza", node="H_TOLL", name="Gerbang Tol Arunika"),
    dict(type="rest_area", x=220, z=HZ + 150, yaw=0.0, name="Rest Area KM 42"),
    dict(type="gas_station", x=1585, z=-560, yaw=math.pi * 0.5, name="Energi Nusa"),
    dict(type="gas_station", x=-1075, z=-890, yaw=0.0, name="Energi Nusa"),
    dict(type="gas_station", x=2700, z=-560, yaw=0.0, name="Energi Nusa"),
    dict(type="mosque", x=-1080, z=-735, yaw=0.0, size=1.0),
    dict(type="mosque", x=-860, z=305, yaw=0.0, size=0.9),
    dict(type="mosque", x=2500, z=-260, yaw=0.0, size=1.6),
    dict(type="mall", x=2500, z=-760, yaw=0.0, name="Arunika Plaza"),
    dict(type="school", x=1180, z=-280, yaw=0.0, name="SD Negeri 3"),
    dict(type="market", x=40, z=-560, yaw=0.0, name="Pasar Wates"),
    dict(type="viewpoint", x=-2060, z=-3460, yaw=0.0, name="Puncak Seruni"),
    dict(type="warung_kopi", x=-2560, z=-2990, yaw=0.0),
    dict(type="beach_huts", x=0, z=1650, yaw=0.0),
    dict(type="workshop", x=1640, z=-180, yaw=math.pi, name="Bengkel Jaya Motor"),
]

# ------------------------------------------------------------------ landmarks (exploration rewards)
landmarks += [
    dict(id="puncak_seruni", name="Puncak Seruni", x=-2080, z=-3420, radius=60, reward=8_000_000),
    dict(id="desa_kabut", name="Desa Kabut", x=-2620, z=-3020, radius=70, reward=4_000_000),
    dict(id="pantai_lestari", name="Pantai Lestari", x=0, z=1600, radius=80, reward=5_000_000),
    dict(id="tugu_arunika", name="Tugu Arunika", x=2380, z=-620, radius=50, reward=3_000_000),
    dict(id="sawah_karanganyar", name="Sawah Karanganyar", x=-500, z=330, radius=70, reward=3_000_000),
    dict(id="rest_area_42", name="Rest Area KM 42", x=220, z=HZ + 120, radius=60, reward=2_000_000),
    dict(id="gerbang_tol", name="Gerbang Tol Arunika", x=1500, z=HZ, radius=50, reward=2_000_000),
    dict(id="sidodadi", name="Desa Sidodadi", x=-2450, z=-120, radius=70, reward=3_000_000),
]

# ------------------------------------------------------------------ challenges
challenges += [
    dict(id="tt_mountain", type="time_trial", name="Tanjakan Seruni", region="mountain",
         route=[(-2400, -1700), (-2120, -2085), (-2450, -2260), (-2150, -2455), (-2440, -2650), (-2560, -2960)],
         target=95.0, reward=12_000_000, level=1),
    dict(id="tt_rice", type="time_trial", name="Lintas Sawah", region="rice",
         route=[(-1000, -760), (-1000, -350), (-920, 180), (-300, 290), (200, 255), (470, 160)],
         target=75.0, reward=7_000_000, level=0),
    dict(id="tt_city", type="time_trial", name="Keliling Arunika", region="city",
         route=[(1950, -620), (2380, -620), (2380, -140), (2860, -140), (2860, -620), (2380, -620)],
         target=80.0, reward=9_000_000, level=1),
    dict(id="tt_coast", type="time_trial", name="Pesisir Lestari", region="rice",
         route=[(-900, 260), (-780, 1000), (-300, 1580), (300, 1580), (590, 1100), (470, 200)],
         target=105.0, reward=10_000_000, level=2),
    dict(id="sp_toll", type="speed_trap", name="Lurus Tol", region="highway", x=-1700, z=HZ - 45, target=150.0,
         reward=5_000_000, level=0),
    dict(id="sp_rural", type="speed_trap", name="Jalan Desa", region="rice", x=-350, z=-760, target=95.0,
         reward=3_000_000, level=0),
    dict(id="sp_suburb", type="speed_trap", name="Lingkar Griya", region="suburb", x=1300, z=-620, target=85.0,
         reward=3_500_000, level=1),
    dict(id="sp_coast", type="speed_trap", name="Pantai Kencang", region="rice", x=0, z=1600, target=120.0,
         reward=4_500_000, level=2),
]

zones = [
    dict(type="city", rect=[1760, -1240, 3240, 240]),
    dict(type="suburb", rect=[920, -1000, 1760, 240]),
    dict(type="highway", rect=[-3300, -1800, 2300, -1500]),
]
mountains = [
    dict(x=-2350, z=-3300, r=1500, h=420),
    dict(x=-1100, z=-3500, r=1000, h=300),
    dict(x=-3400, z=-2500, r=900, h=260),
    dict(x=-2700, z=-2100, r=600, h=120),
    dict(x=600, z=-3000, r=1300, h=180),
]

out = dict(version=1, zones=zones, mountains=mountains, name="Pulau Arunika", bounds=[-3800, -4000, 3600, 2400], sea_level=0.0,
           nodes=list(nodes.values()), edges=edges, places=places, pois=pois, landmarks=landmarks,
           challenges=challenges)
path = os.path.join(os.path.dirname(__file__), "..", "data", "world", "world_layout.json")
with open(path, "w") as f:
    json.dump(out, f, indent=1)
print("nodes", len(nodes), "edges", len(edges))
