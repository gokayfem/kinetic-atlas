#version 300 es
// Kinetic Atlas | 39 | RC charging
// A larger time constant makes the capacitor charge more slowly toward the supply voltage.
// V_C(t) = V₀(1 − e^(−t/τ)),  τ = RC
// uParam: Time Constant τ (s), default 1.5, range 0.5 to 4.0.
// uResolution: framebuffer size in pixels. uTime: elapsed seconds. uYaw: camera offset in radians.
// Sources and notices: https://github.com/gokayfem/kinetic-atlas/tree/main/licenses

precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime, uParam, uYaw;
out vec4 outColor;

const float ch08_PI  = 3.14159265359;
const float ch08_TAU = 6.28318530718;
const float ch08_INF = 1e6;

// --- PCG Integer Hash (No sine hashes) ---
uint ch08_pcg(uint v) {
    uint state = v * 747796405u + 2891336453u;
    uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
    return (word >> 22u) ^ word;
}

float ch08_hash12(vec2 p) {
    uvec2 q = uvec2(ivec2(floor(p))) * uvec2(1597334673u, 3812015801u);
    uint h = ch08_pcg(q.x ^ q.y);
    return float(h) * (1.0 / 4294967295.0);
}

// --- Math & Transforms ---
mat2 ch08_rot2(float a) {
    float c = cos(a);
    float s = sin(a);
    return mat2(c, -s, s, c);
}

vec3 ch08_safeNorm(vec3 v) {
    float l = length(v);
    return l > 1e-6 ? v / l : vec3(0.0, 1.0, 0.0);
}

// --- Analytic Intersections ---
float ch08_iPlaneY(vec3 ro, vec3 rd, float yPlane) {
    if (abs(rd.y) < 1e-6) return -1.0;
    return (yPlane - ro.y) / rd.y;
}

vec2 ch08_iBox(vec3 ro, vec3 rd, vec3 center, vec3 halfExt) {
    vec3 rel = ro - center;
    vec3 invRd = 1.0 / (rd + vec3(equal(rd, vec3(0.0))) * 1e-7);
    vec3 n = invRd * rel;
    vec3 k = abs(invRd) * halfExt;
    vec3 t1 = -n - k;
    vec3 t2 = -n + k;
    float tN = max(max(t1.x, t1.y), t1.z);
    float tF = min(min(t2.x, t2.y), t2.z);
    if (tN > tF || tF < 0.0) return vec2(-1.0);
    return vec2(max(tN, 0.0), tF);
}

// Closest distance between ray (ro, rd) and line segment (a, b)
// Returns vec3(distance, rayT, segU)
vec3 ch08_raySegDist(vec3 ro, vec3 rd, vec3 a, vec3 b) {
    vec3 u = rd;
    vec3 v = b - a;
    vec3 w = ro - a;
    float aDot = dot(u, u);
    float bDot = dot(u, v);
    float cDot = dot(v, v);
    float dDot = dot(u, w);
    float eDot = dot(v, w);
    float denom = max(aDot * cDot - bDot * bDot, 1e-6);

    float tN;
    float tD = denom;
    if (denom < 1e-5) {
        tN = eDot;
        tD = max(cDot, 1e-6);
    } else {
        tN = aDot * eDot - bDot * dDot;
        tN = clamp(tN, 0.0, tD);
    }
    float segU = clamp(tN / tD, 0.0, 1.0);
    vec3 pSeg = a + v * segU;
    float s = max(dot(pSeg - ro, rd), 0.0);
    float dist = length((ro + rd * s) - pSeg);
    return vec3(dist, s, segU);
}

// --- SDF Primitives ---
float ch08_sdSphere(vec3 p, float r) {
    return length(p) - r;
}

float ch08_sdBox(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}

float ch08_sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + vec3(r);
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

float ch08_sdRoundCylY(vec3 p, float r, float h, float rad) {
    vec2 d = abs(vec2(length(p.xz), p.y)) - vec2(r - rad, h - rad);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0)) - rad;
}

float ch08_sdCapsule(vec3 p, vec3 a, vec3 b, float r) {
    vec3 pa = p - a;
    vec3 ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
    return length(pa - ba * h) - r;
}

float ch08_sdTorusY(vec3 p, vec2 t) {
    vec2 q = vec2(length(p.xz) - t.x, p.y);
    return length(q) - t.y;
}

float ch08_sdConeSeg(vec3 p, vec3 a, vec3 b, float ra, float rb) {
    vec3 ba = b - a;
    float l2 = max(dot(ba, ba), 1e-6);
    float rr = ra - rb;
    float a2 = l2 - rr * rr;
    float il2 = 1.0 / l2;
    vec3 pa = p - a;
    float y = dot(pa, ba);
    float z = y - l2;
    vec3 px = pa * l2 - ba * y;
    float x2 = dot(px, px);
    float y2 = y * y * l2;
    float z2 = z * z * l2;
    float k = sign(rr) * rr * rr * x2;
    if (sign(z) * a2 * z2 > k) return sqrt(max(x2 + z2, 0.0)) * il2 - rb;
    if (sign(y) * a2 * y2 < k) return sqrt(max(x2 + y2, 0.0)) * il2 - ra;
    return (sqrt(max(x2 * a2 * il2, 0.0)) + y * rr) * il2 - ra;
}

float ch08_sdArrow(vec3 p, vec3 a, vec3 b, float rShaft, float rHead, float headLen) {
    vec3 ab = b - a;
    float len = length(ab);
    if (len < 1e-4) return ch08_sdSphere(p - a, rShaft);
    vec3 dir = ab / len;
    float hL = min(headLen, len * 0.48);
    vec3 neck = b - dir * hL;
    float dShaft = ch08_sdCapsule(p, a, neck, rShaft);
    float dHead = ch08_sdConeSeg(p, neck, b, rHead, 0.008);
    return min(dShaft, dHead);
}

vec2 ch08_opU(vec2 a, vec2 b) {
    return (a.x < b.x) ? a : b;
}

// --- High-Contrast AgX Punchy Tonemapping + Linear->sRGB ---
vec3 ch08_tonemapAgXPunchy(vec3 c) {
    const mat3 inset = mat3(
        0.842479062253094, 0.0423282422610123, 0.0423756549057051,
        0.0784335999999992, 0.878468636469772, 0.0784336,
        0.0792237451477643, 0.0791661274605434, 0.879142973793104
    );
    const mat3 outset = mat3(
        1.19687900512017, -0.0528968517574562, -0.0529716355144438,
        -0.0980208811401368, 1.15190312990417, -0.0980434501171241,
        -0.0990297440797205, -0.0989611768448433, 1.15107367264116
    );
    const float minEv = -12.47393;
    const float maxEv = 4.026069;
    c = inset * max(c, 0.0);
    c = clamp((log2(max(c, 1e-10)) - minEv) / (maxEv - minEv), 0.0, 1.0);
    vec3 x2 = c * c;
    vec3 x4 = x2 * x2;
    c = 15.5 * x4 * x2 - 40.14 * x4 * c + 31.96 * x4 - 6.868 * x2 * c + 0.4298 * x2 + 0.1191 * c - 0.00232;
    c = pow(max(c, 0.0), vec3(1.30));
    float luma = dot(c, vec3(0.2126, 0.7152, 0.0722));
    c = luma + 1.32 * (c - luma);
    c = outset * c;
    return pow(max(c, 0.0), vec3(2.2));
}

vec3 ch08_linearToSrgb(vec3 c) {
    c = clamp(c, 0.0, 1.0);
    vec3 lo = 12.92 * c;
    vec3 hi = 1.055 * pow(max(c, 1e-6), vec3(1.0 / 2.4)) - 0.055;
    return mix(lo, hi, step(vec3(0.0031308), c));
}

// --- High-Contrast Architectural Stadium Sky & Reflections ---
vec3 ch08_sky(vec3 rd) {
    float y = clamp(rd.y, 0.0, 1.0);
    // Crisp sunlit cobalt-to-ice stadium sky (never bleached grey haze)
    vec3 horizon = vec3(0.24, 0.42, 0.68);
    vec3 zenith  = vec3(0.05, 0.14, 0.34);
    vec3 col = mix(horizon, zenith, pow(y, 0.55));

    // Architectural stadium overhead softbox light strips for crisp glossy reflections
    float strip1 = smoothstep(0.74, 0.94, dot(rd, normalize(vec3(0.45, 0.84, 0.30))));
    float strip2 = smoothstep(0.80, 0.96, dot(rd, normalize(vec3(-0.58, 0.74, -0.34))));
    col += vec3(1.45, 1.38, 1.25) * strip1 + vec3(0.35, 0.75, 1.30) * strip2;

    if (rd.y < 0.0) {
        col = mix(horizon, vec3(0.03, 0.07, 0.16), clamp(-rd.y * 3.0, 0.0, 1.0));
    }
    return col;
}

// --- Shared Electromagnetic Arena Floor Pattern (Midnight-Cobalt Inset + Sunny Ice-White Perimeter) ---
vec3 ch08_arenaFloor(vec3 p) {
    float r = length(p.xz);
    // Large midnight-cobalt inset electromagnetic test bay (r < 4.6)
    float inBay = (1.0 - smoothstep(4.55, 4.65, r));
    // Sunny ice-white architectural stadium perimeter outside bay
    vec3 outerCol = vec3(0.76, 0.83, 0.92);
    vec3 innerCol = vec3(0.022, 0.052, 0.125);

    // Subtle PCB copper/cobalt circuit grid inside the dark bay
    vec2 g = abs(fract(p.xz * 0.65 - 0.5) - 0.5) / 0.5;
    float gridLine = smoothstep(0.965, 0.992, max(g.x, g.y));
    innerCol += vec3(0.03, 0.10, 0.24) * gridLine;

    // Etched diagonal PCB bus lines on the outer bay margin
    float diag = (1.0 - smoothstep(0.015, 0.045, abs(abs(p.x) - abs(p.z))));
    innerCol += vec3(0.06, 0.18, 0.38) * diag * smoothstep(2.4, 3.8, r);

    // Brushed steel curbing lip + saturated cobalt/tangerine team livery rings at bay boundary
    float steelLip = (1.0 - smoothstep(0.06, 0.14, abs(r - 4.60)));
    float orangeStripe = (1.0 - smoothstep(0.03, 0.08, abs(r - 4.86)));
    float cobaltStripe = (1.0 - smoothstep(0.03, 0.08, abs(r - 5.10)));

    // Outer ice-white architectural expansion joints
    vec2 og = abs(fract(p.xz * 0.35 - 0.5) - 0.5) / 0.5;
    float oLine = smoothstep(0.975, 0.995, max(og.x, og.y));
    outerCol = mix(outerCol, vec3(0.45, 0.56, 0.72), oLine * 0.45);

    vec3 col = mix(outerCol, innerCol, inBay);
    col = mix(col, vec3(0.55, 0.64, 0.76), steelLip * 0.9);
    col = mix(col, vec3(0.98, 0.28, 0.02), orangeStripe * 0.95);
    col = mix(col, vec3(0.02, 0.30, 0.95), cobaltStripe * 0.95);
    return col;
}

// --- Architectural Camera Setup (Elevated 3/4, Framed for 1.36:1 Mobile & 16:9 Wide) ---
void ch08_camera(vec2 fragCoord, vec3 target, float dist, float pitch, float yaw, float focal, out vec3 ro, out vec3 rd) {
    vec2 p = (2.0 * fragCoord - uResolution) / min(uResolution.x, uResolution.y);
    float cp = cos(pitch);
    float sp = sin(pitch);
    float cy = cos(yaw);
    float sy = sin(yaw);
    vec3 offset = vec3(cp * sy, sp, cp * cy) * dist;
    ro = target + offset;
    vec3 ww = ch08_safeNorm(target - ro);
    vec3 uu = ch08_safeNorm(cross(ww, vec3(0.0, 1.0, 0.0)));
    vec3 vv = cross(uu, ww);
    rd = ch08_safeNorm(p.x * uu + p.y * vv + focal * ww);
}

// ============================================================================
// LESSON-SPECIFIC SCENES (0..4)
// ============================================================================

// ----------------------------------------------------------------------------
// LESSON 3: RC CHARGING CIRCUIT
// Dark midnight-cobalt PCB circuit bench with bright copper/tangerine traces,
// glowing finned resistor, electric cyan supercapacitor, and high-contrast
// deep-navy OLED holographic oscilloscope with razor-sharp V_C(t) & I(t).
// ----------------------------------------------------------------------------

vec3 ch08_rcState() {
    float tau = clamp(uParam, 0.5, 4.0);
    float cycle = 7.6;
    float tC = mod(uTime, cycle);
    if (tC < 6.8) {
        float e = exp(-tC / tau);
        return vec3(1.0 - e, e, tC / 6.8);
    } else {
        float u = (tC - 6.8) / 0.8;
        float endVc = 1.0 - exp(-6.8 / tau);
        float vc = endVc * (1.0 - smoothstep(0.0, 1.0, u));
        return vec3(vc, 0.0, 1.0);
    }
}

void ch08_sceneConfig(out vec3 target, out float dist, out float pitch, out float yaw, out float focal, out vec3 bCenter, out vec3 bHalf) {
    target  = vec3(0.0, 0.88, -0.05);
    dist    = 4.80;
    pitch   = 0.44;
    yaw     = 0.30 + uYaw;
    focal   = 1.85;
    bCenter = vec3(0.0, 1.08, 0.0);
    bHalf   = vec3(2.55, 1.25, 1.75);
}

vec2 ch08_map(vec3 p) {
    vec3 rc = ch08_rcState();
    float vc = rc.x;

    // 1. Ice-white architectural circuit bench slab + deep midnight-navy PCB deck
    float dSlab = ch08_sdRoundBox(p - vec3(0.0, 0.11, 0.0), vec3(2.34, 0.11, 1.50), 0.04);
    vec2 res = vec2(dSlab, 1.0);

    float dDeck = ch08_sdRoundBox(p - vec3(0.0, 0.218, 0.08), vec3(2.08, 0.02, 1.22), 0.02);
    res = ch08_opU(res, vec2(dDeck, 8.0));

    // 2. DC Voltage Source Module (left-back)
    vec3 pSrc = p - vec3(-1.42, 0.52, -0.25);
    float dSrc = ch08_sdRoundBox(pSrc, vec3(0.36, 0.30, 0.44), 0.035);
    res = ch08_opU(res, vec2(dSrc, 2.0));
    float dSrcCap = ch08_sdRoundCylY(pSrc - vec3(0.0, 0.33, 0.16), 0.095, 0.055, 0.015);
    res = ch08_opU(res, vec2(dSrcCap, 6.0));
    float dSrcGnd = ch08_sdRoundCylY(pSrc - vec3(0.0, 0.33, -0.16), 0.095, 0.055, 0.015);
    res = ch08_opU(res, vec2(dSrcGnd, 7.0));

    // 3. Precision Finned Power Resistor (front center)
    vec3 pRes = p - vec3(-0.08, 0.46, 0.86);
    float dResPosts = ch08_sdRoundBox(vec3(abs(pRes.x) - 0.56, pRes.y + 0.14, pRes.z), vec3(0.065, 0.14, 0.085), 0.015);
    res = ch08_opU(res, vec2(dResPosts, 3.0));
    float dResBody = ch08_sdCapsule(pRes, vec3(-0.48, 0.0, 0.0), vec3(0.48, 0.0, 0.0), 0.13);
    res = ch08_opU(res, vec2(dResBody, 9.0));
    float finX = clamp(round(pRes.x / 0.17), -2.0, 2.0) * 0.17;
    float dFins = ch08_sdRoundBox(vec3(pRes.x - finX, pRes.y, pRes.z), vec3(0.028, 0.19, 0.19), 0.01);
    res = ch08_opU(res, vec2(dFins, 6.0));

    // 4. Cylindrical Supercapacitor Tower (right)
    vec3 pCap = p - vec3(1.42, 0.24, 0.18);
    float dCapBot = ch08_sdRoundCylY(pCap - vec3(0.0, 0.08, 0.0), 0.45, 0.08, 0.02);
    float dCapTop = ch08_sdRoundCylY(pCap - vec3(0.0, 1.38, 0.0), 0.45, 0.08, 0.02);
    res = ch08_opU(res, vec2(min(dCapBot, dCapTop), 3.0));
    float aCap = atan(pCap.z, pCap.x);
    float sCap = ch08_TAU / 3.0;
    float aSnap = floor((aCap + 0.5 * sCap) / sCap) * sCap;
    vec3 strutPos = vec3(cos(aSnap) * 0.41, 0.73, sin(aSnap) * 0.41);
    float dStrut = ch08_sdRoundCylY(pCap - strutPos, 0.026, 0.62, 0.008);
    res = ch08_opU(res, vec2(dStrut, 3.0));
    float dCoreDark = ch08_sdRoundCylY(pCap - vec3(0.0, 0.73, 0.0), 0.30, 0.58, 0.02);
    res = ch08_opU(res, vec2(dCoreDark, 2.0));
    float colH = max(0.03, vc * 0.56);
    float dChargeCol = ch08_sdRoundCylY(pCap - vec3(0.0, 0.16 + colH, 0.0), 0.33, colH, 0.02);
    res = ch08_opU(res, vec2(dChargeCol, 7.0));

    // 5. Holographic Oscilloscope Frame (back wall)
    vec3 pSc = p - vec3(0.0, 1.18, -1.16);
    float dFrameOuter = ch08_sdRoundBox(pSc, vec3(1.50, 0.82, 0.06), 0.025);
    float dFrameHole = ch08_sdBox(pSc, vec3(1.38, 0.70, 0.12));
    float dFrame = max(dFrameOuter, -dFrameHole);
    float dScFeet = ch08_sdRoundBox(vec3(abs(p.x) - 1.15, p.y - 0.30, p.z + 1.16), vec3(0.085, 0.12, 0.085), 0.02);
    res = ch08_opU(res, vec2(min(dFrame, dScFeet), 2.0));

    return res;
}

vec3 ch08_floorDetail(vec3 p, vec3 baseCol, float matId) {
    vec3 rc = ch08_rcState();
    float ic = rc.y;
    vec3 col = baseCol;

    if (matId < 0.5) {
        return ch08_arenaFloor(p);
    } else if (matId > 7.5 && matId < 8.5) {
        // Glowing copper/tangerine PCB circuit trace loop
        vec2 q = abs(p.xz - vec2(0.0, 0.22)) - vec2(1.42, 0.64);
        float dLoop = abs(length(max(q, 0.0)) + min(max(q.x, q.y), 0.0));
        float trace = (1.0 - smoothstep(0.02, 0.065, dLoop));

        float perim = atan(p.z - 0.22, p.x) / ch08_TAU;
        float pulse = 0.5 + 0.5 * sin((perim * 8.0 - uTime * (0.45 + 3.0 * ic)) * ch08_TAU);
        vec3 copperBase = vec3(0.72, 0.32, 0.06);
        vec3 activeGlow = vec3(1.0, 0.48, 0.05) * (1.8 + 2.2 * ic);
        vec3 traceCol = mix(copperBase, activeGlow, pulse * (0.30 + 0.70 * ic));
        col = mix(col, traceCol, trace);

        vec2 cg = abs(fract(p.xz * 2.5) - 0.5);
        float cLine = smoothstep(0.47, 0.495, max(cg.x, cg.y));
        col += vec3(0.03, 0.12, 0.26) * cLine;
    }
    return col;
}

vec3 ch08_heroGlow(vec3 p, vec3 n) {
    vec3 rc = ch08_rcState();
    float vc = rc.x;
    float ic = rc.y;
    vec3 dCap = vec3(1.42, 0.75, 0.18) - p;
    vec3 dRes = vec3(-0.08, 0.46, 0.86) - p;
    float aCap = 1.0 / (0.35 + dot(dCap, dCap));
    float aRes = 1.0 / (0.35 + dot(dRes, dRes));
    return vec3(0.02, 0.78, 1.0) * aCap * max(dot(n, ch08_safeNorm(dCap)), 0.0) * (0.35 + 1.25 * vc)
         + vec3(1.0, 0.38, 0.04) * aRes * max(dot(n, ch08_safeNorm(dRes)), 0.0) * (0.25 + 1.25 * ic);
}

void ch08_vfx(vec3 ro, vec3 rd, float tHit, inout vec3 col) {
    vec3 rc = ch08_rcState();
    float tau = clamp(uParam, 0.5, 4.0);

    // Analytic intersection with the 3D Deep-Navy OLED Glass Oscilloscope plane (z = -1.16)
    if (abs(rd.z) > 1e-5) {
        float tPlane = (-1.16 - ro.z) / rd.z;
        if (tPlane > 0.0 && tPlane < tHit) {
            vec3 hp = ro + rd * tPlane;
            vec2 uv = (hp.xy - vec2(0.0, 1.18)) / vec2(1.38, 0.70);
            if (abs(uv.x) < 1.0 && abs(uv.y) < 1.0) {
                vec2 g = uv * 0.5 + 0.5;
                // Rich deep midnight-navy OLED screen backing (kills sky washout completely!)
                vec3 screenBg = vec3(0.006, 0.016, 0.042);

                // Crisp oscilloscope graticule grid
                vec2 grid = abs(fract(g * vec2(6.0, 4.0)) - 0.5);
                float gLine = smoothstep(0.47, 0.495, max(grid.x, grid.y));
                vec3 sc = screenBg + vec3(0.04, 0.14, 0.30) * gLine;

                // Vertical dashed marker at t = tau
                float tauU = tau / 6.8;
                float dTau = abs(g.x - tauU);
                float dashY = step(0.38, fract(g.y * 12.0));
                sc += vec3(0.75, 0.90, 1.0) * (1.0 - smoothstep(0.003, 0.013, dTau)) * dashY * 0.95;

                // Horizontal dashed marker at 63.2% (1 - 1/e)
                float d63 = abs(g.y - 0.6321);
                float dashX = step(0.38, fract(g.x * 16.0));
                sc += vec3(0.75, 0.90, 1.0) * (1.0 - smoothstep(0.004, 0.015, d63)) * dashX * 0.75;

                // Exact curves V_C(t) = 1 - exp(-t/tau) and I(t) = exp(-t/tau)
                float tAtX = g.x * 6.8;
                float vcCurve = 1.0 - exp(-tAtX / tau);
                float icCurve = exp(-tAtX / tau);

                float dVc = abs(g.y - vcCurve);
                float dIc = abs(g.y - icCurve);

                float traced = g.x <= rc.z ? 1.65 : 0.45;
                sc += vec3(0.06, 0.90, 1.0) * (exp(-dVc * 58.0) * 2.2 + exp(-dVc * 16.0) * 0.32) * traced;
                sc += vec3(1.0, 0.44, 0.06) * (exp(-dIc * 60.0) * 1.9 + exp(-dIc * 16.0) * 0.25) * traced;

                // Live glowing cursor orbs at current cycle time
                vec2 curVc = vec2(rc.z, rc.x);
                vec2 curIc = vec2(rc.z, rc.y);
                float dotVc = exp(-length((g - curVc) * vec2(1.9, 1.0)) * 32.0);
                float dotIc = exp(-length((g - curIc) * vec2(1.9, 1.0)) * 36.0);
                sc += vec3(0.75, 0.98, 1.0) * dotVc * 3.0;
                sc += vec3(1.0, 0.72, 0.28) * dotIc * 2.4;

                // Highlight at (tau, 63.2%) intersection
                float dotTau = exp(-length((g - vec2(tauU, 0.6321)) * vec2(1.9, 1.0)) * 38.0);
                sc += vec3(1.2, 1.25, 1.3) * dotTau * 1.4;

                // Composite as 92% opaque dark OLED glass so curves always POP
                col = mix(col, sc, 0.92);
            }
        }
    }
}


// ============================================================================
// SHARED BOUNDED RAYMARCHER, NORMALS, SHADOWS, AO & HIGH-CONTRAST PBR SHADING
// ============================================================================

vec2 ch08_march(vec3 ro, vec3 rd, float tMin, float tMax) {
    float t = tMin;
    for (int i = 0; i < 80; i++) {
        vec3 p = ro + rd * t;
        vec2 h = ch08_map(p);
        if (h.x < 0.0012 * (1.0 + 0.14 * t)) {
            return vec2(t, h.y);
        }
        t += h.x * 0.92;
        if (t > tMax) break;
    }
    return vec2(-1.0, -1.0);
}

vec3 ch08_calcNormal(vec3 p) {
    const float e = 0.0015;
    vec2 k = vec2(1.0, -1.0);
    return ch08_safeNorm(
        k.xyy * ch08_map(p + k.xyy * e).x +
        k.yyx * ch08_map(p + k.yyx * e).x +
        k.yxy * ch08_map(p + k.yxy * e).x +
        k.xxx * ch08_map(p + k.xxx * e).x
    );
}

float ch08_softShadow(vec3 ro, vec3 rd, float tMin, float tMax, float k) {
    float res = 1.0;
    float t = tMin;
    for (int i = 0; i < 28; i++) {
        float h = ch08_map(ro + rd * t).x;
        if (h < 0.001) return 0.0;
        res = min(res, k * h / max(t, 1e-4));
        t += clamp(h, 0.025, 0.35);
        if (t > tMax) break;
    }
    return clamp(res, 0.0, 1.0);
}

float ch08_calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 4; i++) {
        float h = 0.03 + 0.14 * float(i);
        float d = ch08_map(p + n * h).x;
        occ += (h - d) * sca;
        sca *= 0.65;
    }
    return clamp(1.0 - 2.8 * occ, 0.0, 1.0);
}

vec3 ch08_shade(vec3 p, vec3 n, vec3 v, float matId) {
    vec3 albedo = vec3(0.86, 0.90, 0.96);
    float metallic = 0.0;
    float rough = 0.30;
    float clearcoat = 0.25;
    vec3 emissive = vec3(0.0);

    if (matId < 0.5) {
        // 0: Electromagnetic arena floor (midnight-cobalt bay + sunny ice-white perimeter)
        albedo = vec3(0.03, 0.06, 0.14);
        rough = 0.28;
        clearcoat = 0.22;
    } else if (matId < 1.5) {
        // 1: Sunny ice-white architectural plinth
        albedo = vec3(0.86, 0.91, 0.97);
        rough = 0.22;
        clearcoat = 0.45;
    } else if (matId < 2.5) {
        // 2: Deep midnight-navy anodized chassis / baffle
        albedo = vec3(0.016, 0.040, 0.095);
        metallic = 0.28;
        rough = 0.26;
        clearcoat = 0.45;
    } else if (matId < 3.5) {
        // 3: Brushed titanium / machined steel
        albedo = vec3(0.64, 0.72, 0.82);
        metallic = 0.88;
        rough = 0.18;
        clearcoat = 0.35;
    } else if (matId < 4.5) {
        // 4: Vivid Rocket League Tangerine Glossy Enamel
        albedo = vec3(0.98, 0.14, 0.005);
        metallic = 0.06;
        rough = 0.15;
        clearcoat = 0.95;
        emissive = vec3(0.24, 0.035, 0.0);
    } else if (matId < 5.5) {
        // 5: Vivid Rocket League Cobalt Glossy Enamel
        albedo = vec3(0.006, 0.15, 0.92);
        metallic = 0.06;
        rough = 0.15;
        clearcoat = 0.95;
        emissive = vec3(0.0, 0.04, 0.22);
    } else if (matId < 6.5) {
        // 6: Emissive Vivid Tangerine Accent
        albedo = vec3(1.0, 0.30, 0.02);
        rough = 0.14;
        clearcoat = 0.7;
        emissive = vec3(2.2, 0.58, 0.04);
    } else if (matId < 7.5) {
        // 7: Emissive Electric Cyan Accent
        albedo = vec3(0.02, 0.68, 1.0);
        rough = 0.14;
        clearcoat = 0.7;
        emissive = vec3(0.05, 1.15, 2.2);
    } else if (matId < 8.5) {
        // 8: Deep Midnight-Navy PCB / Obsidian Dial
        albedo = vec3(0.008, 0.020, 0.052);
        metallic = 0.08;
        rough = 0.16;
        clearcoat = 0.55;
    } else {
        // 9: Crisp White Ceramic Insulator
        albedo = vec3(0.92, 0.95, 0.99);
        rough = 0.18;
        clearcoat = 0.55;
    }

    albedo = ch08_floorDetail(p, albedo, matId);

    // High-contrast directional stadium lighting
    vec3 lKey = normalize(vec3(0.56, 0.80, 0.42));
    vec3 lRim = normalize(vec3(-0.66, 0.46, -0.58));
    vec3 rDir = reflect(-v, n);

    float ndlKey = max(dot(n, lKey), 0.0);
    float ndlRim = max(dot(n, lRim), 0.0);
    float ndv    = max(dot(n, v), 0.0);

    // Crisp shadows & deep navy AO
    float sh = 1.0;
    if (ndlKey > 0.001) {
        sh = ch08_softShadow(p + n * 0.012, lKey, 0.04, 7.0, 12.0);
    }
    float ao = ch08_calcAO(p, n);

    // Deep midnight-navy shadow & contact AO (never washed out!)
    vec3 shadowTint = mix(vec3(0.025, 0.06, 0.15), vec3(1.0), sh);
    vec3 aoTint     = mix(vec3(0.020, 0.05, 0.13), vec3(1.0), ao);

    vec3 hKey = ch08_safeNorm(lKey + v);
    vec3 hRim = ch08_safeNorm(lRim + v);
    float specPow = mix(180.0, 18.0, rough * rough);
    float specKey = pow(max(dot(n, hKey), 0.0), specPow) * (specPow + 8.0) * 0.055;
    float specRim = pow(max(dot(n, hRim), 0.0), 56.0) * 0.65;

    float fres = pow(max(1.0 - ndv, 0.0), 5.0);
    float coatSpec = pow(max(dot(n, hKey), 0.0), 240.0) * 1.8 * clearcoat;
    vec3 envRefl = ch08_sky(rDir);

    vec3 F0 = mix(vec3(0.03), albedo, metallic);
    vec3 diffCol = albedo * (1.0 - metallic);

    // Strong directional key sun + cool stadium bounce
    vec3 col = diffCol * (
        vec3(1.45, 1.38, 1.28) * ndlKey * shadowTint +
        vec3(0.18, 0.42, 0.85) * ndlRim * 0.55 * ao +
        vec3(0.14, 0.22, 0.38) * (0.45 + 0.55 * n.y) * aoTint
    );

    // Controlled metallic & clearcoat reflections (preserves deep dark values!)
    col += (F0 + (1.0 - F0) * fres) * envRefl * mix(0.42, 0.06, rough) * ao;
    col += mix(vec3(1.0), albedo, metallic) * (specKey * sh + specRim * 0.45);
    col += vec3(1.0, 0.98, 0.95) * coatSpec * sh;
    col += envRefl * clearcoat * (0.015 + 0.22 * fres) * ao;

    // Local colored glow bounce from hero physics elements
    col += (diffCol + vec3(0.04)) * ch08_heroGlow(p, n);

    col += emissive;
    return col;
}

// ============================================================================
// MAIN ENTRY POINT: vec3 study(vec2 fragCoord)
// ============================================================================
vec3 study(vec2 fragCoord) {
    vec3 target, bCenter, bHalf;
    float dist, pitch, yaw, focal;
    ch08_sceneConfig(target, dist, pitch, yaw, focal, bCenter, bHalf);

    vec3 ro, rd;
    ch08_camera(fragCoord, target, dist, pitch, yaw, focal, ro, rd);

    // 1. Analytic floor intersection (y = 0)
    float tFloor = ch08_iPlaneY(ro, rd, 0.0);
    float tHit = ch08_INF;
    float matId = -1.0;

    if (tFloor > 0.0 && tFloor < 50.0) {
        tHit = tFloor;
        matId = 0.0;
    }

    // 2. Analytic bounding-box clipped raymarching for the 3D apparatus
    vec2 boxHit = ch08_iBox(ro, rd, bCenter, bHalf);
    if (boxHit.y > 0.0 && boxHit.x < tHit) {
        vec2 m = ch08_march(ro, rd, boxHit.x, min(boxHit.y, tHit));
        if (m.x > 0.0 && m.x < tHit) {
            tHit = m.x;
            matId = m.y;
        }
    }

    // 3. Shading or Stadium Sky Dome (NO white fog washout!)
    vec3 col;
    if (matId >= 0.0) {
        vec3 p = ro + rd * tHit;
        vec3 n = (matId < 0.5) ? vec3(0.0, 1.0, 0.0) : ch08_calcNormal(p);
        col = ch08_shade(p, n, -rd, matId);

        // Subtle far-horizon distance blend only beyond r > 14 (zero foreground/midground fog!)
        float farFade = smoothstep(14.0, 42.0, tHit);
        col = mix(col, ch08_sky(vec3(rd.x, max(rd.y, 0.04), rd.z)), farFade * 0.65);
    } else {
        col = ch08_sky(rd);
    }

    // 4. Depth-tested 3D luminous physics VFX (field lines, arcs, OLED scope, trails)
    ch08_vfx(ro, rd, tHit, col);

    // 5. Exposure -> AgX Punchy Tonemap -> Linear-to-sRGB -> Subtle Dither
    col *= 1.05;
    col = ch08_tonemapAgXPunchy(col);
    col = ch08_linearToSrgb(col);

    float dither = (ch08_hash12(fragCoord) - 0.5) / 255.0;
    return clamp(col + dither, 0.0, 1.0);
}

void main() {
    // Keep the full apparatus in frame in a narrow viewport.
    vec2 center = 0.5 * uResolution;
    float fit = max(1.0, 1.60 * uResolution.y / uResolution.x);
    outColor = vec4(study((gl_FragCoord.xy - center) * fit + center), 1.0);
}
