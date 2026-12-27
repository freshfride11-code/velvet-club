# Mobile Graphics Upgrade: All 11 Techniques (RealityKit iOS 26.0)

Built on **Velvet City** commit `89410e9` (`Velvet Club.xcodeproj`, native iOS SwiftUI + RealityKit `RealityView`, Swift 6, iOS 26.0 deployment target).

All **11 techniques** are implemented, defaulted **ON**, and individually toggleable live inside **Menu > Graphics**, with an **All Off** baseline preset and live **On-Screen FPS / ms Overlay** for real-iPhone benchmarking.

## Technique Matrix

| # | Technique | Support in `RealityView` | Default | Implementation |
|---|---|---|---|---|
| 1 | Photoscanned assets | Supported (USDZ) | ON | Loads drop-in CC0 scans (`scan-rock-01.usdz`, `scan-tree-01.usdz`) when present, else existing licensed `Assets3D/` park rocks/palms/oaks, plus hero car aero kit (`heroAeroKit`) |
| 2 | Clearcoat flake shader | Supported | ON | `clearcoatFlakeSurface` Metal shader (`ClearcoatFlake.metal`), pure-ALU 3D metallic micro-flakes anchored in `model_position()` |
| 3 | Dynamic reflections | Partial | ON | Analytical horizon/neon Fresnel reflection in `clearcoatFlakeSurface` + synthesized day/golden/night `DynamicIBLProbes` (CoreGraphics equirectangular `EnvironmentResource`) |
| 4 | Parallax occlusion mapping | Supported | ON | `roadParallaxSurface` Metal shader (`VelvetGraphicsShaders.metal`), 6-step mobile raymarch over procedural asphalt bump/crack heightfield |
| 5 | Leaf translucency | Supported | ON | `leafTranslucencySurface` Metal shader, wrap diffuse + backlit sun transmission driven by live `cityEnvironment.sunDirection` |
| 6 | Cascaded shadow maps | Partial | ON | Dynamic car/player-focused `sunLight` shadow tracking in `CityEnvironment` + soft contact shadow plates beneath owned and showroom cars |
| 7 | Ripple simulation | Supported | ON | `waterRippleSurface` Metal shader (4 wave octaves + expanding concentric wake ring) + interactive splash droplet pool near canal/ocean |
| 8 | Volumetric smoke | Partial | ON | Pre-allocated 18-puff `ModelEntity` pool with `volumetricSmokeSurface` (soft spherical edge falloff + Henyey-Greenstein sun forward-scattering) |
| 9 | Heat haze distortion | Approximation | ON | `heatHazeShimmerSurface` unlit transparent exhaust shimmer quads + pulsed flame cones behind the owned car (no scene grab-pass in `RealityView`) |
| 10 | God rays | Partial | ON | 6 sun-aligned 3D light-shaft planes with `godRaySurface` (Fresnel edge fade, strongest at Golden Hour, hidden indoors/at night) |
| 11 | Per-object motion blur | Approximation | ON | 4 translucent spinning wheel-hub blur discs above 22 km/h + peripheral `SpeedBlurOverlay` radial streaks above 35 km/h (center car stays sharp) |

## Files Added (`Velvet Club/Graphics/`)

- `GraphicsSettings.swift`: `GraphicsEffect`, `GraphicsQualityConfig` (all 11 default `true`, `allOff` preset turns all 11 `false`), `GraphicsQualityStore` (`velvetcity.graphics.quality.v2`)
- `GraphicsSettingsView.swift`: Live benchmark card (`FPS / cap`, `ms`, `X/11 FX`, On-Screen FPS Overlay toggle), `All Off` / `All On` / `Default` presets, and individual toggles for all 11 techniques
- `ClearcoatFlake.metal`: Metal shader for `#2 Clearcoat Flake` and `#3 Dynamic Fresnel Reflections`
- `VelvetGraphicsShaders.metal`: Metal shaders for `#4 roadParallaxSurface`, `#5 leafTranslucencySurface`, `#7 waterRippleSurface`, `#8 volumetricSmokeSurface`, `#9 heatHazeShimmerSurface`, `#10 godRaySurface`
- `CarPaintShader.swift`: Non-compounding car paint material upgrader with native clearcoat fallback
- `WorldSurfaceShaders.swift`: Non-compounding world surface shader manager + `DynamicIBLProbes`
- `RacingEffectsSystem.swift`: Runtime coordinator for `#1` scenic props/hero aero, `#6` contact shadows, `#7` splashes/wake, `#8` smoke pool, `#9` exhaust shimmer/flames, `#10` god rays, and `#11` wheel blur discs

## Files Modified

- `Velvet Club/RenderPolish.swift`
- `Velvet Club/PlayerCar.swift`
- `Velvet Club/TrafficSystem.swift`
- `Velvet Club/CityEnvironment.swift`
- `Velvet Club/CityChunkStreamer.swift`
- `Velvet Club/CityHUDViews.swift`
- `Velvet Club/ContentView.swift`
- `Velvet Club/GameViewModel.swift`

*(Zero `project.pbxproj` edits needed: `Velvet Club/Graphics/` is compiled automatically by `PBXFileSystemSynchronizedRootGroup`.)*

## Adding Optional CC0 Photoscanned USDZ Assets

No unlicensed assets were added. To drop in your own licensed/CC0 mobile-decimated scans (1K-2K textures), place them inside `Velvet Club/Assets3D/` with these names and `RacingEffectsSystem` will load them automatically:
- `scan-rock-01.usdz` (replaces `park-boulder-garden`)
- `scan-tree-01.usdz` (replaces hero roadside palms/oaks)

## Real-iPhone Benchmarking Procedure

1. Build and install on your iPhone from Xcode / macOS runner.
2. Go to **Velvet Street**, open **Menu > Graphics**, and turn **On-Screen FPS Overlay** **ON**.
3. Tap **All Off** to record baseline `FPS` and `ms`.
4. Toggle each effect (`#1` through `#11`) **ON** one at a time while standing near the showroom and driving along the canal/boulevard, noting the FPS delta.
5. Keep any effect that fits your frame-rate target enabled; preferences persist automatically in `UserDefaults`.

## Known Limitations

- Verified statically on Linux without Xcode/`swiftc`/`metal` compilers. Actual Metal compilation, shader visuals, transparency sorting (especially `#10` god rays and `#8` smoke), and real-device FPS measurements must be confirmed on a macOS build and iPhone.
- SwiftUI `RealityView` does not expose scene color grab-passes, depth buffers, velocity buffers, runtime reflection capture cameras, or custom shadow cascade splits; techniques `#3`, `#6`, `#9`, `#10`, and `#11` therefore use the engine-compatible approaches documented above.
