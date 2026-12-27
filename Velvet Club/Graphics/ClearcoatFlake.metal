//
//  ClearcoatFlake.metal
//  Velvet Club
//
//  Techniques #2 (Clearcoat Flake Shader) and #3 (Dynamic Fresnel Reflections)
//  for RealityKit CustomMaterial (.clearcoat lighting model).
//  Pure ALU hashing and analytical horizon/neon mirroring with zero extra
//  texture fetches so cars stay fast on mobile.
//

#include <metal_stdlib>
#include <RealityKit/RealityKit.h>

using namespace metal;

namespace {

inline float3 safeNormalize(float3 v, float3 fallback) {
    float lenSq = dot(v, v);
    return lenSq > 1e-6f ? v * rsqrt(lenSq) : fallback;
}

inline float3 hash33(float3 p) {
    p = fract(p * float3(0.1031f, 0.1030f, 0.0973f));
    p += dot(p, p.yxz + 33.33f);
    return fract((p.xxy + p.yxx) * p.zyx);
}

inline float2 sampleFlakeLayer(float3 modelPos, float scale, float densityCutoff) {
    float3 cell = floor(modelPos * scale);
    float3 h = hash33(cell);
    float mask = smoothstep(densityCutoff, 0.99f, h.z);
    return (h.xy * 2.0f - 1.0f) * mask;
}

inline float3 evaluateDynamicHorizonReflection(float3 reflDir) {
    float up = clamp(reflDir.y, -1.0f, 1.0f);
    float3 groundDark = float3(0.06f, 0.06f, 0.08f);
    float3 horizonGold = float3(1.00f, 0.66f, 0.34f);
    float3 skyZenith = float3(0.20f, 0.44f, 0.78f);

    float3 envColor = up >= 0.0f
        ? mix(horizonGold, skyZenith, pow(max(up, 0.0001f), 0.62f))
        : mix(horizonGold * 0.48f, groundDark, clamp(-up * 2.6f, 0.0f, 1.0f));

    // Subtle Miami boulevard magenta and cyan neon bands along the horizon
    float horizonBand = exp(-abs(up) * 8.5f);
    float magentaSide = smoothstep(0.15f, 0.95f, reflDir.x);
    float cyanSide = smoothstep(0.15f, 0.95f, -reflDir.x);
    float3 neonGlow = float3(0.95f, 0.24f, 0.62f) * magentaSide
        + float3(0.14f, 0.88f, 0.96f) * cyanSide;
    return envColor + neonGlow * (horizonBand * 0.24f);
}

} // namespace

[[visible]]
void clearcoatFlakeSurface(realitykit::surface_parameters params) {
    constexpr sampler colorSampler(filter::linear, mip_filter::linear, address::repeat);

    // custom_parameter:
    //   x = flakeStrength (0.0...1.0)
    //   y = flakeScale (model-space cells per metre)
    //   z = bitmask: +1.0 = hasBaseColorTexture, +2.0 = dynamicReflectionsEnabled
    //   w = sparkleBoost (metallic sheen lift on bright flakes)
    float4 custom = params.uniforms().custom_parameter();
    float flakeStrength = clamp(custom.x, 0.0f, 1.0f);
    float flakeScale = max(custom.y, 40.0f);
    float flags = floor(custom.z + 0.5f);
    bool hasBaseTex = fmod(flags, 2.0f) > 0.5f;
    bool dynamicRefl = flags >= 1.5f;
    float sparkleBoost = clamp(custom.w, 0.0f, 1.0f);

    float3 tintF = float3(params.material_constants().base_color_tint());
    half3 baseColor = half3(tintF);
    if (hasBaseTex) {
        float2 uv = params.geometry().uv0();
        uv.y = 1.0f - uv.y;
        half3 sampledRGB = (half3)params.textures().base_color().sample(colorSampler, uv).rgb;
        baseColor = baseColor * sampledRGB;
    }

    float baseRoughness = clamp(float(params.material_constants().roughness_scale()), 0.12f, 0.48f);
    float baseMetallic = clamp(float(params.material_constants().metallic_scale()), 0.35f, 0.94f);

    float3 modelPos = params.geometry().model_position();
    float2 fineTilt = sampleFlakeLayer(modelPos, flakeScale, 0.68f);
    float2 coarseTilt = sampleFlakeLayer(modelPos + float3(0.37f, 0.71f, 0.19f), flakeScale * 0.52f, 0.74f);
    float2 flakeNormalXY = (fineTilt * 0.65f + coarseTilt * 0.35f) * (0.28f * flakeStrength);

    float3 N = safeNormalize(params.geometry().normal(), float3(0.0f, 1.0f, 0.0f));
    float3 V = safeNormalize(params.geometry().view_direction(), float3(0.0f, 0.0f, 1.0f));
    float ndotv = saturate(dot(N, V));

    float flakeEnergy = clamp(length(flakeNormalXY) * 4.5f, 0.0f, 1.0f);
    float glint = pow(max(ndotv, 0.0001f), 1.6f) * flakeEnergy;
    float fresnel = pow(max(1.0f - ndotv, 0.0001f), 3.0f);

    // Metallic flop + sparkle
    float3 flopColor = mix(float3(baseColor) * 0.84f, float3(baseColor) * 1.08f, ndotv);
    float3 sparkleTint = mix(float3(baseColor), float3(1.0f), 0.58f);
    float3 litBase = flopColor + sparkleTint * (glint * sparkleBoost * flakeStrength * 0.42f);

    // #3 Dynamic world-horizon & neon Fresnel reflection sheen on car panels
    float3 reflEmissive = float3(0.0f);
    if (dynamicRefl) {
        float3 R = reflect(-V, N);
        float3 envMirror = evaluateDynamicHorizonReflection(R);
        float mirrorWeight = clamp(0.08f + fresnel * 0.52f, 0.0f, 0.62f);
        litBase = mix(litBase, envMirror, mirrorWeight * 0.24f);
        reflEmissive = envMirror * (mirrorWeight * 0.20f);
    } else {
        litBase = mix(litBase, litBase * 0.90f, fresnel * 0.30f);
    }

    params.surface().set_base_color(half3(clamp(litBase, 0.0f, 1.0f)));
    params.surface().set_normal(normalize(float3(flakeNormalXY.x, flakeNormalXY.y, 1.0f)));
    params.surface().set_roughness(half(clamp(baseRoughness - glint * 0.08f - (dynamicRefl ? 0.04f : 0.0f), 0.08f, 0.42f)));
    params.surface().set_metallic(half(clamp(baseMetallic + glint * 0.25f + (dynamicRefl ? 0.10f : 0.0f), 0.48f, 0.96f)));
    params.surface().set_clearcoat(1.0h);
    params.surface().set_clearcoat_roughness(half(dynamicRefl ? 0.03f : 0.05f));
    if (dynamicRefl) {
        params.surface().set_emissive_color(half3(clamp(reflEmissive, 0.0f, 0.35f)));
    }
}
