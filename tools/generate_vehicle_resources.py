#!/usr/bin/env python3
"""Generates res://resources/vehicles/*.tres from the table below.
The .tres files are the source of truth for the game; this script is a
convenience for keeping the starter roster consistent. Edit .tres directly or
re-run this script after changing the table."""
import os

ROOT = os.path.join(os.path.dirname(__file__), "..", "resources", "vehicles")
V = [
 dict(id="kencana_mungil", display_name="Kencana Mungil", brand="Kencana", category="hatch", price=0, required_level=0,
      description="Frugal city hatchback. Light, nimble and cheap to run — the car every family starts with.",
      default_color="c8102e", length=3.66, width=1.62, height=1.52, wheelbase=2.45, track=1.40, wheel_radius=0.28, tire_width=0.165,
      ground_clearance=0.16, hood_length=0.70, windshield_length=0.78, roof_end=0.30, rear_glass_length=0.30, belt_height=0.92,
      nose_height=0.74, tail_height=0.98, rear_style="hatch", roundness=0.6, grille_style=0,
      mass=830.0, engine_torque=88.0, max_rpm=6200.0, gear_ratios=[3.18,1.89,1.28,0.97,0.78], final_drive=4.26, drive="fwd",
      top_speed_kmh=152.0, grip=0.98, steer_angle=36.0, suspension_stiffness=30.0, suspension_damping=2.6, suspension_travel=0.18,
      brake_force=0.95, drift_tendency=0.55, engine_sound="small"),
 dict(id="kencana_lincah", display_name="Kencana Lincah S", brand="Kencana", category="hatch", price=48_000_000, required_level=1,
      description="The sporty twin of the Mungil: bigger engine, stiffer springs and a cheeky rear wing.",
      default_color="e8a317", length=3.79, width=1.66, height=1.51, wheelbase=2.45, track=1.43, wheel_radius=0.30, tire_width=0.185,
      ground_clearance=0.15, hood_length=0.74, windshield_length=0.80, roof_end=0.32, rear_glass_length=0.30, belt_height=0.92,
      nose_height=0.70, tail_height=0.96, rear_style="hatch", roundness=0.55, grille_style=1,
      mass=880.0, engine_torque=113.0, max_rpm=6800.0, gear_ratios=[3.25,1.95,1.36,1.03,0.84], final_drive=4.3, drive="fwd",
      top_speed_kmh=168.0, grip=1.06, steer_angle=35.0, suspension_stiffness=38.0, suspension_damping=3.0, suspension_travel=0.16,
      brake_force=1.05, drift_tendency=0.65, engine_sound="sport"),
 dict(id="rajawali_serbaguna", display_name="Rajawali Serbaguna", brand="Rajawali", category="van", price=62_000_000, required_level=1,
      description="Flat-nosed people mover and workhorse of every pasar. Slow, tall, and surprisingly fun.",
      default_color="f2f2f0", length=4.05, width=1.66, height=1.92, wheelbase=2.65, track=1.42, wheel_radius=0.30, tire_width=0.175,
      ground_clearance=0.18, hood_length=0.10, windshield_length=0.40, roof_end=0.05, rear_glass_length=0.05, belt_height=1.08,
      nose_height=1.02, tail_height=1.75, rear_style="van", roundness=0.25, grille_style=2,
      mass=1100.0, engine_torque=128.0, max_rpm=6000.0, gear_ratios=[4.1,2.2,1.5,1.0,0.82], final_drive=4.9, drive="rwd",
      top_speed_kmh=138.0, grip=0.92, steer_angle=38.0, suspension_stiffness=36.0, suspension_damping=3.0, suspension_travel=0.2,
      brake_force=0.9, drift_tendency=0.7, engine_sound="medium"),
 dict(id="rajawali_keluarga", display_name="Rajawali Keluarga", brand="Rajawali", category="mpv", price=72_000_000, required_level=1,
      description="Seven seats for the price of a hatchback. Mudik-ready budget family MPV.",
      default_color="9aa3ad", length=4.11, width=1.66, height=1.60, wheelbase=2.53, track=1.43, wheel_radius=0.29, tire_width=0.175,
      ground_clearance=0.18, hood_length=0.82, windshield_length=0.80, roof_end=0.18, rear_glass_length=0.18, belt_height=0.98,
      nose_height=0.78, tail_height=1.05, rear_style="hatch", roundness=0.5, grille_style=0,
      mass=1010.0, engine_torque=113.0, max_rpm=6200.0, gear_ratios=[3.5,2.0,1.36,1.0,0.8], final_drive=4.6, drive="fwd",
      top_speed_kmh=158.0, grip=0.96, steer_angle=35.0, suspension_stiffness=33.0, suspension_damping=2.8, suspension_travel=0.19,
      brake_force=0.95, drift_tendency=0.5, engine_sound="small"),
 dict(id="kencana_riang", display_name="Kencana Riang RS", brand="Kencana", category="hatch", price=98_000_000, required_level=2,
      description="Tall, clever premium hatch with a rev-happy engine. A favourite with students and enthusiasts.",
      default_color="3fb5c9", length=4.03, width=1.69, height=1.52, wheelbase=2.53, track=1.48, wheel_radius=0.31, tire_width=0.195,
      ground_clearance=0.14, hood_length=0.68, windshield_length=0.98, roof_end=0.28, rear_glass_length=0.32, belt_height=0.94,
      nose_height=0.68, tail_height=0.98, rear_style="hatch", roundness=0.62, grille_style=1,
      mass=1060.0, engine_torque=145.0, max_rpm=7000.0, gear_ratios=[3.3,1.9,1.35,1.03,0.83], final_drive=4.4, drive="fwd",
      top_speed_kmh=188.0, grip=1.1, steer_angle=34.0, suspension_stiffness=40.0, suspension_damping=3.3, suspension_travel=0.16,
      brake_force=1.1, drift_tendency=0.55, engine_sound="sport"),
 dict(id="rajawali_sahabat", display_name="Rajawali Sahabat", brand="Rajawali", category="mpv", price=115_000_000, required_level=2,
      description="The nation's favourite MPV. Rear-drive, honest and endlessly practical.",
      default_color="1c1c1f", length=4.39, width=1.73, height=1.70, wheelbase=2.75, track=1.47, wheel_radius=0.31, tire_width=0.185,
      ground_clearance=0.20, hood_length=0.88, windshield_length=0.86, roof_end=0.20, rear_glass_length=0.20, belt_height=1.02,
      nose_height=0.82, tail_height=1.10, rear_style="hatch", roundness=0.45, grille_style=2,
      mass=1150.0, engine_torque=138.0, max_rpm=6300.0, gear_ratios=[3.6,2.05,1.38,1.0,0.81], final_drive=4.3, drive="rwd",
      top_speed_kmh=172.0, grip=0.98, steer_angle=34.0, suspension_stiffness=36.0, suspension_damping=3.0, suspension_travel=0.2,
      brake_force=1.0, drift_tendency=0.75, engine_sound="medium"),
 dict(id="kencana_anggun", display_name="Kencana Anggun", brand="Kencana", category="sedan", price=135_000_000, required_level=2,
      description="Compact sedan with a proper boot. Smooth on the toll road, composed in the hills.",
      default_color="1f4e9c", length=4.42, width=1.73, height=1.48, wheelbase=2.55, track=1.48, wheel_radius=0.31, tire_width=0.195,
      ground_clearance=0.15, hood_length=0.98, windshield_length=0.86, roof_end=0.92, rear_glass_length=0.48, belt_height=0.92,
      nose_height=0.70, tail_height=0.98, trunk_length=0.52, rear_style="sedan", roundness=0.6, grille_style=1,
      mass=1100.0, engine_torque=140.0, max_rpm=6600.0, gear_ratios=[3.2,1.85,1.3,1.0,0.8], final_drive=4.1, drive="fwd",
      top_speed_kmh=192.0, grip=1.04, steer_angle=33.0, suspension_stiffness=37.0, suspension_damping=3.2, suspension_travel=0.17,
      brake_force=1.05, drift_tendency=0.5, engine_sound="medium"),
 dict(id="satria_tangguh", display_name="Satria Tangguh D-Cab", brand="Satria", category="pickup", price=158_000_000, required_level=3,
      description="Double-cab diesel pickup. Built for plantation roads, comfortable on the highway.",
      default_color="f2f2f0", length=5.30, width=1.85, height=1.81, wheelbase=3.08, track=1.54, wheel_radius=0.38, tire_width=0.255,
      ground_clearance=0.27, hood_length=1.18, windshield_length=0.78, roof_end=1.85, rear_glass_length=0.06, belt_height=1.24,
      nose_height=1.12, tail_height=1.10, trunk_length=1.55, rear_style="pickup", roundness=0.35, grille_style=3,
      mass=1900.0, engine_torque=400.0, max_rpm=4200.0, gear_ratios=[3.6,2.1,1.4,1.0,0.78,0.64], final_drive=3.6, drive="rwd",
      top_speed_kmh=172.0, grip=0.95, steer_angle=33.0, suspension_stiffness=46.0, suspension_damping=4.2, suspension_travel=0.26,
      brake_force=1.0, drift_tendency=0.8, engine_sound="diesel"),
 dict(id="rajawali_priyayi", display_name="Rajawali Priyayi", brand="Rajawali", category="mpv", price=195_000_000, required_level=3,
      description="Premium diesel MPV — the executive's choice for long-distance comfort.",
      default_color="7a1f3d", length=4.75, width=1.83, height=1.80, wheelbase=2.85, track=1.55, wheel_radius=0.34, tire_width=0.215,
      ground_clearance=0.18, hood_length=1.02, windshield_length=0.92, roof_end=0.22, rear_glass_length=0.22, belt_height=1.06,
      nose_height=0.90, tail_height=1.18, rear_style="hatch", roundness=0.5, grille_style=3,
      mass=1720.0, engine_torque=343.0, max_rpm=4400.0, gear_ratios=[3.6,2.1,1.4,1.0,0.71,0.6], final_drive=3.9, drive="rwd",
      top_speed_kmh=182.0, grip=1.02, steer_angle=33.0, suspension_stiffness=44.0, suspension_damping=3.9, suspension_travel=0.2,
      brake_force=1.05, drift_tendency=0.6, engine_sound="diesel"),
 dict(id="satria_perkasa", display_name="Satria Perkasa 4x4", brand="Satria", category="suv", price=255_000_000, required_level=4,
      description="Body-on-frame diesel SUV with full-time four-wheel drive. King of the mountain roads.",
      default_color="2f2f33", length=4.80, width=1.86, height=1.84, wheelbase=2.75, track=1.55, wheel_radius=0.38, tire_width=0.255,
      ground_clearance=0.26, hood_length=1.12, windshield_length=0.78, roof_end=0.38, rear_glass_length=0.10, belt_height=1.20,
      nose_height=1.08, tail_height=1.30, rear_style="suv", roundness=0.4, grille_style=3, has_roof_rails=True,
      mass=2000.0, engine_torque=450.0, max_rpm=4200.0, gear_ratios=[3.6,2.1,1.4,1.0,0.75,0.62], final_drive=3.7, drive="awd",
      top_speed_kmh=186.0, grip=1.05, steer_angle=33.0, suspension_stiffness=50.0, suspension_damping=4.4, suspension_travel=0.27,
      brake_force=1.1, drift_tendency=0.5, engine_sound="diesel"),
 dict(id="satria_gagah", display_name="Satria Gagah Sport", brand="Satria", category="suv", price=290_000_000, required_level=5,
      description="Muscular adventure SUV with sharp styling and the most powerful engine in the range.",
      default_color="5d6670", length=4.79, width=1.82, height=1.83, wheelbase=2.80, track=1.52, wheel_radius=0.37, tire_width=0.255,
      ground_clearance=0.25, hood_length=1.08, windshield_length=0.86, roof_end=0.45, rear_glass_length=0.14, belt_height=1.16,
      nose_height=1.00, tail_height=1.24, rear_style="suv", roundness=0.3, grille_style=2, has_roof_rails=True,
      mass=1950.0, engine_torque=470.0, max_rpm=4500.0, gear_ratios=[3.5,2.1,1.4,1.0,0.75,0.6], final_drive=3.6, drive="awd",
      top_speed_kmh=195.0, grip=1.08, steer_angle=33.0, suspension_stiffness=52.0, suspension_damping=4.5, suspension_travel=0.25,
      brake_force=1.15, drift_tendency=0.55, engine_sound="diesel"),
]

def fmt(v):
    if isinstance(v, bool): return "true" if v else "false"
    if isinstance(v, str):
        return '"%s"' % v.replace('"', '\\"')
    if isinstance(v, list): return "PackedFloat32Array(%s)" % ", ".join(str(x) for x in v)
    return str(v)

os.makedirs(ROOT, exist_ok=True)
for v in V:
    lines = ['[gd_resource type="Resource" script_class="VehicleData" load_steps=2 format=3]', '',
             '[ext_resource type="Script" path="res://scripts/vehicles/vehicle_data.gd" id="1"]', '', '[resource]',
             'script = ExtResource("1")']
    for k, val in v.items():
        if k == "default_color":
            r, g, b = (int(val[i:i+2], 16) / 255.0 for i in (0, 2, 4))
            lines.append("default_color = Color(%.4f, %.4f, %.4f, 1)" % (r, g, b)); continue
        lines.append("%s = %s" % (k, fmt(val)))
    open(os.path.join(ROOT, v["id"] + ".tres"), "w").write("\n".join(lines) + "\n")
print("wrote", len(V))
