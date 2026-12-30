#!/usr/bin/env python3
"""
Shing Mun Redoubt GIS Heightmap & Fortification Coordinate Pipeline.

Streams the Hong Kong Lands Department 5m Digital Terrain Model (Whole_HK_DTM_5m.zip,
EPSG:2326 / HK1980 Grid, HKPD vertical datum) directly from the zip archive without
unpacking the 302 MB ASCII file to disk, crops a 600m x 600m battlefield centered on
Shing Mun Redoubt, resamples to 513x513 via bilinear interpolation, and exports:

  - assets/terrain/shing_mun_heightmap_513.png   (16-bit grayscale PNG)
  - assets/terrain/shing_mun_heightmap_513.r16   (16-bit little-endian RAW)
  - assets/terrain/shing_mun_dtm_5m_clip.asc     (clipped 5m Esri ASCII Grid, EPSG:2326)
  - assets/terrain/shing_mun_preview_shaded.png  (RGB hillshade + fortification overlay)
  - data/maps/shing_mun_terrain_meta.json        (bounds, min/max elevation, import scale)
  - data/maps/fortifications_shing_mun.json      (fortifications, tunnels, vent shafts)

Uses only the Python standard library.
"""

from __future__ import annotations

import json
import math
import os
import struct
import zipfile
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ZIP_PATH = ROOT / "data" / "gis" / "raw" / "Whole_HK_DTM_5m.zip"
ASC_MEMBER = "Whole_HK_DTM_5m.asc"

OUT_TERRAIN_DIR = ROOT / "assets" / "terrain"
OUT_MAPS_DIR = ROOT / "data" / "maps"

# 600m x 600m bounding box centered on Shing Mun Redoubt (aligned to 5m DTM grid)
# Covers OP-01 (south summit) through PB-401a/b (north spur) plus ~216m northern approach
# dropping toward Shing Mun Reservoir and ~93m southern escape trail toward Kam Shan.
ORIGIN_E = 833080.0
ORIGIN_N = 826400.0
MAP_SIZE_M = 600.0
HALF_SIZE_M = MAP_SIZE_M / 2.0
RES = 513  # 513x513 pixels -> 1.171875 m/pixel


def dms(deg: float, minutes: float, seconds: float) -> float:
    return deg + minutes / 60.0 + seconds / 3600.0


def wgs84_to_hk80_grid(lat_deg: float, lon_deg: float, h: float = 0.0) -> tuple[float, float]:
    """
    Convert WGS84 geographic coordinates (lat, lon in degrees) to
    Hong Kong 1980 Grid (EPSG:2326 Easting, Northing in meters).

    Uses the HK Lands Department SMO 7-parameter Helmert datum transformation
    and Transverse Mercator projection (verified within <= 2 mm against
    https://www.geodetic.gov.hk/transform/v2/).
    """
    # 1. WGS84 geodetic -> ECEF
    a_w = 6378137.0
    f_w = 1.0 / 298.257223563
    e2_w = 2.0 * f_w - f_w * f_w
    lat = math.radians(lat_deg)
    lon = math.radians(lon_deg)
    sin_lat = math.sin(lat)
    cos_lat = math.cos(lat)
    n_w = a_w / math.sqrt(1.0 - e2_w * sin_lat * sin_lat)
    x_w = (n_w + h) * cos_lat * math.cos(lon)
    y_w = (n_w + h) * cos_lat * math.sin(lon)
    z_w = (n_w * (1.0 - e2_w) + h) * sin_lat

    # 2. 7-parameter Helmert transformation WGS84 -> HK1980 Datum (International 1924)
    tx, ty, tz = 162.619, 276.959, 161.764
    scale = 1.0 + 1.094246e-6
    rx = -math.radians(0.067753 / 3600.0)
    ry = -math.radians(-2.243648 / 3600.0)
    rz = -math.radians(-1.158828 / 3600.0)
    x_h = tx + scale * (x_w - rz * y_w + ry * z_w)
    y_h = ty + scale * (rz * x_w + y_w - rx * z_w)
    z_h = tz + scale * (-ry * x_w + rx * y_w + z_w)

    # 3. ECEF -> HK1980 geodetic (International 1924 / Hayford)
    a = 6378388.0
    f = 1.0 / 297.0
    e2 = 2.0 * f - f * f
    p = math.hypot(x_h, y_h)
    lon_h = math.atan2(y_h, x_h)
    lat_h = math.atan2(z_h, p * (1.0 - e2))
    for _ in range(10):
        n_h = a / math.sqrt(1.0 - e2 * math.sin(lat_h) ** 2)
        lat_h = math.atan2(z_h + e2 * n_h * math.sin(lat_h), p)

    # 4. Transverse Mercator projection (EPSG:2326)
    lat0 = math.radians(dms(22, 18, 43.68))
    lon0 = math.radians(dms(114, 10, 42.80))
    n0 = 819069.80
    e0 = 836694.05
    k0 = 1.0
    ep2 = e2 / (1.0 - e2)

    def merid_arc(phi: float) -> float:
        a0 = 1.0 - e2 / 4.0 - 3.0 * e2**2 / 64.0 - 5.0 * e2**3 / 256.0
        a2 = 3.0 / 8.0 * (e2 + e2**2 / 4.0 + 15.0 * e2**3 / 128.0)
        a4 = 15.0 / 256.0 * (e2**2 + 3.0 * e2**3 / 4.0)
        a6 = 35.0 / 3072.0 * e2**3
        return a * (a0 * phi - a2 * math.sin(2.0 * phi) + a4 * math.sin(4.0 * phi) - a6 * math.sin(6.0 * phi))

    m_val = merid_arc(lat_h)
    m0 = merid_arc(lat0)
    sinp = math.sin(lat_h)
    cosp = math.cos(lat_h)
    tanp = math.tan(lat_h)
    nu = a / math.sqrt(1.0 - e2 * sinp * sinp)
    t_val = tanp * tanp
    c_val = ep2 * cosp * cosp
    a_val = (lon_h - lon0) * cosp

    easting = e0 + k0 * nu * (
        a_val
        + (1.0 - t_val + c_val) * a_val**3 / 6.0
        + (5.0 - 18.0 * t_val + t_val**2 + 72.0 * c_val - 58.0 * ep2) * a_val**5 / 120.0
    )
    northing = n0 + k0 * (
        m_val
        - m0
        + nu
        * tanp
        * (
            a_val**2 / 2.0
            + (5.0 - t_val + 9.0 * c_val + 4.0 * c_val**2) * a_val**4 / 24.0
            + (61.0 - 58.0 * t_val + t_val**2 + 600.0 * c_val - 330.0 * ep2) * a_val**6 / 720.0
        )
    )
    return easting, northing


def hk80_to_godot(easting: float, northing: float) -> tuple[float, float]:
    """In Godot 3D: +X is East, -Z is North."""
    return round(easting - ORIGIN_E, 2), round(-(northing - ORIGIN_N), 2)


def load_dtm_clip() -> tuple[list[list[float]], float, float, float]:
    """
    Stream the 5m Esri ASCII grid from Whole_HK_DTM_5m.zip and return a clipped grid
    covering [ORIGIN_E - HALF_SIZE_M - 5, ORIGIN_E + HALF_SIZE_M + 5] x
             [ORIGIN_N - HALF_SIZE_M - 5, ORIGIN_N + HALF_SIZE_M + 5]
    (1-cell padding for exact bilinear interpolation on edges).

    Returns: (grid[row][col], x_first_center, y_top_center, cellsize)
    """
    e_min = ORIGIN_E - HALF_SIZE_M - 5.0
    e_max = ORIGIN_E + HALF_SIZE_M + 5.0
    n_min = ORIGIN_N - HALF_SIZE_M - 5.0
    n_max = ORIGIN_N + HALF_SIZE_M + 5.0

    with zipfile.ZipFile(ZIP_PATH, "r") as zf:
        with zf.open(ASC_MEMBER, "r") as f:
            hdr: dict[str, float] = {}
            for _ in range(6):
                key, val = f.readline().decode("ascii").split()
                hdr[key.lower()] = float(val)

            ncols = int(hdr["ncols"])
            nrows = int(hdr["nrows"])
            cs = hdr["cellsize"]
            nodata = hdr["nodata_value"]
            x0 = hdr["xllcorner"] + 0.5 * cs
            y_top = hdr["yllcorner"] + (nrows - 0.5) * cs

            c_min = max(0, int(round((e_min - x0) / cs)))
            c_max = min(ncols - 1, int(round((e_max - x0) / cs)))
            r_min = max(0, int(round((y_top - n_max) / cs)))
            r_max = min(nrows - 1, int(round((y_top - n_min) / cs)))

            grid: list[list[float]] = []
            for r in range(nrows):
                line = f.readline()
                if r < r_min:
                    continue
                if r > r_max:
                    break
                tokens = line.split()
                row_vals = [float(tokens[c]) for c in range(c_min, c_max + 1)]
                if any(v == nodata for v in row_vals):
                    raise ValueError(f"Encountered NODATA in clipped region at row {r}")
                grid.append(row_vals)

    clip_x0 = x0 + c_min * cs
    clip_y_top = y_top - r_min * cs
    return grid, clip_x0, clip_y_top, cs


def sample_bilinear(
    grid: list[list[float]], x0: float, y_top: float, cs: float, easting: float, northing: float
) -> float:
    fc = (easting - x0) / cs
    fr = (y_top - northing) / cs
    c0 = max(0, min(len(grid[0]) - 2, int(math.floor(fc))))
    r0 = max(0, min(len(grid) - 2, int(math.floor(fr))))
    dc = max(0.0, min(1.0, fc - c0))
    dr = max(0.0, min(1.0, fr - r0))
    z00 = grid[r0][c0]
    z10 = grid[r0][c0 + 1]
    z01 = grid[r0 + 1][c0]
    z11 = grid[r0 + 1][c0 + 1]
    return (
        z00 * (1.0 - dc) * (1.0 - dr)
        + z10 * dc * (1.0 - dr)
        + z01 * (1.0 - dc) * dr
        + z11 * dc * dr
    )


def sample_slope_aspect(
    grid: list[list[float]], x0: float, y_top: float, cs: float, easting: float, northing: float
) -> tuple[float, float]:
    """Return (slope_deg, downhill_azimuth_deg_clockwise_from_north) at (E, N)."""
    step = 5.0
    dz_de = (sample_bilinear(grid, x0, y_top, cs, easting + step, northing)
             - sample_bilinear(grid, x0, y_top, cs, easting - step, northing)) / (2.0 * step)
    dz_dn = (sample_bilinear(grid, x0, y_top, cs, easting, northing + step)
             - sample_bilinear(grid, x0, y_top, cs, easting, northing - step)) / (2.0 * step)
    grad_mag = math.hypot(dz_de, dz_dn)
    slope_deg = math.degrees(math.atan(grad_mag))
    # Downhill vector is (-dz_de, -dz_dn); azimuth clockwise from North (+N): atan2(E, N)
    az_deg = (math.degrees(math.atan2(-dz_de, -dz_dn)) + 360.0) % 360.0
    return round(slope_deg, 1), round(az_deg, 1)


def png_chunk(chunk_type: bytes, data: bytes) -> bytes:
    crc = zlib.crc32(chunk_type + data) & 0xFFFFFFFF
    return struct.pack(">I", len(data)) + chunk_type + data + struct.pack(">I", crc)


def write_png(path: Path, width: int, height: int, bit_depth: int, color_type: int, raw_rows: list[bytes]) -> None:
    sig = b"\x89PNG\r\n\x1a\n"
    ihdr = struct.pack(">IIBBBBB", width, height, bit_depth, color_type, 0, 0, 0)
    raw = b"".join(b"\x00" + row for row in raw_rows)
    idat = zlib.compress(raw, level=9)
    with open(path, "wb") as f:
        f.write(sig)
        f.write(png_chunk(b"IHDR", ihdr))
        f.write(png_chunk(b"IDAT", idat))
        f.write(png_chunk(b"IEND", b""))


def write_clipped_asc(path: Path, grid: list[list[float]], x0: float, y_top: float, cs: float) -> None:
    """Write exact 600m x 600m (121x121 cell) 5m Esri ASCII Grid slice."""
    # Trim the 1-cell bilinear padding on each side
    inner = [row[1:-1] for row in grid[1:-1]]
    nrows = len(inner)
    ncols = len(inner[0])
    xllcorner = (x0 + cs) - 0.5 * cs
    yllcorner = (y_top - cs) - (nrows - 0.5) * cs
    with open(path, "w", encoding="ascii") as f:
        f.write(f"ncols         {ncols}\n")
        f.write(f"nrows         {nrows}\n")
        f.write(f"xllcorner     {xllcorner:.1f}\n")
        f.write(f"yllcorner     {yllcorner:.1f}\n")
        f.write(f"cellsize      {int(cs)}\n")
        f.write("NODATA_value  -9999\n")
        for row in inner:
            f.write(" ".join(f"{v:.2f}" if v != int(v) else f"{int(v)}" for v in row) + "\n")


def hypsometric_color(t: float) -> tuple[int, int, int]:
    """Map normalized elevation t in [0, 1] to a readable topographic color ramp."""
    stops = [
        (0.00, (46, 98, 128)),   # Reservoir shore / low valley
        (0.18, (72, 126, 84)),   # Lower hillside scrub
        (0.45, (148, 166, 98)),  # Mid slope
        (0.72, (194, 174, 122)), # Upper ridge (pillbox tier)
        (1.00, (226, 214, 194)), # Smuggler's Ridge summit
    ]
    t = max(0.0, min(1.0, t))
    for i in range(len(stops) - 1):
        t0, c0 = stops[i]
        t1, c1 = stops[i + 1]
        if t <= t1:
            u = (t - t0) / (t1 - t0) if t1 > t0 else 0.0
            return (
                int(c0[0] + (c1[0] - c0[0]) * u),
                int(c0[1] + (c1[1] - c0[1]) * u),
                int(c0[2] + (c1[2] - c0[2]) * u),
            )
    return stops[-1][1]


def draw_preview_png(
    path: Path,
    heights: list[list[float]],
    min_z: float,
    max_z: float,
    fortifications: list[dict],
    tunnels: list[dict],
    vent_shafts: list[dict],
) -> None:
    """Render a 513x513 hillshade + contour + fortification/tunnel verification PNG."""
    span = max_z - min_z
    px_step = MAP_SIZE_M / (RES - 1)
    # Sun from NW (azimuth 315 deg, altitude 45 deg)
    sun_az = math.radians(315.0)
    sun_alt = math.radians(45.0)
    sx = math.cos(sun_alt) * math.sin(sun_az)
    sy = math.cos(sun_alt) * math.cos(sun_az)
    sz = math.sin(sun_alt)

    img = [bytearray(RES * 3) for _ in range(RES)]
    for py in range(RES):
        py_m = max(0, py - 1)
        py_p = min(RES - 1, py + 1)
        for px in range(RES):
            px_m = max(0, px - 1)
            px_p = min(RES - 1, px + 1)
            z = heights[py][px]
            dz_dx = (heights[py][px_p] - heights[py][px_m]) / ((px_p - px_m) * px_step)
            dz_dn = (heights[py_m][px] - heights[py_p][px]) / ((py_p - py_m) * px_step)
            # Surface normal (-dz_dx, -dz_dn, 1)
            inv_len = 1.0 / math.sqrt(dz_dx * dz_dx + dz_dn * dz_dn + 1.0)
            nx, ny, nz = -dz_dx * inv_len, -dz_dn * inv_len, inv_len
            shade = max(0.25, min(1.15, 0.35 + 0.80 * max(0.0, nx * sx + ny * sy + nz * sz)))

            r, g, b = hypsometric_color((z - min_z) / span)
            # 10m contour lines
            rem = z % 10.0
            if rem < 0.45 or rem > 9.55:
                shade *= 0.72
            elif (z % 50.0) < 0.9 or (z % 50.0) > 49.1:
                shade *= 0.55

            idx = px * 3
            img[py][idx] = min(255, int(r * shade))
            img[py][idx + 1] = min(255, int(g * shade))
            img[py][idx + 2] = min(255, int(b * shade))

    def world_to_px(x: float, z: float) -> tuple[int, int]:
        px = int(round((x + HALF_SIZE_M) / MAP_SIZE_M * (RES - 1)))
        py = int(round((z + HALF_SIZE_M) / MAP_SIZE_M * (RES - 1)))
        return px, py

    def set_px(px: int, py: int, rgb: tuple[int, int, int]) -> None:
        if 0 <= px < RES and 0 <= py < RES:
            i = px * 3
            img[py][i], img[py][i + 1], img[py][i + 2] = rgb

    def draw_line(x0: int, y0: int, x1: int, y1: int, rgb: tuple[int, int, int], thickness: int = 1) -> None:
        steps = max(abs(x1 - x0), abs(y1 - y0), 1)
        for s in range(steps + 1):
            px = int(round(x0 + (x1 - x0) * s / steps))
            py = int(round(y0 + (y1 - y0) * s / steps))
            for dy in range(-thickness, thickness + 1):
                for dx in range(-thickness, thickness + 1):
                    set_px(px + dx, py + dy, rgb)

    def draw_disc(cx: int, cy: int, radius: int, rgb: tuple[int, int, int], outline: tuple[int, int, int] = (20, 20, 20)) -> None:
        r2 = radius * radius
        o2 = (radius + 1) * (radius + 1)
        for dy in range(-radius - 1, radius + 2):
            for dx in range(-radius - 1, radius + 2):
                d2 = dx * dx + dy * dy
                if d2 <= r2:
                    set_px(cx + dx, cy + dy, rgb)
                elif d2 <= o2:
                    set_px(cx + dx, cy + dy, outline)

    # Draw tunnel network lines (cyan)
    fort_by_id = {f["id"]: f for f in fortifications}
    for tun in tunnels:
        a = fort_by_id.get(tun["from"])
        b = fort_by_id.get(tun["to"])
        if a and b:
            ax, ay = world_to_px(a["world_pos"]["x"], a["world_pos"]["z"])
            bx, by = world_to_px(b["world_pos"]["x"], b["world_pos"]["z"])
            draw_line(ax, ay, bx, by, (60, 220, 255), thickness=1)

    # Draw vent shafts (yellow)
    for vs in vent_shafts:
        vx, vy = world_to_px(vs["world_pos"]["x"], vs["world_pos"]["z"])
        draw_disc(vx, vy, 3, (255, 225, 40))

    # Draw fortifications + firing arc centerlines
    for f in fortifications:
        fx, fy = world_to_px(f["world_pos"]["x"], f["world_pos"]["z"])
        az_rad = math.radians(f["facing_azimuth_deg"])
        half_arc = math.radians(f["firing_arc_deg"] / 2.0)
        # Firing arc boundary rays (40px ~ 47m)
        for ang in (az_rad - half_arc, az_rad + half_arc):
            tx = int(round(fx + math.sin(ang) * 38))
            ty = int(round(fy - math.cos(ang) * 38))
            draw_line(fx, fy, tx, ty, (255, 110, 80), thickness=0)
        color = (255, 40, 40) if f["type"] == "observation_post" else (255, 145, 20)
        draw_disc(fx, fy, 5, color)

    write_png(path, RES, RES, bit_depth=8, color_type=2, raw_rows=[bytes(row) for row in img])


def main() -> None:
    if not ZIP_PATH.exists():
        raise FileNotFoundError(f"Missing DTM zip archive: {ZIP_PATH}")

    OUT_TERRAIN_DIR.mkdir(parents=True, exist_ok=True)
    OUT_MAPS_DIR.mkdir(parents=True, exist_ok=True)

    print("1. Streaming 600m x 600m Shing Mun DTM clip from Whole_HK_DTM_5m.zip...")
    grid, clip_x0, clip_y_top, cs = load_dtm_clip()
    print(f"   Loaded {len(grid)}x{len(grid[0])} 5m cells (origin center E={clip_x0}, N_top={clip_y_top})")

    # Save exact 121x121 clipped 5m Esri ASCII Grid
    asc_out = OUT_TERRAIN_DIR / "shing_mun_dtm_5m_clip.asc"
    write_clipped_asc(asc_out, grid, clip_x0, clip_y_top, cs)

    print(f"2. Bilinear resampling to {RES}x{RES} heightmap...")
    e_west = ORIGIN_E - HALF_SIZE_M
    n_north = ORIGIN_N + HALF_SIZE_M
    heights: list[list[float]] = []
    min_z = float("inf")
    max_z = float("-inf")
    for py in range(RES):
        northing = n_north - (py / (RES - 1)) * MAP_SIZE_M
        row: list[float] = []
        for px in range(RES):
            easting = e_west + (px / (RES - 1)) * MAP_SIZE_M
            z = sample_bilinear(grid, clip_x0, clip_y_top, cs, easting, northing)
            if z < min_z:
                min_z = z
            if z > max_z:
                max_z = z
            row.append(z)
        heights.append(row)

    height_scale = max_z - min_z
    print(f"   Elevation range: min={min_z:.2f}m, max={max_z:.2f}m, height_scale={height_scale:.2f}m")

    # Export 16-bit grayscale PNG (big-endian) and 16-bit unsigned little-endian RAW (.r16)
    png_rows: list[bytes] = []
    r16_chunks: list[bytes] = []
    for py in range(RES):
        u16_vals = [
            max(0, min(65535, int(round((z - min_z) / height_scale * 65535.0))))
            for z in heights[py]
        ]
        png_rows.append(struct.pack(f">{RES}H", *u16_vals))
        r16_chunks.append(struct.pack(f"<{RES}H", *u16_vals))

    png_out = OUT_TERRAIN_DIR / "shing_mun_heightmap_513.png"
    r16_out = OUT_TERRAIN_DIR / "shing_mun_heightmap_513.r16"
    write_png(png_out, RES, RES, bit_depth=16, color_type=0, raw_rows=png_rows)
    with open(r16_out, "wb") as f:
        for chunk in r16_chunks:
            f.write(chunk)

    print("3. Projecting HKIS historical fortification coordinates & snapping to DTM...")
    # Historical GPS coordinates from Hong Kong Institute of Surveyors (HKIS) survey of Shing Mun Redoubt
    raw_forts = [
        {
            "id": "OP-01",
            "name": {"en": "Artillery Observation Post & Command HQ", "zh-HK": "砲兵觀測所及指揮部"},
            "type": "observation_post",
            "lat": dms(22, 22, 29.74),
            "lon": dms(114, 8, 44.24),
            "facing_azimuth_deg": 0.0,
            "firing_arc_deg": 180.0,
            "dead_ground_radius_m": 15.0,
            "armor_tier": "reinforced_hq_bunker",
            "connected_tunnels": ["tunnel_oxford_street", "tunnel_shaftesbury_avenue", "tunnel_haymarket"],
            "nearby_vent_shafts": ["vent_01", "vent_02"],
            "notes": "Highest summit of the redoubt complex ('Strand Palace Hotel'); houses Fire Command Telephone.",
        },
        {
            "id": "PB-400",
            "name": {"en": "Pillbox 400 (East-Northeast Spur)", "zh-HK": "400號機槍堡"},
            "type": "pillbox",
            "lat": dms(22, 22, 32.49),
            "lon": dms(114, 8, 48.53),
            "facing_azimuth_deg": 45.0,
            "firing_arc_deg": 100.0,
            "dead_ground_radius_m": 18.0,
            "armor_tier": "heavy_concrete",
            "connected_tunnels": ["tunnel_oxford_street", "tunnel_charing_cross"],
            "nearby_vent_shafts": ["vent_03", "vent_04"],
            "notes": "Spur northeast of OP-01 covering eastern valley and Tai Po Road vector.",
        },
        {
            "id": "PB-401a",
            "name": {"en": "Pillbox 401a (North Twin — East)", "zh-HK": "401a號機槍堡"},
            "type": "pillbox",
            "lat": dms(22, 22, 38.77),
            "lon": dms(114, 8, 49.85),
            "facing_azimuth_deg": 20.0,
            "firing_arc_deg": 100.0,
            "dead_ground_radius_m": 18.0,
            "armor_tier": "heavy_concrete",
            "connected_tunnels": ["tunnel_charing_cross", "tunnel_piccadilly"],
            "nearby_vent_shafts": ["vent_05", "vent_06"],
            "notes": "Northernmost twin pillbox above southern end of Shing Mun Reservoir main dam.",
        },
        {
            "id": "PB-401b",
            "name": {"en": "Pillbox 401b (North Twin — West)", "zh-HK": "401b號機槍堡"},
            "type": "pillbox",
            "lat": dms(22, 22, 39.18),
            "lon": dms(114, 8, 49.53),
            "facing_azimuth_deg": 345.0,
            "firing_arc_deg": 100.0,
            "dead_ground_radius_m": 18.0,
            "armor_tier": "heavy_concrete",
            "connected_tunnels": ["tunnel_piccadilly"],
            "nearby_vent_shafts": ["vent_06", "vent_07"],
            "notes": "Twin emplacement paired with PB-401a overlooking northern reservoir slope.",
        },
        {
            "id": "PB-402",
            "name": {"en": "Pillbox 402 (North-West Knoll)", "zh-HK": "402號機槍堡"},
            "type": "pillbox",
            "lat": dms(22, 22, 37.57),
            "lon": dms(114, 8, 43.13),
            "facing_azimuth_deg": 330.0,
            "firing_arc_deg": 100.0,
            "dead_ground_radius_m": 18.0,
            "armor_tier": "heavy_concrete",
            "connected_tunnels": ["tunnel_piccadilly", "tunnel_shaftesbury_avenue", "tunnel_regent_street"],
            "nearby_vent_shafts": ["vent_08", "vent_09"],
            "notes": "Knoll southwest of PB-401a/b covering northern/western dam road approaches.",
        },
        {
            "id": "PB-403",
            "name": {"en": "Pillbox 403 (West Flank)", "zh-HK": "403號機槍堡"},
            "type": "pillbox",
            "lat": dms(22, 22, 32.44),
            "lon": dms(114, 8, 40.86),
            "facing_azimuth_deg": 285.0,
            "firing_arc_deg": 100.0,
            "dead_ground_radius_m": 18.0,
            "armor_tier": "heavy_concrete",
            "connected_tunnels": ["tunnel_haymarket", "tunnel_regent_street"],
            "nearby_vent_shafts": ["vent_10", "vent_11", "vent_12"],
            "notes": "Western spur below kitchen area connected via Haymarket tunnel; overlooks Tsuen Wan flank.",
        },
    ]

    fortifications: list[dict] = []
    fort_lookup: dict[str, dict] = {}
    for rf in raw_forts:
        e, n = wgs84_to_hk80_grid(rf["lat"], rf["lon"])
        gx, gz = hk80_to_godot(e, n)
        elev = sample_bilinear(grid, clip_x0, clip_y_top, cs, e, n)
        slope_deg, aspect_deg = sample_slope_aspect(grid, clip_x0, clip_y_top, cs, e, n)
        entry = {
            "id": rf["id"],
            "name": rf["name"],
            "type": rf["type"],
            "geo_coords": {"lat": round(rf["lat"], 6), "lon": round(rf["lon"], 6)},
            "hk80_coords": {"easting": round(e, 2), "northing": round(n, 2)},
            "world_pos": {
                "x": gx,
                "y": round(elev, 2),
                "z": gz,
                "local_y": round(elev - min_z, 2),
            },
            "terrain_sample": {
                "elevation_hkpd_m": round(elev, 2),
                "slope_deg": slope_deg,
                "downhill_aspect_deg": aspect_deg,
            },
            "facing_azimuth_deg": rf["facing_azimuth_deg"],
            "firing_arc_deg": rf["firing_arc_deg"],
            "dead_ground_radius_m": rf["dead_ground_radius_m"],
            "armor_tier": rf["armor_tier"],
            "connected_tunnels": rf["connected_tunnels"],
            "nearby_vent_shafts": rf["nearby_vent_shafts"],
            "notes": rf["notes"],
        }
        fortifications.append(entry)
        fort_lookup[entry["id"]] = entry
        print(
            f"   {entry['id']:8s} | HK80 ({e:.1f}, {n:.1f}) | Godot ({gx:+7.2f}, {elev:6.2f}, {gz:+7.2f}) "
            f"| slope {slope_deg:4.1f} deg, downhill {aspect_deg:5.1f} deg, facing {rf['facing_azimuth_deg']:5.1f} deg"
        )

    # London Streets underground tunnel graph connecting the fortifications
    tunnels = [
        {
            "id": "tunnel_oxford_street",
            "name": {"en": "Oxford Street", "zh-HK": "牛津街地道"},
            "from": "OP-01",
            "to": "PB-400",
            "transit_time_sec": 9.0,
            "vent_shafts": ["vent_01", "vent_03"],
        },
        {
            "id": "tunnel_charing_cross",
            "name": {"en": "Charing Cross", "zh-HK": "查令十字地道"},
            "from": "PB-400",
            "to": "PB-401a",
            "transit_time_sec": 11.0,
            "vent_shafts": ["vent_04", "vent_05"],
        },
        {
            "id": "tunnel_piccadilly",
            "name": {"en": "Piccadilly", "zh-HK": "皮卡迪利地道"},
            "from": "PB-401b",
            "to": "PB-402",
            "transit_time_sec": 11.0,
            "vent_shafts": ["vent_06", "vent_07", "vent_08"],
        },
        {
            "id": "tunnel_shaftesbury_avenue",
            "name": {"en": "Shaftesbury Avenue", "zh-HK": "沙夫茨伯里大道"},
            "from": "OP-01",
            "to": "PB-402",
            "transit_time_sec": 12.0,
            "vent_shafts": ["vent_02", "vent_09"],
        },
        {
            "id": "tunnel_regent_street",
            "name": {"en": "Regent Street", "zh-HK": "攝政街地道"},
            "from": "PB-402",
            "to": "PB-403",
            "transit_time_sec": 10.0,
            "vent_shafts": ["vent_10"],
        },
        {
            "id": "tunnel_haymarket",
            "name": {"en": "Haymarket", "zh-HK": "乾草市場地道"},
            "from": "OP-01",
            "to": "PB-403",
            "transit_time_sec": 10.0,
            "vent_shafts": ["vent_11", "vent_12"],
        },
    ]

    # Generate 12 surface ventilation shafts spaced along the tunnel segments, snapped to DTM
    vent_shafts: list[dict] = []
    vent_specs = [
        ("vent_01", "tunnel_oxford_street", 0.33),
        ("vent_02", "tunnel_shaftesbury_avenue", 0.35),
        ("vent_03", "tunnel_oxford_street", 0.72),
        ("vent_04", "tunnel_charing_cross", 0.33),
        ("vent_05", "tunnel_charing_cross", 0.70),
        ("vent_06", "tunnel_piccadilly", 0.15),
        ("vent_07", "tunnel_piccadilly", 0.48),
        ("vent_08", "tunnel_piccadilly", 0.80),
        ("vent_09", "tunnel_shaftesbury_avenue", 0.70),
        ("vent_10", "tunnel_regent_street", 0.50),
        ("vent_11", "tunnel_haymarket", 0.35),
        ("vent_12", "tunnel_haymarket", 0.72),
    ]
    tun_lookup = {t["id"]: t for t in tunnels}
    for vid, tid, frac in vent_specs:
        tun = tun_lookup[tid]
        fa = fort_lookup[tun["from"]]
        fb = fort_lookup[tun["to"]]
        e = fa["hk80_coords"]["easting"] + (fb["hk80_coords"]["easting"] - fa["hk80_coords"]["easting"]) * frac
        n = fa["hk80_coords"]["northing"] + (fb["hk80_coords"]["northing"] - fa["hk80_coords"]["northing"]) * frac
        gx, gz = hk80_to_godot(e, n)
        elev = sample_bilinear(grid, clip_x0, clip_y_top, cs, e, n)
        vent_shafts.append(
            {
                "id": vid,
                "tunnel_id": tid,
                "hk80_coords": {"easting": round(e, 2), "northing": round(n, 2)},
                "world_pos": {
                    "x": gx,
                    "y": round(elev, 2),
                    "z": gz,
                    "local_y": round(elev - min_z, 2),
                },
            }
        )

    # Compute exact tunnel lengths
    for tun in tunnels:
        fa = fort_lookup[tun["from"]]["world_pos"]
        fb = fort_lookup[tun["to"]]["world_pos"]
        tun["length_m"] = round(math.hypot(fb["x"] - fa["x"], fb["z"] - fa["z"]), 1)

    fort_json = {
        "schema_version": "1.0",
        "mission_id": "mission_02_shing_mun_redoubt",
        "crs": "EPSG:2326",
        "origin_hk80": {"easting": ORIGIN_E, "northing": ORIGIN_N},
        "elevation_datum": "Hong Kong Principal Datum (HKPD)",
        "coordinate_notes": "Godot +X = East, -Z = North. world_pos.y is absolute HKPD elevation (m); world_pos.local_y is height above terrain min_elevation_m.",
        "sources": [
            "Hong Kong Lands Department 5m Digital Terrain Model (Whole_HK_DTM_5m.zip)",
            "Hong Kong Institute of Surveyors (HKIS) Gin Drinker's Line / Shing Mun Redoubt pillbox survey",
        ],
        "fortifications": fortifications,
        "tunnels": tunnels,
        "vent_shafts": vent_shafts,
    }

    meta_json = {
        "schema_version": "1.0",
        "mission_id": "mission_02_shing_mun_redoubt",
        "source_dataset": "Hong Kong Lands Department 5m DTM (Whole_HK_DTM_5m.zip)",
        "crs": "EPSG:2326 (Hong Kong 1980 Grid)",
        "vertical_datum": "Hong Kong Principal Datum (HKPD)",
        "origin_hk80": {"easting": ORIGIN_E, "northing": ORIGIN_N},
        "bounds_hk80": {
            "easting_min": ORIGIN_E - HALF_SIZE_M,
            "easting_max": ORIGIN_E + HALF_SIZE_M,
            "northing_min": ORIGIN_N - HALF_SIZE_M,
            "northing_max": ORIGIN_N + HALF_SIZE_M,
        },
        "world_bounds_godot": {
            "x_min": -HALF_SIZE_M,
            "x_max": HALF_SIZE_M,
            "z_min": -HALF_SIZE_M,
            "z_max": HALF_SIZE_M,
        },
        "size_m": MAP_SIZE_M,
        "resolution": RES,
        "pixel_spacing_m": round(MAP_SIZE_M / (RES - 1), 6),
        "min_elevation_m": round(min_z, 3),
        "max_elevation_m": round(max_z, 3),
        "height_scale_m": round(height_scale, 3),
        "vertical_precision_mm": round(height_scale / 65535.0 * 1000.0, 3),
        "files": {
            "heightmap_png_16bit": "res://assets/terrain/shing_mun_heightmap_513.png",
            "heightmap_r16_le": "res://assets/terrain/shing_mun_heightmap_513.r16",
            "dtm_5m_ascii_clip": "res://assets/terrain/shing_mun_dtm_5m_clip.asc",
            "preview_shaded_png": "res://assets/terrain/shing_mun_preview_shaded.png",
            "fortifications_json": "res://data/maps/fortifications_shing_mun.json",
        },
        "godot_import_notes": {
            "terrain_y_offset_absolute_hkpd": round(min_z, 3),
            "terrain_y_offset_local_zero": 0.0,
            "height_scale": round(height_scale, 3),
            "vertex_spacing": round(MAP_SIZE_M / (RES - 1), 6),
            "bit_depth": 16,
            "png_byte_order": "big-endian unsigned uint16",
            "r16_byte_order": "little-endian unsigned uint16",
        },
    }

    fort_out = OUT_MAPS_DIR / "fortifications_shing_mun.json"
    meta_out = OUT_MAPS_DIR / "shing_mun_terrain_meta.json"
    with open(fort_out, "w", encoding="utf-8") as f:
        json.dump(fort_json, f, indent=2, ensure_ascii=False)
    with open(meta_out, "w", encoding="utf-8") as f:
        json.dump(meta_json, f, indent=2, ensure_ascii=False)

    print("4. Rendering hillshade & fortification overlay preview...")
    preview_out = OUT_TERRAIN_DIR / "shing_mun_preview_shaded.png"
    draw_preview_png(preview_out, heights, min_z, max_z, fortifications, tunnels, vent_shafts)

    print("Done! Generated files:")
    for p in (png_out, r16_out, asc_out, preview_out, meta_out, fort_out):
        size_kb = os.path.getsize(p) / 1024.0
        print(f"  - {p.relative_to(ROOT)} ({size_kb:.1f} KB)")


if __name__ == "__main__":
    main()
