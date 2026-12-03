#version 300 es
// Kinetic Atlas | 02 | Constant acceleration
// From rest, successive seconds of acceleration cover distances in the ratio one, three, five.
// x(t) = ½ a t²,  v(t) = a t
// uParam: Acceleration (m/s²), default 1.5, range 0.5 to 4.
// uResolution: framebuffer size in pixels. uTime: elapsed seconds. uYaw: camera offset in radians.
// Sources and notices: https://github.com/gokayfem/kinetic-atlas/tree/main/licenses

precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime, uParam, uYaw;
out vec4 outColor;

const float ch01_PI  = 3.14159265359;
const float ch01_TAU = 6.28318530718;

// -----------------------------------------------------------------------------
// Math, Color, and Punchy AgX Tonemapping
// -----------------------------------------------------------------------------

mat2 ch01_rot2(float a) {
    float c = cos(a);
    float s = sin(a);
    return mat2(c, -s, s, c);
}

vec3 ch01_srgbToLinear(vec3 c) {
    c = max(c, 0.0);
    return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}

vec3 ch01_linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// Punchy AgX: high contrast, vivid Rocket League saturation, clean highlight rolloff
vec3 ch01_tonemapAgXPunchy(vec3 c) {
    const mat3 inset = mat3(
        0.842479062253094, 0.0423282422610123, 0.0423756549057051,
        0.0784335999999992, 0.878468636469772,  0.0784336,
        0.0792237451477643, 0.0791661274605434, 0.879142973793104
    );
    const mat3 outset = mat3(
         1.19687900512017,  -0.0528968517574562, -0.0529716355144438,
        -0.0980208811401368, 1.15190312990417,   -0.0980434501171241,
        -0.0990297440797205,-0.0989611768448433,  1.15107367264116
    );
    const float minEv = -12.47393;
    const float maxEv = 4.026069;
    c = inset * max(c, 0.0);
    c = clamp((log2(max(c, 1e-10)) - minEv) / (maxEv - minEv), 0.0, 1.0);
    vec3 x2 = c * c;
    vec3 x4 = x2 * x2;
    c = 15.5 * x4 * x2 - 40.14 * x4 * c + 31.96 * x4 - 6.868 * x2 * c + 0.4298 * x2 + 0.1191 * c - 0.00232;
    c = pow(max(c, 0.0), vec3(1.26));
    float luma = dot(c, vec3(0.2126, 0.7152, 0.0722));
    c = luma + 1.32 * (c - luma);
    c = outset * c;
    return clamp(pow(max(c, 0.0), vec3(2.2)), 0.0, 1.0);
}

// -----------------------------------------------------------------------------
// SDF Primitives & Analytic Intersections
// -----------------------------------------------------------------------------

vec2 ch01_opU(vec2 a, vec2 b) {
    return (a.x < b.x) ? a : b;
}

float ch01_sdSphere(vec3 p, float r) {
    return length(p) - r;
}

float ch01_sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

float ch01_sdCapsule(vec3 p, vec3 a, vec3 b, float r) {
    vec3 pa = p - a;
    vec3 ba = b - a;
    float denom = max(dot(ba, ba), 1e-6);
    float h = clamp(dot(pa, ba) / denom, 0.0, 1.0);
    return length(pa - ba * h) - r;
}

float ch01_sdCappedCylinder(vec3 p, float h, float r) {
    vec2 d = abs(vec2(length(p.xz), p.y)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float ch01_sdTorus(vec3 p, vec2 t) {
    vec2 q = vec2(length(p.xz) - t.x, p.y);
    return length(q) - t.y;
}

float ch01_sdConeSeg(vec3 p, vec3 a, vec3 b, float ra, float rb) {
    float rba = rb - ra;
    float baba = max(dot(b - a, b - a), 1e-6);
    float papa = dot(p - a, p - a);
    float paba = dot(p - a, b - a) / baba;
    float x = sqrt(max(papa - paba * paba * baba, 0.0));
    float cax = max(0.0, x - ((paba < 0.5) ? ra : rb));
    float cay = abs(paba - 0.5) - 0.5;
    float k = rba * rba + baba;
    float f = clamp((rba * (x - ra) + paba * baba) / max(k, 1e-6), 0.0, 1.0);
    float cbx = x - ra - f * rba;
    float cby = paba - f;
    float s = (cbx < 0.0 && cay < 0.0) ? -1.0 : 1.0;
    return s * sqrt(max(min(cax * cax + cay * cay * baba, cbx * cbx + cby * cby * baba), 0.0));
}

float ch01_sdArrow(vec3 p, vec3 a, vec3 b, float rShaft, float rHead, float headLen) {
    vec3 ab = b - a;
    float len = length(ab);
    if (len < 1e-4) return 1e5;
    vec3 dir = ab / len;
    float hl = min(headLen, len * 0.52);
    vec3 neck = b - dir * hl;
    float dShaft = ch01_sdCapsule(p, a, neck, rShaft);
    float dHead = ch01_sdConeSeg(p, neck, b, rHead, 0.005);
    return min(dShaft, dHead);
}

float ch01_iPlaneY(vec3 ro, vec3 rd, float h) {
    if (abs(rd.y) < 1e-6) return -1.0;
    return (h - ro.y) / rd.y;
}

vec2 ch01_iBox(vec3 ro, vec3 rd, vec3 c, vec3 b) {
    vec3 o = ro - c;
    vec3 invD = 1.0 / (rd + vec3(equal(rd, vec3(0.0))) * 1e-6);
    vec3 n = invD * o;
    vec3 k = abs(invD) * b;
    vec3 t1 = -n - k;
    vec3 t2 = -n + k;
    float tN = max(max(t1.x, t1.y), t1.z);
    float tF = min(min(t2.x, t2.y), t2.z);
    if (tN > tF || tF < 0.0) return vec2(-1.0);
    return vec2(max(tN, 0.0), tF);
}

float ch01_rayPointDist(vec3 ro, vec3 rd, vec3 q, float tMax) {
    float t = clamp(dot(q - ro, rd), 0.0, tMax);
    return length((ro + rd * t) - q);
}

float ch01_raySegDist(vec3 ro, vec3 rd, vec3 a, vec3 b, float tMax) {
    vec3 u = rd;
    vec3 v = b - a;
    vec3 w = ro - a;
    float bDot = dot(u, v);
    float cDot = dot(v, v);
    float dDot = dot(u, w);
    float eDot = dot(v, w);
    float denom = cDot - bDot * bDot;
    float s = 0.0;
    float t = 0.0;
    if (denom > 1e-6) {
        s = clamp((bDot * eDot - cDot * dDot) / denom, 0.0, tMax);
        t = clamp((eDot - bDot * dDot) / denom, 0.0, 1.0);
        s = clamp(dot(a + v * t - ro, u), 0.0, tMax);
        t = clamp(dot(ro + u * s - a, v) / max(cDot, 1e-6), 0.0, 1.0);
    } else {
        t = clamp(dot(ro - a, v) / max(cDot, 1e-6), 0.0, 1.0);
        s = clamp(dot(a + v * t - ro, u), 0.0, tMax);
    }
    return length((ro + u * s) - (a + v * t));
}

// -----------------------------------------------------------------------------
// Crisp Velodrome Stadium Sky & Directional Sun Rig (NO white fog washout!)
// -----------------------------------------------------------------------------

const vec3 ch01_KEY_DIR = normalize(vec3(0.56, 0.76, 0.42));
const vec3 ch01_RIM_DIR = normalize(vec3(-0.64, 0.38, -0.66));

vec3 ch01_sky(vec3 rd) {
    float up = clamp(rd.y, 0.0, 1.0);
    // Crisp sunny architectural cyclorama: rich cobalt upper dome + bright ice-white stadium rim
    vec3 rimCol  = ch01_srgbToLinear(vec3(0.76, 0.87, 0.99));
    vec3 midSky  = ch01_srgbToLinear(vec3(0.24, 0.52, 0.92));
    vec3 zenith  = ch01_srgbToLinear(vec3(0.06, 0.20, 0.52));
    vec3 col = mix(rimCol, midSky, smoothstep(0.02, 0.34, up));
    col = mix(col, zenith, smoothstep(0.30, 0.90, up));

    // Architectural stadium roof ribs & cobalt grandstand ring near horizon
    float az = atan(rd.z, rd.x);
    float grandBand = smoothstep(0.0, 0.015, up) * (1.0 - smoothstep(0.085, 0.11, up));
    float louver = smoothstep(0.35, 0.65, sin(az * 24.0));
    vec3 standCol = mix(ch01_srgbToLinear(vec3(0.05, 0.14, 0.36)), ch01_srgbToLinear(vec3(0.12, 0.34, 0.78)), louver);
    col = mix(col, standCol, grandBand * 0.92);

    // Crisp sunny ice-white fascia strip above grandstands
    float fascia = smoothstep(0.088, 0.098, up) * (1.0 - smoothstep(0.118, 0.132, up));
    col = mix(col, ch01_srgbToLinear(vec3(0.96, 0.98, 1.0)), fascia);

    // Subtle tangerine team accent stripe on fascia
    float stripe = smoothstep(0.104, 0.108, up) * (1.0 - smoothstep(0.112, 0.116, up));
    col = mix(col, ch01_srgbToLinear(vec3(1.0, 0.42, 0.04)), stripe * 0.95);

    // Bright overhead stadium key sun + specular softbox
    float sunDot = max(dot(rd, ch01_KEY_DIR), 0.0);
    col += ch01_srgbToLinear(vec3(1.0, 0.96, 0.88)) * (0.45 * pow(sunDot, 16.0) + 2.2 * pow(sunDot, 160.0));

    // Electric cyan rim softbox
    float rimDot = max(dot(rd, ch01_RIM_DIR), 0.0);
    col += ch01_srgbToLinear(vec3(0.10, 0.82, 1.0)) * (0.28 * pow(rimDot, 12.0));

    return col;
}

// Helper for crisp diagonal orange/navy velodrome livery curbing
vec3 ch01_velodromeStripe(vec2 p, float px) {
    float s = fract((p.x + p.y) * 1.15);
    float m = smoothstep(0.48 - px, 0.48 + px, s) - smoothstep(0.96 - px, 0.96 + px, s);
    vec3 orange = ch01_srgbToLinear(vec3(1.0, 0.38, 0.02));
    vec3 navy   = ch01_srgbToLinear(vec3(0.04, 0.09, 0.22));
    return mix(navy, orange, m);
}

// -----------------------------------------------------------------------------
// LESSON-SPECIFIC PHYSICS & MOTION VELODROME SCENES
// -----------------------------------------------------------------------------

// ============================================================================
// LESSON 1: CONSTANT ACCELERATION — Midnight-Cobalt Electromagnetic Velodrome
// ============================================================================

struct ch01_State {
    float a;
    float tRun;
    float tEnd;
    float xSled;
    float vSled;
};

ch01_State ch01_getState() {
    ch01_State st;
    st.a = clamp(uParam, 0.25, 6.0);
    float L = 8.0;
    st.tEnd = sqrt(2.0 * L / st.a);
    float period = st.tEnd + 0.70;
    st.tRun = min(mod(uTime, period), st.tEnd);
    st.xSled = -4.0 + 0.5 * st.a * st.tRun * st.tRun;
    st.vSled = st.a * st.tRun;
    return st;
}

void ch01_getCamera(out vec3 target, out float dist, out float pitch, out float yaw) {
    target = vec3(0.1, 0.82, -0.05);
    dist   = 8.75;
    pitch  = 0.42;
    yaw    = -0.38 + uYaw;
}

void ch01_getBounds(out vec3 c, out vec3 b) {
    c = vec3(0.7, 1.40, -0.15);
    b = vec3(6.5, 1.70, 2.20);
}

vec2 ch01_map(vec3 p, ch01_State st) {
    vec2 res = vec2(1e5, 0.0);

    // Dark-navy recessed electromagnetic launch bed with steel lips
    float dDeck = ch01_sdRoundBox(p - vec3(0.0, 0.22, 0.0), vec3(4.65, 0.22, 0.74), 0.04);
    res = ch01_opU(res, vec2(dDeck, 5.0));

    // Twin saturated cobalt launcher guide rails
    vec3 pr = vec3(p.x, p.y - 0.50, abs(p.z) - 0.58);
    float dRail = ch01_sdRoundBox(pr, vec3(4.62, 0.085, 0.11), 0.025);
    res = ch01_opU(res, vec2(dRail, 2.0));

    // Energized induction coils along the deck (every 1.0 m, ignite tangerine as sled passes!)
    float cx = clamp(round(p.x), -4.0, 4.0);
    vec3 pc = p - vec3(cx, 0.45, 0.0);
    float dCoil = ch01_sdRoundBox(pc, vec3(0.11, 0.045, 0.44), 0.015);
    float coilMat = (cx <= st.xSled + 0.1) ? 7.0 : 4.0;
    res = ch01_opU(res, vec2(dCoil, coilMat));

    // Launch catapult block at x = -4.52
    float dStart = ch01_sdRoundBox(p - vec3(-4.55, 0.64, 0.0), vec3(0.20, 0.42, 0.70), 0.04);
    res = ch01_opU(res, vec2(dStart, 3.0));

    // Dramatic Finish-Line Velodrome Gantry at x = +4.45
    vec3 pf = p - vec3(4.45, 0.0, 0.0);
    float dGantryPost = ch01_sdRoundBox(vec3(pf.x, pf.y - 1.25, abs(pf.z) - 0.96), vec3(0.14, 1.25, 0.14), 0.03);
    float dGantryBar  = ch01_sdRoundBox(pf - vec3(0.0, 2.45, 0.0), vec3(0.16, 0.14, 1.12), 0.03);
    res = ch01_opU(res, vec2(min(dGantryPost, dGantryBar), 2.0));
    float dGantryLED  = ch01_sdRoundBox(pf - vec3(-0.14, 2.38, 0.0), vec3(0.04, 0.05, 0.86), 0.01);
    res = ch01_opU(res, vec2(dGantryLED, (st.xSled > 3.5) ? 7.0 : 6.0));

    // Quadratic-spaced equal-time strobe markers every 0.50 s (1 : 3 : 5 : 7!)
    for (int i = 1; i <= 7; i++) {
        float tM = float(i) * 0.50;
        if (tM <= st.tRun + 0.001) {
            float xM = -4.0 + 0.5 * st.a * tM * tM;
            if (xM <= 4.15) {
                float dBead = ch01_sdSphere(p - vec3(xM, 0.76, 0.96), 0.10);
                float dPin  = ch01_sdCapsule(p, vec3(xM, 0.04, 0.96), vec3(xM, 0.66, 0.96), 0.025);
                res = ch01_opU(res, vec2(dBead, 6.0));
                res = ch01_opU(res, vec2(dPin, 4.0));
            }
        }
    }

    // Hero Electromagnetic Launch Sled (saturated cobalt + vivid tangerine thruster fins)
    vec3 ps = p - vec3(st.xSled, 0.72, 0.0);
    float dChassis = ch01_sdRoundBox(ps, vec3(0.50, 0.17, 0.36), 0.06);
    float dCanopy  = ch01_sdRoundBox(ps - vec3(-0.04, 0.17, 0.0), vec3(0.26, 0.095, 0.22), 0.05);
    res = ch01_opU(res, vec2(dChassis, 2.0));
    res = ch01_opU(res, vec2(dCanopy, 4.0));
    float dFins = ch01_sdRoundBox(vec3(ps.x + 0.14, ps.y + 0.06, abs(ps.z) - 0.40), vec3(0.30, 0.16, 0.055), 0.02);
    res = ch01_opU(res, vec2(dFins, 3.0));

    // Constant-length Vivid Tangerine Acceleration Vector (a)
    float aLen = 0.44 + 0.32 * st.a;
    vec3 accStart = vec3(st.xSled - 0.10, 1.30, 0.0);
    vec3 accEnd   = accStart + vec3(aLen, 0.0, 0.0);
    res = ch01_opU(res, vec2(ch01_sdArrow(p, accStart, accEnd, 0.042, 0.115, 0.25), 7.0));

    // Growing Electric-Cyan Velocity Vector v(t) = a * t
    float vLen = 0.20 + 0.24 * st.vSled;
    vec3 velStart = vec3(st.xSled + 0.54, 0.74, 0.0);
    vec3 velEnd   = velStart + vec3(vLen, 0.0, 0.0);
    res = ch01_opU(res, vec2(ch01_sdArrow(p, velStart, velEnd, 0.044, 0.125, 0.26), 6.0));

    return res;
}

vec3 ch01_floorMarkings(vec3 p, float px, ch01_State st, vec3 baseCol) {
    // Deep midnight-cobalt velodrome launch bay floor
    float inBay = smoothstep(2.05 + px, 2.05 - px, abs(p.z)) * smoothstep(5.45 + px, 5.45 - px, abs(p.x));
    vec3 bayCol = ch01_srgbToLinear(vec3(0.04, 0.10, 0.24));

    vec2 g = abs(fract(p.xz + 0.5) - 0.5);
    float line = 1.0 - smoothstep(0.015 - px, 0.015 + px, min(g.x, g.y));
    bayCol = mix(bayCol, ch01_srgbToLinear(vec3(0.12, 0.28, 0.58)), line * 0.55);

    // Bright orange/white distance ticks along z = -1.45
    float ruler = smoothstep(0.22 + px, 0.22 - px, abs(p.z + 1.45)) * smoothstep(4.5 + px, 4.5 - px, abs(p.x));
    float tick  = smoothstep(0.032 + px, 0.032 - px, abs(fract(p.x + 0.5) - 0.5));
    bayCol = mix(bayCol, ch01_srgbToLinear(vec3(1.0, 0.45, 0.05)), ruler * tick);

    // Energized tangerine-orange induction wake behind sled
    float wakeMask = smoothstep(-4.1, -3.9, p.x) * smoothstep(st.xSled + 0.25, st.xSled - 0.1, p.x);
    float wakeZ = exp(-p.z * p.z * 1.4);
    bayCol += ch01_srgbToLinear(vec3(1.0, 0.42, 0.04)) * wakeMask * wakeZ * 0.45;

    baseCol = mix(baseCol, bayCol, inBay);

    // Velodrome diagonal orange/navy curbing
    float curb = smoothstep(0.18 + px, 0.18 - px, abs(abs(p.z) - 2.22)) * smoothstep(5.65 + px, 5.65 - px, abs(p.x));
    baseCol = mix(baseCol, ch01_velodromeStripe(p.xz, px), curb);

    return baseCol;
}

vec3 ch01_glowPass(vec3 ro, vec3 rd, float tMax, ch01_State st) {
    float aLen = 0.44 + 0.32 * st.a;
    vec3 accStart = vec3(st.xSled - 0.10, 1.30, 0.0);
    vec3 accEnd   = accStart + vec3(aLen, 0.0, 0.0);
    float dAcc = ch01_raySegDist(ro, rd, accStart, accEnd, tMax);

    float vLen = 0.20 + 0.24 * st.vSled;
    vec3 velStart = vec3(st.xSled + 0.54, 0.74, 0.0);
    vec3 velEnd   = velStart + vec3(vLen, 0.0, 0.0);
    float dVel = ch01_raySegDist(ro, rd, velStart, velEnd, tMax);

    vec3 glow = ch01_srgbToLinear(vec3(1.0, 0.48, 0.06)) * (0.016 / (dAcc * dAcc + 0.020));
    glow     += ch01_srgbToLinear(vec3(0.05, 0.88, 1.0)) * (0.017 / (dVel * dVel + 0.020));
    return glow * 0.46;
}


// -----------------------------------------------------------------------------
// Bounded Raymarching, Normals, Deep Navy Shadows, AO, and Clearcoat PBR
// -----------------------------------------------------------------------------

vec2 ch01_raymarch(vec3 ro, vec3 rd, float tMin, float tMax, ch01_State st) {
    float t = tMin;
    float mat = -1.0;
    for (int i = 0; i < 72; i++) {
        vec3 p = ro + rd * t;
        vec2 h = ch01_map(p, st);
        if (h.x < 0.0012 * max(t, 1.0)) {
            mat = h.y;
            break;
        }
        t += h.x * 0.92;
        if (t > tMax) break;
    }
    return vec2(t, mat);
}

vec3 ch01_calcNormal(vec3 p, ch01_State st) {
    const vec2 e = vec2(0.0015, -0.0015);
    return normalize(
        e.xyy * ch01_map(p + e.xyy, st).x +
        e.yyx * ch01_map(p + e.yyx, st).x +
        e.yxy * ch01_map(p + e.yxy, st).x +
        e.xxx * ch01_map(p + e.xxx, st).x
    );
}

float ch01_softShadow(vec3 ro, vec3 rd, float tMin, float tMax, float k, ch01_State st) {
    vec3 bc, bb;
    ch01_getBounds(bc, bb);
    vec2 hit = ch01_iBox(ro, rd, bc, bb);
    if (hit.y < 0.0 || hit.x > tMax) return 1.0;

    float t = max(tMin, hit.x);
    float tEnd = min(tMax, hit.y);
    float res = 1.0;
    for (int i = 0; i < 28; i++) {
        float h = ch01_map(ro + rd * t, st).x;
        if (h < 0.001) return 0.0;
        res = min(res, k * h / max(t, 0.001));
        t += clamp(h, 0.03, 0.45);
        if (t > tEnd) break;
    }
    return clamp(res, 0.0, 1.0);
}

float ch01_calcAO(vec3 p, vec3 n, ch01_State st) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 4; i++) {
        float h = 0.04 + 0.15 * float(i);
        float d = ch01_map(p + n * h, st).x;
        occ += (h - d) * sca;
        sca *= 0.65;
    }
    return clamp(1.0 - 2.1 * occ, 0.0, 1.0);
}

vec3 ch01_shadeHero(vec3 p, vec3 n, vec3 rd, float mat, ch01_State st) {
    vec3 albedo = vec3(0.9);
    float metallic = 0.0;
    float rough = 0.22;
    float clearcoat = 0.0;
    vec3 emissive = vec3(0.0);

    if (mat < 1.5) {
        // 1: Sunny ice-white architectural ceramic
        albedo = ch01_srgbToLinear(vec3(0.94, 0.97, 1.0));
        rough = 0.20;
        clearcoat = 0.65;
    } else if (mat < 2.5) {
        // 2: Saturated Rocket League Cobalt enamel
        albedo = ch01_srgbToLinear(vec3(0.02, 0.28, 0.98));
        rough = 0.16;
        clearcoat = 1.0;
    } else if (mat < 3.5) {
        // 3: Vivid Tangerine-Orange enamel
        albedo = ch01_srgbToLinear(vec3(1.0, 0.34, 0.02));
        rough = 0.14;
        clearcoat = 1.0;
    } else if (mat < 4.5) {
        // 4: Brushed titanium / machined steel
        albedo = ch01_srgbToLinear(vec3(0.76, 0.84, 0.94));
        metallic = 0.90;
        rough = 0.18;
    } else if (mat < 5.5) {
        // 5: Deep midnight-navy velodrome carbon / anodized backdrop
        albedo = ch01_srgbToLinear(vec3(0.035, 0.085, 0.20));
        rough = 0.32;
        clearcoat = 0.45;
    } else if (mat < 6.5) {
        // 6: Electric Cyan Energy (sharp bright core)
        albedo = ch01_srgbToLinear(vec3(0.02, 0.90, 1.0));
        emissive = ch01_srgbToLinear(vec3(0.06, 0.96, 1.0)) * 3.0;
        rough = 0.12;
    } else {
        // 7: Vivid Tangerine Energy (sharp bright core)
        albedo = ch01_srgbToLinear(vec3(1.0, 0.44, 0.04));
        emissive = ch01_srgbToLinear(vec3(1.0, 0.48, 0.05)) * 3.1;
        rough = 0.12;
    }

    vec3 v = -rd;
    float ndv = max(dot(n, v), 0.0);
    float ndl = max(dot(n, ch01_KEY_DIR), 0.0);
    float sha = (ndl > 0.001) ? ch01_softShadow(p + n * 0.006, ch01_KEY_DIR, 0.03, 14.0, 16.0, st) : 0.0;
    float ao  = ch01_calcAO(p, n, st);

    // Crisp, deep dark-navy contact shadows (#060E20 - #0B1933)
    vec3 deepNavy = ch01_srgbToLinear(vec3(0.025, 0.055, 0.14));
    vec3 skyFill  = ch01_srgbToLinear(vec3(0.32, 0.56, 0.95));
    vec3 bounce   = ch01_srgbToLinear(vec3(0.18, 0.30, 0.52));

    vec3 diffColor = albedo * (1.0 - metallic);
    vec3 F0 = mix(vec3(0.04), albedo, metallic);

    // High-contrast key sun
    vec3 sunCol = ch01_srgbToLinear(vec3(1.0, 0.97, 0.92)) * 3.10;
    vec3 col = diffColor * sunCol * ndl * mix(0.06, 1.0, sha);

    // Controlled hemisphere fill + deep navy AO
    float hemi = 0.5 + 0.5 * n.y;
    vec3 amb = mix(bounce * 0.24, skyFill * 0.34, hemi);
    col += diffColor * mix(deepNavy * 0.28, amb, ao);

    // Crisp GGX specular
    vec3 h = normalize(ch01_KEY_DIR + v);
    float ndh = max(dot(n, h), 0.0);
    float specPow = mix(220.0, 20.0, rough * rough);
    float fresnel = pow(max(1.0 - ndv, 0.0), 5.0);
    vec3 F = F0 + (1.0 - F0) * fresnel;
    col += F * sunCol * pow(ndh, specPow) * (specPow * 0.04 + 0.28) * sha;

    // Glossy enamel clearcoat + crisp grazing sky reflection
    vec3 reflDir = reflect(rd, n);
    vec3 envRefl = ch01_sky(reflDir);
    col += envRefl * F * mix(0.28, 1.0, metallic) * (0.30 + 0.70 * ao);
    if (clearcoat > 0.01) {
        float ccSpec = pow(ndh, 260.0) * 1.85 * sha;
        float ccFres = 0.04 + 0.96 * fresnel;
        col += clearcoat * (sunCol * ccSpec * 0.40 + envRefl * ccFres * 0.52);
    }

    // Electric cyan stadium rim light for bold silhouette separation
    float rim = pow(max(1.0 - ndv, 0.0), 3.0) * max(dot(n, ch01_RIM_DIR) * 0.5 + 0.5, 0.0);
    col += ch01_srgbToLinear(vec3(0.14, 0.78, 1.0)) * rim * 0.55 * ao;

    col += emissive;
    return col;
}

vec3 ch01_shadeFloor(vec3 p, vec3 rd, float t, ch01_State st) {
    float px = max(t * 0.0020, 0.002);

    // Sunny ice-white architectural perimeter surrounding the midnight-cobalt velodrome
    vec3 baseCol = ch01_srgbToLinear(vec3(0.88, 0.93, 0.99));

    // Crisp architectural tile seams on the outer perimeter
    vec2 gMaj = abs(fract(p.xz * 0.5 + 0.5) - 0.5) * 2.0;
    float lineMaj = 1.0 - smoothstep(0.018 - px, 0.018 + px, min(gMaj.x, gMaj.y));
    float gridFade = exp(-t * 0.022);
    baseCol = mix(baseCol, ch01_srgbToLinear(vec3(0.45, 0.62, 0.84)), lineMaj * 0.60 * gridFade);

    // Lesson-specific midnight-cobalt velodrome arena + orange/navy curbing + rulers
    baseCol = ch01_floorMarkings(p, px, st, baseCol);

    // Crisp dark-navy directional shadows & contact AO
    float sha = ch01_softShadow(p + vec3(0.0, 0.015, 0.0), ch01_KEY_DIR, 0.05, 18.0, 14.0, st);
    float dNear = ch01_map(p + vec3(0.0, 0.14, 0.0), st).x;
    float contactAO = clamp(dNear / 0.26, 0.16, 1.0);

    vec3 deepNavy = ch01_srgbToLinear(vec3(0.025, 0.055, 0.15));
    float vis = sha * contactAO;
    vec3 litFloor = mix(baseCol * deepNavy * 1.15, baseCol * 1.18, mix(0.18, 1.0, vis));

    // Controlled grazing reflection on polished stadium surface (no milky fog!)
    float fres = pow(max(1.0 - max(-rd.y, 0.0), 0.0), 5.0);
    vec3 reflSky = ch01_sky(reflect(rd, vec3(0.0, 1.0, 0.0)));
    litFloor = mix(litFloor, reflSky, fres * 0.32);

    // Only fade very far horizon (> 32 m) cleanly into stadium sky — ZERO foreground fog!
    float farFade = smoothstep(32.0, 75.0, t);
    return mix(litFloor, ch01_sky(rd), farFade);
}

// -----------------------------------------------------------------------------
// Entry Point: vec3 study(vec2 fragCoord) -> Display sRGB [0, 1]
// -----------------------------------------------------------------------------

vec3 study(vec2 fragCoord) {
    // Frame cleanly for both 1.36:1 mobile and 16:9 wide viewports
    float sc = max(min(uResolution.x, uResolution.y), 1.0);
    vec2 uv = (2.0 * fragCoord - uResolution) / sc;

    ch01_State st = ch01_getState();

    vec3 target;
    float dist, pitch, yaw;
    ch01_getCamera(target, dist, pitch, yaw);

    vec3 ro = target + dist * vec3(
        cos(pitch) * sin(yaw),
        sin(pitch),
        cos(pitch) * cos(yaw)
    );
    ro.y = max(ro.y, 0.55);

    vec3 ww = normalize(target - ro);
    vec3 uu = normalize(cross(ww, vec3(0.0, 1.0, 0.0)));
    vec3 vv = cross(uu, ww);
    vec3 rd = normalize(uv.x * uu + uv.y * vv + 2.15 * ww);

    vec3 col = ch01_sky(rd);
    float tHit = 80.0;

    float tFloor = ch01_iPlaneY(ro, rd, 0.0);
    bool hitFloor = (tFloor > 0.0 && tFloor < tHit);
    if (hitFloor) {
        tHit = tFloor;
    }

    vec3 bc, bb;
    ch01_getBounds(bc, bb);
    vec2 boxHit = ch01_iBox(ro, rd, bc, bb);
    bool hitHero = false;
    float heroMat = -1.0;
    float tHero = tHit;

    if (boxHit.y > 0.0 && boxHit.x < tHit) {
        vec2 rm = ch01_raymarch(ro, rd, boxHit.x, min(boxHit.y, tHit), st);
        if (rm.y > 0.0 && rm.x < tHit) {
            hitHero = true;
            tHero = rm.x;
            tHit = rm.x;
            heroMat = rm.y;
        }
    }

    if (hitHero) {
        vec3 p = ro + rd * tHero;
        vec3 n = ch01_calcNormal(p, st);
        col = ch01_shadeHero(p, n, rd, heroMat, st);
    } else if (hitFloor) {
        vec3 p = ro + rd * tFloor;
        col = ch01_shadeFloor(p, rd, tFloor, st);
    }

    // Depth-occluded luminous 3D vector & trail VFX glow
    col += ch01_glowPass(ro, rd, tHit, st);

    // Punchy AgX tonemap + exact sRGB OETF
    col *= 1.08;
    col = ch01_tonemapAgXPunchy(col);
    col = ch01_linearToSrgb(col);
    return clamp(col, 0.0, 1.0);
}

void main() {
    // Keep the full apparatus in frame in a narrow viewport.
    vec2 center = 0.5 * uResolution;
    float fit = max(1.0, 1.60 * uResolution.y / uResolution.x);
    outColor = vec4(study((gl_FragCoord.xy - center) * fit + center), 1.0);
}
