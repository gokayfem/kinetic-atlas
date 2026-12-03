#version 300 es
// Kinetic Atlas | 11 | Work and kinetic energy
// Doubling the force over the same distance doubles the sled’s gain in kinetic energy.
// W = F · d = ΔK = ½ m v²
// uParam: Applied Force (N), default 8, range 2 to 18.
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

// ---- LESSON 0: WORK-ENERGY THEOREM (W = F * d = 1/2 m v^2) ----

struct ch03_L0State {
    float F;
    float sx;
    float sv;
    float inZone;
    float dSwept;
    float eNorm;
};

ch03_L0State ch03_getL0() {
    ch03_L0State s;
    s.F = clamp(uParam, 2.0, 18.0);
    float m = 2.0;
    float a = s.F / m;
    float dZone = 4.0;
    float dCoast = 3.2;
    float t1 = sqrt(2.0 * dZone / a);
    float vf = a * t1;
    float t2 = dCoast / max(vf, 0.1);
    float tHold = 0.65;
    float T = t1 + t2 + tHold;
    float lt = mod(uTime, T);

    if (lt < t1) {
        s.sx = -3.0 + 0.5 * a * lt * lt;
        s.sv = a * lt;
        s.inZone = 1.0;
    } else if (lt < t1 + t2) {
        s.sx = 1.0 + vf * (lt - t1);
        s.sv = vf;
        s.inZone = 0.0;
    } else {
        s.sx = 4.2;
        s.sv = 0.0;
        s.inZone = 0.0;
    }
    s.dSwept = clamp(s.sx + 3.0, 0.0, 4.0);
    s.eNorm  = (s.F * s.dSwept) / (18.0 * 4.0);
    return s;
}

vec2 ch03_map(vec3 p, ch03_L0State s) {
    vec2 res = vec2(1e5, ch03_MAT_ARCH);

    // High-contrast dark-navy track bed with crisp sunny ice-white side rails & brushed steel curbs
    float plinth = ch03_sdRoundBox(p - vec3(0.5, 0.11, 0.0), vec3(4.55, 0.11, 0.66), 0.03);
    float channel = ch03_sdBox(p - vec3(0.5, 0.20, 0.0), vec3(4.48, 0.07, 0.30));
    res = ch03_opU(res, vec2(max(plinth, -channel), ch03_MAT_ARCH));
    res = ch03_opU(res, vec2(ch03_sdBox(p - vec3(0.5, 0.12, 0.0), vec3(4.46, 0.03, 0.28)), ch03_MAT_NAVY));

    // Twin machined chrome rails
    vec3 pr = vec3(p.x - 0.5, p.y - 0.25, abs(p.z) - 0.38);
    res = ch03_opU(res, vec2(ch03_sdCylinderX(pr, 0.048, 4.40), ch03_MAT_METAL));

    // 4 Electromagnetic Force-Zone Gantry Arches (x = -3.0, -1.67, -0.33, +1.0)
    float gx = clamp(round((p.x + 3.0) * 0.75), 0.0, 3.0);
    float archX = -3.0 + gx * 1.333333;
    vec3 pa = p - vec3(archX, 0.0, 0.0);
    float pillar = ch03_sdRoundBox(vec3(pa.x, pa.y - 0.68, abs(pa.z) - 0.70), vec3(0.065, 0.68, 0.075), 0.02);
    float crossBar = ch03_sdRoundBox(pa - vec3(0.0, 1.36, 0.0), vec3(0.065, 0.065, 0.77), 0.02);
    res = ch03_opU(res, vec2(min(pillar, crossBar), ch03_MAT_NAVY));
    // Ice-white outer cap on arches
    res = ch03_opU(res, vec2(ch03_sdRoundBox(pa - vec3(0.0, 1.43, 0.0), vec3(0.055, 0.025, 0.72), 0.01), ch03_MAT_ARCH));
    // Vivid glowing tangerine inner accelerator coil strip
    float coil = ch03_sdRoundBox(vec3(pa.x, pa.y - 0.70, abs(pa.z) - 0.61), vec3(0.028, 0.56, 0.022), 0.01);
    res = ch03_opU(res, vec2(coil, ch03_MAT_EMIT_O));

    // Heavy navy & tangerine end-stop bumper at x = 4.90
    res = ch03_opU(res, vec2(ch03_sdRoundBox(p - vec3(4.90, 0.36, 0.0), vec3(0.14, 0.36, 0.56), 0.03), ch03_MAT_NAVY));
    res = ch03_opU(res, vec2(ch03_sdRoundBox(p - vec3(4.76, 0.36, 0.0), vec3(0.03, 0.24, 0.44), 0.01), ch03_MAT_TANGERINE));

    // Hero Aerodynamic Glossy Cobalt Enamel Sled
    vec3 ps = p - vec3(s.sx, 0.46, 0.0);
    float sledBody = ch03_sdRoundBox(ps - vec3(0.0, 0.02, 0.0), vec3(0.56, 0.17, 0.32), 0.09);
    float canopy   = ch03_sdRoundBox(ps - vec3(-0.06, 0.16, 0.0), vec3(0.30, 0.10, 0.20), 0.07);
    res = ch03_opU(res, vec2(min(sledBody, canopy), ch03_MAT_COBALT));
    // Crisp white racing spine stripe
    res = ch03_opU(res, vec2(ch03_sdRoundBox(ps - vec3(0.02, 0.20, 0.0), vec3(0.42, 0.025, 0.06), 0.01), ch03_MAT_ARCH));
    // Metallic runner shoes hugging rails
    vec3 pShoe = vec3(ps.x, ps.y + 0.17, abs(ps.z) - 0.38);
    res = ch03_opU(res, vec2(ch03_sdRoundBox(pShoe, vec3(0.46, 0.065, 0.08), 0.02), ch03_MAT_METAL));
    // Rear thruster nozzle
    res = ch03_opU(res, vec2(ch03_sdCylinderX(ps - vec3(-0.55, 0.02, 0.0), 0.12, 0.06), ch03_MAT_NAVY));

    // Rear Midnight-Navy Telemetry Monolith (z = -1.55): Swept Work-Area Ribbon (tangerine) + Exit KE Tower (cyan)
    float fHeight = 0.22 + 1.88 * (s.F / 18.0);
    // Deep navy contrast backpanel with brushed steel frame
    res = ch03_opU(res, vec2(ch03_sdRoundBox(p - vec3(-1.0, 1.24, -1.62), vec3(2.14, 1.18, 0.06), 0.03), ch03_MAT_BACKPANEL));
    res = ch03_opU(res, vec2(ch03_sdRoundBox(p - vec3(-1.0, 2.43, -1.62), vec3(2.18, 0.04, 0.08), 0.015), ch03_MAT_METAL));
    // Swept vivid tangerine Work area block
    if (s.dSwept > 0.02) {
        float wHalf = s.dSwept * 0.5;
        float wBar = ch03_sdRoundBox(p - vec3(-3.0 + wHalf, 0.14 + fHeight * 0.5, -1.53), vec3(wHalf, fHeight * 0.5, 0.05), 0.015);
        res = ch03_opU(res, vec2(wBar, ch03_MAT_EMIT_O));
    }
    // Exit KE Tower at x = 1.65, z = -1.55
    res = ch03_opU(res, vec2(ch03_sdRoundBox(p - vec3(1.65, 1.24, -1.62), vec3(0.38, 1.18, 0.10), 0.03), ch03_MAT_BACKPANEL));
    res = ch03_opU(res, vec2(ch03_sdRoundBox(p - vec3(1.65, 2.43, -1.62), vec3(0.42, 0.04, 0.12), 0.015), ch03_MAT_METAL));
    float keH = max(0.04, s.eNorm * 2.10);
    res = ch03_opU(res, vec2(ch03_sdRoundBox(p - vec3(1.65, 0.14 + keH * 0.5, -1.52), vec3(0.20, keH * 0.5, 0.08), 0.02), ch03_MAT_EMIT_C));
    // Brushed steel base plinth under telemetry
    res = ch03_opU(res, vec2(ch03_sdRoundBox(p - vec3(-0.45, 0.08, -1.58), vec3(2.92, 0.08, 0.20), 0.02), ch03_MAT_METAL));

    return res;
}

vec3 ch03_vfx(vec3 ro, vec3 rd, float tHit, ch03_L0State s) {
    vec3 glow = vec3(0.0);
    vec3 colO = vec3(1.00, 0.26, 0.02);
    vec3 colC = vec3(0.02, 0.78, 1.00);

    // Vivid Tangerine Force Vector pushing rear of sled inside Force Zone
    if (s.inZone > 0.5) {
        float fLen = 0.60 + 1.55 * (s.F / 18.0);
        vec3 a = vec3(s.sx - 0.62 - fLen, 0.50, 0.0);
        vec3 b = vec3(s.sx - 0.62, 0.50, 0.0);
        glow += ch03_glowArrow(ro, rd, tHit, a, b, colO, 0.036, vec3(0.0, 1.0, 0.0));
    }
    // Electric Cyan Velocity Vector ahead of sled
    if (s.sv > 0.08) {
        float vLen = 0.30 + 0.23 * s.sv;
        vec3 a = vec3(s.sx + 0.60, 0.50, 0.0);
        vec3 b = vec3(s.sx + 0.60 + vLen, 0.50, 0.0);
        glow += ch03_glowArrow(ro, rd, tHit, a, b, colC, 0.032, vec3(0.0, 1.0, 0.0));
    }
    // Glowing Force Zone floor boundary strip
    glow += ch03_glowBeam(ro, rd, tHit, vec3(-3.0, 0.17, 0.0), vec3(1.0, 0.17, 0.0), colO, 0.026, 0.75);
    return glow;
}

void ch03_camera(out vec3 ro, out vec3 ta, out vec3 bmin, out vec3 bmax) {
    float aspect = uResolution.x / max(uResolution.y, 1.0);
    float zFix = max(1.0, 1.48 / max(aspect, 0.5));
    ta = vec3(0.35, 0.78, -0.35);
    float yaw = 0.42 + uYaw;
    float elev = 0.43;
    float dist = 6.35 * zFix;
    ro = ta + vec3(sin(yaw) * cos(elev), sin(elev), cos(yaw) * cos(elev)) * dist;
    bmin = vec3(-4.7, -0.05, -1.95);
    bmax = vec3( 5.3,  2.65,  1.05);
}


// ============================================================================
// SHARED BOUNDED RAYMARCHER, NORMALS, SHADOWS, AO & HIGH-CONTRAST PBR LIGHTING
// ============================================================================

#define ch03_STATE ch03_L0State
#define ch03_GET_STATE() ch03_getL0()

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
