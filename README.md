# Game Design Document: *Eighteen Days: Hong Kong 1941*

## 1. High Concept & Design Pillars

* **Genre:** Real-Time Tactics (RTT) — Historical Asymmetric Defense
* **Platform:** PC (Windows / macOS)
* **Core Reference Points:** *Company of Heroes* (directional cover, suppression, tactical combat), *Radio Commander* (fog of war, communication friction), *This War of Mine* (humanizing historical vignettes)
* **Elevator Pitch:** Command a diverse, outnumbered garrison of British, Canadian, Indian, and local Hong Kong defenders across 18 days of desperate delaying actions in December 1941. Built directly on georeferenced 1941 ordnance maps and real soldier accounts, *Eighteen Days* turns historical spatial data into tense, grounded real-time tactics where victory is measured not by conquest, but by how long you can hold the line.

### Design Pillars

1. **Delay, Not Conquest:** Historically, the garrison's mission was to deny the harbor and hold out as long as possible without hope of relief. Players never "win" the war; missions are won by buying time, completing demolitions, holding mountain passes until extraction, and saving lives.
2. **Geography as Gameplay:** Hong Kong’s steep topography, narrow mountain gaps, coastal cliffs, and concrete pillbox networks dictate every tactical decision. Maps are derived directly from 1941 spatial archives rather than generic arena layouts.
3. **The Friction of Command:** Real-time chaos comes from severed telephone lines, nighttime disorientation, dwindling ammunition, and relentless Japanese air and artillery superiority.
4. **Voices in the Bunkers:** Every squad is anchored to real regiments, local volunteer companies, and archival oral histories, bridging top-down military tactics with ground-level human experience.

---

## 2. Core Gameplay Loop & RTT Mechanics

Unlike traditional RTS games, there is **no base-building or unit production**. Players deploy with historically accurate, finite formations and must preserve them across linked engagements.

### The Tactical Loop

1. **Briefing (1941 Ordnance Map):** Review real troop dispositions, defensive firing arcs, and intelligence reports. Assign limited squads, heavy weapons, and demolition charges to sectors.
2. **Real-Time Engagement:** Manage cover, flanking, suppression, and artillery requests as Imperial Japanese Army (IJA) forces probe, bombard, and infiltrate defensive lines.
3. **Adaptation & Fighting Retreat:** When a sector becomes untenable, execute controlled withdrawals to secondary positions while rear guards cover the retreat.
4. **After-Action & Archival Debrief:** Compare player movements against the actual historical timeline via a spatial playback overlay, unlocking soldier diaries and civilian oral histories tied to the locations fought over.

### Signature Systems

* **Directional Cover & Fortification Geometry:**
* Standard *Company of Heroes*-style cover tiers (Heavy/Concrete, Light/Brush & Sandbags, Negative/Open Road).
* **Historically Accurate Pillboxes:** Pillboxes (such as those along the Gin Drinkers Line and Hong Kong Island coast) feature fixed loophole firing arcs of roughly **100 degrees** with effective observation up to ~820 meters. They provide extreme frontal protection against small arms and shrapnel, but are blind to rear/flank approaches and vulnerable to satchel charges, flamethrowers, and direct mountain-gun fire.


* **The Fire Command & Telephone Network (Artillery Mechanic):**
* Rather than calling instant "off-map" abilities, players use the historical **East and West Fire Command** system: fixed landlines connect forward Observation Posts (OPs) to coastal batteries (e.g., Stanley, Mount Davis) and mobile artillery.
* Heavy Japanese shelling can sever telephone wires on the map. When a line drops, artillery response times double or fail entirely until a **Signals Lineman** repairs the cable under fire or a **Runner** physically carries coordinates.


* **Night Combat & Defence Electric Lights (DELs):**
* Major turning points (Shing Mun Redoubt, the December 18 island crossing) occurred in darkness. Night vision is severely restricted.
* Coastal pillboxes are paired with **Defence Electric Light (Lyon Light)** shelters that project dispersed searchlight beams across the water to expose amphibious craft—at the cost of immediately drawing Japanese counter-battery fire.


* **Suppression, Exhaustion & Supply Collapse:**
* **Suppression & Pinning:** Heavy machine guns (Vickers, Type 92) pin infantry, forcing players to use smoke grenades, mortars, or terrain elevation to flank.
* **Cumulative Exhaustion:** Squads that fight continuously without rotation suffer accuracy and movement penalties, reflecting the 18-day attritional grind.
* **Water & Ammo Scarcity (Late Campaign):** Once reservoirs on Hong Kong Island are captured or damaged, squads regenerate stamina much more slowly, creating authentic strategic pressure.


* **Tactical Pause (Slow-Mo):** Players can pause or slow time to 25% to issue orders, inspect terrain sightlines, and read incoming radio/telephone dispatches—making the RTT genre accessible to history enthusiasts who aren't high-APM RTS veterans.

---

## 3. Factions, Units & Historical Asymmetry

### Allied Garrison (Playable)

The garrison is a multicultural force with distinct tactical roles, equipment, and linguistic identities.

| Contingent | Historical Units | Battlefield Role | Tactical Traits & Equipment |
| --- | --- | --- | --- |
| **British Regulars** | 2nd Royal Scots, 1st Middlesex, Royal Engineers | Core line infantry, heavy MG defense, demolitions | **1st Middlesex** specializes in Vickers MG pillbox defense; **Royal Engineers** rig bridges and roadblocks. |
| **Indian Army** | 2/14th Punjab, 5/7th Rajput, HKSRA | Mainland screening, rear-guard holding, artillery crews | High discipline in delaying actions and bayonets/close-quarters defense; **HKSRA** mans coastal and AA batteries. |
| **Canadian Army (C Force)** | Winnipeg Grenadiers, Royal Rifles of Canada | Island sector defense & desperate counterattacks | Recently arrived and unfamiliar with terrain, but high resolve in close combat (e.g., Wong Nai Chung Gap). |
| **Local Forces (HKVDC & Chinese Regt.)** | HKVDC Companies (incl. Portuguese No. 5 & 6 Co., Eurasian, Chinese), HK Chinese Regiment | Static defense, armored cars, local reconnaissance | Superior terrain familiarity on Hong Kong Island; includes Vickers-armed armored cars and AA crews. |

### Imperial Japanese Army (AI Opponent)

Modeled after the **23rd Army / 38th Division** (228th, 229th, and 230th Infantry Regiments) supported by engineers, heavy artillery, and total air supremacy.

* **Infiltration Doctrine:** AI squads probe for gaps between pillboxes at night, using stealth and steep hillsides to bypass frontal arcs.
* **Combined Arms Pressure:** Uses observation planes and mountain guns to suppress known defensive strongpoints before launching multi-axis infantry assaults.
* **Relentless Tempo:** AI forces recover from losses via continuous reinforcements, ensuring the player always feels the encroaching weight of the campaign.

---

## 4. Campaign Structure: The 18-Day Arc

The campaign spans **6 core scenarios** moving geographically from north to south, mirroring the spatial progression of the 1941 campaign.

| Mission | Date | Location | Core Units | Tactical Focus & Historical Objective |
| --- | --- | --- | --- | --- |
| **1. First Contact** | Dec 8 | Sham Chun River & Tai Po Road | 2/14th Punjab, Royal Engineers | **Delay & Demolish:** Hold forward crossings long enough for Engineers to detonate bridges and railway tunnels; withdraw south before encirclement. |
| **2. Breach in the Dark** | Dec 9–10 | Shing Mun Redoubt (Gin Drinkers Line) | 2nd Royal Scots | **Night Tunnel & Pillbox Defense:** Defend PBs 400–403 and underground shafts against surprise nighttime infiltration by the 228th Regiment. High fog of war; cut phone lines. |
| **3. Across the Harbour** | Dec 11–13 | Devil's Peak & Kowloon Foothills | 5/7th Rajput, HKSRA | **Fighting Retreat:** Hold shrinking perimeter rings on the peninsula to cover the ferry evacuation of mainland troops to Hong Kong Island. |
| **4. Fire on the Water** | Dec 18–19 | North Point to Sai Wan | 5/7th Rajput, HKVDC, Coastal Batteries | **Night Amphibious Defense:** Coordinate coastal pillboxes, Lyon Lights, and artillery against Japanese landings under heavy smoke from burning oil tanks. |
| **5. The Crossroads** | Dec 19–20 | Wong Nai Chung Gap & Mount Butler | Winnipeg Grenadiers, Royal Scots, HKVDC | **Mountain Counterattack:** Fight uphill through dense scrub and concrete bunkers to prevent the Japanese from splitting the island in two. |
| **6. Black Christmas** | Dec 21–25 | Stanley Peninsula & Leighton Hill | Royal Rifles of Canada, Middlesex, HKVDC | **Last Stand:** Defend fragmented pockets with rationed ammo and failing communications until the historical Christmas Day ceasefire. |

---

## 5. Educational Architecture & Soldier Stories

To avoid feeling like a dry textbook bolted onto a wargame, historical education is embedded directly into the tactical interface:

### Seamless "Spatial History" Map Toggle

Pressing `Tab` smoothly zooms the 3D camera upward, cross-fading the live battlefield into a georeferenced **1939 1:20,000 Ordnance Map of Hong Kong**.

* Displays authentic military unit symbols, pillbox reference numbers (e.g., PB 401, PB 106), and Fire Command artillery arcs.
* **Post-Mission Historical Playback:** After completing a mission, players can scrub a timeline comparing their squad trajectories against the actual historical movements documented in the HKBU/CSDI Spatial History dataset.

### Integrated Personal Stories ("Thick Descriptions")

* **Unit Dossiers:** Selecting any squad opens a non-intrusive sidebar linking them to real archival records (e.g., Portuguese volunteers in HKVDC No. 5 and No. 6 Companies, Canadian C Force diaries, Indian Army rolls).
* **Location Pins & Civilian Voices:** Key landmarks on the map (such as residential blocks near AA batteries or waterfront warehouses in Western District) unlock short, narrated oral-history cards after the battle—showing how gunfire and shelling affected everyday Hong Kong residents.
* **Respectful Handling of Atrocities & Captivity:** Events such as the killings of surrendered personnel and medical staff at Sai Wan AA Battery, the Salesian Mission, and St. Stephen's College, as well as the 3 years and 8 months of occupation and POW camps, are **never gamified**. Instead, they are presented with solemn documentary weight in post-mission historical epilogues and unit fate summaries.

---

## 6. Art Direction, Audio & UX

* **Visual Style:** Grounded, slightly desaturated subtropical winter palette—muted greens and dry browns of December Hong Kong hillsides, weathered grey concrete pillboxes, terracotta roofs, and heavy black oil smoke over Victoria Harbour. Stylized clarity (clean silhouettes and subtle unit iconography) takes priority over photorealism so the game remains readable and indie-viable.
* **Multilingual Voice Direction:** Squads respond to orders in their historical languages—English (British, Scottish, and Canadian accents), Cantonese, Punjabi/Urdu, and Portuguese—with optional subtitles. This immediately conveys the coalition nature of the defense without a single line of exposition.
* **Diegetic & Clean UI:**
* Minimalist bottom-center unit bar showing squad health, morale/suppression bar, stamina, and remaining grenades/ammo.
* Top-left **Telephone Line Indicator** showing whether Fire Command artillery is *Connected*, *Degraded (Runner)*, or *Cut*.



---

## 7. Technical Architecture & Indie Production Scope

### GIS-to-Battlefield Pipeline

You can leverage your existing GIS/spatial data directly in production:

1. **Terrain Generation:** Export Digital Elevation Models (DEM) of Hong Kong's historical ridges (Shing Mun, Wong Nai Chung Gap, Stanley) to generate accurate 3D heightmaps.
2. **Fortification Placement:** Parse coordinates from the HKBU Spatial History dataset (pillboxes, OPs, batteries, searchlights) into JSON level manifests so fortifications spawn at their true relative distances and elevations.
3. **Engine Recommendation:** **Godot 4** (or Unity) with a data-driven architecture—unit stats, weapon ballistics, cover modifiers, and historical dossier entries stored in external JSON/CSV files for easy historical fact-checking and localization (English & Traditional Chinese).

### Recommended MVP / Vertical Slice

Building all 6 missions at once is high-risk for an indie RTT. Validate the core mechanics and GIS pipeline with a single, self-contained **20-minute Vertical Slice**:

* **Target Mission:** *Mission 2: Night Breach at Shing Mun Redoubt (Dec 9–10, 1941)*.
* **Why this mission:** Compact, self-contained hill terrain (PBs 400–403 plus tunnels), small unit count (1–2 companies of Royal Scots vs. probing Japanese platoons), naturally showcases **pillbox firing arcs**, **night fog of war**, **severed telephone lines**, and **soldier stories** without requiring naval/amphibious or dense urban city assets.


# Reference

https://scholars.hkbu.edu.hk/en/projects/the-battle-of-hong-kong-1941-a-spatial-history-project-1941%E5%B9%B4%E9%A6%99%E6%B8%AF%E6%88%B0%E5%BD%B9%E5%9C%B0/ 

https://digital.lib.hkbu.edu.hk/1941hkbattle/en/view.php?page=Stories

https://www.landsd.gov.hk/en/spatial-data/open-data.html

https://portal.csdi.gov.hk/geoportal/#metadataInfoPanel
