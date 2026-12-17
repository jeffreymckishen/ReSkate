"""Controller driver for the isolated, offline stock/play test copy.

Use the dedicated bmx-gamepad-runtime Python with -I -B and --pid <Skate PID>.
Wait for ready, then write a named action to stock/stock-pad.in.
Escape, loss of focus or quit ends the session.
"""
import argparse
import ctypes as c
import importlib.util
import json
import sys
import time
from ctypes import wintypes as w
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[4]
GAME = Path(__file__).resolve().parents[1] / "play/Skate.exe"
COMMAND = Path(__file__).resolve().parents[1] / "stock-pad.in"
spec = importlib.util.spec_from_file_location("ridepad_api", ROOT / "contrib/bmx-lab/Bmx-VirtualGamepad.py")
api = importlib.util.module_from_spec(spec)
sys.modules[spec.name] = api
spec.loader.exec_module(api)
S, N = api.State, api.NEUTRAL

# Fixed, short segments in milliseconds. All actions return to neutral.
ACTIONS = {
    "quarter-left-285": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(285,S(left_x=-1)),(1715,N),(3800,S(api.B)),(420,N)],
    "quarter-left-300": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(300,S(left_x=-1)),(1700,N),(3800,S(api.B)),(420,N)],
    "quarter-left-315": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(315,S(left_x=-1)),(1685,N),(3800,S(api.B)),(420,N)],
    "quarter-left-324": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(324,S(left_x=-1)),(1676,N),(3800,S(api.B)),(420,N)],
    "hill-left-324": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(324,S(left_x=-1)),(1676,N),(3800,S(api.B)),(660,N),(3600,S(api.B)),(420,N)],
    "exit-left-324": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(324,S(left_x=-1)),(1676,N),(3800,S(api.B)),(660,N),(3600,S(api.B)),(2680,N),(2900,S(api.B)),(420,N)],
    "quarter-left-330": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(330,S(left_x=-1)),(1670,N),(3800,S(api.B)),(420,N)],
    "quarter-left-340": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(340,S(left_x=-1)),(1660,N),(3800,S(api.B)),(420,N)],
    "quarter-left-555": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(555,S(left_x=-1)),(1445,N),(3800,S(api.B)),(420,N)],
    "quarter-left-565": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(565,S(left_x=-1)),(1435,N),(3800,S(api.B)),(420,N)],
    "quarter-left-570": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(570,S(left_x=-1)),(1430,N),(3800,S(api.B)),(420,N)],
    "quarter-left-575": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(575,S(left_x=-1)),(1425,N),(3800,S(api.B)),(420,N)],
    "quarter-left-580": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(580,S(left_x=-1)),(1420,N),(3800,S(api.B)),(420,N)],
    "quarter-left-585": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(585,S(left_x=-1)),(1415,N),(3800,S(api.B)),(420,N)],
    "quarter-left-590": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(590,S(left_x=-1)),(1410,N),(3800,S(api.B)),(420,N)],
    "quarter-left-595": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(595,S(left_x=-1)),(1405,N),(3800,S(api.B)),(420,N)],
    "quarter-left-600": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(600,S(left_x=-1)),(1400,N),(3800,S(api.B)),(420,N)],
    "quarter-left-610": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(610,S(left_x=-1)),(1390,N),(3800,S(api.B)),(420,N)],
    "quarter-right-555": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(555,S(left_x=1)),(1445,N),(3800,S(api.B)),(420,N)],
    "quarter-right-565": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(565,S(left_x=1)),(1435,N),(3800,S(api.B)),(420,N)],
    "quarter-right-570": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(570,S(left_x=1)),(1430,N),(3800,S(api.B)),(420,N)],
    "quarter-right-575": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(575,S(left_x=1)),(1425,N),(3800,S(api.B)),(420,N)],
    "quarter-right-580": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(580,S(left_x=1)),(1420,N),(3800,S(api.B)),(420,N)],
    "quarter-right-585": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(585,S(left_x=1)),(1415,N),(3800,S(api.B)),(420,N)],
    "quarter-right-590": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(590,S(left_x=1)),(1410,N),(3800,S(api.B)),(420,N)],
    "quarter-right-595": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(595,S(left_x=1)),(1405,N),(3800,S(api.B)),(420,N)],
    "quarter-right-600": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(600,S(left_x=1)),(1400,N),(3800,S(api.B)),(420,N)],
    "quarter-right-610": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(610,S(left_x=1)),(1390,N),(3800,S(api.B)),(420,N)],
    "quarter-flat": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(2000,N),(3800,S(api.B)),(420,N)],
    "quarter-left-steer-45-0": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(1900,N),(100,S(left_x=-0.45)),(1350,S(api.B,left_x=-0.45)),(2450,S(api.B)),(420,N)],
    "quarter-left-steer-45-70": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(1970,N),(100,S(left_x=-0.45)),(1350,S(api.B,left_x=-0.45)),(2450,S(api.B)),(420,N)],
    "quarter-left-steer-45-120": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(2020,N),(100,S(left_x=-0.45)),(1350,S(api.B,left_x=-0.45)),(2450,S(api.B)),(420,N)],
    "quarter-left-steer-80-0": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(1900,N),(100,S(left_x=-0.8)),(1350,S(api.B,left_x=-0.8)),(2450,S(api.B)),(420,N)],
    "quarter-left-steer-80-70": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(1970,N),(100,S(left_x=-0.8)),(1350,S(api.B,left_x=-0.8)),(2450,S(api.B)),(420,N)],
    "quarter-left-steer-80-120": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(2020,N),(100,S(left_x=-0.8)),(1350,S(api.B,left_x=-0.8)),(2450,S(api.B)),(420,N)],
    "quarter-left-steer-100-0": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(1900,N),(100,S(left_x=-1.0)),(1350,S(api.B,left_x=-1.0)),(2450,S(api.B)),(420,N)],
    "quarter-left-steer-100-70": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(1970,N),(100,S(left_x=-1.0)),(1350,S(api.B,left_x=-1.0)),(2450,S(api.B)),(420,N)],
    "quarter-left-steer-100-120": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(2020,N),(100,S(left_x=-1.0)),(1350,S(api.B,left_x=-1.0)),(2450,S(api.B)),(420,N)],
    "quarter-right-steer-45-0": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(1900,N),(100,S(left_x=0.45)),(1350,S(api.B,left_x=0.45)),(2450,S(api.B)),(420,N)],
    "quarter-right-steer-45-70": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(1970,N),(100,S(left_x=0.45)),(1350,S(api.B,left_x=0.45)),(2450,S(api.B)),(420,N)],
    "quarter-right-steer-45-120": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(2020,N),(100,S(left_x=0.45)),(1350,S(api.B,left_x=0.45)),(2450,S(api.B)),(420,N)],
    "quarter-right-steer-80-0": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(1900,N),(100,S(left_x=0.8)),(1350,S(api.B,left_x=0.8)),(2450,S(api.B)),(420,N)],
    "quarter-right-steer-80-70": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(1970,N),(100,S(left_x=0.8)),(1350,S(api.B,left_x=0.8)),(2450,S(api.B)),(420,N)],
    "quarter-right-steer-80-120": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(2020,N),(100,S(left_x=0.8)),(1350,S(api.B,left_x=0.8)),(2450,S(api.B)),(420,N)],
    "quarter-right-steer-100-0": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(1900,N),(100,S(left_x=1.0)),(1350,S(api.B,left_x=1.0)),(2450,S(api.B)),(420,N)],
    "quarter-right-steer-100-70": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(1970,N),(100,S(left_x=1.0)),(1350,S(api.B,left_x=1.0)),(2450,S(api.B)),(420,N)],
    "quarter-right-steer-100-120": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(2020,N),(100,S(left_x=1.0)),(1350,S(api.B,left_x=1.0)),(2450,S(api.B)),(420,N)],
    "quarter-left-350": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(350,S(left_x=-1)),(1650,N),(3800,S(api.B)),(420,N)],
    "quarter-left-365": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(365,S(left_x=-1)),(1635,N),(3800,S(api.B)),(420,N)],
    "quarter-left-380": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(380,S(left_x=-1)),(1620,N),(3800,S(api.B)),(420,N)],
    "quarter-left-395": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(395,S(left_x=-1)),(1605,N),(3800,S(api.B)),(420,N)],
    "quarter-right-285": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(285,S(left_x=1)),(1715,N),(3800,S(api.B)),(420,N)],
    "quarter-right-300": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(300,S(left_x=1)),(1700,N),(3800,S(api.B)),(420,N)],
    "quarter-right-315": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(315,S(left_x=1)),(1685,N),(3800,S(api.B)),(420,N)],
    "quarter-right-324": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(324,S(left_x=1)),(1676,N),(3800,S(api.B)),(420,N)],
    "hill-right-324": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(324,S(left_x=1)),(1676,N),(3800,S(api.B)),(660,N),(3600,S(api.B)),(420,N)],
    "exit-right-324": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(324,S(left_x=1)),(1676,N),(3800,S(api.B)),(660,N),(3600,S(api.B)),(2680,N),(2900,S(api.B)),(420,N)],
    "trim-right-324": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(324,S(left_x=1)),(994,N),(682,S(left_x=.12)),(168,S(api.B,left_x=.12)),(3632,S(api.B)),(660,N),(3600,S(api.B)),(2680,N),(2900,S(api.B)),(420,N)],
    "carve-right-324": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(324,S(left_x=1)),(994,N),(682,S(left_x=0.4)),(168,S(api.B,left_x=0.4)),(3910,S(api.B)),(420,N)],
    "other-right-324": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(324,S(left_x=1)),(994,N),(682,S(left_x=-0.4)),(168,S(api.B,left_x=-0.4)),(3910,S(api.B)),(420,N)],
    "mild-right-324": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(324,S(left_x=1)),(994,N),(682,S(left_x=0.35)),(168,S(api.B,left_x=0.35)),(3910,S(api.B)),(420,N)],
    "mid-right-324": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(324,S(left_x=1)),(994,N),(682,S(left_x=0.45)),(168,S(api.B,left_x=0.45)),(3910,S(api.B)),(420,N)],
    "late-right-324": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(324,S(left_x=1)),(1750,N),(832,S(left_x=0.85)),(1650,N),(3850,S(api.B)),(420,N)],
    "carve-left-324": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(324,S(left_x=-1)),(994,N),(682,S(left_x=0.4)),(168,S(api.B,left_x=0.4)),(3910,S(api.B)),(420,N)],
    "other-left-324": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(324,S(left_x=-1)),(994,N),(682,S(left_x=-0.4)),(168,S(api.B,left_x=-0.4)),(3910,S(api.B)),(420,N)],
    "mild-left-324": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(324,S(left_x=-1)),(994,N),(682,S(left_x=0.35)),(168,S(api.B,left_x=0.35)),(3910,S(api.B)),(420,N)],
    "mid-left-324": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(324,S(left_x=-1)),(994,N),(682,S(left_x=0.45)),(168,S(api.B,left_x=0.45)),(3910,S(api.B)),(420,N)],
    "late-left-324": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(324,S(left_x=-1)),(1750,N),(832,S(left_x=0.85)),(1650,N),(3850,S(api.B)),(420,N)],
    "late-mirror-324": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(324,S(left_x=-1)),(1750,N),(832,S(left_x=-0.85)),(1650,N),(3850,S(api.B)),(420,N)],
    "late-square-324": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(324,S(left_x=-1)),(1750,N),(832,S(left_x=0.65)),(1650,N),(3850,S(api.B)),(420,N)],
    "late-lock-324": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(324,S(left_x=-1)),(1750,N),(832,S(left_x=1)),(1650,N),(3850,S(api.B)),(420,N)],
    "late-wide-336": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(336,S(left_x=-1)),(1738,N),(832,S(left_x=0.85)),(1650,N),(3850,S(api.B)),(420,N)],
    "late-tight-312": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(312,S(left_x=-1)),(1762,N),(832,S(left_x=0.85)),(1650,N),(3850,S(api.B)),(420,N)],
    "late-gentle-324": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(324,S(left_x=-1)),(1750,N),(832,S(left_x=0.45)),(1650,N),(3850,S(api.B)),(420,N)],
    "quarter-right-330": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(330,S(left_x=1)),(1670,N),(3800,S(api.B)),(420,N)],
    "quarter-right-340": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(340,S(left_x=1)),(1660,N),(3800,S(api.B)),(420,N)],
    "quarter-right-350": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(350,S(left_x=1)),(1650,N),(3800,S(api.B)),(420,N)],
    "quarter-right-365": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(365,S(left_x=1)),(1635,N),(3800,S(api.B)),(420,N)],
    "quarter-right-380": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(380,S(left_x=1)),(1620,N),(3800,S(api.B)),(420,N)],
    "quarter-right-395": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(130,N),(395,S(left_x=1)),(1605,N),(3800,S(api.B)),(420,N)],
    "half-right-555": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(555,S(left_x=1)),(1555,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "half-right-565": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(565,S(left_x=1)),(1545,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "half-right-575": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(575,S(left_x=1)),(1535,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "half-right-580": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(580,S(left_x=1)),(1530,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "half-right-585": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(585,S(left_x=1)),(1525,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "half-right-590": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(590,S(left_x=1)),(1520,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "half-right-600": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(600,S(left_x=1)),(1510,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "half-left-555": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(555,S(left_x=-1)),(1555,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "half-left-565": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(565,S(left_x=-1)),(1545,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "half-left-575": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(575,S(left_x=-1)),(1535,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "half-left-580": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(580,S(left_x=-1)),(1530,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "half-left-585": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(585,S(left_x=-1)),(1525,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "half-left-590": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(590,S(left_x=-1)),(1520,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "half-left-600": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(600,S(left_x=-1)),(1510,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-right-980": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(980,S(left_x=1)),(1130,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-right-1000": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1000,S(left_x=1)),(1110,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-right-1020": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1020,S(left_x=1)),(1090,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-right-1030": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1030,S(left_x=1)),(1080,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-right-1040": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1040,S(left_x=1)),(1070,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-right-1050": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1050,S(left_x=1)),(1060,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-right-1060": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1060,S(left_x=1)),(1050,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-right-1070": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1070,S(left_x=1)),(1040,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-right-1080": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1080,S(left_x=1)),(1030,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-right-1090": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1090,S(left_x=1)),(1020,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-right-1100": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1100,S(left_x=1)),(1010,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-right-1110": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1110,S(left_x=1)),(1000,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-right-1120": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1120,S(left_x=1)),(990,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-right-1130": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1130,S(left_x=1)),(980,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-right-1140": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1140,S(left_x=1)),(970,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-right-1150": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1150,S(left_x=1)),(960,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-right-1160": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1160,S(left_x=1)),(950,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-right-1170": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1170,S(left_x=1)),(940,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-right-1180": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1180,S(left_x=1)),(930,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-right-1190": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1190,S(left_x=1)),(920,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-right-1200": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1200,S(left_x=1)),(910,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-left-980": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(980,S(left_x=-1)),(1130,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-left-1000": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1000,S(left_x=-1)),(1110,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-left-1020": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1020,S(left_x=-1)),(1090,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-left-1030": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1030,S(left_x=-1)),(1080,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-left-1040": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1040,S(left_x=-1)),(1070,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-left-1050": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1050,S(left_x=-1)),(1060,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-left-1060": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1060,S(left_x=-1)),(1050,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-left-1070": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1070,S(left_x=-1)),(1040,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-left-1080": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1080,S(left_x=-1)),(1030,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-left-1090": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1090,S(left_x=-1)),(1020,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-left-1100": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1100,S(left_x=-1)),(1010,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-left-1110": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1110,S(left_x=-1)),(1000,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-left-1120": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1120,S(left_x=-1)),(990,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-left-1130": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1130,S(left_x=-1)),(980,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-left-1140": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1140,S(left_x=-1)),(970,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-left-1150": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1150,S(left_x=-1)),(960,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-left-1160": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1160,S(left_x=-1)),(950,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-left-1170": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1170,S(left_x=-1)),(940,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-left-1180": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1180,S(left_x=-1)),(930,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-left-1190": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1190,S(left_x=-1)),(920,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "circle-left-1200": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(130,N),(1200,S(left_x=-1)),(910,N),(1550,S(api.B)),(1330,S(api.A)),(2300,S(api.B)),(420,N)],
    "brush-front-1075": [(1075,S(api.A)),(60,N),(128,S(api.R3,left_y=1)),(58,S(left_y=1)),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(2070,N),(2200,S(api.B)),(650,N)],
    "brush-plain-1075": [(1075,S(api.A)),(60,N),(128,S(api.R3,left_y=0)),(58,S(left_y=0)),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(2070,N),(2200,S(api.B)),(650,N)],
    "brush-late-1075": [(1075,S(api.A)),(60,N),(128,S(api.R3,left_y=1)),(58,S(left_y=1)),(950,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(1120,N),(2200,S(api.B)),(650,N)],
    "brush-back-1075": [(1075,S(api.A)),(60,N),(128,S(api.R3,left_y=-1)),(58,S(left_y=-1)),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(2070,N),(2200,S(api.B)),(650,N)],
    "brush-crank-1075": [(1075,S(api.A)),(60,N),(128,S(api.R3,left_y=-1)),(58,S(left_y=-1)),(115,S(left_trigger=1,right_trigger=1,right_y=-1)),(151,S(right_y=-.4)),(2070,N),(2200,S(api.B)),(650,N)],
    "brush-whip-1075": [(1075,S(api.A)),(60,N),(128,S(api.R3,left_y=-1)),(58,S(left_y=-1)),(115,S(left_trigger=1,right_trigger=1,right_x=1)),(151,S(right_y=-.4)),(2070,N),(2200,S(api.B)),(650,N)],
    "brush-front-1085": [(1085,S(api.A)),(60,N),(128,S(api.R3,left_y=1)),(58,S(left_y=1)),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(2070,N),(2200,S(api.B)),(650,N)],
    "brush-plain-1085": [(1085,S(api.A)),(60,N),(128,S(api.R3,left_y=0)),(58,S(left_y=0)),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(2070,N),(2200,S(api.B)),(650,N)],
    "brush-late-1085": [(1085,S(api.A)),(60,N),(128,S(api.R3,left_y=1)),(58,S(left_y=1)),(950,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(1120,N),(2200,S(api.B)),(650,N)],
    "brush-back-1085": [(1085,S(api.A)),(60,N),(128,S(api.R3,left_y=-1)),(58,S(left_y=-1)),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(2070,N),(2200,S(api.B)),(650,N)],
    "brush-crank-1085": [(1085,S(api.A)),(60,N),(128,S(api.R3,left_y=-1)),(58,S(left_y=-1)),(115,S(left_trigger=1,right_trigger=1,right_y=-1)),(151,S(right_y=-.4)),(2070,N),(2200,S(api.B)),(650,N)],
    "brush-whip-1085": [(1085,S(api.A)),(60,N),(128,S(api.R3,left_y=-1)),(58,S(left_y=-1)),(115,S(left_trigger=1,right_trigger=1,right_x=1)),(151,S(right_y=-.4)),(2070,N),(2200,S(api.B)),(650,N)],
    "brush-front-1090": [(1090,S(api.A)),(60,N),(128,S(api.R3,left_y=1)),(58,S(left_y=1)),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(2070,N),(2200,S(api.B)),(650,N)],
    "brush-plain-1090": [(1090,S(api.A)),(60,N),(128,S(api.R3,left_y=0)),(58,S(left_y=0)),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(2070,N),(2200,S(api.B)),(650,N)],
    "brush-late-1090": [(1090,S(api.A)),(60,N),(128,S(api.R3,left_y=1)),(58,S(left_y=1)),(950,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(1120,N),(2200,S(api.B)),(650,N)],
    "brush-back-1090": [(1090,S(api.A)),(60,N),(128,S(api.R3,left_y=-1)),(58,S(left_y=-1)),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(2070,N),(2200,S(api.B)),(650,N)],
    "brush-crank-1090": [(1090,S(api.A)),(60,N),(128,S(api.R3,left_y=-1)),(58,S(left_y=-1)),(115,S(left_trigger=1,right_trigger=1,right_y=-1)),(151,S(right_y=-.4)),(2070,N),(2200,S(api.B)),(650,N)],
    "brush-whip-1090": [(1090,S(api.A)),(60,N),(128,S(api.R3,left_y=-1)),(58,S(left_y=-1)),(115,S(left_trigger=1,right_trigger=1,right_x=1)),(151,S(right_y=-.4)),(2070,N),(2200,S(api.B)),(650,N)],
    "brush-front-1100": [(1100,S(api.A)),(60,N),(128,S(api.R3,left_y=1)),(58,S(left_y=1)),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(2070,N),(2200,S(api.B)),(650,N)],
    "brush-plain-1100": [(1100,S(api.A)),(60,N),(128,S(api.R3,left_y=0)),(58,S(left_y=0)),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(2070,N),(2200,S(api.B)),(650,N)],
    "brush-late-1100": [(1100,S(api.A)),(60,N),(128,S(api.R3,left_y=1)),(58,S(left_y=1)),(950,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(1120,N),(2200,S(api.B)),(650,N)],
    "brush-back-1100": [(1100,S(api.A)),(60,N),(128,S(api.R3,left_y=-1)),(58,S(left_y=-1)),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(2070,N),(2200,S(api.B)),(650,N)],
    "brush-crank-1100": [(1100,S(api.A)),(60,N),(128,S(api.R3,left_y=-1)),(58,S(left_y=-1)),(115,S(left_trigger=1,right_trigger=1,right_y=-1)),(151,S(right_y=-.4)),(2070,N),(2200,S(api.B)),(650,N)],
    "brush-whip-1100": [(1100,S(api.A)),(60,N),(128,S(api.R3,left_y=-1)),(58,S(left_y=-1)),(115,S(left_trigger=1,right_trigger=1,right_x=1)),(151,S(right_y=-.4)),(2070,N),(2200,S(api.B)),(650,N)],
    "brush-front-1110": [(1110,S(api.A)),(60,N),(128,S(api.R3,left_y=1)),(58,S(left_y=1)),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(2070,N),(2200,S(api.B)),(650,N)],
    "brush-plain-1110": [(1110,S(api.A)),(60,N),(128,S(api.R3,left_y=0)),(58,S(left_y=0)),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(2070,N),(2200,S(api.B)),(650,N)],
    "brush-late-1110": [(1110,S(api.A)),(60,N),(128,S(api.R3,left_y=1)),(58,S(left_y=1)),(950,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(1120,N),(2200,S(api.B)),(650,N)],
    "brush-back-1110": [(1110,S(api.A)),(60,N),(128,S(api.R3,left_y=-1)),(58,S(left_y=-1)),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(2070,N),(2200,S(api.B)),(650,N)],
    "brush-crank-1110": [(1110,S(api.A)),(60,N),(128,S(api.R3,left_y=-1)),(58,S(left_y=-1)),(115,S(left_trigger=1,right_trigger=1,right_y=-1)),(151,S(right_y=-.4)),(2070,N),(2200,S(api.B)),(650,N)],
    "brush-whip-1110": [(1110,S(api.A)),(60,N),(128,S(api.R3,left_y=-1)),(58,S(left_y=-1)),(115,S(left_trigger=1,right_trigger=1,right_x=1)),(151,S(right_y=-.4)),(2070,N),(2200,S(api.B)),(650,N)],
    "brush-front-1120": [(1120,S(api.A)),(60,N),(128,S(api.R3,left_y=1)),(58,S(left_y=1)),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(2070,N),(2200,S(api.B)),(650,N)],
    "brush-plain-1120": [(1120,S(api.A)),(60,N),(128,S(api.R3,left_y=0)),(58,S(left_y=0)),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(2070,N),(2200,S(api.B)),(650,N)],
    "brush-late-1120": [(1120,S(api.A)),(60,N),(128,S(api.R3,left_y=1)),(58,S(left_y=1)),(950,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(1120,N),(2200,S(api.B)),(650,N)],
    "brush-back-1120": [(1120,S(api.A)),(60,N),(128,S(api.R3,left_y=-1)),(58,S(left_y=-1)),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(2070,N),(2200,S(api.B)),(650,N)],
    "brush-crank-1120": [(1120,S(api.A)),(60,N),(128,S(api.R3,left_y=-1)),(58,S(left_y=-1)),(115,S(left_trigger=1,right_trigger=1,right_y=-1)),(151,S(right_y=-.4)),(2070,N),(2200,S(api.B)),(650,N)],
    "brush-whip-1120": [(1120,S(api.A)),(60,N),(128,S(api.R3,left_y=-1)),(58,S(left_y=-1)),(115,S(left_trigger=1,right_trigger=1,right_x=1)),(151,S(right_y=-.4)),(2070,N),(2200,S(api.B)),(650,N)],
    "brush-front-1130": [(1130,S(api.A)),(60,N),(128,S(api.R3,left_y=1)),(58,S(left_y=1)),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(2070,N),(2200,S(api.B)),(650,N)],
    "brush-plain-1130": [(1130,S(api.A)),(60,N),(128,S(api.R3,left_y=0)),(58,S(left_y=0)),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(2070,N),(2200,S(api.B)),(650,N)],
    "brush-late-1130": [(1130,S(api.A)),(60,N),(128,S(api.R3,left_y=1)),(58,S(left_y=1)),(950,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(1120,N),(2200,S(api.B)),(650,N)],
    "brush-back-1130": [(1130,S(api.A)),(60,N),(128,S(api.R3,left_y=-1)),(58,S(left_y=-1)),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(2070,N),(2200,S(api.B)),(650,N)],
    "brush-crank-1130": [(1130,S(api.A)),(60,N),(128,S(api.R3,left_y=-1)),(58,S(left_y=-1)),(115,S(left_trigger=1,right_trigger=1,right_y=-1)),(151,S(right_y=-.4)),(2070,N),(2200,S(api.B)),(650,N)],
    "brush-whip-1130": [(1130,S(api.A)),(60,N),(128,S(api.R3,left_y=-1)),(58,S(left_y=-1)),(115,S(left_trigger=1,right_trigger=1,right_x=1)),(151,S(right_y=-.4)),(2070,N),(2200,S(api.B)),(650,N)],
    "edge-1040": [(1040,S(api.A)),(60,N),(128,S(api.R3)),(2310,N),(1920,S(api.B)),(490,N)],
    "edge-1060": [(1060,S(api.A)),(60,N),(128,S(api.R3)),(2310,N),(1920,S(api.B)),(490,N)],
    "edge-1075": [(1075,S(api.A)),(60,N),(128,S(api.R3)),(2310,N),(1920,S(api.B)),(490,N)],
    "edge-1085": [(1085,S(api.A)),(60,N),(128,S(api.R3)),(2310,N),(1920,S(api.B)),(490,N)],
    "edge-1090": [(1090,S(api.A)),(60,N),(128,S(api.R3)),(2310,N),(1920,S(api.B)),(490,N)],
    "edge-1100": [(1100,S(api.A)),(60,N),(128,S(api.R3)),(2310,N),(1920,S(api.B)),(490,N)],
    "edge-1110": [(1110,S(api.A)),(60,N),(128,S(api.R3)),(2310,N),(1920,S(api.B)),(490,N)],
    "edge-1120": [(1120,S(api.A)),(60,N),(128,S(api.R3)),(2310,N),(1920,S(api.B)),(490,N)],
    "edge-1130": [(1130,S(api.A)),(60,N),(128,S(api.R3)),(2310,N),(1920,S(api.B)),(490,N)],
    "edge-1140": [(1140,S(api.A)),(60,N),(128,S(api.R3)),(2310,N),(1920,S(api.B)),(490,N)],
    "edge-1150": [(1150,S(api.A)),(60,N),(128,S(api.R3)),(2310,N),(1920,S(api.B)),(490,N)],
    "edge-1160": [(1160,S(api.A)),(60,N),(128,S(api.R3)),(2310,N),(1920,S(api.B)),(490,N)],
    "drop-front": [(1190,S(api.A)),(60,N),(128,S(api.R3,left_y=1)),(58,S(left_y=1)),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(1750,N),(812,N),(2380,S(api.B)),(560,N)],
    "drop-back": [(1190,S(api.A)),(60,N),(128,S(api.R3,left_y=-1)),(58,S(left_y=-1)),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(1750,N),(812,N),(2380,S(api.B)),(560,N)],
    "drop-late-front": [(1190,S(api.A)),(60,N),(128,S(api.R3,left_y=1)),(58,S(left_y=1)),(760,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(990,N),(812,N),(2380,S(api.B)),(560,N)],
    "drop-late-back": [(1190,S(api.A)),(60,N),(128,S(api.R3,left_y=-1)),(58,S(left_y=-1)),(760,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(990,N),(812,N),(2380,S(api.B)),(560,N)],
    "drop-mid-front": [(1190,S(api.A)),(60,N),(128,S(api.R3,left_y=1)),(58,S(left_y=1)),(384,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(1366,N),(812,N),(2380,S(api.B)),(560,N)],
    "drop-mid-back": [(1190,S(api.A)),(60,N),(128,S(api.R3,left_y=-1)),(58,S(left_y=-1)),(384,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(1366,N),(812,N),(2380,S(api.B)),(560,N)],
    "drop-mid-zero": [(1190,S(api.A)),(60,N),(128,S(api.R3,left_y=0)),(58,S(left_y=0)),(384,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(1366,N),(812,N),(2380,S(api.B)),(560,N)],
    "drop-last-front": [(1190,S(api.A)),(60,N),(128,S(api.R3,left_y=1)),(58,S(left_y=1)),(466,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(1284,N),(812,N),(2380,S(api.B)),(560,N)],
    "drop-apex": [(1190,S(api.A)),(60,N),(128,S(api.R3,left_y=0)),(58,S(left_y=0)),(285,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(1465,N),(812,N),(2380,S(api.B)),(560,N)],
    "wall-front": [(1340,S(api.A)),(60,N),(128,S(api.R3,left_y=1)),(58,S(left_y=1)),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(1220,S(right_y=-.5622)),(580,N),(2180,S(api.B)),(420,N)],
    "wall-back": [(1340,S(api.A)),(60,N),(128,S(api.R3,left_y=-1)),(58,S(left_y=-1)),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),(1220,S(right_y=-.5622)),(580,N),(2180,S(api.B)),(420,N)],
    "drop-mid-whip": [(1190,S(api.A)),(60,N),(128,S(api.R3,left_y=-1)),(58,S(left_y=-1)),(384,N),(120,S(left_trigger=1,right_trigger=1,right_x=1)),(2593,N),(2380,S(api.B)),(560,N)],
    "drop-mid-crank": [(1190,S(api.A)),(60,N),(128,S(api.R3,left_y=-1)),(58,S(left_y=-1)),(384,N),(120,S(left_trigger=1,right_trigger=1,right_y=-1)),(2593,N),(2380,S(api.B)),(560,N)],
    "drop-mid-one": [(1190,S(api.A)),(60,N),(128,S(api.R3,left_y=-1)),(58,S(left_y=-1)),(384,N),(120,S(api.LB,right_x=-1)),(2593,N),(2380,S(api.B)),(560,N)],
    # Shorter approach, same air and brake inputs. Catch the front wheel
    # on the bank, then brake before the far edge of the landing platform.
    "drop-room": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(1750,N),(812,S(right_y=.5622)),(2380,S(api.B)),(560,N)],
    "drop-rear": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(1750,N),(812,S(right_y=-.5622)),(2380,S(api.B)),(560,N)],
    "drop-air": [(1190,S(api.A)),(60,N),(128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),
                  (151,S(right_y=-.4)),(1750,N),(812,N),(2380,S(api.B)),(560,N)],
    "bank-nose": [(1320,S(api.A)),(130,N),(2500,S(right_y=.5622)),(360,N),(2300,S(api.B)),(500,N)],
    "bank-rear": [(1320,S(api.A)),(130,N),(2500,S(right_y=-.5622)),(360,N),(2300,S(api.B)),(500,N)],
    "bank-roll": [(1320,S(api.A)),(130,N),(2500,N),(360,N),(2300,S(api.B)),(500,N)],
    "bank-turn-nose": [(1320,S(api.A)),(130,N),(800,S(right_y=.5622)),(530,S(right_y=.5622,left_x=1)),(530,S(right_y=.5622,left_x=-1)),(640,S(right_y=.5622)),(360,N),(2300,S(api.B)),(500,N)],
    "to-wall": [(1580,S(api.A)),(2400,N),(600,S(api.B)),(460,N)],
    "brake": [(970,S(api.B)),(600,N)],
    "lift": [(1160,S(left_y=.21)),(900,N)],
    "yaw": [(690,S(left_x=.31)),(600,N)],
    "down-soft": [(740,S(left_y=-.17)),(550,N)],
    "fpv-y": [(145,S(api.Y)),(920,N)],
    "deck-hop": [(1280,S(api.A)),(70,N),(115,S(api.R3)),(2380,N),(1870,S(api.B)),(430,N)],
    "roll-flat": [(1100,S(api.A)),(160,N),(118,S(api.R3)),(932,N),(1450,S(api.B)),(500,N)],

    "models": [(200,S(api.LB|api.RB|api.B)),(800,N)],
    "next": [(200,S(api.B,left_trigger=1,right_trigger=1)),(490,N)],
    "ledge": [(220,S(api.RB|api.B,right_trigger=1)),(1550,N)],
    "bank": [(220,S(api.LB|api.B,left_trigger=1)),(1550,N)],
    "stall": [(220,S(api.RB|api.B,left_trigger=1)),(1550,N)],
    "clear": [(220,S(api.LB|api.B,right_trigger=1)),(1050,N)],
    "peg-short": [(930,S(api.A)),(104,N),(135,S(api.R3)),(1380,N),(1850,S(api.B)),(440,N)],
    "peg-mid": [(1015,S(api.A)),(106,N),(135,S(api.R3)),(1260,N),(1850,S(api.B)),(440,N)],
    "peg-stop": [(1090,S(api.A)),(90,N),(135,S(api.R3)),(830,N),(2370,S(api.B)),(600,N)],
    "bank-turn": [(730,S(api.A)),(530,S(left_x=-.54)),(140,N),(1450,S(api.B)),(580,N)],
    "bank-easy": [(250,S(left_trigger=1)),(140,S(api.R3,left_trigger=1)),(1050,N),(525,S(api.A)),(375,N),(1740,S(api.B)),(490,N)],
    "peg-long": [(1090,S(api.A)),(90,N),(135,S(api.R3)),(1340,N),(2000,S(api.B)),(440,N)],
    "bank-hop": [(250,S(left_trigger=1)),(140,S(api.R3,left_trigger=1)),(2000,N),(1700,S(api.B)),(420,N)],
    "peg-run": [(1500,S(api.A)),(145,N),(132,S(api.R3)),(1600,N),(1700,S(api.B)),(430,N)],
    "bank-run": [(260,S(left_trigger=1)),(135,S(api.R3,left_trigger=1)),(1040,N),(920,S(api.A)),(1000,N),(1800,S(api.B)),(530,N)],
    "late-chain": [(140,S(api.R3)),(75,N),(100,S(api.LB,right_x=-1)),(190,N),(135,S(api.RB,right_y=-1)),(1100,N)],
    "stagger-invert": [(100,S(api.R3)),(50,N),(20,S(api.LB,right_x=-1)),(210,S(api.LB|api.RB,right_x=-1)),(1200,N)],
    "stagger-suicide": [(100,S(api.R3)),(50,N),(20,S(api.RB,right_y=-1)),(210,S(api.LB|api.RB,right_y=-1)),(1200,N)],
    "pump-wobble": [(640,S(left_y=.85)),(40,S(api.R3,left_y=.84)),(100,S(api.R3,left_y=.85)),(330,S(left_y=.85)),(1150,N)],
    "back-wobble": [(640,S(left_y=-.85)),(40,S(api.R3,left_y=-.84)),(100,S(api.R3,left_y=-.85)),(330,S(left_y=-.85)),(1150,N)],
    "bar-manual": [(1550,S(api.A)),(125,N),(95,S(api.R3)),(65,N),(120,S(api.LB,right_y=-1)),(155,S(right_y=-.4)),(1600,S(right_y=-.5622)),(760,N),(2250,S(api.B)),(450,N)],
    "bar-nose": [(1550,S(api.A)),(125,N),(95,S(api.R3)),(65,N),(120,S(api.RB,right_y=-1)),(155,S(right_y=-.4)),(1600,S(right_y=.5622)),(760,N),(2250,S(api.B)),(450,N)],
    "manual-pop": [(1560,S(api.A)),(180,N),(310,S(right_y=-.5622)),(125,S(api.R3)),(1400,N),(2200,S(api.B)),(450,N)],
    "nose-pop": [(1560,S(api.A)),(180,N),(395,S(right_y=.5622)),(125,S(api.R3)),(1400,N),(2200,S(api.B)),(450,N)],
    "flip-manual": [(1580,S(api.A)),(180,N),(110,S(api.R3,left_y=-1)),(180,S(left_y=-1)),(85,N),(1670,S(right_y=-.5622)),(700,N),(2150,S(api.B)),(410,N)],
    "a": [(180, S(api.A))],
    "b": [(180, S(api.B))],
    "y": [(200, S(api.Y)), (1200, N)],
    "mount": [(180, S(api.LB)), (160, S(api.LB | api.A)), (120, S(api.LB)), (2200, N)],
    "return": [(140, S(api.LB | api.RB)), (180, S(api.LB | api.RB | api.R3)), (100, S(api.LB | api.RB)), (1700, N)],
    "pedal": [(1200, S(api.A))],
    "brake": [(2000, S(api.B))],
    "left": [(700, S(left_x=-.65))],
    "right": [(700, S(left_x=.65))],
    "walk": [(560, S(left_y=.8))],
    "hop": [(140, S(api.R3)), (1000, N)],
    "front": [(130,S(api.R3,left_y=1)),(200,S(left_y=1)),(1170,N)],
    "back": [(130,S(api.R3,left_y=-1)),(200,S(left_y=-1)),(1170,N)],
    "front-bar": [(120,S(api.R3,left_y=1)),(55,S(left_y=1)),(170,S(api.LB,left_y=1,right_y=-.7)),(1250,N)],
    "back-whip": [(120,S(api.R3,left_y=-1)),(60,S(left_y=-1)),(180,S(left_y=-1,left_trigger=1,right_trigger=1,right_x=.7)),(1250,N)],
    "back-roll": [(1300,S(api.A)),(230,N),(130,S(api.R3,left_y=-1)),(270,S(left_y=-1)),(900,N),(2200,S(api.B))],
    "late-front": [(130,S(api.R3)),(250,N),(310,S(left_y=1)),(1040,N)],
    "pump-hop": [(600,S(left_y=-1)),(120,S(api.R3,left_y=-1)),(200,S(left_y=-1)),(1200,N)],
    "soft-bar": [(120,S(api.R3)),(55,N),(135,S(api.RB,right_y=-.68)),(1350,N)],
    "hand-chain": [(55,S(api.R3)),(100,S(api.LB,right_x=-.8)),(185,S(right_x=-.4)),(120,S(api.RB,right_x=.72)),(1260,N)],
    "foot-chain": [(55,S(api.R3)),(100,S(api.LB,right_x=-.8)),(150,S(right_x=-.4)),(120,S(right_trigger=1,right_x=.72)),(1260,N)],
    "bar-chain": [(55,S(api.R3)),(100,S(api.LB,right_x=-1)),(180,N),(130,S(api.RB,right_y=-1)),(1250,N)],
    "light": [(150,S(api.R3,left_x=.36)),(530,S(left_x=.36)),(1050,N)],
    "rear-balance": [(1570,S(api.A)),(120,N),(1530,S(right_y=-.5622)),(820,N),(1950,S(api.B))],
    "nose-balance": [(1570,S(api.A)),(120,N),(1530,S(right_y=.5622)),(820,N),(1950,S(api.B))],
    "flick": [(400, S(right_y=-1)), (100, S(right_y=1)), (1000, N)],
    "barspin": [(120, S(api.R3)), (80, N), (180, S(api.LB, right_y=-1)), (1000, N)],
    "ride": [(1700, S(api.A)), (260, N), (140, S(api.R3)), (1100, N), (2000, S(api.B))],
    "steer": [(1700, S(api.A)), (200, N), (800, S(left_x=-.55)), (300, N),
              (800, S(left_x=.55)), (300, N), (2000, S(api.B))],
    "neutral": [(200, N)],
    "hop-left": [(250, S(left_trigger=1)), (140, S(api.R3, left_trigger=1)), (1260, N)],
    "hop-right": [(250, S(right_trigger=1)), (140, S(api.R3, right_trigger=1)), (1260, N)],
    "hop-light": [(250, S(right_trigger=.75)), (140, S(api.R3, right_trigger=.75)), (1260, N)],
    "hop-both": [(250, S(left_trigger=1,right_trigger=1)), (140, S(api.R3, left_trigger=1,right_trigger=1)), (1260, N)],
    "rolling-right": [(1500,S(api.A)), (240,S(right_trigger=1)), (150,S(api.R3,right_trigger=1)), (1000,N), (2100,S(api.B))],
    "manual": [(1600,S(api.A)), (1400,S(right_y=-.62)), (900,N), (1800,S(api.B))],
    "tailwhip": [(120,S(api.R3)),(60,N),(180,S(right_x=1,left_trigger=1,right_trigger=1)),(1100,N)],
    "invert": [(120,S(api.R3)),(60,N),(260,S(api.LB | api.RB,right_x=1)),(1100,N)],
    "invert-left": [(120,S(api.R3)),(60,N),(260,S(api.LB | api.RB,right_x=-1)),(1100,N)],
    "spin-bar": [(120,S(api.R3,left_x=1)),(60,S(left_x=1)),(180,S(api.LB,left_x=1,right_y=-1)),(310,S(left_x=1)),(1200,N)],
    "spin-whip": [(120,S(api.R3,left_x=-.7)),(60,S(left_x=-.7)),(180,S(left_x=-.7,right_x=1,left_trigger=1,right_trigger=1)),(310,S(left_x=-.7)),(1200,N)],
    "cut-bar": [(110,S(api.R3,left_x=-1)),(50,S(left_x=-1)),(100,S(api.RB,left_x=-1,right_y=-1)),(100,S(api.RB,right_y=-1)),(1550,N)],
    "early-bar": [(70,S(api.R3)),(180,S(api.LB,right_y=-1)),(1400,N)],
    "early-whip": [(70,S(api.R3)),(180,S(right_x=-1,left_trigger=1,right_trigger=1)),(1400,N)],
    "crank": [(110,S(api.R3)),(65,N),(160,S(right_y=-1,left_trigger=1,right_trigger=1)),(1400,N)],
    "no-hands": [(110,S(api.R3)),(65,N),(200,S(api.LB | api.RB,right_y=-1)),(1400,N)],
    "left-hand": [(110,S(api.R3)),(65,N),(200,S(api.LB,right_x=-1)),(1250,N)],
    "right-hand": [(110,S(api.R3)),(65,N),(200,S(api.RB,right_x=1)),(1250,N)],
    "left-foot": [(110,S(api.R3)),(65,N),(200,S(left_trigger=1,right_x=-1)),(1250,N)],
    "right-foot": [(110,S(api.R3)),(65,N),(200,S(right_trigger=1,right_x=1)),(1250,N)],
    "ride-bar": [(1450,S(api.A)),(200,N),(120,S(api.R3,left_x=1)),(60,S(left_x=1)),(180,S(api.LB,left_x=1,right_y=-1)),(310,S(left_x=1)),(1000,N),(2200,S(api.B))],
    "spin": [(160,S(api.R3,left_x=1)),(500,S(left_x=1)),(1100,N)],
    "spin-mirror": [(160,S(api.R3,left_x=-1)),(510,S(left_x=-1)),(1200,N)],
    "quarter": [(150,S(api.R3,left_x=.7)),(520,S(left_x=.7)),(1200,N)],
    "quarter-mirror": [(150,S(api.R3,left_x=-.7)),(520,S(left_x=-.7)),(1200,N)],
    "short": [(150,S(api.R3,left_x=1)),(60,S(left_x=1)),(1600,N)],
    "short-mirror": [(150,S(api.R3,left_x=-1)),(60,S(left_x=-1)),(1600,N)],
    "mid": [(150,S(api.R3,left_x=.85)),(520,S(left_x=.85)),(1200,N)],
    "mid-mirror": [(150,S(api.R3,left_x=-.85)),(520,S(left_x=-.85)),(1200,N)],
    "sweep": [(2400,S(api.A)),(330,N),(1250,S(left_x=1)),(1400,S(left_x=-1)),(1400,N),(2000,S(api.B))],
    "weave": [(1900,S(api.A)),(300,N),(1200,S(left_x=-.64)),(1400,S(left_x=.64)),(1300,N),(2000,S(api.B))],
    "roll-quarter": [(1350,S(api.A)),(210,N),(150,S(api.R3,left_x=.7)),(520,S(left_x=.7)),(1550,N),(2200,S(api.B))],
    "roll-short": [(1200,S(api.A)),(210,N),(180,S(api.R3,left_x=-1)),(1400,N),(2100,S(api.B))],
}


for side, lead, opposite in ((-1, api.LB, api.RB),(1,api.RB,api.LB)):
    for name,x,y,hold in (("edge",.235,.92,340),("tiny",.26,.45,530),("tweak",.30,0,530),
                          ("fine",.36,.45,530),("small",.36,0,530),("mild",.4,0,530)):
        ACTIONS[f"{name}-{side}"] = [(150,S(api.R3,left_x=x*side,left_y=y*side)),
            (hold,S(left_x=x*side,left_y=y*side)),(1270,N)]
    for at in (300,330,360):
        ACTIONS[f"release-both-{side}-{at}"] = [
            (45,S(api.R3)),(90,S(lead,right_x=side)),(at-135,N),
            (125,S(api.LB|api.RB,right_y=-1)),(1050,N)]
        ACTIONS[f"catch-one-{side}-{at}"] = [
            (45,S(api.R3)),(90,S(api.LB|api.RB,right_y=-1)),(at-135,N),
            (125,S(lead,right_x=side)),(1050,N)]
    ACTIONS[f"roll-hand-{side}"] = [(125,S(api.R3,left_y=side)),
        (50,S(left_y=side)),(200,S(lead,right_x=side,left_y=side)),(1300,N)]
    ACTIONS[f"yaw-flip-{side}"] = [(136,S(api.R3,left_x=.235*side,left_y=.92*side)),
        (460,S(left_x=.7*side)),(1370,N)]
    ACTIONS[f"brush-{side}"] = [(15,S(api.R3,left_y=side)),(85,S(api.R3,left_y=.78*side)),
        (15,S(api.R3,left_y=side)),(330,S(left_y=.78*side)),(1320,N)]
    ACTIONS[f"edge-bar-{side}"] = [(125,S(api.R3,left_x=.235*side,left_y=.92*side)),
        (55,S(left_x=.235*side,left_y=.92*side)),(165,S(lead,left_x=.235*side,left_y=.92*side,right_y=-.75)),(1380,N)]
    # Vertical push grazes the edge, straightens for a beat, then drifts.
    ACTIONS[f"noisy-flip-{side}"] = [(13,S(api.R3,left_x=.240*side,left_y=.92*side)),
        (67,S(api.R3,left_x=.235*side,left_y=.92*side)),(75,S(left_x=.240*side,left_y=.92*side)),
        (145,S(lead,left_x=.235*side,left_y=.92*side,right_y=-.9)),(1280,N)]
    ACTIONS[f"carve-test-{side}"] = [(194,S(left_x=.35*side,left_y=.92*side)),
        (112,S(api.R3,left_x=.235*side,left_y=.92*side)),(56,S(left_x=.235*side,left_y=.92*side)),
        (145,S(lead,left_x=.235*side,left_y=.92*side,right_y=-.9)),(1290,N)]
    ACTIONS[f"blend-{side}"] = [(120,S(api.R3,left_x=.60*side)),(47,S(left_x=.60*side)),
        (142,S(lead,left_y=.65*side,right_y=-.9)),(209,S(left_y=.65*side)),(1280,N)]
    # Push diagonally, add the bumper across the boundary, finish sideways.
    ACTIONS[f"curve-hand-{side}"] = [
        (71,S(api.R3)),(29,S(right_x=.9063*side,right_y=.4226)),
        (78,S(lead,right_x=.9397*side,right_y=.342)),(175,S(lead,right_x=side)),(1250,N)]
    ACTIONS[f"curve-bar-{side}"] = [
        (48,S(api.R3)),(14,S(lead,right_x=.9*side,right_y=-.37)),
        (400,S(lead,right_x=.9*side,right_y=-.44)),(110,S(lead,right_x=.90*side)),(1320,N)]
    for click in (13,28,44):
        ACTIONS[f"bar-roll-{side}-{click}"] = [
            (click,S(api.R3)),(13,S(lead,right_x=.90*side,right_y=-.37)),
            (375-click,S(lead,right_x=.90*side,right_y=-.44)),(109,S(lead,right_x=.90*side)),(1310,N)]
        ACTIONS[f"flick-roll-{side}-{click}"] = [
            (click,S(api.R3)),(393-click,S(lead,right_x=.9*side,right_y=-.44)),
            (109,S(lead,right_x=.90*side)),(1310,N)]
    for click in (24,36,46,61,77,92):
        ACTIONS[f"down-link-{side}-{click}"] = [
            (click,S(api.R3)),(394-click,S(lead,right_y=-1)),(138,S(lead,right_x=.96*side)),(1270,N)]
        ACTIONS[f"flat-link-{side}-{click}"] = [
            (click,S(api.R3)),(15,S(lead,right_x=.90*side,right_y=-.37)),
            (376-click,S(lead,right_x=.90*side,right_y=-.44)),(140,S(lead,right_x=.90*side)),(1290,N)]
    ACTIONS[f"curve-hop-{side}"] = [
        (100,S(api.R3,left_y=side)),(33,S(left_y=side)),
        (184,S(right_x=side,left_y=side,left_trigger=1,right_trigger=1)),(1300,N)]
    for power,throttle in (("slow",1510),("roll",2080)):
        ACTIONS[f"fakie-{power}-{side}"] = [
            (throttle,S(api.A)),(175,N),(120,S(api.R3,left_x=side)),(555,S(left_x=side)),(425,N),
            (520,S(left_x=.95*side)),(520,S(left_x=-.95*side)),(1180,N),(2280,S(api.B)),(400,N)]
        ACTIONS[f"fakie-whip-{power}-{side}"] = [
            (throttle,S(api.A)),(175,N),(120,S(api.R3,left_x=side)),(45,S(left_x=side)),
            (163,S(right_x=side,left_x=side,left_trigger=1,right_trigger=1)),(347,S(left_x=side)),
            (460,N),(520,S(left_x=-.85*side)),(520,S(left_x=.85*side)),(1180,N),(2280,S(api.B)),(400,N)]
    for pedal in (2000,3000,3600):
        for raw in (80,82,83,85):
            x=side*raw/100
            ACTIONS[f"arc-{side}-{pedal}-{raw}"] = [
                (pedal,S(api.A)),(197,N),(116,S(api.R3,left_x=x)),(555,S(left_x=x)),
                (1940,N),(2590,S(api.B)),(385,N)]
        ACTIONS[f"road-mid-{side}-{pedal}"] = [
            (pedal,S(api.A)),(197,N),(325,S(left_x=.95*side)),(323,S(api.B,left_x=-.95*side)),
            (3040,S(api.B)),(545,N)]
    for pedal in (3000,3600):
        ACTIONS[f"road-{side}-{pedal}"] = [
            (pedal,S(api.A)),(197,N),(330,S(left_x=.95*side)),(93,S(left_x=-.95*side)),
            (230,S(api.B,left_x=-.95*side)),(3010,S(api.B)),(545,N)]
        ACTIONS[f"road-early-{side}-{pedal}"] = [
            (pedal,S(api.A)),(197,N),(162,S(left_x=.95*side)),(159,S(api.B,left_x=.95*side)),
            (327,S(api.B,left_x=-.95*side)),(3100,S(api.B)),(550,N)]
    for gesture in ("foot","whip"):
        left = (1 if gesture=="whip" else 0)
        ACTIONS[f"manual-{gesture}-{side}"] = [
            (1560,S(api.A)),(172,N),(923,S(right_y=side*.5622)),(91,S(api.R3,left_y=side)),(42,S(left_y=side)),
            (187,S(right_x=1,left_trigger=left,right_trigger=1,left_y=side)),(185,S(left_y=side)),
            (1110,N),(2290,S(api.B)),(400,N)]
        ACTIONS[f"{gesture}-manual-{side}"] = [
            (1560,S(api.A)),(172,N),(91,S(api.R3,left_y=side)),(42,S(left_y=side)),
            (187,S(right_x=1,left_trigger=left,right_trigger=1,left_y=side)),(150,S(left_y=side)),
            (1420,S(right_y=side*.5622)),(740,N),(2290,S(api.B)),(400,N)]
    for speed,pedal in [("low",1850),("fast",3260),("full",4370)]:
        ACTIONS[f"slide-{speed}-{side}"] = [
            (pedal,S(api.A)),(220,N),(125,S(api.R3,left_x=.90*side)),(555,S(left_x=.90*side)),
            (2050,N),(2200,S(api.B)),(490,N)]
    ACTIONS[f"rear-fast-{side}"] = [
        (2580,S(api.A)), (150,N), (500,S(left_x=side,right_y=-.5622)),
        (500,S(left_x=-side,right_y=-.5622)), (970,S(right_y=-.5622)),
        (860,N), (2700,S(api.B)), (480,N)]
    for cue,pressure in (("ease",.50),("hold",.5622)):
        ACTIONS[f"nose-{cue}-{side}"] = [
            (1560,S(api.A)), (150,N), (500,S(left_x=side,right_y=.5622)),
            (500,S(left_x=-side,right_y=.5622)), (83,S(right_y=.5622)), (900,S(right_y=pressure)),
            (860,N), (2200,S(api.B)), (480,N)]
    ACTIONS[f"rear-tap-{side}"] = [
        (740,S(api.A)), (280,N), (33,S(api.A)), (980,S(left_x=side,right_y=-.54)),
        (640,S(left_x=-side,right_y=-.54)), (820,N), (1850,S(api.B)), (560,N)]
    ACTIONS[f"rear-hop-{side}"] = [
        (2340,S(api.A)), (155,N), (500,S(left_x=side,right_y=-.5622)),
        (500,S(left_x=-side,right_y=-.5622)), (510,S(right_y=-.5622)),
        (115,S(api.R3)), (1300,N), (2650,S(api.B)), (480,N)]
    # Test in the offline city with fixed, mirrored throttle, yaw and whip.
    for runup in (900, 1050, 1120, 1180, 1240, 1320, 1520, 1750):
        ACTIONS[f"whiproll-{side}-{runup}"]=[
            (runup,S(api.A)),(180,N),(120,S(api.R3,left_x=.70*side)),(60,S(left_x=.70*side)),
            (160,S(left_x=.70*side,right_x=side,left_trigger=1,right_trigger=1)),
            (335,S(left_x=.70*side)),(1300,N),(800,S(api.B)),(420,N)]
    for at in (234, 246, 255, 265, 278):
        ACTIONS[f"handbar-{side}-{at}"]=[
            (55,S(api.R3)),(100,S(lead,right_x=side)),(at-155,N),
            (130,S(opposite,right_y=-1)),(1290,N)]
    for tick in (2,3,4):
        for bar in (19,21,22,23,24,25):
            start = round(1000*tick/60)
            ACTIONS[f"combo-{side}-{tick}-{bar}"] = [
                (start,S(api.R3)),(100,S(lead,right_x=side)),
                (round(1000*bar/60)-start-100,N),(133,S(opposite,right_y=-1)),(950,N)]

    ACTIONS[f"rehop-{side}"] = [(1210,S(api.A)), (270,N), (112,S(api.R3,left_x=side)), (171,S(left_x=side)), (466,N), (117,S(api.R3)), (1620,N), (1800,S(api.B)), (550,N)]
    ACTIONS[f"rehop-roll-{side}"] = [(1590,S(api.A)), (270,N), (117,S(api.R3,left_x=side)), (166,S(left_x=side)), (462,N), (113,S(api.R3)), (1570,N), (2100,S(api.B)), (550,N)]
    ACTIONS[f"rehop-spin-{side}"] = [(1300,S(api.A)), (270,N), (117,S(api.R3,left_x=side)), (166,S(left_x=side)), (459,N), (85,S(api.R3)), (480,S(left_x=-side*.8)), (1240,N), (2100,S(api.B)), (550,N)]
    ACTIONS[f"double-still-{side}"] = [(110,S(api.R3,left_x=side)),(545,S(left_x=side)),(65,N),(170,S(api.R3)),(1550,N)]
    ACTIONS[f"double-link-{side}"] = [(110,S(api.R3,left_x=side)),(510,S(left_x=side)),(83,N),(155,S(api.R3)),(88,N),(157,S(opposite,right_y=-.90)),(1510,N)]
    ACTIONS[f"flip-link-{side}"] = [(120,S(api.R3,left_y=side)),(155,S(left_y=side)),(425,N),(170,S(api.R3)),(280,S(left_y=-side)),(1520,N)]
    ACTIONS[f"bar-link-{side}"] = [(120,S(api.R3)),(70,N),(141,S(lead,right_y=-.90)),(372,N),(170,S(api.R3)),(75,N),(147,S(opposite,right_y=-.90)),(1280,N)]
    ACTIONS[f"nose-turn-{side}"] = [(1510,S(api.A)),(185,N),(490,S(left_x=side,right_y=.5622)),(490,S(left_x=-side,right_y=.5622)),(590,S(right_y=.5622)),(800,N),(2260,S(api.B)),(500,N)]
    for wheel in [-1,1]:
        # Free balance. Show a drifting wheel, then correct with a short
        # 6.5% change before holding the ordinary half-stick position.
        for start, correction in ((.59,-.065),(.54,.065)):
            ACTIONS[f"cue-{wheel}-{round(100*start)}"] = [
                (1590,S(api.A)),(160,N),(1420,S(right_y=wheel*start)),
                (250,S(right_y=wheel*(start+correction))),(825,S(right_y=wheel*.5622)),
                (720,N),(2260,S(api.B)),(470,N)]
        for pressure in [55,56,58]:
            y = wheel*pressure*.01
            ACTIONS[f"manual-turn-{side}-{wheel}-{pressure}"] = [(1480,S(api.A)),(182,N),(490,S(left_x=side,right_y=y)),(490,S(left_x=-side,right_y=y)),(1250,S(right_y=y)),(770,N),(2160,S(api.B)),(470,N)]
    ACTIONS[f"nose-arc-{side}"] = [(1420,S(api.A)),(185,N),(490,S(left_x=side*.78,right_y=.5622)),(490,S(left_x=-side*.78,right_y=.5622)),(590,S(right_y=.5622)),(800,N),(2260,S(api.B)),(500,N)]
    ACTIONS[f"lift-link-{side}"] = [(1500,S(api.A)),(160,N),(1000,S(right_y=side*.5622)),(110,S(api.R3,right_y=side*.5622)),(1940,S(right_y=side*.5622)),(730,N),(2040,S(api.B)),(530,N)]
    ACTIONS[f"ease-link-{side}"] = [(1500,S(api.A)),(160,N),(1080,S(right_y=side*.5622)),(115,S(api.R3,right_y=side*.5622)),(55,S(right_y=side*.5622)),(730,S(right_y=side*.48)),(25,S(right_y=side*.502)),(25,S(right_y=side*.524)),(25,S(right_y=side*.546)),(1360,S(right_y=side*.5622)),(720,N),(2090,S(api.B)),(520,N)]
    ACTIONS[f"drop-hop-{side}"] = [(1420,S(api.A)),(150,N),(3160,S(right_y=side*.534)),(108,S(api.R3,right_y=side*.534)),(1890,S(right_y=side*.5622)),(650,N),(1920,S(api.B)),(430,N)]
    ACTIONS[f"reset-link-{side}"] = [(1500,S(api.A)),(160,N),(545,S(right_y=side*.5622)),(130,S(api.R3)),(230,N),(1850,S(right_y=side*.5622)),(700,N),(1950,S(api.B)),(530,N)]
    ACTIONS[f"cross-link-{side}"] = [(1500,S(api.A)),(160,N),(840,S(right_y=side*.5622)),(120,S(api.R3)),(280,N),(1510,S(right_y=-side*.5622)),(690,N),(2130,S(api.B)),(460,N)]
    ACTIONS[f"soft-turn-{side}"] = [(1510,S(api.A)),(185,N),(480,S(left_x=side,right_y=.5622)),(490,S(left_x=-side,right_y=.549)),(590,S(right_y=.5622)),(820,N),(2260,S(api.B)),(480,N)]
    ACTIONS[f"half-roll-{side}"] = [(1100,S(api.A)),(210,N),(110,S(api.R3,left_x=side)),(565,S(left_x=side)),(65,N),(170,S(api.R3)),(1300,N),(2300,S(api.B)),(550,N)]
    ACTIONS[f"speed-flip-{side}"] = [(1470,S(api.A)), (240,N),(132,S(api.R3,left_y=side)),(160,S(api.LB,left_y=side,right_y=-.88)),(1590,N),(2200,S(api.B)),(480,N)]

for ms in range(1050,2351,25):
    # A measured approach to the kerb, changing only when we press R3.
    ACTIONS[f"curb-{ms}"] = [(min(ms-60,1550),S(api.A)),(max(60,ms-1550),N),
        (128,S(api.R3)),(58,N),(115,S(api.LB,right_y=-1)),(151,S(right_y=-.4)),
        (1220,S(right_y=-.5622)),(580,N),(2180,S(api.B)),(420,N)]
for ms in (350,500,700,850,1000,1250,1450,1650,1800,1950,2100,2350):
    ACTIONS[f"line-{ms}"] = [(ms,S(api.A)),(200,N),(2300,S(api.B)),(420,N)]
for side in (-1,1):
    ACTIONS[f"reverse-{side}"] = [(1480,S(api.A)),(140,N),(145,S(api.R3,left_x=side)),(530,S(left_x=side)),
        (320,N),(108,S(api.R3,left_x=-side)),(560,S(left_x=-side)),(840,N),(2200,S(api.B)),(480,N)]
    ACTIONS[f"bank-link-{side}"] = [(1650,S(api.A)),(155,N),(110,S(api.R3,left_y=side)),
        (125,S(left_y=side)),(80,N),(1570,S(right_y=.5622*side)),(780,N),(2320,S(api.B)),(490,N)]

for side in (-1,1):
    for tail in (0,4,8,12,19,23,35,100):
        def foot_pose(first, second, x):
            lt,rt=(first,second) if side==-1 else (second,first)
            return S(left_trigger=lt,right_trigger=rt,right_x=side*x)
        for at in (310,328,344,364):
            ACTIONS[f"swap-{side}-{tail}-{at}"]=[
                (45,S(api.R3)),(43,foot_pose(1,0,.88)),(at-155,foot_pose(.65,0,0)),
                (34,foot_pose(.33,0,0)),(33,foot_pose(tail/100,0,0)),
                (20,foot_pose(tail/100,1,-.88)),(100,foot_pose(0,1,-.88)),(1070,N)]
        ACTIONS[f"fromcrank-{side}-{tail}"]=[
            (37,S(api.R3)),(85,S(left_trigger=1,right_trigger=1,right_y=-.88)),
            (138,foot_pose(.65,1,0)),(34,foot_pose(.33,1,0)),(33,foot_pose(tail/100,1,0)),
            (20,foot_pose(tail/100,1,-.88)),(100,foot_pose(0,1,-.88)),(1070,N)]
        for at in (342,368):
            bumper=api.RB if side==-1 else api.LB
            ACTIONS[f"tohand-{side}-{tail}-{at}"]=[
                (45,S(api.R3)),(43,foot_pose(1,0,.88)),(at-155,foot_pose(.65,0,0)),
                (34,foot_pose(.33,0,0)),(33,foot_pose(tail/100,0,0)),
                (105,S(bumper,left_trigger=tail/100 if side==-1 else 0,
                    right_trigger=tail/100 if side==1 else 0,right_x=-side*.88)),(1070,N)]
    for tail in (0,8,19,20,21,100):
        for wait in (18,35,50):
            for follow in ("hand","foot","none"):
                rest=tail/100
                button=(api.LB if side==-1 else api.RB) if follow=="hand" else 0
                left=1 if follow=="foot" and side==-1 else rest
                right=1 if follow=="foot" and side==1 else rest
                ACTIONS[f"damp-{side}-{tail}-{wait}-{follow}"]=[
                    (46,S(api.R3)),(85,S(left_trigger=1,right_trigger=1,right_y=-.88)),
                    (108,S(left_trigger=.65,right_trigger=.65)),(34,S(left_trigger=.33,right_trigger=.33)),
                    (58,S(left_trigger=rest,right_trigger=rest)),
                    (wait,S(left_trigger=rest,right_trigger=rest,right_x=side*.88)),
                    (105,S(button,left_trigger=left,right_trigger=right,right_x=side*.88)),(1080,N)]
    ACTIONS[f"held44-{side}"]=[(672,S(left_y=.841*side)), (134,S(api.R3,left_y=.841*side,left_x=.10)),
        (270,S(left_y=.841*side,left_x=.10)), (1160,N)]
    ACTIONS[f"fresh44-{side}"]=[(134,S(api.R3,left_y=.845*side,left_x=.10)), (270,S(left_y=.845*side,left_x=.10)),(1160,N)]
    for pitch in (0,45,70,90):
        ACTIONS[f"light44-{side}-{pitch}"]=[(139,S(api.R3,left_x=.4*side,left_y=pitch*.01*side)),
            (544,S(left_x=.4*side,left_y=pitch*.01*side)),(1240,N)]
    for at in (249,258,266,282,298,314,330,346,362,370,378):
        bumper=api.LB if side==-1 else api.RB
        foot=S(right_x=side*.92,left_trigger=1 if side==-1 else 0,right_trigger=1 if side==1 else 0)
        ACTIONS[f"barfoot-{side}-{at}"]=[
            (40,S(api.R3)),(94,S(bumper,right_y=-1)),(at-134,N),
            (132,foot),(1080,N)]
        ACTIONS[f"crankhand-{side}-{at}"]=[
            (46,S(api.R3)),(85,S(left_trigger=1,right_trigger=1,right_y=-.88)),
            (at-197,S(left_trigger=.62,right_trigger=.62)),(66,S(left_trigger=.08,right_trigger=.08)),
            (25,S(left_trigger=.08,right_trigger=.08,right_x=side*.9)),
            (114,S(bumper,left_trigger=.08,right_trigger=.08,right_x=side*.9)),(1080,N)]
    for at in (248,265,282,299,316,333,350,368,386):
        ACTIONS[f"footcatch-{side}-{at}"]=[
            (46,S(api.R3)),(85,S(left_trigger=1,right_trigger=1,right_y=-.88)),
            (at-198,foot_pose(.65,1,0)),(34,foot_pose(.33,1,0)),(33,foot_pose(.08,1,0)),
            (23,foot_pose(.08,1,-.88)),(98,foot_pose(0,1,-.88)),(1120,N)]
        hand=api.RB if side==1 else api.LB
        ACTIONS[f"handcatch-{side}-{at}"]=[
            (46,S(api.R3)),(at-46,S(hand,right_y=-1)),(141,S(hand,right_x=.96*side)),(1220,N)]
    for click in (46,54,62,77,86):
        ACTIONS[f"fromcrank-{side}-{click}-8"]=[
            (click,S(api.R3)),(85,S(left_trigger=1,right_trigger=1,right_y=-.88)),
            (181-click,foot_pose(.65,1,0)),(34,foot_pose(.33,1,0)),(33,foot_pose(.08,1,0)),
            (23,foot_pose(.08,1,-.88)),(98,foot_pose(0,1,-.88)),(1070,N)]
    for pitch in (-1,1):
        def flip_foot(old,x,vertical):
            lt,rt=(old,1) if side==-1 else (1,old)
            return S(left_y=vertical,left_trigger=lt,right_trigger=rt,right_x=-side*x)
        ACTIONS[f"flipfoot-{side}-{pitch}"]=[
            (45,S(api.R3,left_y=pitch)),(82,S(left_y=pitch,left_trigger=1,right_trigger=1,right_y=-.88)),
            (135,flip_foot(.65,0,pitch)),(33,flip_foot(.33,0,pitch)),(33,flip_foot(.08,0,pitch)),
            (23,flip_foot(.08,.88,pitch)),(94,flip_foot(0,.88,0)),(1320,N)]
        ACTIONS[f"wheelcombo-{side}-{pitch}"]=[
            (1560,S(api.A)),(172,N),(923,S(right_y=pitch*.5622)),(45,S(api.R3,left_y=pitch)),
            (82,S(left_y=pitch,left_trigger=1,right_trigger=1,right_y=-.88)),
            (135,flip_foot(.65,0,pitch)),(33,flip_foot(.33,0,pitch)),(33,flip_foot(.08,0,pitch)),
            (23,flip_foot(.08,.88,pitch)),(94,flip_foot(0,.88,0)),(1130,N),(2290,S(api.B)),(405,N)]
    for throttle in (2400,3400,4400,4800):
        for raw in (38,70,82):
            yaw=side*raw/100
            def rolling_foot(old,x):
                lt,rt=(old,1) if side==-1 else (1,old)
                return S(left_x=yaw,left_trigger=lt,right_trigger=rt,right_x=-side*x)
            ACTIONS[f"rolling-combo-{side}-{throttle}-{raw}"]=[
                (throttle,S(api.A)),(187,N),(45,S(api.R3,left_x=yaw)),
                (80,S(left_x=yaw,left_trigger=1,right_trigger=1,right_y=-.88)),
                (136,rolling_foot(.65,0)),(32,rolling_foot(.33,0)),(33,rolling_foot(.08,0)),
                (23,rolling_foot(.08,.88)),(93,rolling_foot(0,.88)),(212,S(left_x=yaw)),
                (1380,N),(2950,S(api.B)),(530,N)]
    for ms in (154,180,205,220,237,255,272,289):
        ACTIONS[f"crank-{side}-{ms}"]=[
            (85,S(api.R3)),(ms-85,N),(164,S(left_trigger=1,right_trigger=1,right_y=-.95,right_x=.08*side)),(1140,N)]

# Curved flicks with a modifier held from the start. No new controller plumbing.
for side in (-1,1):
    for a,buttons,lt,rt in (("hand",api.RB,0,0),("whip",0,1,1),("invert",api.LB|api.RB,0,0),("foot",0,1,0)):
        def reach(x,y):
            return S(buttons,right_x=side*x,right_y=y,left_trigger=lt,right_trigger=rt)
        ACTIONS[f"arc65-{a}-{side}"]=[(110,S(api.R3)), (68,reach(.906308,.422618)),
            (152,reach(.939693,.342020)),(1350,N)]
        ACTIONS[f"straight70-{a}-{side}"]=[(110,S(api.R3)),(220,reach(.939693,.342020)),(1350,N)]
        ACTIONS[f"under65-{a}-{side}"]=[(110,S(api.R3)),(220,reach(.906308,.422618)),(1350,N)]
    for press in (715,745,775):
        for drive in (0,680,880,1060):
            for raw in (52,70):
                x=side*raw*.01
                a=S(left_x=x)
                b=S(left_x=-x)
                shoulder=api.RB if side>0 else api.LB
                ACTIONS[f"pivot-{side}-{drive}-{press}-{raw}"]=([(drive,S(api.A)),(140,N)] if drive else [])+[
                    (112,S(api.R3,left_x=x)),(110,S(left_x=x,left_trigger=1,right_trigger=1,right_x=side)),
                    (442,a),(press-664,N),(73,S(api.R3)),(71,b),(115,S(shoulder,left_x=-x,right_y=-1)),
                    (460,b),(850,N),(1450,S(api.B)),(540,N)]
class Log:
    def write(self, event, **data):
        print(json.dumps(dict(utc=datetime.now(timezone.utc).isoformat(), event=event, **data)), flush=True)


log = Log()


def validate_backend():
    base = api.DEPENDENCY_ROOT
    if Path(sys.executable) != api.DEPENDENCY_PYTHON or not sys.flags.isolated or not sys.dont_write_bytecode:
        raise api.Refused("Use build/bmx-gamepad-runtime/Scripts/python.exe -I -B")
    if any(p.resolve() != p for p in (base, api.DEPENDENCY_PYTHON, COMMAND.parent)):
        raise api.Refused("Redirected test path")
    if Path(importlib.util.find_spec("vgamepad").origin) != base / "__init__.py":
        raise api.Refused("Unexpected vgamepad import")
    files = {p.relative_to(base).as_posix(): p for p in base.rglob("*") if p.is_file()}
    if files.keys() != api.DEPENDENCY_FILES.keys():
        raise api.Refused("Expected the six reviewed backend files")
    for name, path in files.items():
        if path.resolve() != path or (api.sha256(path), path.stat().st_size) != api.DEPENDENCY_FILES[name]:
            raise api.Refused(f"Unrecognized backend file: {name}")


class Guard(api.WindowsGuard):
    # Use the lab's normal checks on the new clone, binding the live PID once at startup.
    def __init__(self, pid):
        self.runtime = GAME.with_name("ReSkate.dll")
        if GAME.resolve(strict=True) != GAME or self.runtime.resolve(strict=True) != self.runtime:
            raise api.Refused("Expected a private, non-redirected game and runtime")
        if api.sha256(GAME) != api.GAME_SHA256:
            raise api.Refused("Unsupported game build")
        self.kernel, self.user = c.WinDLL("kernel32", use_last_error=True), c.WinDLL("user32", use_last_error=True)
        k, u = self.kernel, self.user
        ptr = c.POINTER
        k.OpenProcess.argtypes = [w.DWORD, w.BOOL, w.DWORD]
        k.OpenProcess.restype = w.HANDLE
        k.CloseHandle.argtypes = [w.HANDLE]
        k.GetProcessTimes.argtypes = [w.HANDLE] + [ptr(w.FILETIME)] * 4
        k.GetExitCodeProcess.argtypes = [w.HANDLE, ptr(w.DWORD)]
        k.QueryFullProcessImageNameW.argtypes = [w.HANDLE, w.DWORD, w.LPWSTR, ptr(w.DWORD)]
        k.K32EnumProcessModulesEx.argtypes = [w.HANDLE, ptr(w.HMODULE), w.DWORD, ptr(w.DWORD), w.DWORD]
        k.K32GetModuleFileNameExW.argtypes = [w.HANDLE, w.HMODULE, w.LPWSTR, w.DWORD]
        k.K32GetModuleInformation.argtypes = [w.HANDLE, w.HMODULE, ptr(self.ModuleInfo), w.DWORD]
        u.GetForegroundWindow.restype = w.HWND
        u.GetWindowThreadProcessId.argtypes = [w.HWND, ptr(w.DWORD)]
        u.GetAsyncKeyState.restype = c.c_short
        self.handle = k.OpenProcess(0x0410, False, pid)
        if not self.handle:
            raise c.WinError(c.get_last_error())
        try:
            times = [w.FILETIME() for _ in range(4)]
            if not k.GetProcessTimes(self.handle, *map(c.byref, times)):
                raise c.WinError(c.get_last_error())
            birth = (times[0].dwHighDateTime << 32) | times[0].dwLowDateTime
            self.owner = api.Owner(pid, birth, str(GAME), api.sha256(self.runtime))
            self.file_tokens = self._file_tokens()
            self.last_modules = 0
            self.check()
            log.write("guard", **vars(self.owner))
        except BaseException:
            self.close()
            raise


def commands(guard, pad):
    first = time.perf_counter()
    last_write = time.time_ns()
    log.write("ready", actions=sorted(ACTIONS) + ["quit"])
    pending = []
    until = first
    last = first
    action = None
    check_at = None
    state = N
    while time.perf_counter() - first < 900:
        guard.check()
        now = time.perf_counter()
        if action and now - last > .12:
            # A late report always cancels any outstanding input. Don't disconnect
            # a neutral pad while the game is waiting for the next trial.
            if state != N or any(v != N for _,v in pending):
                pad.send(N)
                log.write("aborted", action=action, reason="late report")
                action, state, pending = None, N, []
                log.write("ready", cancelled=True)
            else:
                log.write("idle_pause", ms=1000*(now-last))
        last = now
        if check_at is not None and now >= check_at:
            received = pad.readback()
            log.write("xinput", **received)
            if received.get("slot") != 0 or not received["available"]:
                raise api.Refused("XInput slot zero lost")
            check_at = None
        try:
            st = COMMAND.lstat()
            if st.st_mtime_ns > last_write and st.st_size:
                if COMMAND.resolve() != COMMAND or st.st_size > 60:
                    raise api.Refused("Invalid command file")
                cmd = COMMAND.read_text(encoding="utf-8-sig").strip().lower()
                if cmd:
                    last_write = st.st_mtime_ns
                    if cmd == "quit":
                        return
                    if cmd not in ACTIONS or time.time_ns() - last_write > 3_000_000_000:
                        log.write("ignored", reason="unknown or stale action")
                    elif action and cmd != "neutral":
                        log.write("ignored", reason="busy", action=action)
                    else:
                        pending = ACTIONS[cmd] + [(240, N)]
                        until, action = now, cmd
                        log.write("start", action=action)
        except (FileNotFoundError, PermissionError):
            pass
        if now >= until:
            if pending:
                ms, state = pending.pop(0)
                guard.check()
                pad.send(state)
                # Start the hold once the report is on the bus. Checking the
                # guard and reading the command can take most of a short tap.
                sent = time.perf_counter()
                until = sent + ms / 1000
                check_at = sent + .05
                log.write("sent", ms=ms, report=pad.raw_report_hex())
            elif action:
                log.write("ready", completed=action)
                action = None
        time.sleep(min(.01, max(.001, until - time.perf_counter())) if action else .01)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pid", type=int, help="foreground offline clone's Skate PID, otherwise preflight only")
    pid = parser.parse_args().pid
    validate_backend()
    if pid is None:
        log.write("offline_check", actions={k: sum(ms for ms, _ in v) + 240 for k, v in ACTIONS.items()})
        return
    guard = Guard(pid)
    pad = None
    ole = c.OleDLL("ole32")
    ole.CoInitializeEx(None, 0)
    try:
        # vgamepad opens the bus as it imports. Only import it after the foreground check.
        guard.check()
        import vgamepad
        guard.check()
        pad = api.VGamepadBackend(vgamepad)
        api.bootstrap(pad, guard, log, api.Clock())
        if pad.readback().get("slot") != 0:
            raise api.Refused("BMX is bound to XInput slot zero")
        commands(guard, pad)
    finally:
        try:
            if pad:
                try:
                    pad.send(N)
                finally:
                    pad.close()
        finally:
            guard.close()
            ole.CoUninitialize()
            log.write("ended")


if __name__ == "__main__":
    main()
