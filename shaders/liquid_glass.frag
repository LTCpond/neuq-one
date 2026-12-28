#include <flutter/runtime_effect.glsl>

// Required by ui.ImageFilter.shader: slot 0-1 is vec2 (bound texture size).
uniform vec2 u_size;
// Slot 2: Corner radius in physical pixels.
uniform float u_radius;
// Slot 3: Convex meniscus edge refraction strength in physical pixels.
uniform float u_refract;
// Slot 4: Spectral chromatic dispersion strength in physical pixels.
uniform float u_chroma;
// Slot 5: Optical micro-blur radius in physical pixels (0..2px for liquid glass).
uniform float u_blur;
// Slot 6: Subtle convex center magnification relative to the widget's own center.
uniform float u_zoom;
// Slot 7: Saturation multiplier (>1.0 keeps refracted colors vivid and liquid).
uniform float u_saturation;
// Slot 8: 0.0 for light glass, 1.0 for dark glass.
uniform float u_is_dark;
// Slots 9-12: Widget bounding rect in physical pixels (left, top, width, height).
uniform float u_rect_x;
uniform float u_rect_y;
uniform float u_rect_w;
uniform float u_rect_h;
// Slot 13: 0.0 = floating bar glass, 1.0 = active capsule lens (7-band spectral).
uniform float u_lens_mode;
// Slot 14: 0.0..1.0 active press/glide bloom factor.
uniform float u_press;
// Slot 15: Device pixel ratio for resolution-independent bevel & rim AA.
uniform float u_dpr;

uniform sampler2D u_texture_input;

out vec4 frag_color;

const vec3 kLuma = vec3(0.2126, 0.7152, 0.0722);

float sdRoundedBox(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + vec2(r);
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

// Analytical outward unit normal of a rounded rectangle SDF (1x cost vs 4x finite diff).
vec2 gradRoundedBox(vec2 p, vec2 b, float r) {
  vec2 s = vec2(p.x < 0.0 ? -1.0 : 1.0, p.y < 0.0 ? -1.0 : 1.0);
  vec2 q = abs(p) - b + vec2(r);
  if (q.x > 0.0 || q.y > 0.0) {
    vec2 m = max(q, vec2(0.0));
    float len = length(m);
    return len > 1e-5 ? s * (m / len) : vec2(s.x, 0.0);
  }
  return q.x > q.y ? vec2(s.x, 0.0) : vec2(0.0, s.y);
}

vec4 sampleBackdrop(vec2 screenUv) {
  vec2 tUv = clamp(screenUv, vec2(0.002), vec2(0.998));
#ifdef IMPELLER_TARGET_OPENGLES
  tUv.y = 1.0 - tUv.y;
#endif
  return texture(u_texture_input, tUv);
}

vec3 sampleBlurred(vec2 uv, vec2 texel, float blurPx) {
  if (blurPx <= 0.35) {
    return sampleBackdrop(uv).rgb;
  }

  vec3 acc = sampleBackdrop(uv).rgb * 0.24;
  // Smooth 8-tap circular optical micro-blur kernel.
  vec2 o1 = texel * blurPx;
  const float diag = 0.70710678;
  acc += sampleBackdrop(uv + vec2(o1.x, 0.0)).rgb * 0.095;
  acc += sampleBackdrop(uv - vec2(o1.x, 0.0)).rgb * 0.095;
  acc += sampleBackdrop(uv + vec2(0.0, o1.y)).rgb * 0.095;
  acc += sampleBackdrop(uv - vec2(0.0, o1.y)).rgb * 0.095;
  acc += sampleBackdrop(uv + vec2(o1.x, o1.y) * diag).rgb * 0.095;
  acc += sampleBackdrop(uv + vec2(-o1.x, o1.y) * diag).rgb * 0.095;
  acc += sampleBackdrop(uv + vec2(o1.x, -o1.y) * diag).rgb * 0.095;
  acc += sampleBackdrop(uv + vec2(-o1.x, -o1.y) * diag).rgb * 0.095;
  return acc;
}

// Energy-conserving 7-band spectral sampling (R, O, Y, G, C, B, V) whose
// channel weights sum strictly to (1.0, 1.0, 1.0) so neutral whites stay pure.
vec3 sampleSpectral7(vec2 baseUv, vec2 dispUv) {
  vec3 c0 = sampleBackdrop(baseUv + dispUv).rgb;
  vec3 c1 = sampleBackdrop(baseUv + dispUv * 0.6666667).rgb;
  vec3 c2 = sampleBackdrop(baseUv + dispUv * 0.3333333).rgb;
  vec3 c3 = sampleBackdrop(baseUv).rgb;
  vec3 c4 = sampleBackdrop(baseUv - dispUv * 0.3333333).rgb;
  vec3 c5 = sampleBackdrop(baseUv - dispUv * 0.6666667).rgb;
  vec3 c6 = sampleBackdrop(baseUv - dispUv).rgb;

  float r = c0.r * 0.30 + c1.r * 0.30 + c2.r * 0.30 + c6.r * 0.10;
  float g = c1.g * 0.1428571 + (c2.g + c3.g + c4.g) * 0.2857143;
  float b = (c4.b + c5.b + c6.b) * 0.3333333;
  return vec3(r, g, b);
}

vec3 applySaturation(vec3 color, float sat) {
  float luma = dot(color, kLuma);
  return clamp(mix(vec3(luma), color, sat), 0.0, 1.0);
}

void main() {
  vec2 size = max(u_size, vec2(1.0));
  vec2 texel = 1.0 / size;
  vec2 fragPx = FlutterFragCoord().xy;
  float dpr = max(u_dpr, 1.0);

  // Use the widget's exact physical rect relative to the current backdrop pass
  // so refraction and magnification stay anchored to THIS widget whether it
  // sits on the root pass or inside a parent BackdropFilter subpass.
  bool validRect = u_rect_w > 1.0 && u_rect_h > 1.0 &&
      u_rect_x >= -u_rect_w && u_rect_y >= -u_rect_h &&
      u_rect_x <= size.x + 2.0 && u_rect_y <= size.y + 2.0;
  vec2 rectSize = validRect ? vec2(u_rect_w, u_rect_h) : size;
  vec2 rectOrigin =
      (validRect && (size.x > rectSize.x + 4.0 || size.y > rectSize.y + 4.0))
          ? vec2(u_rect_x, u_rect_y)
          : vec2(0.0, 0.0);

  vec2 halfSize = rectSize * 0.5;
  vec2 rectCenter = rectOrigin + halfSize;
  vec2 localP = fragPx - rectCenter;

  float minDim = min(rectSize.x, rectSize.y);
  float r = clamp(u_radius, 1.0, min(halfSize.x, halfSize.y));
  float d = sdRoundedBox(localP, halfSize, r);
  float distIn = max(0.0, -d);

  // Curved spherical-meniscus bezel width around THIS widget's perimeter.
  float bevel = clamp(minDim * 0.30, 10.0 * dpr, 38.0 * dpr);
  vec2 localNorm = localP / max(halfSize, vec2(1.0));

  vec3 refracted;
  float edgeT = 0.0;
  vec2 normal2 = vec2(0.0);
  float normalZ = 1.0;

  if (distIn >= bevel) {
    // Fast-path flat interior: zero bezel curvature, zero Snell refraction,
    // zero spectral dispersion and zero edge rim — skips edge math entirely.
    vec2 zoomShiftPx = -localNorm * (u_zoom * halfSize);
    vec2 samplePx = clamp(fragPx + zoomShiftPx, vec2(1.0), size - vec2(1.0));
    vec2 baseUv = samplePx * texel;
    refracted = sampleBlurred(baseUv, texel, u_blur);
  } else {
    // Curved meniscus bezel: 3D spherical dome normal + Snell's law refraction.
    edgeT = clamp(1.0 - distIn / bevel, 0.0, 1.0);
    float domeCos = edgeT;
    float domeSin = sqrt(max(1e-4, 1.0 - domeCos * domeCos));
    normal2 = gradRoundedBox(localP, halfSize, r);
    vec3 normal3 = normalize(vec3(normal2 * domeCos, domeSin));
    normalZ = normal3.z;

    // Incident view ray entering crown glass (IOR = 1.52).
    const float invIor = 1.0 / 1.52;
    vec3 refractedRay = refract(vec3(0.0, 0.0, -1.0), normal3, invIor);
    vec2 snellSlope = refractedRay.xy / max(0.25, abs(refractedRay.z));

    float safeRefract = min(u_refract, minDim * 0.24);
    vec2 refractShiftPx = clamp(
      snellSlope * (safeRefract * 1.45),
      vec2(-safeRefract * 1.35),
      vec2(safeRefract * 1.35)
    );
    vec2 zoomShiftPx =
        -localNorm * (u_zoom * halfSize) * (1.0 - edgeT * 0.72);

    vec2 samplePx = clamp(
      fragPx + zoomShiftPx + refractShiftPx,
      vec2(1.0),
      size - vec2(1.0)
    );
    vec2 baseUv = samplePx * texel;

    // Spectral chromatic dispersion focused on the curved bezel & capsule arcs.
    float maxChroma = min(u_chroma, minDim * 0.09);
    float cornerBoost = (u_lens_mode > 0.5)
        ? (0.42 + 0.88 * abs(localNorm.x * localNorm.y))
        : (0.65 + 0.50 * abs(localNorm.x * localNorm.y));
    float chromaPx = pow(edgeT, 1.9) * maxChroma * cornerBoost;
    vec2 chromaUv = normal2 * chromaPx * texel;

    if (chromaPx > 0.14) {
      if (u_lens_mode > 0.5 && u_blur <= 0.35) {
        refracted = sampleSpectral7(baseUv, chromaUv);
      } else {
        float red = sampleBlurred(baseUv + chromaUv, texel, u_blur * 0.85).r;
        vec3 mid = sampleBlurred(baseUv, texel, u_blur);
        float blue = sampleBlurred(baseUv - chromaUv, texel, u_blur * 0.85).b;
        refracted = vec3(red, mid.g, blue);
      }
    } else {
      refracted = sampleBlurred(baseUv, texel, u_blur);
    }
  }

  // Keep refracted colors vivid and liquid-clear.
  refracted = applySaturation(refracted, u_saturation);

  // Subtle content-adaptive contrast compensation on floating bar glass so
  // high-brightness / low-brightness scrolling cards never wash out labels.
  float backdropLuma = dot(refracted, kLuma);
  if (u_lens_mode <= 0.5) {
    if (u_is_dark > 0.5) {
      float brightBg = smoothstep(0.55, 0.92, backdropLuma);
      refracted = mix(refracted, refracted * 0.82, brightBg * 0.45);
    } else {
      float darkBg = 1.0 - smoothstep(0.08, 0.36, backdropLuma);
      refracted = mix(refracted, vec3(0.96, 0.98, 1.0), darkBg * 0.16);
    }
  } else if (u_press > 0.01) {
    // Subtle inner meniscus depth when the sliding water droplet is active.
    float innerSpan = max(1.0, 7.0 * dpr * u_press);
    float depth = clamp(1.0 - distIn / innerSpan, 0.0, 1.0);
    float topBias = clamp(0.55 - 0.45 * localNorm.y, 0.15, 1.0);
    refracted = mix(refracted, vec3(0.0), 0.075 * u_press * depth * depth * topBias);
  }

  // Smooth continuous Fresnel glass rim with gentle overhead sheen so wide
  // bars/pills and taller surfaces stay evenly lit along all sides without
  // dark gaps in the middle or isolated hotspots at opposite ends.
  if (edgeT > 0.001) {
    float rimSharp = pow(edgeT, 4.8);
    float rimSoft = pow(edgeT, 2.2) * (1.0 - rimSharp * 0.42);
    const vec2 lightDir = vec2(0.0, -1.0);
    float topSpec = pow(max(dot(normal2, lightDir), 0.0), 1.6);
    float fresnel = (1.0 - normalZ) * rimSoft * 0.14;

    float specular = rimSharp * (0.18 + topSpec * 0.18) +
                     rimSoft * (0.03 + topSpec * 0.04) +
                     fresnel;

    // Tint highlights subtly with saturated backdrop colors for optical realism.
    float maxC = max(max(refracted.r, refracted.g), refracted.b);
    float satWeight = clamp((maxC - backdropLuma) * 2.4, 0.0, 0.38);
    vec3 tintColor = mix(
      vec3(1.0),
      clamp(refracted / max(backdropLuma, 0.05), 0.0, 1.35),
      satWeight
    );

    float intensity = mix(1.0, 0.74, u_is_dark);
    if (u_lens_mode > 0.5) {
      intensity *= mix(0.75, 1.15, clamp(u_press, 0.0, 1.0));
    }
    refracted = clamp(refracted + tintColor * (specular * intensity), 0.0, 1.0);
  }

  // Interleaved Gradient Noise dithering to eliminate 8-bit banding.
  float ign =
      fract(52.9829189 * fract(dot(fragPx, vec2(0.06711056, 0.00583715)))) - 0.5;
  refracted = clamp(refracted + vec3(ign / 255.0), 0.0, 1.0);

  vec2 alphaUv = clamp(fragPx * texel, vec2(0.002), vec2(0.998));
  float alpha = sampleBackdrop(alphaUv).a;
  frag_color = vec4(refracted, alpha);
}
