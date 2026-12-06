# MotoRunner3D (Godot 4.x - Target: Android)
## Complete Technical Audit & Engineering Assessment Report

**Audit Date:** November 23, 2026  
**Auditing Entity:** Senior Godot 4 Mobile Game Engineering Team  
**Project Path:** `D:\سباق دراجات\moto-runner-3d-(4.3)`  
**Target Platform:** Android (Low-end to Mid-range Mobile Focus)  
**Engine Detected:** Godot Engine 4.x (Editor active: Godot 4.6.3-stable)

---

## Executive Summary

A comprehensive architectural, performance, and code-level technical audit of **MotoRunner3D** was conducted. The project is an endless 3D runner built on Godot 4 with procedurally styled environment chunks, dynamic collectible pooling, and multiple character models.

While the core concept demonstrates strong visual intent, the current codebase suffers from several **architectural blockers, severe performance bottlenecks, geometric mismatches, and critical memory/node duplication leaks** that make the game unviable for deployment on Android devices in its current state.

### Key Audit Findings Overview:
- **Renderer Mismatch (Critical):** Configured for desktop `Forward Plus` rather than `Mobile` or `Compatibility (OpenGL ES 3.0)`.
- **Severe Geometric Overlap (Critical):** `chunk_length` is defined as `1.0m`, while individual chunk assets are scaled between `10m` and `20m`, creating a 10x-16x physical mesh overlap, severe Z-fighting, and draw-call inflation.
- **Node & Area3D Duplication (Critical):** `load_selected_hero()` is invoked in `Player.gd._ready()` and re-invoked on every "PLAY" press in `UI.gd`, spawning duplicate `Area3D` collection zones and duplicate particle emitters without freeing prior instances. This causes double/triple coin and power-up triggers.
- **Deadly Lane-Wall Inversion in Desert (Critical):** In `DesertChunk.gd`, lateral lanes are placed at $X = \pm 6.4\text{m}$, while invisible barrier walls are placed at $X = \pm 4.8\text{m}$. Spawning obstacles, ramps, cars, or coins in side lanes renders them completely behind invisible collision walls.
- **Mobile GPU Context Exhaustion in Store UI (Critical):** The store interface instantiates 18 concurrent `SubViewport` nodes, 18 isolated 3D worlds, 36 `DirectionalLight3D` nodes, and 18 FBX character models in a single scroll grid, which will exceed Android hardware context limits and trigger immediate GPU out-of-memory crashes.
- **Dead Day/Night Cycle (High):** Day/night cycle interpolation runs every frame in `MainWorld.gd._process()`, but `cycle` is hardcoded to `0.0`. Moon and 3,500 MultiMesh stars have their alpha locked to 0.0 (invisible) while incurring per-frame CPU transform overhead.
- **Incorrect Script Attachment (High):** `CityChunk_Cyberpunk.tscn` is bound to `CityChunk.gd` instead of its dedicated script `CityChunk_Cyberpunk.gd`.

---

## 1. Project Configuration & Mobile Android Readiness

### Finding 1.1: Desktop Forward Plus Renderer Enabled for Mobile Target
- **Severity:** Critical
- **Exact File & Line:** `project.godot`, Line 19
  ```ini
  config/features=PackedStringArray("4.6", "Forward Plus")
  ```
- **Explanation:** The project is configured with the `Forward Plus` clustered renderer. Forward+ uses desktop Vulkan features that require high GPU bandwidth and desktop-level driver support.
- **Why it matters:** On Android (specifically Mali, Adreno 5xx/6xx, and PowerVR GPUs), Forward+ either fails to initialize entirely (resulting in a black screen crash on launch) or suffers from severe thermal throttling and sub-15 FPS performance.
- **Recommended Fix:** Change rendering method to `gl_compatibility` (for broadest low-end compatibility via OpenGL ES 3.0) or `mobile` (Vulkan Mobile). In `project.godot`:
  ```ini
  [rendering]
  renderer/rendering_method="gl_compatibility"
  renderer/rendering_method.mobile="gl_compatibility"
  ```
- **Dependencies & Regression Risks:** Switching to Compatibility renderer requires auditing custom spatial shaders (e.g., in `Player.gd`, `CityChunk.gd`, and `DesertChunk.gd`) to ensure no unsupported vertex/fragment functions or instance uniforms fail to compile.

---

### Finding 1.2: Missing Window Stretch & Mobile Aspect Configuration
- **Severity:** High
- **Exact File & Line:** `project.godot`, Lines 26-30
  ```ini
  [display]
  window/size/viewport_width=1280
  window/size/viewport_height=720
  window/size/mode=2
  ```
- **Explanation:** There is no `window/stretch/mode` or `window/stretch/aspect` defined. `window/size/mode=2` forces desktop maximized mode.
- **Why it matters:** On mobile devices with modern aspect ratios (18:9, 19.5:9, 20:9), the viewport will not scale properly. CanvasLayers will distort, UI elements will clip into device camera cutouts, and 3D aspect ratios will warp.
- **Recommended Fix:** Configure standard mobile responsive stretch settings:
  ```ini
  [display]
  window/stretch/mode="canvas_items"
  window/stretch/aspect="expand"
  window/handheld/orientation=4 ; Sensor Landscape (or 6 for Sensor Portrait if portrait runner)
  ```
- **Dependencies & Regression Risks:** UI anchor presets in `UI.gd` must be audited to ensure elements adhere to screen edges across varied screen notches and safe areas.

---

### Finding 1.3: Android Export Preset Incomplete
- **Severity:** Medium
- **Exact File & Line:** `export_presets.cfg`, Lines 25-55
  ```ini
  package/unique_name="com.example.$genname"
  custom_template/debug=""
  custom_template/release=""
  ```
- **Explanation:** The Android export preset has default package names (`com.example.$genname`), no release or debug keystores configured, and `gradle_build/use_gradle_build=false`.
- **Why it matters:** The project cannot be packaged into an APK or AAB bundle for device testing or Google Play distribution without properly defined package names and keystore configurations.
- **Recommended Fix:** Set a proper reverse domain package identifier (e.g. `com.yourstudio.motorunner3d`) and provide keystore credentials.

---

## 2. Scene & Resource Dependencies

### Finding 2.1: Incorrect Script Attachment on `CityChunk_Cyberpunk.tscn`
- **Severity:** Critical
- **Exact File & Line:** `CityChunk_Cyberpunk.tscn`, Line 3
  ```ini
  [ext_resource type="Script" uid="uid://c3kt8newe0xir" path="res://Scripts/CityChunk.gd" id="1_script"]
  ```
- **Explanation:** `CityChunk_Cyberpunk.tscn` has the standard `CityChunk.gd` attached instead of its dedicated script `res://Scripts/CityChunk_Cyberpunk.gd`.
- **Why it matters:** All cyberpunk-specific logic, materials, obstacle spacing, and lane configurations in `CityChunk_Cyberpunk.gd` are completely dormant and ignored.
- **Recommended Fix:** Change the external resource script path in `CityChunk_Cyberpunk.tscn` to `res://Scripts/CityChunk_Cyberpunk.gd`.
- **Dependencies & Regression Risks:** Road scale in `CityChunk_Cyberpunk.gd` uses a narrower road ($X = \pm 2.2\text{m}$) compared to `CityChunk.gd` ($X = \pm 6.4\text{m}$), which must be coordinated with player bounds.

---

### Finding 2.2: Duplicate Root Node Unique IDs Across Chunk Scenes
- **Severity:** Medium
- **Exact File & Line:**
  - `CityChunk.tscn`, Line 5: `unique_id=621209018`
  - `CityChunk_Cyberpunk.tscn`, Line 5: `unique_id=621209018`
  - `DesertChunk.tscn`, Line 5: `name="CityChunk" unique_id=621209018`
- **Explanation:** All three chunk scenes share the exact same numeric node `unique_id` (`621209018`), and `DesertChunk.tscn` has its root node named `CityChunk`.
- **Why it matters:** In Godot 4 UID resolution, duplicate unique IDs across instantiated scenes can cause scene caching conflicts and incorrect scene loading.
- **Recommended Fix:** Rename `DesertChunk.tscn`'s root node to `DesertChunk`, and re-save the scenes in the Godot Editor to generate distinct UIDs.

---

### Finding 2.3: Verified Missing Asset References
- **Severity:** High
- **Verified Missing Files:**
  1. `res://Assets/Player/character_model.tscn`: Referenced in `Scripts/UI.gd` Line 374 (`load("res://Assets/Player/character_model.tscn")`). File does not exist on disk.
  2. `res://icon.svg`: Referenced in `project.godot` Line 20 (`config/icon="res://icon.svg"`). File does not exist on disk.
  3. `res://Assets/UI/BebasNeue-Regular.ttf`: Referenced in `Scripts/UI.gd` Line 57. File does not exist on disk (handled gracefully with `ResourceLoader.exists()`, but font visual styling is absent).
- **Why it matters:**
  - The start screen 3D spinning character showcase in `UI.gd` silently fails and never instantiates.
  - The missing application icon prevents standard APK compilation.
- **Recommended Fix:**
  - In `UI.gd`, replace the missing `character_model.tscn` reference with the default runner FBX (`res://Running2.fbx`) or a dedicated hero preview instance.
  - Provide an `icon.svg` or `.png` in the project root.

---

## 3. Player Architecture & Input Systems (`Scripts/Player.gd`)

### Finding 3.1: Duplicate Node Creation & Collector Area Leak in `load_selected_hero()`
- **Severity:** Critical
- **Exact File & Line:** `Scripts/Player.gd`, Lines 181-226; `Scripts/UI.gd`, Line 904
  ```gdscript
  # Scripts/Player.gd
  func load_selected_hero():
      ...
      _setup_collector() # Line 181
      flight_particles = CPUParticles3D.new() # Line 184
      ...
      coin_particles = CPUParticles3D.new() # Line 205
  ```
- **Explanation:**
  1. `load_selected_hero()` is called inside `Player.gd._ready()` (Line 116).
  2. When the player presses "PLAY" in `UI.gd`, `UI.gd._on_play_pressed()` invokes `player.load_selected_hero()` a second time (Line 904).
  3. `_setup_collector()` (Lines 236-244) creates a new `Area3D` with a `CollisionShape3D` and connects `_on_collector_area_entered` to `add_child(collector)` without checking for or freeing existing collectors.
  4. `flight_particles` and `coin_particles` instantiate new `CPUParticles3D` nodes and call `add_child()` without freeing prior particle nodes.
- **Why it matters:**
  - The player immediately possesses **two active Area3D collectors**. When passing a coin or powerup, `_on_collector_area_entered` fires twice simultaneously, awarding double coins and double audio triggers.
  - If a player enters the hero store, switches hero, and presses play again, a third collector and third set of particles are added, compounding the bug and leaking CPU memory.
- **Recommended Fix:**
  - Move `_setup_collector()`, `flight_particles`, and `coin_particles` initialization strictly into `_ready()`, completely removing them from `load_selected_hero()`.
  - In `_setup_collector()`, maintain a class member reference `var collector: Area3D` and guard against re-instantiation.

---

### Finding 3.2: Missing `is_dead` Guard in `die()` Allows Multiple Game-Over Triggers
- **Severity:** High
- **Exact File & Line:** `Scripts/Player.gd`, Lines 291-317
  ```gdscript
  func die(obstacle: Node = null):
      if shield_time_left > 0.0:
          ...
          return
      var global = get_node_or_null("/root/Global")
      if global:
          global.play_sfx("crash")
          global.play_sfx("game_over")
      var ui = get_node_or_null("../UI")
      if ui and ui.has_method("trigger_game_over"):
          if global:
              if score > global.high_score:
                  global.high_score = score
              global.save_game()
          ui.trigger_game_over(score)
  ```
- **Explanation:** There is no boolean flag (e.g. `is_dead` or `is_active`) guarding `die()`. If a player collides with an obstacle while an adjacent traffic car touches the player, or if multiple collision contacts register across successive physics ticks, `die()` is called multiple times.
- **Why it matters:** Triggers overlapping audio SFX playback, redundant disk write operations (`global.save_game()`), and repeated UI state transitions.
- **Recommended Fix:** Add a state flag `var is_dead: bool = false`. Check `if is_dead: return` at the start of `die()`, set `is_dead = true`, and reset `is_dead = false` in `revive()`.

---

### Finding 3.3: Incompatible Touch Steer and Missing Mobile Jump Control
- **Severity:** High
- **Exact File & Line:** `Scripts/Player.gd`, Lines 401-404, 478-491
  ```gdscript
  # Jump implementation (Desktop only):
  if Input.is_action_just_pressed("ui_accept"):
      velocity.y = 13.0

  # Touch implementation:
  func _input(event):
      if event is InputEventScreenTouch:
          if event.pressed:
              touch_steer = -1.0 if event.position.x < get_viewport().size.x / 2.0 else 1.0
  ```
- **Explanation:**
  - Jumping is strictly hardcoded to `ui_accept` (Keyboard Spacebar). There is **no mobile swipe-up gesture or on-screen jump button**. On Android touch devices, the player is completely unable to jump over obstacles.
  - `InputEventScreenTouch` splits the screen into binary left/right halves without tracking touch index (`event.index`). Multi-touch or touches near UI elements (e.g., Pause button) hijack player steering.
  - Buttons `GasButton` and `BrakeButton` exist in `UI.tscn` but are not connected to `Player.gd`.
- **Recommended Fix:**
  - Implement swipe detection (detecting `drag` with $Y < -\text{threshold}$) or a dedicated jump button for mobile jumping.
  - Implement multi-touch index tracking or a dedicated virtual joystick / swipe-to-change-lane controller.

---

### Finding 3.4: Per-Frame Tree Traversals in `_physics_process()`
- **Severity:** Medium
- **Exact File & Line:** `Scripts/Player.gd`, Lines 361, 414-419, 441
  ```gdscript
  get_tree().call_group("sky_coins", "set_visible", is_flying) # Line 361
  var all_coins = get_tree().get_nodes_in_group("coins") # Line 414
  var ui = get_node_or_null("../UI") # Line 441
  ```
- **Explanation:**
  - `get_tree().call_group()` traverses the scene tree to set visibility on all sky coin nodes every single physics tick (60 times/sec).
  - During magnet activation, `get_tree().get_nodes_in_group("coins")` collects all active coin nodes across all chunks on every physics tick.
  - `get_node_or_null("../UI")` performs a node hierarchy search every physics tick.
- **Why it matters:** Scene tree queries and group allocations 60 times per second generate continuous GC garbage and unnecessary CPU overhead on mobile.
- **Recommended Fix:**
  - Cache the UI node with `@onready var ui = get_node_or_null("../UI")`.
  - Only emit a signal or call `call_group` when `is_flying` state changes (state transition, not per frame).
  - Use a dedicated `Area3D` with a larger sphere collision for the magnet pull instead of iterating through all coins in the entire scene tree.

---

### Finding 3.5: Duplicate Code Line in Power-Up Handling
- **Severity:** Low
- **Exact File & Line:** `Scripts/Player.gd`, Lines 281 & 283
  ```gdscript
  elif area.is_in_group("speed"):
      speed_boost_time_left = 8.0
      if global: global.play_sfx("magnet")
      if area.has_method("collect"): area.collect() # Line 281
      
      if area.has_method("collect"): area.collect() # Line 283 (Duplicate)
  ```
- **Explanation:** `area.collect()` is invoked twice back-to-back.
- **Why it matters:** Redundant function call.
- **Recommended Fix:** Delete line 283.

---

## 4. World Generation & Lifecycle (`Scripts/MainWorld.gd`)

### Finding 4.1: Catastrophic Chunk Spacing Mismatch (`chunk_length = 1.0`)
- **Severity:** Critical
- **Exact File & Line:** `Scripts/MainWorld.gd`, Line 6
  ```gdscript
  var chunk_length: float = 1.0 
  var chunks_ahead: int = 45
  ```
- **Explanation:**
  - `MainWorld.gd` sets `chunk_length = 1.0`. Chunks are spaced 1.0 meter apart along the Z-axis.
  - However, in `CityChunk.gd` (Line 120), the physical floor box is `Vector3(22.0, 1.0, 12.0)` (12 meters long).
  - The road mesh (`road_straight`, Line 95) is scaled along Z by `16.0`.
  - The sidewalks and grass boxes (Lines 148, 153) are 10 meters long.
- **Why it matters:**
  - Because chunks are spawned every 1.0 meter, **between 10 to 16 chunks overlap each other at any given point along the road**.
  - In a 60-chunk range (from $-15$ to $45$), there are approximately 60 overlapping road segments, 60 overlapping collision bodies, and hundreds of overlapping buildings.
  - This causes severe **Z-fighting (texture flickering)**, **physics collision snagging** (player getting stuck on box edges), and **skyrocketing draw calls** (thousands of overlapping polygons rendered redundantly).
- **Why was `chunk_length` set to 1.0?** The curve calculation in Lines 225-253 attempts to bend the road by steering 1-meter chunks. However, the assets inside the chunk were never redesigned for 1-meter slices.
- **Recommended Fix:**
  - Standardize chunk architecture: Set `chunk_length = 10.0` (or `20.0`), and align all child meshes, collision boxes, and sidewalks to match that exact chunk length.
  - For smooth curved roads, use curved chunk prefabs or a spline path rather than stacking 1-meter chunks with 16-meter meshes.

---

### Finding 4.2: Dead Day/Night Cycle with Permanent Zero Alpha for Stars & Moon
- **Severity:** High
- **Exact File & Line:** `Scripts/MainWorld.gd`, Lines 21, 99-150, 172-218
  ```gdscript
  # Lines 99-100:
  var cycle = 0.0
  is_night = false
  ```
- **Explanation:**
  - In `_process()`, `cycle` is explicitly reset to `0.0` and `is_night` is reset to `false` every frame. The declared variable `day_cycle_speed: float = 0.005` (Line 21) is never referenced anywhere in the script.
  - `var night_alpha = clamp((cycle - 0.5) * 2.5, 0.0, 1.0)` resolves to `clamp(-1.25, 0.0, 1.0) = 0.0`.
  - The alpha of `stars_mat` and `moon_mesh.material_override` is permanently set to `0.0` (100% transparent).
  - In `_create_night_sky()`, a `MultiMeshInstance3D` with **3,500 individual sphere instances** is allocated and transformed (Lines 177, 193).
  - Every frame, `stars_multi.global_position` and `moon_mesh.global_position` are updated, and procedural sky material colors, ambient lights, fog colors, and sun angles are recalculated for a static value of `cycle = 0.0`.
- **Why it matters:**
  - The feature is completely broken: day/night never transitions, and stars and moon are permanently invisible.
  - 3,500 invisible MultiMesh instances consume VRAM and draw-pass overhead on mobile GPUs.
  - Redundant math and material property updates occur every frame without any visual effect.
- **Recommended Fix:**
  - Advance `cycle` over time: `cycle = wrapf(cycle + day_cycle_speed * delta, 0.0, 1.0)`.
  - Update sky and star properties only when `cycle` changes or when transitioning between day and night phases, rather than every frame.
  - Reduce stars count on mobile from 3,500 to 200-500, or use a skybox cubemap texture.

---

### Finding 4.3: Orphaned Scenes (`DesertChunk.tscn` and `CityChunk_Cyberpunk.tscn`)
- **Severity:** High
- **Exact File & Line:** `Scripts/MainWorld.gd`, Line 3
  ```gdscript
  var chunk_scene = preload("res://CityChunk.tscn")
  ```
- **Explanation:** `MainWorld.gd` hardcodes `chunk_scene` to `CityChunk.tscn`. There is no logic or configuration anywhere in `MainWorld.gd` or `Global.gd` that selects or swaps `chunk_scene` to `DesertChunk.tscn` or `CityChunk_Cyberpunk.tscn`.
- **Why it matters:** Two entire environments (Desert and Cyberpunk), representing over 2,600 lines of procedural generation code and bespoke assets, are completely inaccessible in the game.
- **Recommended Fix:** Implement a level/theme selector in `Global.gd` and instantiate the appropriate chunk scene based on player selection or distance milestones.

---

## 5. Procedural Chunk Generation & Object Pooling (`CityChunk.gd`, `DesertChunk.gd`)

### Finding 5.1: Critical Geometry & Lane Inversion in `DesertChunk.gd`
- **Severity:** Critical
- **Exact File & Line:** `Scripts/DesertChunk.gd`, Lines 194-206 vs Lines 270, 363, 693, 707, 771, 1218
  ```gdscript
  # Lines 197 & 204: Invisible wall positions:
  left_wall.position = Vector3(-4.8, 0, -0.55)
  right_wall.position = Vector3(4.8, 0, -0.55)

  # Lines 270, 363, etc.: Lane spawn coordinates:
  var lanes = [-6.4, 0.0, 6.4]
  ```
- **Explanation:**
  - The invisible barrier walls are placed at $X = -4.8\text{m}$ and $X = +4.8\text{m}$.
  - The procedural lane positions for obstacles, cars, ramps, ground coins, and sky coins are defined as $[-6.4, 0.0, 6.4]$.
- **Why it matters:**
  - Left-lane items (at $X = -6.4\text{m}$) and right-lane items (at $X = +6.4\text{m}$) spawn **outside the collision boundaries of the road**.
  - A player attempting to collect coins or avoid obstacles in side lanes hits the invisible wall at $X = \pm 4.8\text{m}$ and cannot reach them.
  - Spawning ramps or obstacles at $X = \pm 6.4\text{m}$ places them penetrating or completely outside the playable zone.
- **Recommended Fix:** Align lanes and walls:
  - If the playable road width is 12.8m, set walls to $X = \pm 8.5\text{m}$ (as in `CityChunk.gd`).
  - Or if walls are at $\pm 4.8\text{m}$, restrict lanes to $[-3.2, 0.0, 3.2]$.

---

### Finding 5.2: Broken Object Recycling for Sky Coins in `CityChunk.gd`
- **Severity:** High
- **Exact File & Line:** `Scripts/CityChunk.gd`, Lines 342, 378-386
  ```gdscript
  # Line 342:
  elif not child.is_in_group("sky_coins"):
      child.position.x = new_lane

  # Lines 378-386:
  elif child.is_in_group("sky_coins"):
      var is_flying = false
      ...
      child.visible = is_flying
  ```
- **Explanation:**
  - When a chunk is recycled via `recycle()`, `sky_coins` nodes are excluded from having their X position set (Line 342).
  - In `_spawn_sky_coins()` (Lines 743-804), 5 sky coins are spawned with offsets along Z (`-i * 2.0`).
  - When collected, a coin is hidden and its collision shape disabled.
  - During `recycle()`, `CityChunk.gd` does **not** restore the original relative Z or Y positions of collected sky coins, and does not re-enable their collision shapes. (Contrast with `DesertChunk.gd` which uses metadata `original_y` and `original_z`).
- **Why it matters:** Once the initial batch of sky coins is collected or cycled, recycled chunks either have invisible/disabled sky coins or coins stuck at stale positions.
- **Recommended Fix:** Implement proper metadata caching for initial local offsets (`original_y`, `original_z`) and reset collision disabled states upon recycling.

---

### Finding 5.3: Material Duplication on Every Building Surface Breaks Batching
- **Severity:** Critical
- **Exact File & Line:** `Scripts/CityChunk.gd`, Lines 964-978
  ```gdscript
  func _apply_tint_recursive(node: Node, tint: Color) -> void:
      if node is MeshInstance3D:
          ...
          var new_mat = orig_mat.duplicate() as StandardMaterial3D # Line 973
          new_mat.albedo_color = orig_mat.albedo_color * tint
          mi.set_surface_override_material(i, new_mat)
  ```
- **Explanation:** Every time a building is spawned (up to 4 buildings per chunk, across 60 active chunks), `_apply_tint_recursive` traverses every mesh surface and executes `orig_mat.duplicate()`.
- **Why it matters:**
  - In Godot, duplicating materials creates unique material state objects in memory.
  - **Unique materials completely defeat draw-call batching and instancing**.
  - A single chunk with 4 buildings (each having 4-8 mesh surfaces) generates 30+ unique materials. Across 45-60 chunks, this generates over **1,500 unique material instances**, creating extreme CPU state-change overhead and draw call thrashing on mobile GPUs.
- **Recommended Fix:**
  - Use instance shader uniforms (`instance uniform vec3 tint`) as used in `DesertChunk.gd` via `set_instance_shader_parameter()`, sharing a single master shader material.
  - Or pre-create a fixed palette of 6-8 shared materials and assign them by reference without duplicating.

---

### Finding 5.4: Excessive Dynamic Lights in Procedural Chunks
- **Severity:** High
- **Exact File & Line:**
  - `Scripts/CityChunk.gd`, Lines 215-237: Spawns a `SpotLight3D` and an `OmniLight3D` for every street lamp (every 8 chunks).
  - `Scripts/CityChunk.gd`, Line 495: Spawns an `OmniLight3D` on every mossy log obstacle.
  - `Scripts/DesertChunk.gd`, Lines 134-140: Spawns an extra `DirectionalLight3D` inside chunk 0.
- **Explanation:** Over a span of 60 chunks, there can be 10-15 active `SpotLight3D` and `OmniLight3D` instances simultaneously.
- **Why it matters:** Mobile hardware (especially with Compatibility OpenGL ES 3.0 or mobile Vulkan) has strict limits on active forward lights per cluster/tile (typically 8 maximum). Exceeding this limit causes lights to pop, artifacts to appear, or major frame-rate drops.
- **Recommended Fix:**
  - Remove dynamic light sources from obstacles and collectibles. Use emissive materials with bloom/glow instead.
  - For street lights, use static baked light sprites, unshaded glow cones, or limit active dynamic lights to a maximum of 2 near the player.

---

## 6. Game State, Persistence & UI Systems (`Scripts/Global.gd`, `Scripts/UI.gd`)

### Finding 6.1: 18 Concurrent SubViewports in Hero Store Crashes Mobile GPU
- **Severity:** Critical
- **Exact File & Line:** `Scripts/UI.gd`, Lines 663-883
  ```gdscript
  for path in hero_paths: # 18 heroes
      var sv = SubViewport.new()
      sv.transparent_bg = true
      sv.own_world_3d = true
      ...
      var particles = GPUParticles3D.new()
      ...
      var light = DirectionalLight3D.new()
      ...
      var rim = DirectionalLight3D.new()
      ...
      var hero = scene.instantiate()
  ```
- **Explanation:** The hero store builds an item card for all 18 characters. For each character, it creates:
  - An independent `SubViewport`
  - An independent `World3D`
  - A `Camera3D`
  - A `GPUParticles3D` system
  - Two `DirectionalLight3D` nodes
  - A full 3D FBX character model with skeleton and animation
- **Why it matters:**
  - On Android, each active `SubViewport` allocates an off-screen framebuffer (FBO) and OpenGL/Vulkan texture target.
  - **18 simultaneous 3D viewports running particle systems and dual directional lights will instantly crash low-end to mid-range mobile GPUs** due to FBO limits, context switching, and VRAM exhaustion.
- **Recommended Fix:**
  - Replace the 18 separate viewports with a **single 3D preview stage**:
    - The store displays one 3D character in the center of the screen that rotates.
    - The user scrolls through a 2D thumbnail carousel or clicks Left/Right arrows to preview characters.
    - Only 1 character model and 1 viewport exist in memory at any time.

---

### Finding 6.2: Missing Persistence for Selected Hero
- **Severity:** Medium
- **Exact File & Line:** `Scripts/Global.gd`, Lines 45-64
  ```gdscript
  func save_game():
      var data = {
          "total_coins": total_coins,
          "high_score": high_score
      }
      file.store_var(data)
  ```
- **Explanation:** `selected_hero_path` is maintained in `Global.gd` during the session, but is completely omitted from `save_game()` and `load_game()`.
- **Why it matters:** Every time the player restarts the application on Android, their chosen character resets to the default (`res://Running2.fbx`).
- **Recommended Fix:** Include `selected_hero_path` in `save_game()` dictionary and load it in `load_game()`.

---

### Finding 6.3: Potential Coin Loss on Application Exit or Scene Reload
- **Severity:** High
- **Exact File & Line:** `Scripts/Player.gd`, Line 252; `Scripts/UI.gd`, Lines 490-494
  ```gdscript
  # Scripts/UI.gd:
  main_menu_btn.pressed.connect(func():
      get_tree().paused = false
      get_tree().reload_current_scene()
  )
  ```
- **Explanation:**
  - When collecting coins, `global.total_coins += coin_value` is updated in memory.
  - However, `global.save_game()` is **only** called in `Player.gd.die()` (Line 315).
  - If a player pauses the game and clicks "MAIN MENU" or exits the app directly from Android's multitasking view, `save_game()` is never executed.
- **Why it matters:** Players lose all coins collected during any run where they quit through the pause menu or when the app is backgrounded by Android OS.
- **Recommended Fix:**
  - Call `global.save_game()` in `UI.gd` when returning to the main menu.
  - In `Global.gd`, implement `_notification(what)` to handle `NOTIFICATION_APPLICATION_PAUSED` and `NOTIFICATION_WM_CLOSE_REQUEST` and auto-save.

---

## 7. Performance & Low-End Android Suitability

| System / Bottleneck | Current State | Mobile Impact | Low-End Android Feasibility |
| :--- | :--- | :--- | :--- |
| **Renderer** | Forward Plus (Clustered) | Vulkan desktop features, high bandwidth | **FAIL** (Driver crash or sub-15 FPS) |
| **Chunk Density** | `chunk_length = 1.0` (10-16x mesh overlap) | Catastrophic draw calls, high overdraw, Z-fighting | **FAIL** (Thermal throttling within 60s) |
| **Hero Store UI** | 18 concurrent 3D SubViewports | 18 FBOs, 36 DirLights, 18 Particle systems | **FAIL** (Out-of-memory GPU crash) |
| **Dynamic Lighting** | Real-time Spot & Omni lights per chunk | Clustered lighting limits exceeded | **POOR** (Major frame hitching) |
| **Shader Compilation** | Runtime string compilation in `_ready()` | Shader pipeline compile stutter | **POOR** (Micro-freezes during gameplay) |
| **Skinned Animations** | Full FBX skeletons on pedestrians & player | CPU matrix transformations per frame | **MODERATE** (High CPU consumption) |
| **Asset Formats** | Raw `.fbx` and uncompressed textures | Heavy disk footprint and memory | **MODERATE** (Should use `.glb` & ASTC/ETC2) |

---

## 8. Code Quality, Redundancy & Architectural Debt

### Finding 8.1: Orphaned Root Scripts and Loose Shell Scripts
- **Severity:** Low
- **Files Identified:**
  - `D:\سباق دراجات\moto-runner-3d-(4.3)\debug_anim.gd`
  - `D:\سباق دراجات\moto-runner-3d-(4.3)\inspect_bike.gd`
  - `D:\سباق دراجات\moto-runner-3d-(4.3)\measure_heroes.gd`
  - `D:\سباق دراجات\moto-runner-3d-(4.3)\print_anims.gd`
  - `D:\سباق دراجات\moto-runner-3d-(4.3)\temp_check.gd`
  - `D:\سباق دراجات\moto-runner-3d-(4.3)\test_anims.gd`
  - `fix_png.ps1`, `fix_scale.ps1`, `replace.ps1`, `replace.py`
- **Explanation:** Standalone debug scripts extending `SceneTree` left in the root directory. They are not part of the game build and should be archived or moved to a `Tools/` folder.

---

### Finding 8.2: Massive Script Duplication Between Chunks (3,920 Lines of Code)
- **Severity:** High
- **Files:** `CityChunk.gd` (1,232 lines), `CityChunk_Cyberpunk.gd` (1,130 lines), `DesertChunk.gd` (1,558 lines).
- **Explanation:** Approximately 80% of the code across these three scripts is copy-pasted:
  - Obstacle generation (`_spawn_obstacles`)
  - Collectible generation (`_spawn_collectibles`, `_randomize_smart_collectible`, `_spawn_sky_coins`)
  - Traffic generation (`_spawn_traffic`)
  - Pedestrian logic (`_spawn_pedestrians`)
  - Street lighting and tree generators
- **Why it matters:** Fixing a bug in one chunk (e.g. fixing sky coin recycling or collector coordinates) leaves the bug active in the other two chunks.
- **Recommended Fix:** Extract shared chunk behavior into a base class `BaseChunk.gd` (handling recycling, collectible pooling, and traffic tracking), and have `CityChunk.gd`, `DesertChunk.gd`, and `CyberpunkChunk.gd` inherit from it, providing only theme-specific visual spawning.

---

### Finding 8.3: Dangling Serialized Properties in Scenes
- **Severity:** Low
- **Files:**
  - `player.tscn`, Line 10: `road_limit = 0.8`
  - `main_world.tscn`, Line 54: `road_limit = 2.0`
- **Explanation:** `road_limit` was removed from `Scripts/Player.gd`, but remains serialized in `.tscn` scene files as a dangling property.
- **Recommended Fix:** Remove the dangling property from the scenes or reintroduce `road_limit` in `Player.gd` to properly clamp lateral player movement.

---

## 9. Prioritized Implementation Roadmap

Based on severity, performance impact, and dependency ordering, implementation should follow these 5 distinct phases:

### Phase 1: Core Engine & Mobile Stability (P0 - Immediate Blockers)
1. Switch `project.godot` renderer from `Forward Plus` to `gl_compatibility` (Compatibility OpenGL ES 3.0).
2. Configure mobile viewport scaling: `stretch/mode = "canvas_items"`, `stretch/aspect = "expand"`, and orientation lock.
3. Fix `CityChunk_Cyberpunk.tscn` script attachment to bind to `CityChunk_Cyberpunk.gd`.
4. Fix `load_selected_hero()` in `Player.gd`: Remove `_setup_collector()` and particle instantiations from `load_selected_hero()` and isolate them strictly in `_ready()` with duplicate guards.
5. Add `is_dead` boolean guard in `Player.gd.die()` to eliminate multiple game-over triggers and audio spam.

### Phase 2: World Generation & Geometry Normalization (P0 - Visual & Physics Integrity)
1. Correct chunk length and spacing: Normalize `chunk_length` to match asset dimensions (e.g. 10.0m or 12.0m) and eliminate the 16x chunk overlap.
2. Fix `DesertChunk.gd` lateral lane-to-wall mismatch: Align walls and lane coordinates so side lanes do not spawn outside boundaries.
3. Implement metadata restoration for sky coins in `CityChunk.gd.recycle()` to ensure collected coins reset cleanly.
4. Replace building material duplication (`orig_mat.duplicate()`) in `CityChunk.gd` with shared instance shader parameters to restore mobile draw-call batching.

### Phase 3: Mobile Input & UI Overhaul (P1 - Playability)
1. Implement touch-based mobile jump (swipe-up gesture or on-screen jump button) in `Player.gd`.
2. Connect or remove unused `GasButton` and `BrakeButton` in `UI.tscn`.
3. Overhaul the Hero Store in `UI.gd`: Replace 18 simultaneous `SubViewport` instances with a single 3D rotating stage and a 2D thumbnail selection strip.
4. Replace missing `res://Assets/Player/character_model.tscn` reference in `UI.gd` with a valid model instance.

### Phase 4: Lifecycle, Persistence & Environment Systems (P2 - Completeness)
1. Implement dynamic day/night cycle progression in `MainWorld.gd` (`cycle += day_cycle_speed * delta`) or make it a static, optimized environment preset.
2. Remove permanently invisible 3,500 MultiMesh stars or activate them properly during night phase with reduced instance count (e.g. 300).
3. Connect theme selection: Allow `MainWorld.gd` to spawn `DesertChunk.tscn` and `CityChunk_Cyberpunk.tscn` based on user selection or distance.
4. Add `selected_hero_path` to `Global.gd.save_game()` and auto-save on pause menu exit and Android lifecycle pause events.

### Phase 5: Architecture Cleanup & Asset Optimization (P3 - Polish & Maintenance)
1. Refactor `CityChunk.gd`, `DesertChunk.gd`, and `CityChunk_Cyberpunk.gd` into a shared `BaseChunk.gd` hierarchy.
2. Archive loose debug scripts (`debug_anim.gd`, `measure_heroes.gd`, `.ps1` files) into a `Tools/` subdirectory.
3. Convert raw `.fbx` character models and loose `.png` textures into optimized Godot binary meshes/GLTF (`.glb`) and compressed VRAM textures (ASTC/ETC2).
4. Supply an app icon (`res://icon.svg` or `res://icon.png`) and finalize Android package metadata in `export_presets.cfg`.

---

**End of Audit Report**
