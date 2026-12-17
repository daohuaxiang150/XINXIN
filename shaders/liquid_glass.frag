#version 460 core

#include <flutter/runtime_effect.glsl>

// Set automatically by Flutter Impeller for ImageFilter.shader (texture size in physical px).
uniform vec2 u_size;

// Widget global screen rect in physical pixels: (left, top, width, height).
uniform vec4 u_rect;

// Optical parameters in physical pixels:
// x = cornerRadiusPx, y = bezelWidthPx, z = refractStrengthPx, w = chromaticDispersion (0..0.24).
uniform vec4 u_optics;

// Glass body tint RGBA (non-premultiplied RGB, alpha in [0, 1]).
uniform vec4 u_tint;

// Touch & lighting:
// x = pointerNormX (0..1), y = pointerNormY (0..1), z = pointerIntensity (0..1), w = specularStrength (0..1.6).
uniform vec4 u_interaction;

// Theme optical tuning:
// x = isLight (0.0 dark, 1.0 light), y = saturationBoost, z = bottomShadeStrength, w = rimBoost.
uniform vec4 u_theme;

// Bound automatically by Flutter Impeller for ImageFilter.shader.
uniform sampler2D u_texture_input;

out vec4 frag_color;

vec4 sampleRaw(vec2 px) {
  vec2 safeSize = max(u_size, vec2(1.0));
  vec2 uv = clamp(px / safeSize, vec2(0.002), vec2(0.998));
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif
  return texture(u_texture_input, uv);
}

// Safely resolves a backdrop sample against transparent black subpass padding
// without paying an extra fallback fetch when the sample is already opaque.
vec3 resolveSample(vec4 c, vec2 originPx, inout bool hasBase, inout vec3 baseRgb) {
  if (c.a >= 0.995) {
    return c.rgb;
  }
  if (!hasBase) {
    vec4 baseRaw = sampleRaw(originPx);
    baseRgb = baseRaw.a > 0.01
        ? clamp(baseRaw.rgb / max(baseRaw.a, 0.01), 0.0, 1.0)
        : u_tint.rgb;
    hasBase = true;
  }
  if (c.a <= 0.005) {
    return baseRgb;
  }
  vec3 unpremul = clamp(c.rgb / c.a, 0.0, 1.0);
  return mix(baseRgb, unpremul, smoothstep(0.05, 0.95, c.a));
}

void main() {
  vec2 px = FlutterFragCoord().xy;

  vec2 rectOrigin = u_rect.xy;
  vec2 rectSize = max(u_rect.zw, vec2(1.0));
  vec2 halfSize = rectSize * 0.5;
  vec2 local = px - rectOrigin;
  vec2 p = local - halfSize;

  float minHalf = min(halfSize.x, halfSize.y);
  float radius = clamp(u_optics.x, 1.0, minHalf);

  // Rounded-rectangle signed distance field & outward unit normal.
  vec2 q = abs(p) - (halfSize - vec2(radius));
  vec2 s = vec2(p.x < 0.0 ? -1.0 : 1.0, p.y < 0.0 ? -1.0 : 1.0);
  float dist;
  vec2 normal;
  if (q.x > 0.0 && q.y > 0.0) {
    float qLen = max(length(q), 0.0001);
    dist = qLen - radius;
    normal = (q / qLen) * s;
  } else if (q.x > q.y) {
    dist = q.x - radius;
    normal = vec2(s.x, 0.0);
  } else {
    dist = q.y - radius;
    normal = vec2(0.0, s.y);
  }

  // Distance inward from the outer glass outline.
  float inside = max(0.0, -dist);
  float bezel = clamp(u_optics.y, 4.0, minHalf * 0.85);
  float t = clamp(1.0 - inside / bezel, 0.0, 1.0);

  // iOS 26 convex crystal lens curvature: clear flat center, steep optical
  // bend and edge compression along the rim bevel.
  float smoothT = t * t * (3.0 - 2.0 * t);
  float bend = pow(smoothT, 1.32);
  float edgeCaustic = pow(smoothT, 2.75);

  float refractPx = u_optics.z;
  vec2 rimShift = -normal * (bend + edgeCaustic * 0.45) * refractPx;

  // Subtle convex water-drop magnification across the body.
  vec2 normPos = clamp(p / max(halfSize, vec2(1.0)), vec2(-1.0), vec2(1.0));
  vec2 bodyShift = -normPos * (refractPx * 0.16);

  // Real-time finger-tracked specular & soft jelly lens bulge.
  float pressAmt = clamp(u_interaction.z, 0.0, 1.0);
  vec2 touchShift = vec2(0.0);
  float touchSpot = 0.0;
  if (pressAmt > 0.001) {
    vec2 touchPx = rectOrigin + u_interaction.xy * rectSize;
    vec2 toTouch = px - touchPx;
    float touchRadius = max(min(rectSize.x, rectSize.y) * 0.88, 68.0);
    float dNorm = length(toTouch) / touchRadius;
    float bulge = exp(-dNorm * dNorm * 2.5) * pressAmt;
    touchShift = -normalize(toTouch + vec2(0.0001)) * bulge * (refractPx * 0.40);
    touchSpot = exp(-dNorm * dNorm * 4.2) * pressAmt;
  }

  vec2 shift = rimShift + bodyShift + touchShift;

  // Performance-optimized sampling:
  // - Flat card center (bend == 0) uses 1 texture fetch instead of 4 (-75% bandwidth).
  // - Curved bezel rim runs full prismatic R/G/B dispersion with lazy alpha fallback.
  bool hasBase = false;
  vec3 baseRgb = u_tint.rgb;
  vec3 cG = resolveSample(sampleRaw(px + shift), px, hasBase, baseRgb);

  float disp = clamp(u_optics.w, 0.0, 0.24) * bend;
  vec3 refracted;
  if (disp > 0.003) {
    vec3 cR = resolveSample(sampleRaw(px + shift * (1.0 + disp)), px, hasBase, baseRgb);
    vec3 cB = resolveSample(sampleRaw(px + shift * (1.0 - disp)), px, hasBase, baseRgb);
    refracted = vec3(cR.r, cG.g, cB.b);
  } else {
    refracted = cG;
  }

  float isLight = clamp(u_theme.x, 0.0, 1.0);
  float satBoost = max(1.0, u_theme.y);

  // Luminous vibrancy boost so gradients, scrolled text, and video stay vivid
  // and crystal-clear instead of washing out into milky haze.
  float luma = dot(refracted, vec3(0.2126, 0.7152, 0.0722));
  refracted = mix(vec3(luma), refracted, satBoost);

  // Subtle internal refraction caustic lift along the curved rim (no milky wash).
  vec3 darkRimLift = vec3(0.032, 0.044, 0.052);
  vec3 lightRimLift = vec3(0.035, 0.040, 0.046);
  refracted += mix(darkRimLift, lightRimLift, isLight) * (bend * 0.35 + edgeCaustic * 0.65);

  // Apply crystal-clear glass tint.
  vec3 color = mix(refracted, u_tint.rgb, clamp(u_tint.a, 0.0, 1.0));

  // Two-layer specular rim light: razor-sharp outer crystal edge + tight inner bevel.
  float sharpRim = smoothstep(max(2.4, bezel * 0.085), 0.0, inside);
  float softBevel = smoothstep(bezel * 0.24, 0.0, inside) * (1.0 - sharpRim * 0.55);

  vec2 lightDir = normalize(vec2(-0.62, -0.78));
  float upperLeft = pow(max(0.0, dot(normal, lightDir)), 1.50);
  float lowerRight = pow(max(0.0, dot(normal, -lightDir)), 1.95) * 0.62;

  float sharpSpec = (0.28 + 0.72 * upperLeft + lowerRight) * sharpRim;
  float bevelGlow = (0.06 + 0.50 * upperLeft + lowerRight * 0.38) * softBevel;

  // Whisper-thin top surface sheen & subtle bottom depth shadow (0 in light mode).
  float normY = clamp(local.y / rectSize.y, 0.0, 1.0);
  float topSheen = exp(-normY * mix(5.8, 5.4, isLight)) * mix(0.035, 0.060, isLight);
  float bottomShadow = smoothstep(0.76, 1.0, normY) * clamp(u_theme.z, 0.0, 0.22);
  color *= (1.0 - bottomShadow);

  float spec = max(0.0, u_interaction.w);
  float rimBoost = max(0.5, u_theme.w);
  vec3 darkSpecTint = mix(vec3(0.92, 0.96, 1.0), vec3(0.78, 0.98, 0.92), upperLeft * 0.40);
  vec3 specTint = mix(darkSpecTint, vec3(1.0), isLight);
  float totalRimLight = (sharpSpec * mix(0.42, 0.56, isLight) + bevelGlow * mix(0.06, 0.085, isLight)) * rimBoost;
  color += specTint * (totalRimLight + topSheen) * spec;

  // Dynamic finger-tracked specular hotspot.
  vec3 touchTint = mix(vec3(0.86, 0.98, 0.94), vec3(1.0), isLight);
  color += touchTint * touchSpot * mix(0.18, 0.25, isLight) * spec;

  frag_color = vec4(clamp(color, 0.0, 1.0), 1.0);
}
