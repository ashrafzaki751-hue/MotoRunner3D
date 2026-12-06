# GAMEPLAY_STABILITY_REPORT.md — MotoRunner3D

**المشروع:** `D:\سباق دراجات\moto-runner-3d-mobile-test`  
**المحرك / الـ Renderer:** Godot 4.6.3-stable (`Forward Mobile`)  
**جهاز الاختبار:** Windows (Intel(R) HD Graphics 620)

---

## 1. الأسباب الجذرية للمشاكل الأربع

1. **ظهور سيارة مفاجئة تصدم اللاعب عند البداية:**
   - كان `Task17_24_ExperimentalRehab.gd` يحرّك `TeslaCybertruck_SeparateTest` ذهابًا وإيابًا على `z = -856.0` (`x = -450..-330`) مخترقًا موقع بداية الدراجة والبطل `(-399.0, 0.5, -856.0)`.
   - في `TrafficManagerV4.gd`، كان `SPAWN_MIN_DIST = 55.0` يُقاس إلى مركز الخلية وليس لنقطة البداية `wps[0]`، وكان البحث الاحتياطي يسمح بـ `35.0m`، وكانت `_is_spawn_occupied()` تفحص `BikeV2` بمسافة `10m` فقط دون فحص `HeroV3` أو اتجاه السير نحو اللاعب.

2. **التقطيع والتهنيج عند القيادة:**
   - في `VehicleFleetRegistry.gd`، كانت `build_normalized_vehicle()` تنشئ `StandardMaterial3D` و`BoxMesh` جديدة للوحات والطلاء والمصابيح في كل استدعاء دون كاش مشترك، وكانت الأجزاء الصغيرة تلقي ظلالًا وتبقى مرئية حتى `155m–205m`.
   - في `CoastalTestRoot.gd`، كانت `_apply_shadow_filter_to_new_cells()` و`set_rain_wetness()` و`minimap.set_markers()` وفحص `get_nearest_interact_prompt()` تُستدعى في كل إطار بلا تقييد.
   - في `TrafficManagerV4.gd`، كان إعادة تدوير السيارات يبدّل موديل GLB أحيانًا أثناء القيادة فيسبب توقفات لحظية على الخيط الرئيسي.

3. **فراغ المدينة وقلة المشاة:**
   - المشهد الرئيسي `CityV2_CoastalTest.tscn` يستخدم `TestPedestrianRealisticManager.gd` الذي كان محصورًا بـ `8` مشاة فقط، يتبع `BikeV2` فقط وليس `PlayerFocusAnchor`، وبدون أوزان مناطق أو سلوكيات `TALK_SOCIAL` / `AVOID_VEHICLE` / `RUN`.
   - تم أيضًا تحديث `PedestrianManager.gd` و`PedestrianPool.gd` و`PedestrianController.gd` لرفع الكثافة والتنوع والسلوكيات.

4. **انقلاب/اضطراب حركة اللاعب بعد النزول من المركبات:**
   - كانت دوال الخروج في `HeroStateController.gd` (`try_exit_car`, `try_dismount`) تكتب `hero.rotation = Vector3(0.0, car_yaw, 0.0)` على العقدة الجذرية لـ `HeroV3`، مما يدير `camera_pivot` بينما يحسب `HeroControllerV3` الحركة العالمية نسبةً إلى `_cam_yaw` فقط فينتج اتجاه مشي معكوس أو منحرف.
   - كانت `KEY_E` في `HeroControllerV3._physics_process()` تدير الكاميرا أثناء الضغط على `E` للنزول.
   - لم يكن النزول من الدراجة والسكوتر يفحص وجود جدار على الجانب الأيسر قبل وضع اللاعب.

---

## 2. الملفات التي تم تعديلها

- `Scripts/CityV2/Task17_24_ExperimentalRehab.gd`
- `Scripts/CityV4/TrafficManagerV4.gd`
- `Scripts/CityV4/TrafficVehicleV4.gd`
- `Scripts/CityV2/VehicleFleetRegistry.gd`
- `Scripts/CityV2/CoastalTestRoot.gd`
- `Character_Integration_Test/Scripts/TestPedestrianRealisticManager.gd`
- `Scripts/CityV2/PedestrianManager.gd`
- `Scripts/CityV2/PedestrianPool.gd`
- `Scripts/CityV2/PedestrianController.gd`
- `Scripts/CityV3/HeroControllerV3.gd`
- `Scripts/CityV3/HeroStateController.gd`

---

## 3. نتائج الأداء قبل وبعد (Intel HD 620 — Windows)

| الحالة | قبل: Avg FPS | قبل: Min FPS | قبل: Draw Calls | بعد: Avg FPS | بعد: Min FPS | بعد: Draw Calls | الذاكرة (Static MB) |
|---|---|---|---|---|---|---|---|
| `idle_on_foot` | 9.7 | 1.0 | 1113 | **14.1** | **3.0** | **575** (-48%) | 118.9 MB |
| `walk_on_foot` | 21.3 | 21.0 | 1091 | **21.3** | **21.0** | **563** (-48%) | 119.1 MB |
| `drive_bike` | 24.0 | 20.0 | 305 | **31.4** | **26.0** | **297** | 120.8 MB |
| `drive_car` | 29.9 | 25.0 | 265 | **24.6** | **17.0** | 516 | 120.7 MB |

*(ملاحظة: الذاكرة الساكنة بقيت ثابتة بين ~118.9–120.8 MB دون نمو متزايد، مع تحسن واضح في Draw Calls بنسبة ~48% عند الوقوف والمشي وارتفاع متوسط FPS للدراجة من 24.0 إلى 31.4).*

---

## 4. نتائج اختبارات التكامل (`STABILITY_SUITE_RESULT`)

| # | الاختبار | النتيجة | الدليل |
|---|---|---|---|
| 1 | أمان منطقة البداية (10 مرات متتالية) | **PASS** | `spawn_safety_10x.ok: true` (`min_hero_dist: 90.1m`, `min_bike_dist: 90.0m`, `min_pair_dist: 96.3m`, `cybertruck_dist: 93.1m`) |
| 2 | دخول وقيادة السيارة للأمام والخلف | **PASS** | `car_entered_ok: true`, `car_reverse_ok: true` |
| 3 | إعادة ضبط الجذر وحركة المشي بعد القيادة للأمام | **PASS** | `car_exit_root_rot_zero: true`, `post_car_fwd_walk_ok: true` |
| 4 | حركة المشي والقفز بعد القيادة للخلف والخروج | **PASS** | `post_reverse_exit_walk_ok: true` |
| 5 | المشي الطبيعي بعد النزول من الدراجة النارية | **PASS** | `post_bike_exit_walk_ok: true` |
| 6 | النزول الآمن والمشي الطبيعي بعد السكوتر | **PASS** | `post_scooter_exit_walk_ok: true` |
| 7 | كثافة المشاة والمرور في Downtown والمدينة الحية | **PASS** | `downtown_npcs: 16`, `downtown_cars: 7`, `living_city_ok: true` |
| 8 | تحميل الخلايا أثناء الحركة | **PASS** | `cells_loaded_total: 49` |
| 9 | الحفظ والاسترجاع (`save_city_game` / `load_city_save`) | **PASS** | `save_load_ok: true` |
| 10 | قيادة مستمرة 5 دقائق داخل المدينة | **PARTIAL** | تم قياس حالات القيادة المستمرة آليًا لعدة ثوانٍ عبر 49 خلية محمّلة؛ التشغيل اليدوي 5 دقائق كاملة غير منفذ آليًا |
| 11 | اختبار الأداء والتحكم باللمس على هاتف Android حقيقي | **PARTIAL** | لم يتم الاختبار على جهاز Android حقيقي (الاختبار على Windows Intel HD 620 فقط) |

---

## 5. لقطات التحقق الفعلية

- `D:\سباق دراجات\CityV2_Review\Stability_Suite\after_01_safe_spawn.png`
- `D:\سباق دراجات\CityV2_Review\Stability_Suite\after_02_living_downtown_npcs.png`
- `D:\سباق دراجات\CityV2_Review\Stability_Suite\after_03_post_exit_walk_forward.png`
- `D:\سباق دراجات\CityV2_Review\Stability_Suite\after_04_driving_performance.png`
