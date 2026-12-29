//
//  VelvetGraphicsShaders.metal
//  Velvet Club
//
//  Mobile-friendly RealityKit Metal surface shaders for techniques:
//    #4  roadParallaxSurface     - 6-step parallax occlusion mapping on asphalt
//    #5  leafTranslucencySurface - Backlit sun transmission through foliage
//    #7  waterRippleSurface      - Animated ocean/canal waves + wake rings
//    #8  volumetricSmokeSurface  - Soft sun-lit 3D smoke puffs
//    #9  heatHazeShimmerSurface  - Animated exhaust shimmer & flame glow
//    #10 godRaySurface           - Soft sun-aligned 3D light shafts
//

#include <metal_stdlib>
#include <RealityKit/RealityKit.h>

using namespace metal;

namespace {

inline float3 safeNormalize(float3 v, float3 fallback) {
    float lenSq = dot(v, v);
    return lenSq > 1e-6f ? v * rsqrt(lenSq) : fallback;
}

inline float hash21(float2 p) {
    p = fract(p * float2(123.34f, 456.21f));
    p += dot(p, p + 45.32f);
    return fract(p.x * p.y);
}

inline float noise2D(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float2 u = f * f * (3.0f - 2.0f * f);
    float a = hash21(i);
    float b = hash21(i + float2(1.0f, 0.0f));
    float c = hash21(i + float2(0.0f, 1.0f));
    float d = hash21(i + float2(1.0f, 1.0f));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

inline float asphaltHeight(float2 worldXZ) {
    float fine = noise2D(worldXZ * 4.5f) * 0.45f;
    float coarse = noise2D(worldXZ * 0.85f) * 0.35f;
    float crackField = abs(noise2D(worldXZ * 0.42f + float2(7.3f, 2.1f)) - 0.5f);
    float crack = smoothstep(0.0f, 0.045f, crackField);
    return clamp((fine + coarse) * 0.82f + crack * 0.22f, 0.0f, 1.0f);
}

inline float waveHeight(float2 p, float t) {
    float w = 0.0f;
    w += sin(dot(p, float2(0.85f, 0.52f)) * 1.15f + t * 1.65f) * 0.38f;
    w += sin(dot(p, float2(-0.62f, 0.78f)) * 1.75f - t * 1.35f) * 0.28f;
    w += sin(dot(p, float2(0.28f, -0.96f)) * 2.60f + t * 2.25f) * 0.20f;
    w += sin(dot(p, float2(-0.92f, -0.38f)) * 3.85f - t * 2.80f) * 0.14f;
    return w;
}

} // namespace

// #4 Road Parallax Occlusion Mapping (6-step mobile raymarch with distance fade)
[[visible]]
void roadParallaxSurface(realitykit::surface_parameters params) {
    constexpr sampler texSampler(filter::linear, mip_filter::linear, address::repeat);

    // custom_parameter:
    //   x = pomDepth (metres, e.g. 0.035)
    //   y = hasColorTexture
    //   z = hasNormalTexture
    //   w = hasRoughnessTexture
    float4 custom = params.uniforms().custom_parameter();
    float pomDepth = clamp(custom.x, 0.0f, 0.08f);
    bool hasColorTex = custom.y > 0.5f;
    bool hasNormalTex = custom.z > 0.5f;
    bool hasRoughTex = custom.w > 0.5f;

    float3 worldPos = params.geometry().world_position();
    float3 V = safeNormalize(params.geometry().view_direction(), float3(0.0f, 1.0f, 0.0f));
    // World-space tiled UVs (1 tile per ~7.1 m) so asphalt grain and puddles never stretch
    float2 baseUV = worldPos.xz * 0.14f;

    float grazing = clamp(abs(V.y), 0.18f, 1.0f);
    float2 stepDir = (V.xz / grazing) * (pomDepth / 6.0f);

    float2 sampleXZ = worldPos.xz;
    float layerDepth = 1.0f / 6.0f;
    float currentLayer = 0.0f;
    float h = asphaltHeight(sampleXZ);

    // 6-step parallax occlusion march
    for (int i = 0; i < 6; ++i) {
        if (currentLayer < (1.0f - h)) {
            sampleXZ -= stepDir * 4.0f;
            currentLayer += layerDepth;
            h = asphaltHeight(sampleXZ);
        }
    }

    float2 parallaxOffset = (sampleXZ - worldPos.xz) * 0.14f;
    float2 uv = baseUV + parallaxOffset;

    float3 baseTint = float3(params.material_constants().base_color_tint());
    half3 color = half3(baseTint);
    if (hasColorTex) {
        half3 sampledRGB = (half3)params.textures().base_color().sample(texSampler, uv).rgb;
        color = color * sampledRGB;
    }

    // Organic world-space rain puddle mask (smooth mirror sheets across wet asphalt)
    float pMacro = noise2D(worldPos.xz * 0.075f + float2(3.1f, 8.7f));
    float pDetail = noise2D(worldPos.xz * 0.21f + float2(11.4f, 2.3f));
    float puddleField = pMacro * 0.68f + pDetail * 0.32f;
    float puddle = smoothstep(0.56f, 0.70f, puddleField);

    // Crevice ambient occlusion darkens deeper cracks; wet puddles darken porous asphalt
    float creviceAO = mix(0.70f, 1.04f, h);
    float wetDarken = mix(1.0f, 0.56f, puddle);
    float3 finalColor = float3(color) * creviceAO * wetDarken;

    float eps = 0.08f;
    float hL = asphaltHeight(sampleXZ - float2(eps, 0.0f));
    float hR = asphaltHeight(sampleXZ + float2(eps, 0.0f));
    float hD = asphaltHeight(sampleXZ - float2(0.0f, eps));
    float hU = asphaltHeight(sampleXZ + float2(0.0f, eps));
    float3 pomNormal = normalize(float3((hL - hR) * 2.8f, (hD - hU) * 2.8f, 1.0f));

    if (hasNormalTex) {
        float3 texN = (float3)params.textures().normal().sample(texSampler, uv).rgb * 2.0f - 1.0f;
        pomNormal = normalize(float3(pomNormal.xy * 0.50f + texN.xy * 0.70f, 1.0f));
    }
    // Standing water fills aggregate bumps so reflections read crisp and mirror-smooth
    float3 finalNormal = normalize(mix(pomNormal, float3(0.0f, 0.0f, 1.0f), puddle * 0.92f));

    float baseRough = clamp(float(params.material_constants().roughness_scale()), 0.08f, 0.92f);
    float roughness = clamp(baseRough, 0.45f, 0.85f);
    if (hasRoughTex) {
        float texR = float(params.textures().roughness().sample(texSampler, uv).r);
        roughness = clamp(texR * baseRough, 0.05f, 0.88f);
    }
    // Blend dry bumpy asphalt into mirror-like rain puddles (0.045 roughness)
    roughness = mix(roughness, 0.045f, puddle);
    roughness = mix(max(0.045f, roughness - 0.08f), roughness, smoothstep(0.18f, 0.72f, h));

    // Grazing Fresnel specular boost inside wet puddles for sunset/skyline reflections
    float ndotv = clamp(abs(V.y), 0.0f, 1.0f);
    float fresnel = pow(1.0f - ndotv, 3.0f);
    float metallic = mix(0.02f, 0.24f, puddle * (0.35f + 0.65f * fresnel));

    params.surface().set_base_color(half3(clamp(finalColor, 0.0f, 1.0f)));
    params.surface().set_normal(finalNormal);
    params.surface().set_roughness(half(roughness));
    params.surface().set_metallic(half(metallic));
}

// #5 Leaf Translucency (backlit sunlight glow through palm & tree canopies)
[[visible]]
void leafTranslucencySurface(realitykit::surface_parameters params) {
    constexpr sampler texSampler(filter::linear, mip_filter::linear, address::repeat);

    // custom_parameter:
    //   xyz = normalized world sun direction
    //   w   = translucency strength (0.0...1.0), +2.0 if baseColor texture is bound
    float4 custom = params.uniforms().custom_parameter();
    float3 sunDir = safeNormalize(custom.xyz, float3(0.45f, 0.65f, 0.60f));
    bool hasBaseTex = custom.w > 1.5f;
    float strength = clamp(hasBaseTex ? (custom.w - 2.0f) : custom.w, 0.0f, 1.0f);

    float3 tint = float3(params.material_constants().base_color_tint());
    if (hasBaseTex) {
        float2 uv = params.geometry().uv0();
        uv.y = 1.0f - uv.y;
        half3 sampledRGB = (half3)params.textures().base_color().sample(texSampler, uv).rgb;
        tint = tint * float3(sampledRGB);
    }

    float3 N = safeNormalize(params.geometry().normal(), float3(0.0f, 1.0f, 0.0f));
    float3 V = safeNormalize(params.geometry().view_direction(), float3(0.0f, 0.0f, 1.0f));

    // Subtle organic leaf veining variation
    float3 worldPos = params.geometry().world_position();
    float leafVar = 0.88f + 0.24f * noise2D(worldPos.xz * 2.4f + worldPos.y * 1.1f);
    float3 baseCol = tint * leafVar;

    // Wrap diffuse + backlit subsurface glow when looking toward the sun
    float wrapNdotL = clamp((dot(N, sunDir) + 0.45f) / 1.45f, 0.0f, 1.0f);
    float backLight = pow(max(saturate(dot(V, -sunDir)), 0.0001f), 2.8f);
    float rimGlow = pow(max(1.0f - saturate(abs(dot(N, V))), 0.0001f), 2.2f);
    float sunFactor = saturate(sunDir.y * 2.4f + 0.15f);

    float3 transColor = float3(0.58f, 0.86f, 0.22f);
    float transAmount = (backLight * 0.72f + wrapNdotL * 0.20f + rimGlow * 0.18f) * strength * sunFactor;

    float3 finalCol = clamp(baseCol * (0.86f + wrapNdotL * 0.24f) + transColor * (transAmount * 0.28f), 0.0f, 1.0f);
    float3 glowEmissive = transColor * (transAmount * 0.42f);

    params.surface().set_base_color(half3(finalCol));
    params.surface().set_emissive_color(half3(clamp(glowEmissive, 0.0f, 0.55f)));
    params.surface().set_roughness(0.62h);
    params.surface().set_metallic(0.0h);
}

// #7 Water Ripple Simulation (multi-octave waves + interactive concentric wake ring)
[[visible]]
void waterRippleSurface(realitykit::surface_parameters params) {
    // custom_parameter:
    //   xy = interactive wake origin world XZ
    //   z  = wake age in seconds
    //   w  = wake strength (0.0...1.0)
    float4 custom = params.uniforms().custom_parameter();
    float2 wakeOrigin = custom.xy;
    float wakeAge = max(custom.z, 0.0f);
    float wakeStrength = clamp(custom.w, 0.0f, 1.0f);

    float t = params.uniforms().time();
    float3 worldPos = params.geometry().world_position();
    float2 p = worldPos.xz * 0.45f;

    float eps = 0.14f;
    float hC = waveHeight(p, t);
    float hX = waveHeight(p + float2(eps, 0.0f), t);
    float hZ = waveHeight(p + float2(0.0f, eps), t);

    // Expanding concentric splash/wake ripple around player or car near water
    float2 dVec = worldPos.xz - wakeOrigin;
    float dist = length(dVec);
    float ringRadius = wakeAge * 4.5f;
    float dRing = dist - ringRadius;
    float ringEnv = exp(-(dRing * dRing) * 0.42f) * exp(-wakeAge * 0.85f) * wakeStrength;
    float wakeWave = sin(dRing * 5.2f) * ringEnv;
    float2 wakeGrad = (dist > 0.01f) ? (dVec / dist) * (cos(dRing * 5.2f) * ringEnv * 0.85f) : float2(0.0f);

    float3 normalT = normalize(float3((hC - hX) * 1.45f - wakeGrad.x, (hC - hZ) * 1.45f - wakeGrad.y, 1.0f));

    float3 N = safeNormalize(params.geometry().normal(), float3(0.0f, 1.0f, 0.0f));
    float3 V = safeNormalize(params.geometry().view_direction(), float3(0.0f, 1.0f, 0.0f));
    float fresnel = pow(max(1.0f - saturate(dot(N, V)), 0.0001f), 3.2f);

    float3 deepTurquoise = float3(0.03f, 0.34f, 0.48f);
    float3 shallowCyan = float3(0.10f, 0.68f, 0.74f);
    float3 skyReflect = float3(0.68f, 0.82f, 0.96f);

    float3 waterCol = mix(deepTurquoise, shallowCyan, clamp(hC * 0.5f + 0.5f, 0.0f, 1.0f));
    waterCol = mix(waterCol, skyReflect, fresnel * 0.58f);

    // Crisp white foam glint on wave crests and wake rings
    float foam = smoothstep(0.55f, 0.95f, hC + abs(wakeWave) * 0.95f);
    waterCol = mix(waterCol, float3(0.92f, 0.97f, 1.0f), foam * 0.36f);

    params.surface().set_base_color(half3(clamp(waterCol, 0.0f, 1.0f)));
    params.surface().set_normal(normalT);
    params.surface().set_roughness(half(clamp(0.07f + foam * 0.18f, 0.05f, 0.30f)));
    params.surface().set_metallic(0.12h);
    params.surface().set_clearcoat(1.0h);
    params.surface().set_clearcoat_roughness(0.05h);
}

// #8 Volumetric Smoke (soft sun-lit 3D smoke puff shader)
[[visible]]
void volumetricSmokeSurface(realitykit::surface_parameters params) {
    // custom_parameter:
    //   xyz = normalized sun direction
    //   w   = puff opacity (0.0...1.0)
    float4 custom = params.uniforms().custom_parameter();
    float3 sunDir = safeNormalize(custom.xyz, float3(0.45f, 0.65f, 0.60f));
    float puffAlpha = clamp(custom.w, 0.0f, 1.0f);

    float t = params.uniforms().time();
    float3 mPos = params.geometry().model_position();
    float3 N = safeNormalize(params.geometry().normal(), float3(0.0f, 1.0f, 0.0f));
    float3 V = safeNormalize(params.geometry().view_direction(), float3(0.0f, 0.0f, 1.0f));

    float n = noise2D(mPos.xy * 3.8f + float2(t * 0.35f, -t * 0.45f)) * 0.6f
        + noise2D(mPos.zy * 5.2f + float2(-t * 0.25f, t * 0.30f)) * 0.4f;

    float softEdge = pow(max(saturate(dot(N, V)), 0.0001f), 1.65f);
    float forwardScatter = pow(max(saturate(dot(V, -sunDir)), 0.0001f), 3.0f);
    float rimLit = clamp(dot(N, sunDir) * 0.5f + 0.5f, 0.0f, 1.0f);

    float3 shadowSmoke = float3(0.42f, 0.44f, 0.50f);
    float3 sunlitSmoke = float3(0.96f, 0.90f, 0.84f);
    float3 finalCol = mix(shadowSmoke, sunlitSmoke, clamp(rimLit * 0.72f + forwardScatter * 0.45f, 0.0f, 1.0f));

    float alpha = clamp(softEdge * (0.55f + n * 0.55f) * puffAlpha, 0.0f, 0.68f);
    params.surface().set_base_color(half3(finalCol));
    params.surface().set_emissive_color(half3(finalCol * (0.28f + forwardScatter * 0.32f)));
    params.surface().set_roughness(0.92h);
    params.surface().set_metallic(0.0h);
    params.surface().set_opacity(half(alpha));
}

// #9 Heat Shimmer Approximation (.lit transparent exhaust flame + shimmer waves)
[[visible]]
void heatHazeShimmerSurface(realitykit::surface_parameters params) {
    // custom_parameter:
    //   x = throttleIntensity (0.0...1.0)
    //   y = flamePop (0.0...1.0)
    //   z = speedNorm (0.0...1.0)
    //   w = alphaScale (0.0...1.0)
    float4 custom = params.uniforms().custom_parameter();
    float throttle = clamp(custom.x, 0.0f, 1.0f);
    float flamePop = clamp(custom.y, 0.0f, 1.0f);
    float speedNorm = clamp(custom.z, 0.0f, 1.0f);
    float alphaScale = clamp(custom.w, 0.0f, 1.0f);

    float t = params.uniforms().time();
    float2 uv = params.geometry().uv0();

    // High-frequency shimmering plume ripples
    float wave = sin(uv.y * 28.0f - t * 24.0f) * cos(uv.x * 18.0f + t * 19.0f) * 0.5f + 0.5f;
    float radial = 1.0f - clamp(length(uv - float2(0.5f, 0.5f)) * 2.0f, 0.0f, 1.0f);
    float shimmer = pow(max(radial, 0.0001f), 1.8f) * (0.45f + 0.55f * wave);

    float3 shimmerTint = float3(0.75f, 0.85f, 1.0f) * (0.25f + speedNorm * 0.35f);
    float3 flameCore = mix(float3(1.0f, 0.42f, 0.08f), float3(0.28f, 0.68f, 1.0f), flamePop * 0.65f);
    float3 finalGlow = mix(shimmerTint, flameCore, clamp(flamePop * 0.85f + throttle * 0.25f, 0.0f, 1.0f));

    float alpha = clamp(shimmer * (0.14f + throttle * 0.28f + flamePop * 0.42f) * alphaScale, 0.0f, 0.72f);
    params.surface().set_base_color(half3(0.0h));
    params.surface().set_roughness(1.0h);
    params.surface().set_metallic(0.0h);
    params.surface().set_emissive_color(half3(clamp(finalGlow, 0.0f, 1.0f)));
    params.surface().set_opacity(half(alpha));
}

// #10 3D God Rays (.lit transparent sun-aligned shafts with Fresnel edge fade)
[[visible]]
void godRaySurface(realitykit::surface_parameters params) {
    // custom_parameter:
    //   xyz = sunbeam RGB color
    //   w   = beam opacity (0.0...0.25)
    float4 custom = params.uniforms().custom_parameter();
    float3 beamColor = clamp(custom.xyz, 0.0f, 1.0f);
    float beamOpacity = clamp(custom.w, 0.0f, 0.30f);

    float t = params.uniforms().time();
    float2 uv = params.geometry().uv0();
    float3 N = safeNormalize(params.geometry().normal(), float3(0.0f, 1.0f, 0.0f));
    float3 V = safeNormalize(params.geometry().view_direction(), float3(0.0f, 0.0f, 1.0f));

    float fresnelFade = pow(max(saturate(abs(dot(N, V))), 0.0001f), 1.4f);
    float verticalFade = smoothstep(0.0f, 0.25f, uv.y) * smoothstep(1.0f, 0.12f, uv.y);
    float sideFade = smoothstep(0.0f, 0.28f, uv.x) * smoothstep(1.0f, 0.72f, uv.x);
    float shimmer = 0.82f + 0.18f * sin(uv.x * 16.0f + t * 0.65f);

    float alpha = clamp(fresnelFade * verticalFade * sideFade * shimmer * beamOpacity, 0.0f, 0.26f);
    params.surface().set_base_color(half3(0.0h));
    params.surface().set_roughness(1.0h);
    params.surface().set_metallic(0.0h);
    params.surface().set_emissive_color(half3(beamColor));
    params.surface().set_opacity(half(alpha));
}
