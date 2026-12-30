# MVP Vertical Slice: Mission 2 — *Breach in the Dark* (Shing Mun Redoubt)

**Historical Context:** Night of 9–10 December 1941. Built on the northern slopes of Smuggler’s Ridge ("225 High Ground") overlooking Shing Mun Reservoir, the Shing Mun Redoubt was designed to hold roughly 120 men for weeks, but was manned by only ~43 soldiers of the **2nd Battalion, Royal Scots**. At ~21:00 on 9 December, assault scouts of Colonel Doi Tei-ichi’s **228th Infantry Regiment** exploited the terrain’s dead ground and exposed ventilation shafts to breach the complex before dawn.

**MVP Target Runtime:** 15–20 minutes

**Playable Area:** 600m × 600m (1:1 scale)

**Win / Loss Conditions:**

* **Tactical Victory (Ahistorical Delay):** Hold the Artillery Observation Post (OP) and at least two Pillboxes until 04:00 (15 minutes real-time) while keeping the telephone line active long enough to call in 3 defensive barrages.
* **Historical Outcome (Fighting Retreat):** Evacuate at least 15 Royal Scots south toward Golden Hill (Kam Shan) once the OP falls.

---

## 1. Exact Map Layout & Tactical Geometry

The battlefield is divided into **three elevation tiers** and **two playable layers** (Surface Terrain and Underground Tunnel Network).

### Core Fortification Nodes

| Node ID | Historical Structure | Elevation | Firing Arc & Tactical Role | Historical Vulnerability (Gameplay Mechanic) |
| --- | --- | --- | --- | --- |
| **OP-01** | Artillery Observation Post & HQ Bunker | Summit (~225m) | 180° north-facing observation slit; houses the **Fire Command Telephone**. | Blind to rear/south approaches; if captured, player loses all off-map artillery. |
| **PB-400** | Pillbox 400 (North-West) | Upper Slope | 100° arc covering the western approach and reservoir dam road. | **Dead Ground:** Steep slope directly beneath the loophole prevents the Vickers MG from depressing low enough to hit crawling enemies. |
| **PB-401** | Pillbox 401 (North-Center) | Upper Slope | 100° arc covering the central ridge; closest to the barbed wire perimeter. | Poor mutual covering fire with PB-400 and PB-402. |
| **PB-402** | Pillbox 402 (North-East) | Mid-Upper Slope | 100° arc covering the eastern gully and Tai Po Road vector. | Connected to `Piccadilly` tunnel; vulnerable to satchel charges from the east ravine. |
| **PB-403** | Pillbox 403 (East Flank) | Mid Slope | 100° arc covering the far-eastern flank via `Haymarket` tunnel. | Isolated; longest runner/reinforcement transit time from HQ. |

### The Two-Layer Tunnel Mechanic (London Streets)

Instead of rendering a full 3D subterranean camera, the underground network (`Oxford Street`, `Piccadilly`, `Haymarket`, `Shaftesbury Avenue`, `Charing Cross`) functions as a **fast-transit and vulnerability graph** overlaid on the map when toggled:

* **Safe Transit:** Squads garrisoned in a pillbox can move to another connected pillbox or the OP underground in 8–12 seconds, immune to surface mortar fire.
* **Ventilation Shafts (Key Hazard):** 12+ concrete ventilation shafts protrude onto the surface hillside. If Japanese assault troops reach a shaft uncontested, they can drop grenades down it—dealing heavy suppression and casualties to any Royal Scots currently transiting that tunnel segment.

### Terrain & Line-of-Sight Zones

* **Northern Approach (0–250m):** Steep, scrub-covered hillside dropping toward Shing Mun Reservoir. High concealment for crawling AI.
* **Barbed Wire Belt (Perimeter):** Slows infantry movement by 75% and generates an **audio ping** (metallic clinking) when Japanese engineers cut it, giving attentive players a 5-second warning in the dark.
* **Southern Escape Trail:** Narrow ridge path leading toward Kam Shan (Golden Hill), serving as the player’s extraction zone if the redoubt collapses.

---

## 2. Unit & Structure JSON Data Schema

Store all historical units, weapons, and fortification specs in external JSON files so you can balance combat without recompiling and easily localize into English and Traditional Chinese.

### `units_shing_mun.json`

```json
{
  "schema_version": "1.0",
  "units": [
    {
      "id": "uk_royal_scots_rifle_sec",
      "faction": "allied",
      "name": {
        "en": "2nd Royal Scots — Rifle Section",
        "zh-HK": "皇家蘇格蘭團第二營 — 步槍班"
      },
      "squad_size": 8,
      "stats": {
        "hp_per_model": 100,
        "move_speed_mps": 3.2,
        "sprint_multiplier": 1.45,
        "vision_radius_night_m": 28.0,
        "hearing_radius_m": 45.0,
        "suppression_threshold": 100.0,
        "pin_threshold": 200.0,
        "stamina_max": 100.0
      },
      "weapons": [
        { "weapon_id": "lee_enfield_no1_mk3", "count": 7 },
        { "weapon_id": "bren_lmg", "count": 1 }
      ],
      "abilities": ["throw_mills_bomb", "repair_phone_line", "enter_tunnel"],
      "historical_dossier_id": "dossier_royal_scots_a_co"
    },
    {
      "id": "uk_vickers_mg_team",
      "faction": "allied",
      "name": {
        "en": "Vickers Medium Machine Gun Team",
        "zh-HK": "維克斯重機槍組"
      },
      "squad_size": 3,
      "stats": {
        "hp_per_model": 100,
        "move_speed_mps": 2.1,
        "vision_radius_night_m": 35.0,
        "hearing_radius_m": 40.0,
        "suppression_threshold": 120.0,
        "pin_threshold": 220.0,
        "stamina_max": 100.0
      },
      "weapons": [
        { "weapon_id": "vickers_303_mmg", "count": 1 },
        { "weapon_id": "lee_enfield_no1_mk3", "count": 2 }
      ],
      "garrison_rules": {
        "can_mount_pillbox": true,
        "pillbox_arc_degrees": 100,
        "min_depression_range_m": 18.0
      },
      "historical_dossier_id": "dossier_pb401_garrison"
    },
    {
      "id": "ija_228_assault_scouts",
      "faction": "ija",
      "name": {
        "en": "228th Regiment — Night Assault Scouts",
        "zh-HK": "日軍第228聯隊 — 夜襲偵察隊"
      },
      "squad_size": 10,
      "stats": {
        "hp_per_model": 95,
        "move_speed_mps": 3.5,
        "stealth_crawl_speed_mps": 1.4,
        "vision_radius_night_m": 34.0,
        "suppression_threshold": 130.0,
        "pin_threshold": 240.0
      },
      "weapons": [
        { "weapon_id": "arisaka_type38", "count": 8 },
        { "weapon_id": "type96_lmg", "count": 1 },
        { "weapon_id": "type89_knee_mortar", "count": 1 }
      ],
      "abilities": ["cut_barbed_wire", "grenade_vent_shaft", "satchel_charge_pb"]
    }
  ]
}

```

### `fortifications_shing_mun.json`

```json
{
  "fortifications": [
    {
      "id": "PB-401",
      "type": "pillbox",
      "geo_coords": { "lat": 22.3688, "lon": 114.1476 },
      "world_pos": { "x": 12.5, "y": 218.2, "z": -44.0 },
      "facing_azimuth_deg": 350.0,
      "firing_arc_deg": 100.0,
      "dead_ground_radius_m": 18.0,
      "armor_tier": "heavy_concrete",
      "connected_tunnels": ["tunnel_piccadilly_n", "tunnel_oxford_w"],
      "nearby_vent_shafts": ["vent_03", "vent_04"]
    }
  ]
}

```

---

## 3. AI Infiltration State Machine (228th Regiment)

Standard RTS AI charges directly into machine-gun arcs. To recreate Colonel Doi’s historical night breach, the IJA AI uses a **Utility-Weighted Hierarchical State Machine (HSM)** driven by an **Influence Map** of player firing arcs.

### Influence Map Layer (Updated every 0.5s)

The battlefield grid (4m × 4m cells) tracks two values:

* `Threat_Arc`: High value inside any active pillbox’s 100° cone (beyond the 18m dead-ground ring).
* `Dead_Ground`: High desirability score for steep slopes, gullies, and the 0–18m blind ring around pillboxes.

### Squad States & Transitions

| State | Behavior | Transition Trigger |
| --- | --- | --- |
| **`1. RECON_CRAWL`** | Squad moves in `stealth_crawl` along lowest `Threat_Arc` cells (gullies/scrub). Does not fire unless spotted. | Reaches Barbed Wire → **`BREACH_WIRE`**<br>

<br>Spotted & Fired Upon → **`SUPPRESS_AND_FIX`** |
| **`2. BREACH_WIRE`** | 2 engineer models cut wire (6s channel; emits audio ping). Rest of squad provides overwatch. | Wire cut → **`INFILTRATE_DEAD_GROUND`**<br>

<br>Pinned by MG → **`SMOKE_AND_RETREAT`** |
| **`3. INFILTRATE_DEAD_GROUND`** | Sprint into the 0–18m blind zone beneath a pillbox or toward an unguarded `vent_shaft` node. | Reaches Vent Shaft → **`DROP_GRENADE_SHAFT`**<br>

<br>Reaches PB Rear/Blind Spot → **`ASSAULT_PILLBOX`** |
| **`4. DROP_GRENADE_SHAFT`** | Tosses Type 97 grenades into ventilation shaft, damaging/suppressing defenders in linked tunnels. | Shaft cleared / cooldown → **`ASSAULT_PILLBOX`** |
| **`5. ASSAULT_PILLBOX`** | Plants satchel charge on rear door or fires point-blank into loophole. | Pillbox neutralized → **`EXPLOIT_TO_OP`** (pushes toward OP-01) |
| **`6. SUPPRESS_AND_FIX`** | If caught in the open, Type 96 LMG and Knee Mortar pin the player’s surface squad while a second AI squad flanks via `Dead_Ground`. | Flanking squad engages or target pinned → **`INFILTRATE_DEAD_GROUND`** |

---

## 4. GIS Heightmap & Spatial Data Workflow

This pipeline converts real Hong Kong spatial data into a playable 1:1 Godot 4 (or Unity) battlefield in under an afternoon.

### Step 1: Acquire Source Data

1. **Elevation (DEM):** Download the 5m-resolution **Digital Terrain Model (DTM)** for the Shing Mun / Smuggler's Ridge tile from the **Hong Kong CSDI Portal** (Lands Department open GeoTIFF data).
2. **Fortification Coordinates:** Export the lat/lon points for `PB-400` through `PB-403`, `OP-01`, and the tunnel entrances from the **HKBU Spatial History Project** dataset.

### Step 2: Process in QGIS (Free/Open Source)

1. Load the GeoTIFF DTM into QGIS and set the project CRS to **EPSG:2326 (Hong Kong 1980 Grid System)**—this converts coordinates directly into **meters** (Easting/Northing), eliminating map projection distortion.
2. Draw a **600m × 600m** bounding box centered on Shing Mun Redoubt (`E: 833200, N: 825400` approx.).
3. Use **Raster → Extraction → Clip Raster by Mask Layer** to crop the DTM to the 600m square.
4. Resample the clipped raster to **513 × 513 pixels** (or **1025 × 1025**) using Bilinear interpolation, and export as a **16-bit PNG** (or `.r16` RAW) heightmap. Record the exact `min_elevation` (e.g., 120m) and `max_elevation` (e.g., 240m) for engine scaling.

### Step 3: Coordinate-to-Engine Snapping Script

Convert the HKBU fortification coordinates from EPSG:2326 into your game engine's local `(X, Z)` coordinates using a simple Python preprocessing script:

```python
# Origin = center of the 600m x 600m clipped bounding box in EPSG:2326
ORIGIN_E = 833200.0
ORIGIN_N = 825400.0

def hk80_to_godot(easting: float, northing: float) -> tuple[float, float]:
    # In Godot, +X is East, -Z is North
    godot_x = easting - ORIGIN_E
    godot_z = -(northing - ORIGIN_N)
    return round(godot_x, 2), round(godot_z, 2)

```

**No—you do not need Blender MCP (or Blender at all) for Steps 1 and 2.** Those two steps are purely GIS data processing: cropping a GeoTIFF elevation file and exporting it as a 16-bit heightmap image.

### What You Actually Need for Steps 1 & 2

You have two options, neither of which involves Blender:

* **Visual / GUI Route:** **QGIS** (free, open-source). Best if you want to visually inspect the Shing Mun hills and double-check that your bounding box covers all four pillboxes and the reservoir dam.
* **Terminal / Script Route (Faster):** **GDAL CLI** (`gdalwarp` + `gdal_translate`). You can reproject to `EPSG:2326`, crop the 600m × 600m box, resample to `513 × 513`, and export a 16-bit PNG in two terminal commands without ever opening QGIS.

### Where Blender (and Blender MCP) *Actually* Fits

Blender only enters the pipeline **after** Step 2, for 3D asset creation:

1. **Fortification & Prop Assets:** Modeling the concrete Pillboxes (PB-400–403 with recessed loopholes), OP-01, ventilation shafts, sandbags, and barbed wire to export as `.glb` files. **Blender MCP** is useful here if you want an AI agent to quickly generate rough greybox placeholder meshes for your vertical slice.
2. **Optional Static Terrain Mesh:** If you decide to render the terrain as a static `.glb` mesh (e.g., for Three.js/WebGL) instead of using a native heightmap terrain plugin in Godot/Unity, you would import the 16-bit PNG from Step 2 into Blender, apply a **Displace Modifier** to a subdivided plane, and export the resulting mesh.


### Step 4: Engine Import (Godot 4 + Terrain3D)

1. Import the 16-bit heightmap into **Terrain3D** (or Godot's native mesh terrain), setting `height_scale = max_elevation - min_elevation` (e.g., `120.0` meters).
2. Run a `@tool` editor script that reads `fortifications_shing_mun.json`, raycasts straight down from `(godot_x, 500, godot_z)` to hit the terrain surface, and automatically instantiates the Pillbox, OP, and Vent Shaft scenes at their exact historical positions and azimuths.
3. Bake a `NavigationRegion3D` over the terrain, marking slopes greater than 40° as unwalkable and tagging barbed-wire areas with a high navigation cost so AI engineers prioritize cutting paths.
