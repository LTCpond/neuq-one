#include <flutter/runtime_effect.glsl>

// Required by ui.ImageFilter.shader: first uniform is vec2 (bound texture size).
uniform vec2 u_size;
// Corner radius in physical pixels.
uniform float u_radius;
// Convex meniscus edge refraction strength in physical pixels.
uniform float u_refract;
// Prismatic RGB chromatic dispersion at the curved bezel in physical pixels.
uniform float u_chroma;
// Optical micro-blur radius in physical pixels (0..2px for liquid glass).
uniform float u_blur;
// Subtle convex center magnification relative to the widget's own center.
uniform float u_zoom;
// Saturation multiplier (>1.0 keeps refracted colors vivid and wet).
uniform float u_saturation;
// 0.0 for light glass, 1.0 for dark glass.
uniform float u_is_dark;
// Widget bounding rect in physical screen pixels (left, top, width, height).
uniform float u_rect_x;
uniform float u_rect_y;
uniform float u_rect_w;
uniform float u_rect_h;

uniform sampler2D u_texture_input;

out vec4 frag_color;

float sdRoundedBox(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + vec2(r);
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

vec2 roundedBoxNormal(vec2 p, vec2 b, float r) {
  const float eps = 1.25;
  float dx = sdRoundedBox(p + vec2(eps, 0.0), b, r) -
             sdRoundedBox(p - vec2(eps, 0.0), b, r);
  float dy = sdRoundedBox(p + vec2(0.0, eps), b, r) -
             sdRoundedBox(p - vec2(0.0, eps), b, r);
  vec2 g = vec2(dx, dy);
  float len = length(g);
  return len > 0.0001 ? g / len : vec2(0.0);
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
  float total = 0.24;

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
  total += 0.76;

  return acc / total;
}

vec3 applySaturation(vec3 color, float sat) {
  float luma = dot(color, vec3(0.2126, 0.7152, 0.0722));
  return clamp(mix(vec3(luma), color, sat), 0.0, 1.0);
}

void main() {
  vec2 size = max(u_size, vec2(1.0));
  vec2 texel = 1.0 / size;
  vec2 fragPx = FlutterFragCoord().xy;

  // Use the widget's exact physical rect relative to the current backdrop pass
  // so refraction and magnification stay anchored to THIS widget whether it
  // sits on the root pass or inside a parent BackdropFilter subpass.
  bool validRect = u_rect_w > 1.0 && u_rect_h > 1.0 &&
      u_rect_x >= -u_rect_w && u_rect_y >= -u_rect_h &&
      u_rect_x <= size.x + 2.0 && u_rect_y <= size.y + 2.0;
  vec2 rectSize = validRect ? vec2(u_rect_w, u_rect_h) : size;
  vec2 rectOrigin = (validRect && (size.x > rectSize.x + 4.0 || size.y > rectSize.y + 4.0))
      ? vec2(u_rect_x, u_rect_y)
      : vec2(0.0, 0.0);

  vec2 halfSize = rectSize * 0.5;
  vec2 rectCenter = rectOrigin + halfSize;
  vec2 localP = fragPx - rectCenter;

  float minDim = min(rectSize.x, rectSize.y);
  float r = clamp(u_radius, 1.0, min(halfSize.x, halfSize.y));
  float d = sdRoundedBox(localP, halfSize, r);

  // Curved liquid meniscus bezel strictly around THIS widget's perimeter.
  float bevel = clamp(minDim * 0.28, 10.0, 42.0);
  float edgeT = clamp(1.0 + d / bevel, 0.0, 1.0);
  float h = sqrt(max(0.001, 1.0 - edgeT * edgeT));
  float refractCurve = clamp((edgeT * edgeT) / max(0.35, h), 0.0, 2.2);

  vec2 normal = roundedBoxNormal(localP, halfSize, r);

  // Cap edge displacement proportionally to widget size so small pills never
  // pull distant pixels from above/below into their labels.
  float safeRefract = min(u_refract, minDim * 0.24);
  vec2 localNorm = localP / max(halfSize, vec2(1.0));
  vec2 zoomShiftPx = -localNorm * (u_zoom * halfSize) * (1.0 - edgeT * 0.72);
  vec2 refractShiftPx = -normal * (refractCurve * safeRefract);

  vec2 samplePx = clamp(fragPx + zoomShiftPx + refractShiftPx, vec2(1.0), size - vec2(1.0));
  vec2 baseUv = samplePx * texel;

  // Prismatic RGB chromatic dispersion concentrated on the curved glass bezel.
  float chromaAmount = pow(edgeT, 2.1) * min(u_chroma, minDim * 0.08);
  vec2 chromaShift = normal * chromaAmount * texel;

  vec3 refracted;
  if (chromaAmount > 0.15) {
    float red = sampleBlurred(baseUv + chromaShift, texel, u_blur * 0.85).r;
    vec3 mid = sampleBlurred(baseUv, texel, u_blur);
    float blue = sampleBlurred(baseUv - chromaShift, texel, u_blur * 0.85).b;
    refracted = vec3(red, mid.g, blue);
  } else {
    refracted = sampleBlurred(baseUv, texel, u_blur);
  }

  // Keep refracted colors vivid and liquid-clear.
  refracted = applySaturation(refracted, u_saturation);

  // Pure neutral Fresnel specular catch + opposite internal caustic exit glint.
  float rimSharp = pow(edgeT, 5.2);
  float rimSoft = pow(edgeT, 2.3) * (1.0 - rimSharp * 0.45);
  vec2 lightDir = normalize(vec2(-0.50, -0.866));
  float topSpec = pow(max(dot(normal, lightDir), 0.0), 2.3);
  float bottomCaustic = pow(max(dot(normal, -lightDir), 0.0), 2.6);

  float specular = rimSharp * (0.06 + topSpec * 0.42 + bottomCaustic * 0.24) +
                   rimSoft * (topSpec * 0.08 + bottomCaustic * 0.04);
  float intensity = mix(1.0, 0.72, u_is_dark);
  refracted = clamp(refracted + vec3(specular * intensity), 0.0, 1.0);

  float alpha = sampleBackdrop(baseUv).a;
  frag_color = vec4(refracted, alpha);
}
