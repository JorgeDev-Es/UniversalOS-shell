#version 440
// Apple Liquid Glass surface fragment shader (gentpan/liquidglass optical model):
// analytical rounded-box SDF & exact outward normal, Snell's-law squircle dome
// bezel profile h(s) = (1 - (1 - s)^k)^(1/k), prismatic R/G/B bezel dispersion,
// curved crystal dome sheen, and crisp two-tier directional specular rim with
// far-side counter-reflection. Keeps interior alpha >= 0.22 for Hyprland blur.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 res;
    vec4 radii;         // x: topRight, y: bottomRight, z: topLeft, w: bottomLeft
    vec4 freeEdges;     // x: left, y: top, z: right, w: bottom (1 = free rim, 0 = docked)
    vec4 bodyColor;
    vec4 rimColor;
    vec4 chromaColor;
    vec4 counterColor;
    vec4 depthColor;
    vec2 lightPos;      // normalized pointer position for subtle interactive caustic
    float rimWidth;     // specularWidth in px (crisp rim line; soft glow extends 5x)
    float lensStrength; // master optical intensity multiplier (default 1.0)
    float bezel;        // curved-rim share of half short side (0.3..1.0)
    float curvature;    // squircle exponent k (2 circular, 4 squircle, 2.5 rod)
    float ior;          // index of refraction (default 1.5)
    float chroma;       // chromatic dispersion strength (0..0.3)
    float specular;     // directional rim highlight strength (0..1)
    float lightAngle;   // light direction in radians (default -120 deg)
};

float sdRoundedBox(vec2 p, vec2 b, vec4 rad) {
    float maxR = max(min(b.x, b.y), 0.0);
    float r = (p.x >= 0.0)
        ? ((p.y >= 0.0) ? rad.y : rad.x)
        : ((p.y >= 0.0) ? rad.w : rad.z);
    r = clamp(r, 0.0, maxR);
    vec2 q = abs(p) - b + vec2(r);
    return min(max(q.x, q.y), 0.0) + length(max(q, vec2(0.0))) - r;
}

vec2 sdRoundedBoxNormal(vec2 p, vec2 b, vec4 rad) {
    float maxR = max(min(b.x, b.y), 0.0);
    float r = (p.x >= 0.0)
        ? ((p.y >= 0.0) ? rad.y : rad.x)
        : ((p.y >= 0.0) ? rad.w : rad.z);
    r = clamp(r, 0.0, maxR);
    vec2 sgn = vec2(p.x >= 0.0 ? 1.0 : -1.0, p.y >= 0.0 ? 1.0 : -1.0);
    vec2 q = abs(p) - b + vec2(r);
    vec2 n;
    if (q.x > 0.0 && q.y > 0.0) {
        n = q / max(length(q), 1e-6);
    } else if (q.x > q.y) {
        n = vec2(1.0, 0.0);
    } else {
        n = vec2(0.0, 1.0);
    }
    return n * sgn;
}

// Normalised Snell's-law lateral bend m(s) in [0, 1] for s = inset / bezelPx.
float snellProfile(float s, float k, float nIor) {
    if (s >= 1.0)
        return 0.0;
    float u = clamp(1.0 - s, 1e-5, 1.0);
    float a = pow(u, k);
    float oneMinusA = max(1.0 - a, 1e-6);
    float slope = pow(u, k - 1.0) * pow(oneMinusA, (1.0 / k) - 1.0);
    float theta = atan(slope);
    float refracted = asin(clamp(sin(theta) / max(nIor, 1.01), -0.9999, 0.9999));
    float bend = tan(max(theta - refracted, 0.0));
    float maxBend = sqrt(max(nIor * nIor - 1.0, 1e-4));
    return clamp(bend / maxBend, 0.0, 1.0);
}

void main() {
    vec2 size = max(res, vec2(1.0));
    vec2 halfSize = size * 0.5;
    vec2 uv = qt_TexCoord0;
    vec2 p = (uv - 0.5) * size;

    float d = sdRoundedBox(p, halfSize, radii);
    float mask = clamp(0.5 - d, 0.0, 1.0);
    if (mask <= 0.001) {
        fragColor = vec4(0.0);
        return;
    }

    vec2 n = sdRoundedBoxNormal(p, halfSize, radii);
    float edgeDist = max(-d, 0.0);

    // Mask out docked edges so coves/flush seams never draw a bright specular border
    float edgeMask = 1.0;
    edgeMask *= mix(smoothstep(0.0, 4.0, halfSize.x + p.x), 1.0, freeEdges.x);
    edgeMask *= mix(smoothstep(0.0, 4.0, halfSize.y + p.y), 1.0, freeEdges.y);
    edgeMask *= mix(smoothstep(0.0, 4.0, halfSize.x - p.x), 1.0, freeEdges.z);
    edgeMask *= mix(smoothstep(0.0, 4.0, halfSize.y - p.y), 1.0, freeEdges.w);

    // 1. Snell's-law squircle dome bezel profile
    float bezelPx = max(0.5, clamp(bezel, 0.05, 1.0) * min(halfSize.x, halfSize.y));
    float s = edgeDist / bezelPx;
    float k = max(curvature, 1.5);
    float nIor = max(ior, 1.05);
    float m = snellProfile(s, k, nIor);

    // 2. Crystal translucent glass body + curved upper dome reflection + subtle lower depth
    vec3 rgb = mix(bodyColor.rgb, depthColor.rgb, smoothstep(0.55, 1.0, uv.y) * 0.24 * depthColor.a);
    float topArc = exp(-uv.y * 3.8) * (0.09 + 0.14 * m) * lensStrength;
    rgb += rimColor.rgb * (topArc * rimColor.a);

    // 3. Pointer-reactive internal caustic glide
    float minDim = max(min(size.x, size.y), 1.0);
    vec2 delta = (uv - lightPos) * (size / minDim);
    float caustic = exp(-dot(delta, delta) * 5.5) * 0.12 * lensStrength * rimColor.a;
    rgb += rimColor.rgb * caustic;

    // 4. Prismatic bezel refraction band driven by Snell's-law m(s) & chroma dispersion
    float prismEnergy = 0.0;
    if (chroma > 0.001) {
        float mR = snellProfile(clamp(s * (1.0 - chroma * 0.25), 0.0, 1.0), k, nIor);
        float mB = snellProfile(clamp(s * (1.0 + chroma * 0.45), 0.0, 1.0), k, nIor);
        float dispersion = clamp(abs(mR - mB) * 3.0 + m * chroma * 0.85, 0.0, 1.0);
        float innerFade = smoothstep(0.0, 1.5, edgeDist);
        float orient = 0.40 + 0.60 * abs(n.x - n.y);
        vec3 prismTint = mix(chromaColor.rgb, counterColor.rgb, clamp(0.5 + 0.5 * (n.x + n.y), 0.0, 1.0));
        prismEnergy = dispersion * innerFade * orient * edgeMask * chromaColor.a * 0.72 * lensStrength;
        rgb += prismTint * prismEnergy;
    }

    // 5. Crisp Apple Liquid Glass two-tier directional specular rim:
    //    bright 1.5-2.4px crisp rim + 5x soft curved-bevel glow, shaded by
    //    0.12 + 0.88 * (f > 0 ? f : -0.4 * f)
    float sw = max(rimWidth, 0.5);
    float crisp = clamp(1.0 - edgeDist / sw, 0.0, 1.0);
    float glow = clamp(1.0 - edgeDist / (sw * 5.5), 0.0, 1.0);
    vec2 L = vec2(cos(lightAngle), sin(lightAngle));
    float facing = dot(n, L);
    float litSide = max(facing, 0.0);
    float farSide = max(-facing, 0.0);
    float shade = 0.16 + 0.84 * (facing > 0.0 ? litSide : 0.45 * farSide);
    float rimEnergy = clamp(specular, 0.0, 1.0) * (crisp * crisp + 0.36 * glow * glow) * shade * edgeMask * lensStrength;

    // Bright white specular rim with subtle far-side counter-tint
    vec3 rimTint = mix(rimColor.rgb, counterColor.rgb, clamp(farSide * 0.35, 0.0, 0.35));
    rgb += rimTint * (rimEnergy * rimColor.a);

    // Keep interior alpha >= 0.22 so Hyprland ignore_alpha=0.14 blurs the entire crystal glass
    float baseAlpha = max(bodyColor.a, 0.22);
    float alpha = clamp(baseAlpha + rimEnergy * rimColor.a * 0.58 + prismEnergy * 0.25, baseAlpha, 1.0) * mask * qt_Opacity;
    fragColor = vec4(clamp(rgb, 0.0, 1.0) * alpha, alpha);
}
