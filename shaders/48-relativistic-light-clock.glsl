#version 300 es
// Kinetic Atlas | 48 | Relativistic light clock
// The moving photon travels diagonally between mirrors, so the laboratory measures longer ticks.
// Δt = γ Δt_0,   γ = 1 / √(1 − v²/c²)
// uParam: Clock speed (c), default 0.75, range 0.0 to 0.95.
// uResolution: framebuffer size in pixels. uTime: elapsed seconds. uYaw: camera offset in radians.
// Sources and notices: https://github.com/gokayfem/kinetic-atlas/tree/main/licenses

precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime, uParam, uYaw;
out vec4 outColor;

const float ch10_PI  = 3.14159265359;
const float ch10_TAU = 6.28318530718;

const float ch10_MAT_FLOOR     = 1.0;
const float ch10_MAT_WHITE     = 2.0;
const float ch10_MAT_COBALT    = 3.0;
const float ch10_MAT_TANGERINE = 4.0;
const float ch10_MAT_METAL     = 5.0;
const float ch10_MAT_NAVY      = 6.0;
const float ch10_MAT_EMIT_A    = 7.0;
const float ch10_MAT_EMIT_B    = 8.0;
const float ch10_MAT_SPEC      = 9.0;
const float ch10_MAT_DAUGHTER  = 10.0;
const float ch10_MAT_PANEL     = 11.0;

// -----------------------------------------------------------------------------
// Hash & Math Helpers (PCG integer hash, NaN-safe)
// -----------------------------------------------------------------------------

uint ch10_pcg(uint v) {
    uint state = v * 747796405u + 2891336453u;
    uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
    return (word >> 22u) ^ word;
}

float ch10_hash11(float p) {
    uint u = ch10_pcg(uint(int(floor(p)) + 1024));
    return float(u) * (1.0 / 4294967295.0);
}

float ch10_hash13(vec3 p) {
    ivec3 ip = ivec3(floor(p)) + ivec3(512);
    uint h = ch10_pcg(uint(ip.x) ^ ch10_pcg(uint(ip.y) ^ ch10_pcg(uint(ip.z))));
    return float(h) * (1.0 / 4294967295.0);
}

mat2 ch10_rot2(float a) {
    float c = cos(a);
    float s = sin(a);
    return mat2(c, -s, s, c);
}

vec3 ch10_srgbToLin(vec3 c) {
    return pow(max(c, vec3(0.0)), vec3(2.2));
}

vec3 ch10_linToSrgb(vec3 c) {
    c = clamp(c, 0.0, 1.0);
    return mix(12.92 * c, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), c));
}

vec3 ch10_tonemap(vec3 x) {
    x = max(x, vec3(0.0));
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// -----------------------------------------------------------------------------
// Physics Color & Spectral Helpers
// -----------------------------------------------------------------------------

vec3 ch10_wavelengthToRGB(float nm) {
    vec3 col = vec3(0.0);
    if (nm >= 380.0 && nm < 440.0) {
        col = vec3(-(nm - 440.0) / 60.0, 0.0, 1.0);
    } else if (nm >= 440.0 && nm < 490.0) {
        col = vec3(0.0, (nm - 440.0) / 50.0, 1.0);
    } else if (nm >= 490.0 && nm < 510.0) {
        col = vec3(0.0, 1.0, -(nm - 510.0) / 20.0);
    } else if (nm >= 510.0 && nm < 580.0) {
        col = vec3((nm - 510.0) / 70.0, 1.0, 0.0);
    } else if (nm >= 580.0 && nm < 645.0) {
        col = vec3(1.0, -(nm - 645.0) / 65.0, 0.0);
    } else if (nm >= 645.0 && nm <= 780.0) {
        col = vec3(1.0, 0.0, 0.0);
    }
    if (nm < 380.0) {
        float u = clamp((nm - 240.0) / 140.0, 0.0, 1.0);
        col = mix(vec3(0.36, 0.12, 0.92), vec3(0.58, 0.22, 1.0), u);
    } else if (nm > 780.0) {
        float u = clamp((nm - 780.0) / 520.0, 0.0, 1.0);
        col = mix(vec3(0.95, 0.12, 0.04), vec3(0.45, 0.05, 0.03), u);
    } else {
        float edge = 1.0;
        if (nm < 415.0) edge = 0.55 + 0.45 * (nm - 380.0) / 35.0;
        else if (nm > 710.0) edge = 0.55 + 0.45 * (780.0 - nm) / 70.0;
        col *= edge;
    }
    return ch10_srgbToLin(clamp(col, 0.0, 1.0));
}

vec3 ch10_blackbodyColor(float kelvin) {
    float t = clamp(kelvin, 1500.0, 12000.0) / 100.0;
    float r, g, b;
    if (t <= 66.0) {
        r = 1.0;
        g = clamp((99.4708025861 * log(max(t, 1.0)) - 161.1195681661) / 255.0, 0.0, 1.0);
        if (t <= 19.0) {
            b = 0.0;
        } else {
            b = clamp((138.5177312231 * log(max(t - 10.0, 1.0)) - 305.0447927307) / 255.0, 0.0, 1.0);
        }
    } else {
        r = clamp((329.698727446 * pow(max(t - 60.0, 0.01), -0.1332047592)) / 255.0, 0.0, 1.0);
        g = clamp((288.1221695283 * pow(max(t - 60.0, 0.01), -0.0755148492)) / 255.0, 0.0, 1.0);
        b = 1.0;
    }
    return ch10_srgbToLin(vec3(r, g, b));
}

// -----------------------------------------------------------------------------
// SDF Primitives & Analytic Intersections
// -----------------------------------------------------------------------------

vec2 ch10_opU(vec2 a, vec2 b) {
    return (a.x < b.x) ? a : b;
}

float ch10_sdBox(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}

float ch10_sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

float ch10_sdCylinder(vec3 p, float h, float r) {
    vec2 d = abs(vec2(length(p.xz), p.y)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float ch10_sdCylinderX(vec3 p, float h, float r) {
    vec2 d = abs(vec2(length(p.yz), p.x)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float ch10_sdCapsule(vec3 p, vec3 a, vec3 b, float r) {
    vec3 pa = p - a;
    vec3 ba = b - a;
    float denom = max(dot(ba, ba), 1e-6);
    float h = clamp(dot(pa, ba) / denom, 0.0, 1.0);
    return length(pa - ba * h) - r;
}

float ch10_sdTorus(vec3 p, vec2 t) {
    vec2 q = vec2(length(p.xz) - t.x, p.y);
    return length(q) - t.y;
}

float ch10_iPlaneY(vec3 ro, vec3 rd, float y) {
    if (abs(rd.y) < 1e-5) return -1.0;
    float t = (y - ro.y) / rd.y;
    return (t > 0.0) ? t : -1.0;
}

vec2 ch10_iBox(vec3 ro, vec3 rd, vec3 bmin, vec3 bmax) {
    vec3 invR = 1.0 / (rd + vec3(lessThan(abs(rd), vec3(1e-6))) * 1e-6);
    vec3 t0 = (bmin - ro) * invR;
    vec3 t1 = (bmax - ro) * invR;
    vec3 tsmall = min(t0, t1);
    vec3 tbig = max(t0, t1);
    float tmin = max(max(tsmall.x, tsmall.y), tsmall.z);
    float tmax = min(min(tbig.x, tbig.y), tbig.z);
    return vec2(tmin, tmax);
}

vec2 ch10_rayPointDist(vec3 ro, vec3 rd, vec3 pt) {
    float t = max(dot(pt - ro, rd), 0.0);
    float d = length((ro + rd * t) - pt);
    return vec2(d, t);
}

vec2 ch10_raySegDist(vec3 ro, vec3 rd, vec3 a, vec3 b) {
    vec3 u = rd;
    vec3 v = b - a;
    vec3 w = ro - a;
    float a1 = dot(u, u);
    float b1 = dot(u, v);
    float c1 = dot(v, v);
    float d1 = dot(u, w);
    float e1 = dot(v, w);
    float D = a1 * c1 - b1 * b1;
    float sc, tc;
    if (D < 1e-5) {
        sc = 0.0;
        tc = (b1 > c1) ? (d1 / max(b1, 1e-5)) : (e1 / max(c1, 1e-5));
    } else {
        sc = (b1 * e1 - c1 * d1) / D;
        tc = (a1 * e1 - b1 * d1) / D;
    }
    tc = clamp(tc, 0.0, 1.0);
    sc = max(dot((a + v * tc) - ro, u), 0.0);
    vec3 pRay = ro + u * sc;
    vec3 pSeg = a + v * tc;
    return vec2(length(pRay - pSeg), sc);
}

// -----------------------------------------------------------------------------
// High-Contrast Modern Science Spectrometry Arena (Deep Navy + Sunny Ice-White)
// -----------------------------------------------------------------------------

vec3 ch10_sky(vec3 rd, vec3 sunDir) {
    float y = clamp(rd.y, 0.0, 1.0);
    // Rich midnight-cobalt architectural dome with crisp stadium light ribs
    vec3 horizon = ch10_srgbToLin(vec3(0.06, 0.13, 0.28));
    vec3 midSky  = ch10_srgbToLin(vec3(0.04, 0.09, 0.21));
    vec3 zenith  = ch10_srgbToLin(vec3(0.02, 0.05, 0.13));
    vec3 col = mix(horizon, midSky, smoothstep(0.0, 0.35, y));
    col = mix(col, zenith, smoothstep(0.30, 0.90, y));

    // Crisp sunny ice-white perimeter stadium light-band near the horizon
    float band = smoothstep(0.00, 0.04, y) * (1.0 - smoothstep(0.06, 0.16, y));
    col += ch10_srgbToLin(vec3(0.18, 0.34, 0.62)) * band * 0.55;

    // Architectural ceiling structural ribs
    float az = atan(rd.z, rd.x);
    float rib = smoothstep(0.90, 0.985, abs(sin(az * 6.0))) * smoothstep(0.04, 0.25, y) * (1.0 - smoothstep(0.55, 0.88, y));
    col += ch10_srgbToLin(vec3(0.16, 0.32, 0.58)) * rib * 0.35;

    // Directional stadium key light bloom
    float sunAmt = max(dot(rd, sunDir), 0.0);
    col += vec3(0.95, 0.88, 0.78) * (0.14 * pow(sunAmt, 12.0) + 0.45 * pow(sunAmt, 96.0));
    return col;
}

vec3 ch10_floorPattern(vec3 p, float dist, out float floorRough, out float floorCC) {
    // Large midnight-cobalt inset spectrometer arena surrounded by sunny ice-white outer housing
    float r = length(p.xz);
    vec2 aBox = abs(p.xz);
    float dArena = max(aBox.x - 3.35, aBox.y - 2.45);
    float inArena = 1.0 - smoothstep(-0.04, 0.04, dArena);
    float steelLip = smoothstep(-0.14, -0.06, dArena) * (1.0 - smoothstep(0.04, 0.12, dArena));
    float liveryStripe = smoothstep(-0.24, -0.18, dArena) * (1.0 - smoothstep(-0.14, -0.10, dArena));

    // Deep midnight-navy spectrometer deck vs sunny ice-white architectural perimeter
    vec3 navyDeck   = ch10_srgbToLin(vec3(0.055, 0.105, 0.22));
    vec3 iceOuter   = ch10_srgbToLin(vec3(0.76, 0.84, 0.93));
    vec3 steelCol   = ch10_srgbToLin(vec3(0.52, 0.60, 0.72));
    vec3 cobaltCol  = ch10_srgbToLin(vec3(0.04, 0.42, 1.0));
    vec3 tangCol    = ch10_srgbToLin(vec3(1.0, 0.36, 0.05));
    vec3 cyanInk    = ch10_srgbToLin(vec3(0.10, 0.68, 0.96));

    float fade = exp(-0.012 * dist * dist);

    // Inset metric calibration rules inside the midnight-cobalt arena
    vec2 gMaj = abs(fract(p.xz + 0.5) - 0.5);
    float lineMaj = 1.0 - smoothstep(0.008, 0.022, min(gMaj.x, gMaj.y));
    vec2 gMin = abs(fract(p.xz * 4.0 + 0.5) - 0.5);
    float lineMin = 1.0 - smoothstep(0.016, 0.042, min(gMin.x, gMin.y));

    // Concentric precision reticle ring inside arena
    float ring = 1.0 - smoothstep(0.010, 0.025, abs(r - 1.95));
    float ang = atan(p.z, p.x);
    float tick = (1.0 - smoothstep(0.02, 0.06, abs(fract(ang * 36.0 / ch10_TAU + 0.5) - 0.5)))
               * smoothstep(1.86, 1.90, r) * (1.0 - smoothstep(2.02, 2.07, r));

    vec3 innerCol = navyDeck;
    innerCol = mix(innerCol, cobaltCol, (0.28 * lineMaj + 0.08 * lineMin) * fade);
    innerCol = mix(innerCol, cyanInk, (0.35 * ring + 0.45 * tick) * fade);

    // Outer sunny ice-white architectural stadium deck with crisp navy expansion joints
    vec2 gOut = abs(fract(p.xz * 0.5 + 0.5) - 0.5);
    float outJoint = 1.0 - smoothstep(0.006, 0.016, min(gOut.x, gOut.y));
    vec3 outerCol = mix(iceOuter, ch10_srgbToLin(vec3(0.16, 0.28, 0.48)), 0.35 * outJoint * fade);

    vec3 col = mix(outerCol, innerCol, inArena);
    // Split team-livery curb stripe: cobalt on -X, tangerine on +X
    vec3 teamCol = mix(cobaltCol, tangCol, smoothstep(-0.15, 0.15, p.x));
    col = mix(col, teamCol, liveryStripe * 0.92);
    col = mix(col, steelCol, steelLip * 0.95);

    floorRough = mix(0.28, 0.18, inArena);
    floorCC = mix(0.45, 0.78, inArena);
    return col;
}

vec3 ch10_shadePBR(
    vec3 p, vec3 n, vec3 v,
    vec3 albedo, float rough, float metal, float clearcoat,
    vec3 sunDir, float shadow, float ao, vec3 emitCol
) {
    vec3 l = sunDir;
    vec3 h = normalize(v + l);
    float NoL = max(dot(n, l), 0.0);
    float NoV = max(dot(n, v), 1e-4);
    float NoH = max(dot(n, h), 0.0);
    float VoH = max(dot(v, h), 0.0);

    // Deep midnight-navy contact shadow tint (#060E20) for dramatic contrast
    vec3 shadowTint = mix(vec3(0.025, 0.055, 0.14), vec3(1.0), shadow);
    vec3 sunCol = vec3(2.85, 2.74, 2.58);

    // GGX specular
    float a = max(rough * rough, 0.012);
    float a2 = a * a;
    float denom = NoH * NoH * (a2 - 1.0) + 1.0;
    float D = a2 / max(ch10_PI * denom * denom, 1e-5);
    vec3 f0 = mix(vec3(0.04), albedo, metal);
    vec3 F = f0 + (1.0 - f0) * pow(max(1.0 - VoH, 0.0), 5.0);
    float kG = (rough + 1.0);
    kG = (kG * kG) * 0.125;
    float G = (NoV / (NoV * (1.0 - kG) + kG)) * (NoL / (NoL * (1.0 - kG) + kG));
    vec3 spec = (D * G * F) / max(4.0 * NoV * NoL, 0.002);

    vec3 diff = albedo * (1.0 - metal) / ch10_PI;
    vec3 direct = (diff + spec) * NoL * sunCol * shadowTint;

    // Clearcoat lobe for glossy cobalt & tangerine enamel
    if (clearcoat > 0.01) {
        float ccA = 0.055;
        float ccDen = NoH * NoH * (ccA * ccA - 1.0) + 1.0;
        float ccD = (ccA * ccA) / max(ch10_PI * ccDen * ccDen, 1e-5);
        float ccF = 0.04 + 0.96 * pow(max(1.0 - VoH, 0.0), 5.0);
        direct += vec3(ccD * ccF * 0.30) * NoL * sunCol * shadow * clearcoat;
    }

    // Controlled stadium hemisphere fill + warm bounce (no washed-out ambient)
    vec3 skyFill = mix(vec3(0.08, 0.14, 0.28), vec3(0.32, 0.50, 0.80), 0.5 + 0.5 * n.y);
    vec3 bounceDir = normalize(vec3(-l.x, 0.22, -l.z));
    float bounce = max(dot(n, bounceDir), 0.0);
    vec3 indirect = albedo * (1.0 - metal) * (skyFill * 0.42 + vec3(0.24, 0.30, 0.44) * bounce * 0.26) * ao;

    // Crisp grazing environment reflection
    vec3 refl = reflect(-v, n);
    vec3 envCol = ch10_sky(refl, sunDir) * 1.45;
    vec3 fresEnv = f0 + (max(vec3(1.0 - rough), f0) - f0) * pow(max(1.0 - NoV, 0.0), 4.0);
    vec3 envSpec = envCol * fresEnv * (0.48 + 0.40 * clearcoat) * ao * smoothstep(-0.20, 0.30, refl.y);

    // Crisp electric-sky rim highlight for unmistakable 3D silhouette separation
    float rim = pow(max(1.0 - NoV, 0.0), 3.2) * smoothstep(-0.15, 0.65, n.y) * 0.28;
    vec3 rimCol = vec3(0.42, 0.72, 1.0) * rim * ao;

    return direct + indirect + envSpec + rimCol + emitCol;
}


float ch10_clockH() { return 1.32; }
float ch10_clockY0() { return 0.28; }

void ch10_clockKinematics(out float beta, out float gamma, out float xCar, out float yStat, out float yMov, out float vVis) {
    beta = clamp(uParam, 0.0, 0.95);
    gamma = 1.0 / sqrt(max(1.0 - beta * beta, 0.01));
    float rate0 = 0.85;
    float H = ch10_clockH();
    float cVis = 2.0 * H * rate0;
    vVis = beta * cVis;

    float ph0 = uTime * rate0;
    yStat = ch10_clockY0() + H * abs(fract(ph0) * 2.0 - 1.0);

    float phM = uTime * (rate0 / gamma);
    yMov = ch10_clockY0() + H * abs(fract(phM) * 2.0 - 1.0);

    if (beta < 0.005) {
        xCar = 0.0;
    } else {
        // Start near x = +0.55 at t = 0 so diagonal zigzag path is prominently visible immediately
        xCar = -1.95 + mod(uTime * vVis + 2.50, 3.90);
    }
}

vec2 ch10_map(vec3 p) {
    float beta, gamma, xCar, yStat, yMov, vVis;
    ch10_clockKinematics(beta, gamma, xCar, yStat, yMov, vVis);
    float H = ch10_clockH();
    float y0 = ch10_clockY0();
    vec2 res = vec2(1e5, 0.0);

    // 0. Dark-navy spacetime light-screen backdrop behind the dual tracks
    float dScreen = ch10_sdRoundBox(p - vec3(0.0, 0.96, -1.32), vec3(2.32, 0.92, 0.05), 0.025);
    res = ch10_opU(res, vec2(dScreen, ch10_MAT_PANEL));
    float dScreenFrame = max(
        ch10_sdRoundBox(p - vec3(0.0, 0.96, -1.36), vec3(2.40, 1.00, 0.06), 0.03),
        -ch10_sdBox(p - vec3(0.0, 0.96, -1.28), vec3(2.28, 0.88, 0.12))
    );
    res = ch10_opU(res, vec2(dScreenFrame, ch10_MAT_WHITE));

    // 1. Back Track (z = -0.82): Stationary Reference Light Clock (Cobalt)
    float dTrack0 = ch10_sdRoundBox(p - vec3(0.0, 0.07, -0.82), vec3(2.28, 0.07, 0.34), 0.025);
    res = ch10_opU(res, vec2(dTrack0, ch10_MAT_WHITE));

    vec3 sp = p - vec3(0.0, 0.0, -0.82);
    float dSBot = ch10_sdRoundBox(sp - vec3(0.0, y0 - 0.05, 0.0), vec3(0.38, 0.05, 0.28), 0.02);
    float dSTop = ch10_sdRoundBox(sp - vec3(0.0, y0 + H + 0.05, 0.0), vec3(0.38, 0.05, 0.28), 0.02);
    res = ch10_opU(res, vec2(min(dSBot, dSTop), ch10_MAT_COBALT));
    float dSMirB = ch10_sdBox(sp - vec3(0.0, y0 + 0.005, 0.0), vec3(0.30, 0.012, 0.22));
    float dSMirT = ch10_sdBox(sp - vec3(0.0, y0 + H - 0.005, 0.0), vec3(0.30, 0.012, 0.22));
    res = ch10_opU(res, vec2(min(dSMirB, dSMirT), ch10_MAT_METAL));
    float dSStrutL = ch10_sdCapsule(sp, vec3(-0.33, y0, -0.22), vec3(-0.33, y0 + H, -0.22), 0.028);
    float dSStrutR = ch10_sdCapsule(sp, vec3( 0.33, y0, -0.22), vec3( 0.33, y0 + H, -0.22), 0.028);
    res = ch10_opU(res, vec2(min(dSStrutL, dSStrutR), ch10_MAT_NAVY));

    // 2. Front Track (z = 0.65): Moving Light Clock Carriage (Tangerine)
    float dTrack1 = ch10_sdRoundBox(p - vec3(0.0, 0.07, 0.65), vec3(2.28, 0.07, 0.36), 0.025);
    res = ch10_opU(res, vec2(dTrack1, ch10_MAT_WHITE));
    float dRailA = ch10_sdBox(p - vec3(0.0, 0.15, 0.49), vec3(2.18, 0.018, 0.028));
    float dRailB = ch10_sdBox(p - vec3(0.0, 0.15, 0.81), vec3(2.18, 0.018, 0.028));
    res = ch10_opU(res, vec2(min(dRailA, dRailB), ch10_MAT_METAL));

    vec3 mp = p - vec3(xCar, 0.0, 0.65);
    float dMBot = ch10_sdRoundBox(mp - vec3(0.0, y0 - 0.05, 0.0), vec3(0.38, 0.05, 0.28), 0.02);
    float dMTop = ch10_sdRoundBox(mp - vec3(0.0, y0 + H + 0.05, 0.0), vec3(0.38, 0.05, 0.28), 0.02);
    res = ch10_opU(res, vec2(min(dMBot, dMTop), ch10_MAT_TANGERINE));
    float dMMirB = ch10_sdBox(mp - vec3(0.0, y0 + 0.005, 0.0), vec3(0.30, 0.012, 0.22));
    float dMMirT = ch10_sdBox(mp - vec3(0.0, y0 + H - 0.005, 0.0), vec3(0.30, 0.012, 0.22));
    res = ch10_opU(res, vec2(min(dMMirB, dMMirT), ch10_MAT_METAL));
    float dMStrutL = ch10_sdCapsule(mp, vec3(-0.33, y0, -0.22), vec3(-0.33, y0 + H, -0.22), 0.028);
    float dMStrutR = ch10_sdCapsule(mp, vec3( 0.33, y0, -0.22), vec3( 0.33, y0 + H, -0.22), 0.028);
    res = ch10_opU(res, vec2(min(dMStrutL, dMStrutR), ch10_MAT_NAVY));

    // 3. Lorentz Factor gamma Telemetry Column at (2.36, 0.0, -0.08)
    float dGCol = ch10_sdCylinder(p - vec3(2.36, 0.90, -0.08), 0.90, 0.13);
    res = ch10_opU(res, vec2(dGCol, ch10_MAT_NAVY));
    float gHeight = clamp(gamma * 0.50, 0.45, 1.72);
    float dGBar = ch10_sdCylinder(p - vec3(2.36, 0.5 * gHeight, -0.08), 0.5 * gHeight, 0.155);
    res = ch10_opU(res, vec2(dGBar, ch10_MAT_EMIT_B));

    return res;
}

vec3 ch10_lessonBoundsMin() { return vec3(-2.55, 0.0, -1.50); }
vec3 ch10_lessonBoundsMax() { return vec3( 2.65, 2.05, 1.15); }

void ch10_lessonCamera(out vec3 ro, out vec3 ta) {
    float yaw = 0.24 + uYaw;
    ta = vec3(0.05, 0.85, -0.10);
    ro = ta + vec3(sin(yaw) * 4.70, 2.00, cos(yaw) * 4.70);
}

vec3 ch10_lessonMatColor(float matId, vec3 p, out float rough, out float metal, out float cc, out vec3 emit) {
    rough = 0.28; metal = 0.0; cc = 0.0; emit = vec3(0.0);
    if (matId == ch10_MAT_WHITE) {
        rough = 0.24; cc = 0.45;
        return ch10_srgbToLin(vec3(0.88, 0.92, 0.97));
    } else if (matId == ch10_MAT_PANEL) {
        rough = 0.22; cc = 0.55;
        vec3 col = ch10_srgbToLin(vec3(0.04, 0.08, 0.18));
        float gridX = 1.0 - smoothstep(0.008, 0.018, abs(fract(p.x * 2.0) - 0.5));
        float gridY = 1.0 - smoothstep(0.008, 0.018, abs(fract(p.y * 2.0) - 0.5));
        col += ch10_srgbToLin(vec3(0.08, 0.30, 0.62)) * max(gridX, gridY) * 0.35;
        return col;
    } else if (matId == ch10_MAT_COBALT) {
        rough = 0.15; cc = 0.92;
        return ch10_srgbToLin(vec3(0.04, 0.38, 1.0));
    } else if (matId == ch10_MAT_TANGERINE) {
        rough = 0.15; cc = 0.92;
        return ch10_srgbToLin(vec3(1.0, 0.36, 0.05));
    } else if (matId == ch10_MAT_METAL) {
        rough = 0.12; metal = 0.94;
        return vec3(0.84, 0.88, 0.95);
    } else if (matId == ch10_MAT_NAVY) {
        rough = 0.22; cc = 0.50;
        return ch10_srgbToLin(vec3(0.06, 0.12, 0.25));
    } else if (matId == ch10_MAT_EMIT_B) {
        vec3 gCol = ch10_srgbToLin(vec3(1.0, 0.44, 0.08));
        float band = (1.0 - smoothstep(0.010, 0.032, abs(fract(p.y * 2.0) - 0.5)));
        emit = mix(gCol * 2.2, vec3(1.0, 0.95, 0.85) * 4.0, band);
        return gCol;
    }
    return vec3(0.8);
}

vec3 ch10_lessonGlow(vec3 ro, vec3 rd, float tMax) {
    float beta, gamma, xCar, yStat, yMov, vVis;
    ch10_clockKinematics(beta, gamma, xCar, yStat, yMov, vVis);
    float H = ch10_clockH();
    float y0 = ch10_clockY0();
    vec3 cyanCol = ch10_srgbToLin(vec3(0.04, 0.86, 1.0));
    vec3 tangCol = ch10_srgbToLin(vec3(1.0, 0.44, 0.06));
    vec3 glow = vec3(0.0);

    // 1. Stationary clock vertical laser beam + photon pulse
    vec2 sBeam = ch10_raySegDist(ro, rd, vec3(0.0, y0, -0.82), vec3(0.0, y0 + H, -0.82));
    if (sBeam.y < tMax) {
        glow += vec3(0.80, 0.98, 1.0) * exp(-sBeam.x * 32.0) * 1.8 + cyanCol * exp(-sBeam.x * 8.5) * 0.45;
    }
    vec2 sPh = ch10_rayPointDist(ro, rd, vec3(0.0, yStat, -0.82));
    if (sPh.y < tMax) {
        glow += vec3(0.85, 0.98, 1.0) * exp(-sPh.x * 22.0) * 4.2 + cyanCol * exp(-sPh.x * 7.5) * 1.25;
    }

    // 2. Moving clock photon pulse
    vec2 mPh = ch10_rayPointDist(ro, rd, vec3(xCar, yMov, 0.65));
    if (mPh.y < tMax) {
        glow += vec3(1.0, 0.95, 0.80) * exp(-mPh.x * 22.0) * 4.4 + tangCol * exp(-mPh.x * 7.5) * 1.35;
    }

    // 3. Relativistic diagonal zigzag world-path (always prominent behind moving photon)
    if (beta < 0.01) {
        vec2 mBeam = ch10_raySegDist(ro, rd, vec3(0.0, y0, 0.65), vec3(0.0, y0 + H, 0.65));
        if (mBeam.y < tMax) {
            glow += vec3(1.0, 0.90, 0.72) * exp(-mBeam.x * 32.0) * 1.8 + tangCol * exp(-mBeam.x * 8.5) * 0.45;
        }
    } else {
        float rateM = 0.85 / gamma;
        float span = min(xCar + 2.05, 3.85);
        float dx = span / 14.0;
        vec3 prevP = vec3(xCar, yMov, 0.65);
        for (int i = 1; i <= 14; i++) {
            float xi = xCar - float(i) * dx;
            float dt = (xCar - xi) / max(vVis, 0.01);
            float yi = y0 + H * abs(fract((uTime - dt) * rateM) * 2.0 - 1.0);
            vec3 curP = vec3(xi, yi, 0.65);
            vec2 sg = ch10_raySegDist(ro, rd, prevP, curP);
            if (sg.y < tMax) {
                float fade = 1.0 - float(i) / 16.0;
                glow += (vec3(1.0, 0.92, 0.72) * exp(-sg.x * 28.0) * 1.9 + tangCol * exp(-sg.x * 8.5) * 0.42) * fade;
            }
            prevP = curP;
        }
    }
    return glow;
}


// -----------------------------------------------------------------------------
// Bounded Raymarching, Normals, Soft Shadows & AO
// -----------------------------------------------------------------------------

vec2 ch10_march(vec3 ro, vec3 rd, float tLimit) {
    vec2 boxT = ch10_iBox(ro, rd, ch10_lessonBoundsMin(), ch10_lessonBoundsMax());
    if (boxT.y < 0.0 || boxT.x > boxT.y) return vec2(-1.0, 0.0);

    float t = max(boxT.x, 0.02);
    float tEnd = min(boxT.y, tLimit);
    if (t >= tEnd) return vec2(-1.0, 0.0);

    for (int i = 0; i < 84; i++) {
        vec3 p = ro + rd * t;
        vec2 h = ch10_map(p);
        float eps = max(0.0008, 0.0005 * t);
        if (h.x < eps) {
            return vec2(t, h.y);
        }
        t += h.x;
        if (t > tEnd) break;
    }
    return vec2(-1.0, 0.0);
}

vec3 ch10_calcNormal(vec3 p, float t) {
    float e = max(0.001, 0.0006 * t);
    vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * ch10_map(p + k.xyy * e).x +
        k.yyx * ch10_map(p + k.yyx * e).x +
        k.yxy * ch10_map(p + k.yxy * e).x +
        k.xxx * ch10_map(p + k.xxx * e).x
    );
}

float ch10_softShadow(vec3 ro, vec3 rd, float tmin, float tmax, float k) {
    vec2 boxT = ch10_iBox(ro, rd, ch10_lessonBoundsMin(), ch10_lessonBoundsMax());
    if (boxT.y < tmin || boxT.x > boxT.y) return 1.0;

    float res = 1.0;
    float t = max(tmin, boxT.x);
    float tEnd = min(tmax, boxT.y);
    for (int i = 0; i < 28; i++) {
        if (t >= tEnd) break;
        float h = ch10_map(ro + rd * t).x;
        if (h < 0.001) return 0.0;
        res = min(res, k * h / t);
        t += clamp(h, 0.02, 0.35);
    }
    return clamp(res, 0.0, 1.0);
}

float ch10_calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 5; i++) {
        float h = 0.022 + 0.090 * float(i);
        float d = min(ch10_map(p + n * h).x, p.y + n.y * h);
        occ += (h - d) * sca;
        sca *= 0.72;
    }
    return clamp(1.0 - 2.5 * occ, 0.10, 1.0);
}

// -----------------------------------------------------------------------------
// Entry Point: vec3 study(vec2 fragCoord)
// -----------------------------------------------------------------------------

vec3 study(vec2 fragCoord) {
    vec2 res = max(uResolution, vec2(1.0));
    vec2 uv = (2.0 * fragCoord - res) / min(res.x, res.y);

    vec3 ro, ta;
    ch10_lessonCamera(ro, ta);

    vec3 fw = normalize(ta - ro);
    vec3 rt = normalize(cross(fw, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(rt, fw);
    vec3 rd = normalize(fw * 1.85 + rt * uv.x + up * uv.y);

    vec3 sunDir = normalize(vec3(0.55, 0.80, 0.44));
    vec3 skyCol = ch10_sky(rd, sunDir);

    // Analytic ground plane intersection
    float tFloor = ch10_iPlaneY(ro, rd, 0.0);
    float tLimit = (tFloor > 0.0) ? min(tFloor, 42.0) : 42.0;

    // Bounded SDF raymarch against hero apparatus
    vec2 hit = ch10_march(ro, rd, tLimit);

    vec3 col = skyCol;
    float tHit = 42.0;

    if (hit.x > 0.0) {
        tHit = hit.x;
        vec3 p = ro + rd * tHit;
        vec3 n = ch10_calcNormal(p, tHit);
        float sh = ch10_softShadow(p + n * 0.004, sunDir, 0.02, 10.0, 16.0);
        float ao = ch10_calcAO(p, n);

        float rough, metal, cc;
        vec3 emit;
        vec3 albedo = ch10_lessonMatColor(hit.y, p, rough, metal, cc, emit);
        col = ch10_shadePBR(p, n, -rd, albedo, rough, metal, cc, sunDir, sh, ao, emit);
    } else if (tFloor > 0.0 && tFloor < 42.0) {
        tHit = tFloor;
        vec3 p = ro + rd * tHit;
        vec3 n = vec3(0.0, 1.0, 0.0);
        float sh = ch10_softShadow(p + n * 0.004, sunDir, 0.02, 12.0, 14.0);
        float ao = ch10_calcAO(p, n);
        float floorRough, floorCC;
        vec3 albedo = ch10_floorPattern(p, tHit, floorRough, floorCC);
        col = ch10_shadePBR(p, n, -rd, albedo, floorRough, 0.0, floorCC, sunDir, sh, ao, vec3(0.0));
        // Subtle distance fade ONLY in the far perimeter (>14m), NEVER white fog washout
        float farFade = smoothstep(14.0, 38.0, tHit);
        col = mix(col, skyCol, farFade * 0.75);
    }

    // Dynamic grounded volumetric / luminous quantum VFX pass
    col += ch10_lessonGlow(ro, rd, tHit);

    // Subtle crisp vignette for stadium focus
    float vig = 1.0 - 0.14 * dot(uv * 0.55, uv * 0.55);
    col *= clamp(vig, 0.78, 1.0);

    // Exposure, ACES tonemap, and single sRGB encode
    col *= 1.08;
    col = ch10_tonemap(col);
    col = ch10_linToSrgb(col);
    return clamp(col, 0.0, 1.0);
}

void main() {
    // Keep the full apparatus in frame in a narrow viewport.
    vec2 center = 0.5 * uResolution;
    float fit = max(1.0, 1.60 * uResolution.y / uResolution.x);
    outColor = vec4(study((gl_FragCoord.xy - center) * fit + center), 1.0);
}
