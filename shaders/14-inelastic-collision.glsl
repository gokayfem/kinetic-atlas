#version 300 es
// Kinetic Atlas | 14 | Inelastic collision
// The sleds latch together after impact. A heavier stationary target reduces their shared speed.
// vᶠ = m₁v₁ / (m₁ + m₂),   K lost / Kᵢ = m₂ / (m₁ + m₂)
// uParam: Target Mass (kg), default 2.0, range 0.5 to 6.0.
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

// ---- LESSON 3: INELASTIC COLLISION (m1*v1 = (m1+m2)*vf, Delta K < 0) ----

struct ch03_L3State {
    float m2;
    float hx1;
    float hx2;
    float ballastH;
    float x1;
    float x2;
    float v1;
    float v2;
    float hitDt;
    float xSeam;
    float kRet;
    float kLoss;
};

ch03_L3State ch03_getL3() {
    ch03_L3State s;
    s.m2 = clamp(uParam, 0.5, 6.0);
    float m1 = 2.0;
    float v1_0 = 3.6;
    float vf = (m1 / (m1 + s.m2)) * v1_0;
    s.kRet  = m1 / (m1 + s.m2);
    s.kLoss = s.m2 / (m1 + s.m2);

    s.hx1 = 0.52;
    s.hx2 = 0.46 + 0.055 * s.m2;
    s.ballastH = 0.08 + 0.085 * s.m2;

    float x1_0 = -3.45;
    float x2_0 = 0.55;
    float tHit = (x2_0 - (s.hx1 + s.hx2) - x1_0) / v1_0;
    float T = tHit + 2.15;
    float lt = mod(uTime, T);

    if (lt < tHit) {
        s.x1 = x1_0 + v1_0 * lt;
        s.x2 = x2_0;
        s.v1 = v1_0;
        s.v2 = 0.0;
        s.hitDt = -1.0;
        s.xSeam = x2_0 - s.hx2;
    } else {
        s.hitDt = lt - tHit;
        float shift = min(vf * s.hitDt, 3.65 - x2_0);
        s.x1 = (x2_0 - (s.hx1 + s.hx2)) + shift;
        s.x2 = x2_0 + shift;
        s.v1 = vf;
        s.v2 = vf;
        s.xSeam = s.x1 + s.hx1;
    }
    return s;
}

vec2 ch03_map(vec3 p, ch03_L3State s) {
    vec2 res = vec2(1e5, ch03_MAT_ARCH);

    // Heavy-duty crash-test sledway base with sunny ice-white curbing & deep navy channel
    res = ch03_opU(res, vec2(ch03_sdRoundBox(p - vec3(0.0, 0.11, 0.0), vec3(4.65, 0.11, 0.74), 0.03), ch03_MAT_ARCH));
    res = ch03_opU(res, vec2(ch03_sdBox(p - vec3(0.0, 0.21, 0.0), vec3(4.55, 0.03, 0.38)), ch03_MAT_NAVY));

    // Twin heavy brushed-steel rails
    vec3 pr = vec3(p.x, p.y - 0.27, abs(p.z) - 0.50);
    res = ch03_opU(res, vec2(ch03_sdRoundBox(pr, vec3(4.55, 0.055, 0.06), 0.015), ch03_MAT_METAL));

    // Impact zone overhead crash-lab sensor arch at x = -0.15
    vec3 pg = p - vec3(-0.15, 0.0, 0.0);
    float archP = ch03_sdRoundBox(vec3(pg.x, pg.y - 0.92, abs(pg.z) - 0.84), vec3(0.085, 0.92, 0.085), 0.02);
    float archT = ch03_sdRoundBox(pg - vec3(0.0, 1.84, 0.0), vec3(0.085, 0.075, 0.92), 0.02);
    res = ch03_opU(res, vec2(min(archP, archT), ch03_MAT_NAVY));
    res = ch03_opU(res, vec2(ch03_sdRoundBox(pg - vec3(0.0, 1.92, 0.0), vec3(0.06, 0.025, 0.86), 0.01), ch03_MAT_TANGERINE));

    // Carriage 1: Glossy Cobalt Striker Sled with magnetic front coupler
    vec3 p1 = p - vec3(s.x1, 0.52, 0.0);
    res = ch03_opU(res, vec2(ch03_sdRoundBox(p1, vec3(s.hx1 - 0.04, 0.21, 0.38), 0.05), ch03_MAT_COBALT));
    res = ch03_opU(res, vec2(ch03_sdRoundBox(p1 - vec3(s.hx1 - 0.02, 0.0, 0.0), vec3(0.045, 0.16, 0.28), 0.015), ch03_MAT_METAL));

    // Carriage 2: Glossy Tangerine Target Sled with stacked metallic ballast mass plates scaling with m2
    vec3 p2 = p - vec3(s.x2, 0.52, 0.0);
    res = ch03_opU(res, vec2(ch03_sdRoundBox(p2, vec3(s.hx2 - 0.04, 0.21, 0.40), 0.05), ch03_MAT_TANGERINE));
    res = ch03_opU(res, vec2(ch03_sdRoundBox(p2 - vec3(-s.hx2 + 0.02, 0.0, 0.0), vec3(0.045, 0.16, 0.28), 0.015), ch03_MAT_METAL));
    // Stacked dark-steel ballast mass plates with chrome top bevel
    res = ch03_opU(res, vec2(ch03_sdRoundBox(p2 - vec3(0.0, 0.21 + s.ballastH * 0.5, 0.0), vec3(s.hx2 * 0.78, s.ballastH * 0.5, 0.32), 0.02), ch03_MAT_NAVY));
    res = ch03_opU(res, vec2(ch03_sdRoundBox(p2 - vec3(0.0, 0.21 + s.ballastH + 0.015, 0.0), vec3(s.hx2 * 0.72, 0.018, 0.28), 0.01), ch03_MAT_METAL));

    // Glowing molten-orange thermal seam strip when locked together
    if (s.hitDt >= 0.0) {
        res = ch03_opU(res, vec2(ch03_sdRoundBox(p - vec3(s.xSeam, 0.52, 0.0), vec3(0.036, 0.19, 0.33), 0.01), ch03_MAT_EMIT_O));
    }

    // Rear Midnight-Navy Energy Loss Telemetry Wall (z = -1.58): K_i vs [K_f (cyan) + DeltaK Heat (tangerine)]
    res = ch03_opU(res, vec2(ch03_sdRoundBox(p - vec3(0.0, 1.30, -1.66), vec3(1.16, 1.24, 0.07), 0.03), ch03_MAT_BACKPANEL));
    res = ch03_opU(res, vec2(ch03_sdRoundBox(p - vec3(0.0, 2.56, -1.66), vec3(1.20, 0.04, 0.09), 0.015), ch03_MAT_METAL));
    res = ch03_opU(res, vec2(ch03_sdRoundBox(p - vec3(0.0, 0.09, -1.58), vec3(1.28, 0.09, 0.22), 0.02), ch03_MAT_NAVY));
    float barH = 2.05;
    // Left column: Initial K_i reference bar (cyan)
    res = ch03_opU(res, vec2(ch03_sdRoundBox(p - vec3(-0.44, 0.18 + barH * 0.5, -1.56), vec3(0.24, barH * 0.5, 0.075), 0.02), ch03_MAT_EMIT_C));
    // Right column: Splits at impact into K_f (cyan bottom) + Q = DeltaK (vivid orange top)
    float hRet  = (s.hitDt < 0.0) ? barH : s.kRet * barH;
    float hLoss = (s.hitDt < 0.0) ? 0.0  : s.kLoss * barH;
    if (hRet > 0.015) {
        res = ch03_opU(res, vec2(ch03_sdRoundBox(p - vec3(0.44, 0.18 + hRet * 0.5, -1.56), vec3(0.24, hRet * 0.5, 0.075), 0.02), ch03_MAT_EMIT_C));
    }
    if (hLoss > 0.015) {
        res = ch03_opU(res, vec2(ch03_sdRoundBox(p - vec3(0.44, 0.18 + hRet + hLoss * 0.5, -1.56), vec3(0.24, hLoss * 0.5, 0.075), 0.02), ch03_MAT_EMIT_O));
    }

    return res;
}

vec3 ch03_vfx(vec3 ro, vec3 rd, float tHit, ch03_L3State s) {
    vec3 glow = vec3(0.0);
    vec3 colC = vec3(0.02, 0.80, 1.00);
    vec3 colHeat = vec3(1.00, 0.24, 0.02);

    // Electric-Cyan Velocity vector above striker / coupled carriages
    float vLen = 0.28 + 0.30 * s.v1;
    vec3 vStart = (s.hitDt < 0.0) ? vec3(s.x1, 1.08, 0.0) : vec3(s.xSeam, 1.18 + s.ballastH, 0.0);
    glow += ch03_glowArrow(ro, rd, tHit, vStart, vStart + vec3(vLen, 0.0, 0.0), colC, 0.036, vec3(0.0, 1.0, 0.0));

    // Intense molten-orange thermal compression glow & heat ring at locked coupling seam
    if (s.hitDt >= 0.0) {
        float pulse = 0.65 + 0.55 * exp(-s.hitDt * 2.0);
        glow += ch03_glowBeam(ro, rd, tHit, vec3(s.xSeam, 0.30, -0.35), vec3(s.xSeam, 0.76, 0.35), colHeat, 0.075, pulse * (0.75 + s.kLoss));
        if (s.hitDt < 0.9) {
            float rRing = 0.16 + s.hitDt * 2.1;
            float fade = exp(-s.hitDt * 3.4) * (0.75 + s.kLoss);
            glow += ch03_glowRing(ro, rd, tHit, vec3(s.xSeam, 0.52, 0.0), vec3(1.0, 0.0, 0.0), rRing, 0.058, colHeat, fade * 2.0);
        }
    }
    return glow;
}

void ch03_camera(out vec3 ro, out vec3 ta, out vec3 bmin, out vec3 bmax) {
    float aspect = uResolution.x / max(uResolution.y, 1.0);
    float zFix = max(1.0, 1.48 / max(aspect, 0.5));
    ta = vec3(0.0, 0.94, -0.30);
    float yaw = -0.32 + uYaw;
    float elev = 0.44;
    float dist = 6.25 * zFix;
    ro = ta + vec3(sin(yaw) * cos(elev), sin(elev), cos(yaw) * cos(elev)) * dist;
    bmin = vec3(-4.85, -0.05, -2.05);
    bmax = vec3( 4.85,  2.85,  1.15);
}


// ============================================================================
// SHARED BOUNDED RAYMARCHER, NORMALS, SHADOWS, AO & HIGH-CONTRAST PBR LIGHTING
// ============================================================================

#define ch03_STATE ch03_L3State
#define ch03_GET_STATE() ch03_getL3()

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
