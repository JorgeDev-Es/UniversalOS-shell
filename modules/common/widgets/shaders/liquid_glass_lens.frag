#version 440
// True pixel-refracting Liquid Glass lens shader (exact GPU port of gentpan/liquidglass):
// samples sourceTex through an analytical Snell's-law squircle dome with per-channel RGB
// chromatic dispersion, optional 9-tap circular frost blur, palette-preserving tint, and
// two-tier directional specular rim (crisp + 5x soft glow) with far-side counter-reflection.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(binding = 1) uniform sampler2D sourceTex;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 res;           // lens size in px
    vec2 sourceSize;    // sourceTex size in px
    vec4 sourceUvRect;  // x: u0, y: v0, z: uSpan, w: vSpan in sourceTex UV space
    vec4 radii;         // x: topRight, y: bottomRight, z: topLeft, w: bottomLeft
    vec4 tintColor;     // translucent glass tint over refracted backdrop (preserves text contrast)
    vec4 rimColor;      // specular highlight colour (palette-derived)
    float refraction;   // maximum lateral bend at the rim in px (e.g. 6..28)
    float bezel;        // curved-rim share of half short side (0.3..1.0)
    float curvature;    // squircle exponent k (2 circular, 4 squircle, 3 thumb)
    float ior;          // index of refraction (default 1.5)
    float chroma;       // chromatic dispersion: blue bends (1 + chroma)x as far as red
    float blur;         // frost blur radius in px (0 = crystal clear)
    float specular;     // directional rim highlight strength (0..1)
    float specularWidth;// crisp rim line width in px (glow extends 5x)
    float lightAngle;   // light direction in radians (default -120 deg)
    float invert;       // 0.0 = convex (magnifies), 1.0 = concave (pushes outward)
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

vec4 sampleBackdrop(vec2 uv, vec2 invSourceSize, float blurPx) {
    vec2 cUv = clamp(uv, vec2(0.001), vec2(0.999));
    if (blurPx <= 0.05) {
        return texture(sourceTex, cUv);
    }
    vec2 r = blurPx * invSourceSize;
    vec4 acc = texture(sourceTex, cUv) * 0.24;
    acc += texture(sourceTex, clamp(cUv + vec2( r.x,  0.0), 0.001, 0.999)) * 0.095;
    acc += texture(sourceTex, clamp(cUv + vec2(-r.x,  0.0), 0.001, 0.999)) * 0.095;
    acc += texture(sourceTex, clamp(cUv + vec2( 0.0,  r.y), 0.001, 0.999)) * 0.095;
    acc += texture(sourceTex, clamp(cUv + vec2( 0.0, -r.y), 0.001, 0.999)) * 0.095;
    vec2 d = r * 0.70710678;
    acc += texture(sourceTex, clamp(cUv + vec2( d.x,  d.y), 0.001, 0.999)) * 0.095;
    acc += texture(sourceTex, clamp(cUv + vec2(-d.x,  d.y), 0.001, 0.999)) * 0.095;
    acc += texture(sourceTex, clamp(cUv + vec2( d.x, -d.y), 0.001, 0.999)) * 0.095;
    acc += texture(sourceTex, clamp(cUv + vec2(-d.x, -d.y), 0.001, 0.999)) * 0.095;
    return acc;
}

void main() {
    vec2 size = max(res, vec2(1.0));
    vec2 halfSize = size * 0.5;
    vec2 p = (qt_TexCoord0 - 0.5) * size;

    float d = sdRoundedBox(p, halfSize, radii);
    float mask = clamp(0.5 - d, 0.0, 1.0);
    if (mask <= 0.001) {
        fragColor = vec4(0.0);
        return;
    }

    vec2 n = sdRoundedBoxNormal(p, halfSize, radii);
    float edgeDist = max(-d, 0.0);
    float bezelPx = max(0.5, clamp(bezel, 0.05, 1.0) * min(halfSize.x, halfSize.y));
    float s = edgeDist / bezelPx;
    float m = snellProfile(s, max(curvature, 1.5), max(ior, 1.05));

    // Convex lens samples from further inside (-n); concave samples outward (+n)
    float dir = invert > 0.5 ? 1.0 : -1.0;
    vec2 invSourceSize = 1.0 / max(sourceSize, vec2(1.0));
    vec2 baseUv = sourceUvRect.xy + qt_TexCoord0 * sourceUvRect.zw;
    vec2 bendUv = (n * dir * m * refraction) * invSourceSize;

    vec3 refracted;
    float srcAlpha;
    if (chroma > 0.001) {
        vec4 sR = sampleBackdrop(baseUv + bendUv, invSourceSize, blur);
        vec4 sG = sampleBackdrop(baseUv + bendUv * (1.0 + chroma * 0.5), invSourceSize, blur);
        vec4 sB = sampleBackdrop(baseUv + bendUv * (1.0 + chroma), invSourceSize, blur);
        refracted = vec3(sR.r, sG.g, sB.b);
        srcAlpha = sG.a;
    } else {
        vec4 sAll = sampleBackdrop(baseUv + bendUv, invSourceSize, blur);
        refracted = sAll.rgb;
        srcAlpha = sAll.a;
    }

    // Un-premultiply safely if sourceTex has partial alpha, then composite glass tint
    vec3 baseRgb = srcAlpha > 0.001 ? clamp(refracted / max(srcAlpha, 0.001), 0.0, 1.0) : vec3(0.0);
    vec3 rgb = mix(baseRgb, tintColor.rgb, tintColor.a);
    float outAlpha = clamp(max(srcAlpha, tintColor.a), 0.0, 1.0);

    // Exact gentpan/liquidglass two-tier directional specular rim
    float sw = max(specularWidth, 0.5);
    float crisp = clamp(1.0 - edgeDist / sw, 0.0, 1.0);
    float glow = clamp(1.0 - edgeDist / (sw * 5.0), 0.0, 1.0);
    vec2 L = vec2(cos(lightAngle), sin(lightAngle));
    float facing = dot(n, L);
    float shade = 0.12 + 0.88 * (facing > 0.0 ? facing : -0.4 * facing);
    float rim = clamp(specular, 0.0, 1.0) * (crisp * crisp + 0.3 * glow * glow) * shade;

    rgb = clamp(rgb + rimColor.rgb * (rim * rimColor.a), 0.0, 1.0);
    float alpha = clamp(max(outAlpha, rim * rimColor.a), 0.0, 1.0) * mask * qt_Opacity;
    fragColor = vec4(rgb * alpha, alpha);
}
