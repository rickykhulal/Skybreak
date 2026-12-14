"""Regenerate Skybreak's map and tileable detail texture. Needs NumPy and Pillow."""
from pathlib import Path
import numpy as np
from PIL import Image

OUT = Path(__file__).resolve().parent
rng = np.random.default_rng(8708)

def smooth(v):
    t = np.clip(v, 0, 1)
    return t*t*(3-2*t)

def noise(x, z, n):
    # Periodic smooth value noise evaluated at arbitrary, optionally warped points.
    values = rng.normal(0, .73, (n, n))
    i = np.floor(x*n).astype(int)
    j = np.floor(z*n).astype(int)
    u, v = smooth(x*n-i), smooth(z*n-j)
    a = values[j % n, i % n]*(1-u) + values[j % n, (i+1) % n]*u
    b = values[(j+1) % n, i % n]*(1-u) + values[(j+1) % n, (i+1) % n]*u
    return a*(1-v)+b*v


def bake_map():
    gx = np.arange(-384, 385) * 24
    x, z = np.meshgrid(gx, gx)
    # Define rough land masses and break the coastlines with domain warping.
    def n(scale):
        return noise(x/(scale*64), z/(scale*64), 64)
    u = x+355*n(1330)+179*n(560)+77*n(240)+35*n(118)+16*n(47)
    v = z+260*n(1450)+172*n(580)+70*n(260)+42*n(90)+22*n(49)
    def peak(cx, cz, rx, rz, h, tilt=0):
        return h*(1-np.hypot((u-cx+tilt*(v-cz))/rx, (v-cz)/rz))

    h = np.maximum.reduce([
        peak(-3100,-1200,2100,3420,960,-.34), peak(-2150,-3200,1720,1900,1185),
        peak(-4420,-4180,2300,3300,1310), peak(-6100,-3500,1400,1710,927),
        peak(-6040,1020,1380,2150,840,-.27), peak(-3050,980,1800,1300,835),
        peak(-2300,2330,1260,1670,830), peak(-1700,4500,2800,1500,995),
        peak(1400,5450,1870,1800,1190,.34), peak(4510,5910,2415,1450,950),
        peak(-1200,-6540,2700,1330,1190,.54), peak(1440,-7060,2080,1300,1420),
        peak(5270,-5600,2170,1950,1010,-.13), peak(3620,-3550,1540,2230,770,.21),
        peak(2300,-3030,1190,1430,413,-.19), peak(5230,-1520,1750,2340,1030),
        peak(3480,650,1620,1660,865,.54), peak(6560,2400,1370,2270,840,.48),
        peak(1790,2640,1020,1280,415), peak(-5620,5440,1360,1440,880,.37),
        peak(50,0,810,1330,165,-.07), peak(1210,-920,800,1200,304,.18),
        peak(650,-2080,480,630,271), peak(-1200,-450,1220,1860,244),
        peak(-3990,3130,930,690,305), peak(840,1300,450,400,193),
        peak(1280,-1670,530,700,315), peak(2080,650,580,1040,311),
        peak(3010,3090,490,1280,345,.16), peak(-60,-3900,760,630,349),
    ])
    # Add eroded ridges with sharper detail on the upper slopes.
    ridge = 0
    for size, amp in [(1150,196),(600,120),(290,65),(140,37),(65,16),(28,6)]:
        ridge += (.39-np.abs(noise(u/(64*size),v/(64*size),64)))*amp
    h = h+ridge*smooth((h+110)/520)+n(120)*10+n(35)*4
    # A drowned river in the western mountains with sandbanks and oxbows.
    river = -1350-305*np.sin(z/490)-144*np.cos(z/214)-27*np.cos(z/68)
    banks = np.abs(x-river)-83-32*np.sin(z/201)
    h = np.minimum(h, (banks*.17+np.maximum(banks-150,0)*.46+n(77)*3)
                   +np.maximum(np.abs(z+980)-2180,0)*.6)
    # Keep the approach lane open and grade open pads with blends at the edges.
    h = np.minimum(h, 44+np.maximum(np.abs(x)-300,0)*.62+np.maximum(np.abs(z+470)-4300,0)*.67+n(250)*19)
    def pad(cx, cz, width, length, level, feather):
        nonlocal h
        d = np.hypot(np.maximum(np.abs(x-cx)-width,0), np.maximum(np.abs(z-cz)-length,0))
        h = level+(h-level)*smooth(d/feather)
    pad(20, 0, 300, 916, 18, 268)
    pad(1150, -900, 396, 442, 13, 235)
    pad(2200, -3500, 383, 382, 35, 347)
    h = np.minimum(h, (8900-np.maximum(np.abs(x),np.abs(z)))*.52)
    h = np.clip(h,-120.,1950.)
    pixels = np.rint((h+128)*16).astype(np.uint16)
    wet = np.clip(130+84*n(870)+42*n(220)+27*n(125)+19*n(51),1,254)
    Image.fromarray(np.stack([pixels//256,pixels%256,wet],axis=-1).astype(np.uint8)).save(OUT/'relief.png')


def bake_detail():
    a = np.arange(1024)/1024
    x, z = np.meshgrid(a,a)
    channels = []
    for start, gain in [(5,.63), (14,.79), (32,.85)]:
        tex = sum(noise(x,z,start*2**i)*gain**i for i in range(6))
        tex = (tex-tex.mean())/tex.std()
        channels.append(np.clip(127+tex*42,0,255).astype(np.uint8))
    Image.fromarray(np.stack(channels,axis=-1)).save(OUT/'detail.png')


if __name__ == '__main__':
    bake_map()
    bake_detail()
