#version 300 es
// Kinetic Atlas | 13 | Elastic collision
// The striker rebounds from a heavier target and continues forward after hitting a lighter one.
// v₁' = ((m₁ − m₂)/(m₁ + m₂)) v₁,   v₂' = (2m₁/(m₁ + m₂)) v₁
// uParam: Mass Ratio (m₁/m₂) (×), default 1.0, range 0.2 to 5.0.
// uResolution: framebuffer size in pixels. uTime: elapsed seconds. uYaw: camera offset in radians.
// Sources and notices: https://github.com/gokayfem/kinetic-atlas/tree/main/licenses

precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime, uParam, uYaw;
out vec4 outColor;

const float ch03_PI  = 3.14159265359;
const float ch03_TAU = 6.28318530718;
const float ch03_G   = 9.81;

// Material IDs
const float ch03_MAT_FLOOR     = 0.0;
const float ch03_MAT_ARCH      = 1.0;
const float ch03_MAT_METAL     = 2.0;
const float ch03_MAT_COBALT    = 3.0;
const float ch03_MAT_TANGERINE = 4.0;
const float ch03_MAT_NAVY      = 5.0;
const float ch03_MAT_BACKPANEL = 6.0;
const float ch03_MAT_EMIT_C    = 7.0;
const float ch03_MAT_EMIT_O    = 8.0;

// ---- Math & Color Utilities ----

float ch03_sat(float x) { return clamp(x, 0.0, 1.0); }
vec3  ch03_sat3(vec3 v) { return clamp(v, 0.0, 1.0); }

vec3 ch03_srgbToLinear(vec3 c) {
    return pow(max(c, vec3(0.0)), vec3(2.2));
}

vec3 ch03_linearToSrgb(vec3 c) {
    return pow(max(c, vec3(0.0)), vec3(1.0 / 2.2));
}

vec3 ch03_tonemap(vec3 x) {
    // High-contrast punchy filmic curve preserving saturated cobalt & tangerine hues
    x = max(x, vec3(0.0));
    vec3 a = x * (2.51 * x + 0.03);
    vec3 b = x * (2.43 * x + 0.59) + 0.14;
    vec3 mapped = ch03_sat3(a / b);
    // Slight vibrance boost so enamel & luminous energy stay intensely colored
    float luma = dot(mapped, vec3(0.2126, 0.7152, 0.0722));
    return ch03_sat3(mix(vec3(luma), mapped, 1.14));
}

// ---- Analytic Intersections & Ray Distances ----

vec2 ch03_iBox(vec3 ro, vec3 rd, vec3 bmin, vec3 bmax) {
    vec3 invR = 1.0 / (rd + sign(rd) * 1e-6 + vec3(1e-7));
    vec3 t0 = (bmin - ro) * invR;
    vec3 t1 = (bmax - ro) * invR;
    vec3 tmin = min(t0, t1);
    vec3 tmax = max(t0, t1);
    float tn = max(max(tmin.x, tmin.y), tmin.z);
    float tf = min(min(tmax.x, tmax.y), tmax.z);
    return vec2(tn, tf);
}

// Closest distance from ray (ro, rd) to 3D line segment A->B.
// Returns vec3(dist, tRay, segU)
vec3 ch03_raySeg(vec3 ro, vec3 rd, vec3 a, vec3 b) {
    vec3 u = rd;
    vec3 v = b - a;
    vec3 w = ro - a;
    float uu = dot(u, u);
    float uv = dot(u, v);
    float vv = dot(v, v);
    float uw = dot(u, w);
    float vw = dot(v, w);
    float denom = uu * vv - uv * uv;
    float sc, tc;
    if (denom < 1e-6) {
        sc = 0.0;
        tc = (vv > 1e-6) ? clamp(vw / vv, 0.0, 1.0) : 0.0;
    } else {
        tc = clamp((uu * vw - uv * uw) / denom, 0.0, 1.0);
        sc = max(0.0, (uv * tc - uw) / max(uu, 1e-6));
        tc = (vv > 1e-6) ? clamp((vw + uv * sc) / vv, 0.0, 1.0) : 0.0;
        sc = max(0.0, (uv * tc - uw) / max(uu, 1e-6));
    }
    vec3 dP = (ro + u * sc) - (a + v * tc);
    return vec3(length(dP), sc, tc);
}

// High-contrast luminous 3D arrow (sharp bright core + controlled saturated halo)
vec3 ch03_glowArrow(vec3 ro, vec3 rd, float tHit, vec3 a, vec3 b, vec3 col, float radius, vec3 upDir) {
    vec3 dir = b - a;
    float len = length(dir);
    if (len < 0.04) return vec3(0.0);
    vec3 fwd = dir / len;
    vec3 cAxis = cross(fwd, upDir);
    vec3 side = (length(cAxis) > 1e-3) ? normalize(cAxis) : vec3(0.0, 0.0, 1.0);
    float headLen = min(0.28, len * 0.42);
    vec3 h1 = b - fwd * headLen + side * (headLen * 0.56);
    vec3 h2 = b - fwd * headLen - side * (headLen * 0.56);

    vec3 r0 = ch03_raySeg(ro, rd, a, b);
    vec3 r1 = ch03_raySeg(ro, rd, b, h1);
    vec3 r2 = ch03_raySeg(ro, rd, b, h2);

    vec3 glow = vec3(0.0);
    vec3 coreTint = mix(col, vec3(1.0), 0.35);
    if (r0.y > 0.0 && r0.y < tHit + 0.06) {
        float d = r0.x;
        glow += coreTint * exp(-d * d / (radius * radius)) * 2.1 + col * exp(-d / (radius * 3.8)) * 0.55;
    }
    if (r1.y > 0.0 && r1.y < tHit + 0.06) {
        float d = r1.x;
        glow += coreTint * exp(-d * d / (radius * radius)) * 1.9 + col * exp(-d / (radius * 3.4)) * 0.42;
    }
    if (r2.y > 0.0 && r2.y < tHit + 0.06) {
        float d = r2.x;
        glow += coreTint * exp(-d * d / (radius * radius)) * 1.9 + col * exp(-d / (radius * 3.4)) * 0.42;
    }
    return glow;
}

// High-contrast luminous 3D beam segment occluded by tHit
vec3 ch03_glowBeam(vec3 ro, vec3 rd, float tHit, vec3 a, vec3 b, vec3 col, float radius, float intensity) {
    vec3 r = ch03_raySeg(ro, rd, a, b);
    if (r.y <= 0.0 || r.y >= tHit + 0.06) return vec3(0.0);
    float d = r.x;
    vec3 coreTint = mix(col, vec3(1.0), 0.32);
    float core = exp(-d * d / (radius * radius)) * 1.9;
    float halo = exp(-d / (radius * 3.8)) * 0.48;
    return (coreTint * core + col * halo) * intensity;
}

// Sharp expanding shockwave ring in a given plane (center c, normal n)
vec3 ch03_glowRing(vec3 ro, vec3 rd, float tHit, vec3 c, vec3 n, float ringR, float width, vec3 col, float intensity) {
    if (intensity <= 0.001) return vec3(0.0);
    float denom = dot(rd, n);
    if (abs(denom) < 1e-4) return vec3(0.0);
    float t = dot(c - ro, n) / denom;
    if (t <= 0.0 || t >= tHit + 0.08) return vec3(0.0);
    vec3 p = ro + rd * t;
    float d = abs(length(p - c) - ringR);
    vec3 coreTint = mix(col, vec3(1.0), 0.45);
    float core = exp(-d * d / (width * width)) * 2.2;
    float halo = exp(-d / (width * 3.8)) * 0.55;
    return (coreTint * core + col * halo) * intensity;
}

// ---- SDF Primitives ----

float ch03_sdSphere(vec3 p, float r) {
    return length(p) - r;
}

float ch03_sdBox(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}

float ch03_sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + vec3(r);
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

float ch03_sdCylinderX(vec3 p, float r, float hx) {
    vec2 d = abs(vec2(length(p.yz), p.x)) - vec2(r, hx);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

vec2 ch03_opU(vec2 a, vec2 b) {
    return (a.x < b.x) ? a : b;
}

// ---- Architectural Sports Stadium Sky & Midnight-Cobalt Inset Arena Deck ----

vec3 ch03_sky(vec3 rd) {
    float y = ch03_sat(rd.y);
    // Crisp sunny architectural stadium cyclorama: deep cobalt lower stadium bowl -> bright sunlit azure sky
    vec3 bowlNavy = ch03_srgbToLinear(vec3(0.07, 0.14, 0.28));
    vec3 rimIce   = ch03_srgbToLinear(vec3(0.74, 0.86, 0.98));
    vec3 zenith   = ch03_srgbToLinear(vec3(0.18, 0.42, 0.78));

    vec3 sky = mix(rimIce, zenith, pow(y, 0.60));

    // Architectural lower stadium wall band (gives crisp framing behind horizon, kills white washout)
    float wallMask = (1.0 - smoothstep(0.04, 0.18, rd.y));
    float ang = atan(rd.z, rd.x);
    float bayRib = (1.0 - smoothstep(0.02, 0.08, abs(fract(ang * 16.0 / ch03_TAU) - 0.5)));
    float accentStripe = (1.0 - smoothstep(0.004, 0.012, abs(rd.y - 0.135)));
    vec3 liveryCol = (sin(ang * 2.0) >= 0.0)
        ? ch03_srgbToLinear(vec3(0.06, 0.56, 1.00))
        : ch03_srgbToLinear(vec3(1.00, 0.40, 0.05));
    vec3 wallCol = mix(bowlNavy, ch03_srgbToLinear(vec3(0.16, 0.28, 0.48)), bayRib * 0.55);
    wallCol = mix(wallCol, liveryCol * 1.4, accentStripe * 0.85);
    sky = mix(sky, wallCol, wallMask * 0.92);

    // Crisp warm stadium sun key
    vec3 sunDir = normalize(vec3(0.54, 0.76, 0.42));
    float sunAmt = max(dot(rd, sunDir), 0.0);
    sky += vec3(0.55, 0.50, 0.42) * pow(sunAmt, 16.0);
    sky += vec3(1.40, 1.32, 1.18) * pow(sunAmt, 180.0);

    // Overhead architectural stadium light-bar strips (sharp clearcoat reflections on enamel)
    if (rd.y > 0.16) {
        vec2 ceilingUV = rd.xz / max(rd.y, 0.16);
        float stripZ = abs(fract(ceilingUV.y * 0.45 + 0.5) - 0.5);
        float stripMask = (1.0 - smoothstep(0.035, 0.08, stripZ)) * (1.0 - smoothstep(1.0, 4.2, abs(ceilingUV.x)));
        float softFade = smoothstep(0.16, 0.35, rd.y);
        sky += vec3(0.85, 0.94, 1.05) * stripMask * softFade;
    }

    return sky;
}

// Returns floor albedo + outputs floor roughness and clearcoat
vec3 ch03_floorColor(vec3 p, float px, out float outRough, out float outCoat) {
    float fw = max(px * 1.4, 0.002);

    // Signed distance to the large midnight-cobalt inset sports-impact arena bay
    vec2 bayHalf = vec2(5.45, 2.55);
    vec2 q = abs(p.xz) - bayHalf;
    float dBay = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0);

    // Palette
    vec3 deepNavy  = ch03_srgbToLinear(vec3(0.045, 0.095, 0.21));
    vec3 midCobalt = ch03_srgbToLinear(vec3(0.075, 0.155, 0.32));
    vec3 laneCyan  = ch03_srgbToLinear(vec3(0.05, 0.78, 1.00));
    vec3 teamBlue  = ch03_srgbToLinear(vec3(0.04, 0.44, 0.98));
    vec3 teamOrg   = ch03_srgbToLinear(vec3(1.00, 0.38, 0.04));
    vec3 steelLip  = ch03_srgbToLinear(vec3(0.68, 0.76, 0.86));
    vec3 iceWhite  = ch03_srgbToLinear(vec3(0.88, 0.92, 0.97));
    vec3 iceTile   = ch03_srgbToLinear(vec3(0.80, 0.86, 0.93));
    vec3 seamNavy  = ch03_srgbToLinear(vec3(0.16, 0.26, 0.44));

    vec3 col;
    if (dBay < 0.0) {
        // Inside midnight-cobalt inset impact-test arena
        outRough = 0.22;
        outCoat = 0.65;
        vec2 cell = floor(p.xz);
        float chk = mod(cell.x + cell.y, 2.0);
        col = mix(deepNavy, midCobalt, chk * 0.42);

        // Subtle crisp 1m metric grid on the dark cobalt deck
        vec2 g1 = abs(fract(p.xz + 0.5) - 0.5);
        float d1 = min(g1.x, g1.y);
        float gridLine = 1.0 - smoothstep(0.008, 0.008 + fw, d1);
        col = mix(col, ch03_srgbToLinear(vec3(0.14, 0.30, 0.56)), gridLine * 0.55);

        // Foreground etched luminous cyan/white ruler along z = 1.28
        float rulerBand = (1.0 - smoothstep(0.16, 0.24, abs(p.z - 1.28))) * (1.0 - smoothstep(4.4, 4.9, abs(p.x)));
        float dTick1  = abs(fract(p.x + 0.5) - 0.5);
        float dTick02 = abs(fract(p.x * 5.0 + 0.5) - 0.5) * 0.2;
        float tickMaj = (1.0 - smoothstep(0.015, 0.015 + fw, dTick1)) * (1.0 - smoothstep(0.12, 0.18, abs(p.z - 1.28)));
        float tickMin = (1.0 - smoothstep(0.008, 0.008 + fw, dTick02)) * (1.0 - smoothstep(0.04, 0.08, abs(p.z - 1.35)));
        float axisLn  = (1.0 - smoothstep(0.010, 0.010 + fw, abs(p.z - 1.44))) * (1.0 - smoothstep(4.4, 4.9, abs(p.x)));
        col = mix(col, iceWhite, (tickMin * 0.45 + axisLn * 0.55) * rulerBand);
        col = mix(col, laneCyan * 1.45, tickMaj * 0.90 * rulerBand);

        // Inset inner cobalt/tangerine team zone accent stripe near arena lip
        float innerTrim = 1.0 - smoothstep(0.045, 0.045 + fw, abs(dBay + 0.18));
        vec3 trimCol = (p.x < 0.0) ? teamBlue : teamOrg;
        col = mix(col, trimCol * 1.35, innerTrim * 0.85);
    } else if (dBay < 0.28) {
        // Brushed steel curbing lip + livery corner chevrons
        outRough = 0.16;
        outCoat = 0.85;
        float curbSplit = smoothstep(0.13, 0.15, dBay);
        vec3 livCol = (p.x < 0.0) ? teamBlue : teamOrg;
        float stripe = step(0.5, fract((p.x + p.z) * 1.4));
        col = mix(steelLip, mix(livCol, iceWhite, stripe * 0.35), curbSplit * 0.72);
    } else {
        // Sunny ice-white architectural stadium outer concourse
        outRough = 0.30;
        outCoat = 0.35;
        vec2 cell2 = floor(p.xz * 0.5);
        float chk2 = mod(cell2.x + cell2.y, 2.0);
        col = mix(iceWhite, iceTile, chk2 * 0.45);

        vec2 g2 = abs(fract(p.xz * 0.5 + 0.5) - 0.5) / 0.5;
        float d2 = min(g2.x, g2.y);
        float majLine = 1.0 - smoothstep(0.010, 0.010 + fw, d2);
        float distFade = exp(-0.0025 * dot(p.xz, p.xz));
        col = mix(col, seamNavy, majLine * 0.38 * distFade);

        // Outer architectural dark-cobalt track ring at radius ~15m
        float rRing = abs(length(p.xz) - 14.5);
        float outerBand = 1.0 - smoothstep(0.45, 0.55, rRing);
        col = mix(col, deepNavy, outerBand * 0.75);
    }

    return col;
}

// ============================================================================
// LESSON-SPECIFIC PHYSICS & HERO 3D APPARATUS + LUMINOUS VFX
// ============================================================================

// ---- LESSON 2: ELASTIC COLLISION (m1*v1 + m2*v2 = const, K_i = K_f) ----

struct ch03_L2State {
    float m1;
    float r1;
    float r2;
    float x1;
    float x2;
    float v1;
    float v2;
    float hitDt;
    float hitX;
    float k1Frac;
    float k2Frac;
};

ch03_L2State ch03_getL2() {
    ch03_L2State s;
    s.m1 = clamp(uParam, 0.2, 5.0);
    float m2 = 1.0;
    s.r1 = clamp(0.40 * pow(s.m1, 0.20), 0.28, 0.55);
    s.r2 = 0.40;

    float v1_0 = 3.2;
    float v1_f = ((s.m1 - m2) / (s.m1 + m2)) * v1_0;
    float v2_f = ((2.0 * s.m1) / (s.m1 + m2)) * v1_0;

    float x1_0 = -3.4;
    float x2_0 = 0.25;
    float dSep = s.r1 + s.r2;
    float tHit = (x2_0 - dSep - x1_0) / v1_0;
    float T = tHit + 1.85;
    float lt = mod(uTime, T);

    s.hitX = x2_0 - s.r2;
    if (lt < tHit) {
        s.x1 = x1_0 + v1_0 * lt;
        s.x2 = x2_0;
        s.v1 = v1_0;
        s.v2 = 0.0;
        s.hitDt = -1.0;
        s.k1Frac = 1.0;
        s.k2Frac = 0.0;
    } else {
        s.hitDt = lt - tHit;
        s.x1 = clamp((x2_0 - dSep) + v1_f * s.hitDt, -4.15, 4.15);
        s.x2 = clamp(x2_0 + v2_f * s.hitDt, -4.15, 4.15);
        s.v1 = v1_f;
        s.v2 = v2_f;
        s.k1Frac = (v1_f * v1_f) / (v1_0 * v1_0);
        s.k2Frac = (m2 * v2_f * v2_f) / (s.m1 * v1_0 * v1_0);
    }
    return s;
}

vec2 ch03_map(vec3 p, ch03_L2State s) {
    vec2 res = vec2(1e5, ch03_MAT_ARCH);

    // Elevated architectural optical air-track bridge (y = 0.52) with deep navy air-cushion trough
    float deck = ch03_sdRoundBox(p - vec3(0.0, 0.44, 0.0), vec3(4.65, 0.11, 0.62), 0.03);
    float groove = ch03_sdBox(p - vec3(0.0, 0.54, 0.0), vec3(4.55, 0.06, 0.24));
    res = ch03_opU(res, vec2(max(deck, -groove), ch03_MAT_ARCH));
    res = ch03_opU(res, vec2(ch03_sdBox(p - vec3(0.0, 0.49, 0.0), vec3(4.52, 0.025, 0.22)), ch03_MAT_NAVY));

    // Twin brushed-chrome air-track rails
    vec3 pr = vec3(p.x, p.y - 0.57, abs(p.z) - 0.48);
    res = ch03_opU(res, vec2(ch03_sdCylinderX(pr, 0.042, 4.55), ch03_MAT_METAL));

    // Angled architectural bridge piers (x = -3.4, 0, +3.4)
    float pierX = clamp(round(p.x / 3.4) * 3.4, -3.4, 3.4);
    res = ch03_opU(res, vec2(ch03_sdRoundBox(p - vec3(pierX, 0.18, 0.0), vec3(0.24, 0.18, 0.46), 0.03), ch03_MAT_NAVY));

    // End bumpers with team livery pads
    vec3 pb = vec3(abs(p.x) - 4.62, p.y - 0.70, p.z);
    res = ch03_opU(res, vec2(ch03_sdRoundBox(pb, vec3(0.11, 0.24, 0.50), 0.03), ch03_MAT_NAVY));
    float padMat = (p.x < 0.0) ? ch03_MAT_COBALT : ch03_MAT_TANGERINE;
    res = ch03_opU(res, vec2(ch03_sdRoundBox(vec3(abs(p.x) - 4.50, p.y - 0.70, p.z), vec3(0.025, 0.16, 0.38), 0.01), padMat));

    // Hero Sphere 1: Glossy Cobalt Enamel Striker (radius scales with m1)
    float yTrack = 0.53;
    float sp1 = ch03_sdSphere(p - vec3(s.x1, yTrack + s.r1, 0.0), s.r1);
    res = ch03_opU(res, vec2(sp1, ch03_MAT_COBALT));
    float band1 = max(ch03_sdSphere(p - vec3(s.x1, yTrack + s.r1, 0.0), s.r1 + 0.009), abs(p.y - (yTrack + s.r1)) - 0.038);
    res = ch03_opU(res, vec2(band1, ch03_MAT_METAL));

    // Hero Sphere 2: Glossy Tangerine Enamel Target
    float sp2 = ch03_sdSphere(p - vec3(s.x2, yTrack + s.r2, 0.0), s.r2);
    res = ch03_opU(res, vec2(sp2, ch03_MAT_TANGERINE));
    float band2 = max(ch03_sdSphere(p - vec3(s.x2, yTrack + s.r2, 0.0), s.r2 + 0.009), abs(p.y - (yTrack + s.r2)) - 0.035);
    res = ch03_opU(res, vec2(band2, ch03_MAT_ARCH));

    // Rear Midnight-Navy KE Conservation Stacked Bar Totem (z = -1.55)
    res = ch03_opU(res, vec2(ch03_sdRoundBox(p - vec3(0.0, 1.32, -1.62), vec3(0.62, 1.26, 0.08), 0.03), ch03_MAT_BACKPANEL));
    res = ch03_opU(res, vec2(ch03_sdRoundBox(p - vec3(0.0, 2.60, -1.62), vec3(0.66, 0.04, 0.10), 0.015), ch03_MAT_METAL));
    res = ch03_opU(res, vec2(ch03_sdRoundBox(p - vec3(0.0, 0.09, -1.55), vec3(0.78, 0.09, 0.24), 0.02), ch03_MAT_NAVY));
    float totH = 2.05;
    float h1 = s.k1Frac * totH;
    float h2 = s.k2Frac * totH;
    if (h1 > 0.015) {
        res = ch03_opU(res, vec2(ch03_sdRoundBox(p - vec3(0.0, 0.18 + h1 * 0.5, -1.52), vec3(0.30, h1 * 0.5, 0.08), 0.02), ch03_MAT_EMIT_C));
    }
    if (h2 > 0.015) {
        res = ch03_opU(res, vec2(ch03_sdRoundBox(p - vec3(0.0, 0.18 + h1 + h2 * 0.5, -1.52), vec3(0.30, h2 * 0.5, 0.08), 0.02), ch03_MAT_EMIT_O));
    }
    // Fixed 100% K_total chrome cap showing total KE is conserved!
    res = ch03_opU(res, vec2(ch03_sdRoundBox(p - vec3(0.0, 0.18 + totH + 0.04, -1.52), vec3(0.50, 0.035, 0.10), 0.01), ch03_MAT_METAL));

    return res;
}

vec3 ch03_vfx(vec3 ro, vec3 rd, float tHit, ch03_L2State s) {
    vec3 glow = vec3(0.0);
    vec3 colC = vec3(0.02, 0.78, 1.00);
    vec3 colO = vec3(1.00, 0.28, 0.02);
    float yTrack = 0.53;

    // Electric-Cyan Velocity vector above Sphere 1
    if (abs(s.v1) > 0.08) {
        float len1 = 0.30 + 0.30 * abs(s.v1);
        float dir1 = sign(s.v1);
        vec3 a = vec3(s.x1, yTrack + s.r1 * 2.0 + 0.24, 0.0);
        vec3 b = a + vec3(dir1 * len1, 0.0, 0.0);
        glow += ch03_glowArrow(ro, rd, tHit, a, b, colC, 0.034, vec3(0.0, 1.0, 0.0));
    }
    // Vivid Tangerine Velocity vector above Sphere 2
    if (abs(s.v2) > 0.08) {
        float len2 = 0.30 + 0.30 * abs(s.v2);
        float dir2 = sign(s.v2);
        vec3 a = vec3(s.x2, yTrack + s.r2 * 2.0 + 0.24, 0.0);
        vec3 b = a + vec3(dir2 * len2, 0.0, 0.0);
        glow += ch03_glowArrow(ro, rd, tHit, a, b, colO, 0.034, vec3(0.0, 1.0, 0.0));
    }
    // Razor-sharp expanding 3D elastic impact shockwave ring in YZ plane
    if (s.hitDt >= 0.0 && s.hitDt < 0.75) {
        float rRing = 0.14 + s.hitDt * 2.5;
        float fade = exp(-s.hitDt * 4.2);
        glow += ch03_glowRing(ro, rd, tHit, vec3(s.hitX, yTrack + s.r2, 0.0), vec3(1.0, 0.0, 0.0), rRing, 0.048, vec3(0.15, 0.85, 1.0), fade * 2.2);
    }
    return glow;
}

void ch03_camera(out vec3 ro, out vec3 ta, out vec3 bmin, out vec3 bmax) {
    float aspect = uResolution.x / max(uResolution.y, 1.0);
    float zFix = max(1.0, 1.48 / max(aspect, 0.5));
    ta = vec3(0.0, 0.96, -0.25);
    float yaw = 0.34 + uYaw;
    float elev = 0.40;
    float dist = 6.25 * zFix;
    ro = ta + vec3(sin(yaw) * cos(elev), sin(elev), cos(yaw) * cos(elev)) * dist;
    bmin = vec3(-4.85, -0.05, -1.95);
    bmax = vec3( 4.85,  2.85,  0.85);
}


// ============================================================================
// SHARED BOUNDED RAYMARCHER, NORMALS, SHADOWS, AO & HIGH-CONTRAST PBR LIGHTING
// ============================================================================

#define ch03_STATE ch03_L2State
#define ch03_GET_STATE() ch03_getL2()

vec3 ch03_calcNormal(vec3 p, ch03_STATE s) {
    const vec2 e = vec2(0.0015, -0.0015);
    vec3 n = e.xyy * ch03_map(p + e.xyy, s).x +
             e.yyx * ch03_map(p + e.yyx, s).x +
             e.yxy * ch03_map(p + e.yxy, s).x +
             e.xxx * ch03_map(p + e.xxx, s).x;
    float len = length(n);
    return (len > 1e-6) ? (n / len) : vec3(0.0, 1.0, 0.0);
}

float ch03_softShadow(vec3 ro, vec3 rd, float tmin, float tmax, ch03_STATE s, vec3 bmin, vec3 bmax) {
    vec2 box = ch03_iBox(ro, rd, bmin, bmax);
    if (box.y < tmin || box.x > tmax || box.x > box.y) return 1.0;
    float tStart = max(tmin, box.x);
    float tEnd   = min(tmax, box.y);
    float res = 1.0;
    float t = tStart;
    for (int i = 0; i < 30; i++) {
        float h = ch03_map(ro + rd * t, s).x;
        if (h < 0.001) return 0.0;
        res = min(res, 14.0 * h / max(t, 0.01));
        t += clamp(h, 0.02, 0.42);
        if (t > tEnd) break;
    }
    return ch03_sat(res);
}

float ch03_calcAO(vec3 pos, vec3 nor, ch03_STATE s) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 4; i++) {
        float h = 0.03 + 0.15 * float(i);
        float d = min(ch03_map(pos + h * nor, s).x, pos.y + h * nor.y);
        occ += (h - d) * sca;
        sca *= 0.70;
    }
    return ch03_sat(1.0 - 2.3 * occ);
}

vec3 ch03_shade(vec3 pos, vec3 nor, vec3 rd, float matId, float t, float px, ch03_STATE s, vec3 bmin, vec3 bmax) {
    vec3 V = -rd;
    vec3 L = normalize(vec3(0.54, 0.78, 0.42));
    vec3 H = normalize(L + V);

    vec3 albedo = vec3(0.85);
    float rough = 0.32;
    float metal = 0.0;
    float clearcoat = 0.0;
    vec3 emissive = vec3(0.0);

    if (matId < 0.5) {
        // Midnight-cobalt inset impact arena + sunny ice-white stadium perimeter
        albedo = ch03_floorColor(pos, px, rough, clearcoat);
    } else if (matId < 1.5) {
        // Sunny ice-white architectural ceramic/concrete
        albedo = ch03_srgbToLinear(vec3(0.92, 0.95, 0.99));
        rough = 0.34;
        clearcoat = 0.22;
    } else if (matId < 2.5) {
        // Brushed anodized steel / chrome
        albedo = ch03_srgbToLinear(vec3(0.76, 0.83, 0.92));
        rough = 0.16;
        metal = 0.92;
    } else if (matId < 3.5) {
        // Saturated Rocket League Cobalt Enamel with deep clearcoat
        albedo = ch03_srgbToLinear(vec3(0.02, 0.34, 0.98));
        rough = 0.20;
        clearcoat = 1.0;
    } else if (matId < 4.5) {
        // Saturated Rocket League Tangerine Enamel with deep clearcoat
        albedo = ch03_srgbToLinear(vec3(1.00, 0.32, 0.03));
        rough = 0.20;
        clearcoat = 1.0;
    } else if (matId < 5.5) {
        // Deep Midnight-Navy Structural Steel / Channels
        albedo = ch03_srgbToLinear(vec3(0.05, 0.10, 0.22));
        rough = 0.30;
        clearcoat = 0.45;
    } else if (matId < 6.5) {
        // Deep Midnight-Navy Contrast Telemetry Backpanel with crisp etched measurement grid
        vec3 basePanel = ch03_srgbToLinear(vec3(0.035, 0.075, 0.17));
        vec2 pg = abs(fract(pos.xy * 2.0 + 0.5) - 0.5);
        float dGrid = min(pg.x, pg.y);
        float gLine = 1.0 - smoothstep(0.015, 0.035, dGrid);
        albedo = mix(basePanel, ch03_srgbToLinear(vec3(0.12, 0.28, 0.54)), gLine * 0.55);
        rough = 0.14;
        clearcoat = 0.85;
    } else if (matId < 7.5) {
        // Electric Cyan Energy Core (high contrast, vivid saturation)
        albedo = ch03_srgbToLinear(vec3(0.02, 0.78, 1.00));
        emissive = vec3(0.04, 1.25, 1.85);
        rough = 0.12;
    } else {
        // Vivid Rocket League Tangerine-Orange Energy Core (saturated, never pale yellow)
        albedo = ch03_srgbToLinear(vec3(1.00, 0.30, 0.02));
        emissive = vec3(1.70, 0.26, 0.01);
        rough = 0.12;
    }

    float ndl = max(dot(nor, L), 0.0);
    float ndv = max(dot(nor, V), 0.001);
    float ndh = max(dot(nor, H), 0.0);
    float vdh = max(dot(V, H), 0.0);

    float sh = (ndl > 0.001) ? ch03_softShadow(pos + nor * 0.012, L, 0.02, 14.0, s, bmin, bmax) : 0.0;
    float ao = ch03_calcAO(pos, nor, s);

    // Crisp dark-navy contact shadow tint (#060E20 - #0B1933)
    vec3 navyShadow = ch03_srgbToLinear(vec3(0.03, 0.07, 0.16));

    // GGX specular
    vec3 F0 = mix(vec3(0.04), albedo, metal);
    vec3 F  = F0 + (1.0 - F0) * pow(ch03_sat(1.0 - vdh), 5.0);
    float a2 = max(rough * rough, 0.004);
    float denom = ndh * ndh * (a2 - 1.0) + 1.0;
    float D = a2 / (ch03_PI * denom * denom + 1e-5);
    vec3 spec = D * F * 0.36;

    // Glossy clearcoat lobe
    float ccSpec = clearcoat * pow(ndh, 110.0) * 0.72;

    // Strong directional stadium key sun + crisp shadows
    vec3 keyCol = vec3(1.65, 1.58, 1.46);
    vec3 diff = albedo * (1.0 - metal) / ch03_PI;
    vec3 direct = (diff + spec + vec3(ccSpec)) * keyCol * ndl * (0.04 + 0.96 * sh);

    // Controlled sky/bounce fill (low enough to keep shadows & midtones dramatic!)
    float skyFac = 0.5 + 0.5 * nor.y;
    vec3 bounceFill = mix(ch03_srgbToLinear(vec3(0.10, 0.20, 0.38)), ch03_srgbToLinear(vec3(0.45, 0.64, 0.90)), skyFac);
    vec3 amb = albedo * (1.0 - metal * 0.65) * bounceFill * mix(navyShadow * 1.2, vec3(1.0), ao) * 0.42;

    // Grazing Fresnel environment reflection from stadium sky
    vec3 R = reflect(rd, nor);
    vec3 envRefl = ch03_sky(R);
    float fresnel = pow(ch03_sat(1.0 - ndv), 4.0);
    float reflAmt = mix(0.08, 0.88, fresnel) * max(clearcoat * 0.65, metal * 0.96);
    vec3 refl = envRefl * mix(vec3(1.0), albedo, metal) * reflAmt * (0.28 + 0.72 * ao);

    // Crisp stadium specular rim for unmistakable silhouettes
    vec3 rimCol = ch03_srgbToLinear(vec3(0.70, 0.88, 1.00));
    vec3 rim = rimCol * pow(ch03_sat(1.0 - ndv), 3.2) * (0.14 + 0.24 * clearcoat) * (0.35 + 0.65 * sh);

    vec3 col = direct + amb + refl + rim + emissive;
    if (matId < 0.5) {
        // Rich dark-navy contact shadows directly beneath hero apparatus
        col = mix(col * navyShadow * 2.6, col, 0.22 + 0.78 * sh * ao);
    }

    return col;
}

vec3 study(vec2 fragCoord) {
    vec2 uv = (2.0 * fragCoord - uResolution.xy) / max(uResolution.y, 1.0);
    float px = 2.0 / max(uResolution.y, 1.0);

    vec3 ro, ta, bmin, bmax;
    ch03_camera(ro, ta, bmin, bmax);

    vec3 ww = normalize(ta - ro);
    vec3 uu = normalize(cross(ww, vec3(0.0, 1.0, 0.0)));
    vec3 vv = cross(uu, ww);
    vec3 rd = normalize(uv.x * uu + uv.y * vv + 1.65 * ww);

    ch03_STATE state = ch03_GET_STATE();

    // Analytic ground plane (y = 0)
    float tHit = 1e5;
    float matHit = -1.0;
    if (rd.y < -1e-4) {
        float tFloor = -ro.y / rd.y;
        if (tFloor > 0.0 && tFloor < 90.0) {
            tHit = tFloor;
            matHit = ch03_MAT_FLOOR;
        }
    }

    // Bounded raymarching inside apparatus AABB
    vec2 box = ch03_iBox(ro, rd, bmin, bmax);
    if (box.y > 0.0 && box.x < box.y && box.x < tHit) {
        float t = max(0.01, box.x);
        float tMax = min(tHit, box.y);
        for (int i = 0; i < 68; i++) {
            vec2 h = ch03_map(ro + rd * t, state);
            if (h.x < 0.0012 * (1.0 + t * 0.12)) {
                tHit = t;
                matHit = h.y;
                break;
            }
            t += h.x * 0.92;
            if (t > tMax) break;
        }
    }

    vec3 skyCol = ch03_sky(rd);
    vec3 col = skyCol;

    if (matHit >= 0.0) {
        vec3 pos = ro + rd * tHit;
        vec3 nor = (matHit < 0.5) ? vec3(0.0, 1.0, 0.0) : ch03_calcNormal(pos, state);
        col = ch03_shade(pos, nor, rd, matHit, tHit, px * tHit, state, bmin, bmax);

        // NO white fog washout — only subtle far-horizon atmospheric blend beyond 28 m
        float farFade = smoothstep(28.0, 75.0, tHit);
        col = mix(col, skyCol, farFade * 0.65);
    }

    // High-contrast grounded luminous 3D telemetry VFX (arrows, trails, shockwaves)
    col += ch03_vfx(ro, rd, tHit, state);

    // Filmic tonemap + vibrance + gamma encode to display sRGB [0,1]
    col = ch03_tonemap(col * 1.06);
    col = ch03_linearToSrgb(col);
    return ch03_sat3(col);
}

void main() {
    // Keep the full apparatus in frame in a narrow viewport.
    vec2 center = 0.5 * uResolution;
    float fit = max(1.0, 1.60 * uResolution.y / uResolution.x);
    outColor = vec4(study((gl_FragCoord.xy - center) * fit + center), 1.0);
}
