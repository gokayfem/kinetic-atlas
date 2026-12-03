#version 300 es
// Kinetic Atlas | 46 | Blackbody spectrum
// Doubling the emitter’s temperature shifts peak emission to half its original wavelength.
// λ_max = b / T,   B(λ, T) = (2hc²/λ⁵) / (e^(hc/λkT) − 1)
// uParam: Temperature T (K), default 5500, range 2000 to 9000.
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

// =============================================================================
// LESSON 0: BLACKBODY SPECTRUM
// =============================================================================

float ch10_planckHeight(float lamNm, float T) {
    // Physically exact Planck spectral radiance shape B(lambda, T) with fixed Wien peak at lambda_max = b/T
    float x = 1.438777e7 / max(lamNm * T, 1.0);
    if (x > 60.0) return 0.0;
    float lamUm = max(lamNm * 0.001, 0.05);
    float lamUm2 = lamUm * lamUm;
    float lamUm5 = lamUm2 * lamUm2 * lamUm;
    float b = 1.0 / (lamUm5 * max(exp(x) - 1.0, 1e-5));
    // Normalize so 5500K peak (~527nm, b ~ 0.184) towers ~1.25m, 2000K ~0.42m, 9000K ~1.88m
    float norm = b * 8.2;
    return clamp(pow(max(norm, 0.0), 0.36) * 1.18, 0.0, 1.95);
}

vec2 ch10_map(vec3 p) {
    float T = clamp(uParam, 2000.0, 9000.0);
    vec2 res = vec2(1e5, 0.0);

    // 0. Dark-navy spectrometer backdrop baffle framed in sunny ice-white housing
    float dBaffle = ch10_sdRoundBox(p - vec3(0.85, 1.05, -0.78), vec3(1.62, 1.02, 0.06), 0.025);
    res = ch10_opU(res, vec2(dBaffle, ch10_MAT_PANEL));
    float dBaffleFrame = max(
        ch10_sdRoundBox(p - vec3(0.85, 1.05, -0.82), vec3(1.70, 1.10, 0.07), 0.03),
        -ch10_sdBox(p - vec3(0.85, 1.05, -0.74), vec3(1.58, 0.98, 0.12))
    );
    res = ch10_opU(res, vec2(dBaffleFrame, ch10_MAT_WHITE));

    // 1. Left Hero: Blackbody Cavity Furnace at (-1.52, 0.78, 0.05)
    vec3 fp = p - vec3(-1.52, 0.78, 0.05);
    float dBase = ch10_sdRoundBox(p - vec3(-1.52, 0.14, 0.05), vec3(0.64, 0.14, 0.56), 0.04);
    res = ch10_opU(res, vec2(dBase, ch10_MAT_WHITE));
    float dCradle = ch10_sdRoundBox(p - vec3(-1.52, 0.32, 0.05), vec3(0.48, 0.09, 0.42), 0.03);
    res = ch10_opU(res, vec2(dCradle, ch10_MAT_COBALT));

    float dBody = ch10_sdCylinderX(fp, 0.54, 0.48);
    float dCavity = ch10_sdCylinderX(fp - vec3(0.24, 0.0, 0.0), 0.40, 0.30);
    float dFurnace = max(dBody, -dCavity);
    res = ch10_opU(res, vec2(dFurnace, ch10_MAT_NAVY));

    // Brushed steel cooling fins
    float finCell = mod(clamp(fp.x, -0.40, 0.22) + 0.06, 0.13) - 0.065;
    float dFins = ch10_sdCylinderX(vec3(finCell, fp.y, fp.z), 0.020, 0.545);
    dFins = max(dFins, abs(fp.x + 0.09) - 0.34);
    res = ch10_opU(res, vec2(dFins, ch10_MAT_METAL));

    // Tangerine collimating aperture ring
    float dRing = ch10_sdTorus(vec3(fp.y, fp.x - 0.54, fp.z), vec2(0.34, 0.048));
    res = ch10_opU(res, vec2(dRing, ch10_MAT_TANGERINE));

    // Glowing inner blackbody cavity core
    float dCore = ch10_sdCylinderX(fp - vec3(-0.08, 0.0, 0.0), 0.06, 0.295);
    res = ch10_opU(res, vec2(dCore, ch10_MAT_EMIT_A));

    // 2. Right Hero: 3D Planck Spectral Sculpture Stage (x in [-0.30, 2.25])
    float dStage = ch10_sdRoundBox(p - vec3(0.96, 0.11, 0.05), vec3(1.42, 0.11, 0.62), 0.03);
    res = ch10_opU(res, vec2(dStage, ch10_MAT_WHITE));
    float dDeckIn = ch10_sdBox(p - vec3(0.96, 0.22, 0.02), vec3(1.32, 0.015, 0.48));
    res = ch10_opU(res, vec2(dDeckIn, ch10_MAT_NAVY));

    // Visible spectrum calibration strip on front lip
    float dStrip = ch10_sdBox(p - vec3(0.96, 0.23, 0.54), vec3(1.28, 0.016, 0.065));
    res = ch10_opU(res, vec2(dStrip, ch10_MAT_SPEC));

    // Tall 3D Sculpted Planck Radiance Blades (physically fixed peak for given T)
    if (p.x > -0.40 && p.x < 2.35 && abs(p.z - 0.02) < 0.45 && p.y > 0.16 && p.y < 2.35) {
        float u = clamp((p.x + 0.30) / 2.52, 0.0, 1.0);
        float lamNm = mix(200.0, 1600.0, u);
        float hCurve = ch10_planckHeight(lamNm, T);
        float zEnv = cos(clamp((p.z - 0.02) / 0.34, -1.0, 1.0) * 1.35);
        float topY = 0.24 + hCurve * (0.82 + 0.18 * zEnv);
        float dSurf = max((p.y - topY) * 0.42, max(abs(p.x - 0.96) - 1.26, abs(p.z - 0.02) - 0.28));
        dSurf = max(dSurf, 0.23 - p.y);
        float ribSlot = abs(fract(p.x * 7.5) - 0.5) - 0.36;
        dSurf = max(dSurf, ribSlot * 0.32);
        res = ch10_opU(res, vec2(dSurf, ch10_MAT_SPEC));
    }

    // 3. Wien Peak Caliper Arch tracking lambda_max = 2.89777e6 / T
    float lamPeak = clamp(2897770.0 / T, 200.0, 1600.0);
    float uPeak = (lamPeak - 200.0) / 1400.0;
    float xPeak = mix(-0.30, 2.22, uPeak);
    float hPeak = 0.24 + ch10_planckHeight(lamPeak, T) + 0.14;

    float dPostL = ch10_sdCapsule(p, vec3(xPeak, 0.22, -0.38), vec3(xPeak, hPeak, -0.38), 0.026);
    float dPostR = ch10_sdCapsule(p, vec3(xPeak, 0.22,  0.42), vec3(xPeak, hPeak,  0.42), 0.026);
    float dCross = ch10_sdCapsule(p, vec3(xPeak, hPeak, -0.38), vec3(xPeak, hPeak,  0.42), 0.026);
    res = ch10_opU(res, vec2(min(min(dPostL, dPostR), dCross), ch10_MAT_COBALT));

    float dBeacon = length(p - vec3(xPeak, hPeak + 0.085, 0.02)) - 0.085;
    res = ch10_opU(res, vec2(dBeacon, ch10_MAT_EMIT_B));

    return res;
}

vec3 ch10_lessonBoundsMin() { return vec3(-2.35, 0.0, -1.05); }
vec3 ch10_lessonBoundsMax() { return vec3( 2.65, 2.55, 0.95); }

void ch10_lessonCamera(out vec3 ro, out vec3 ta) {
    float yaw = 0.28 + uYaw;
    ta = vec3(0.05, 0.80, -0.05);
    ro = ta + vec3(sin(yaw) * 4.55, 2.10, cos(yaw) * 4.55);
}

vec3 ch10_lessonMatColor(float matId, vec3 p, out float rough, out float metal, out float cc, out vec3 emit) {
    float T = clamp(uParam, 2000.0, 9000.0);
    vec3 bbCol = ch10_blackbodyColor(T);
    float radBoost = pow(T / 5200.0, 1.8);
    rough = 0.30; metal = 0.0; cc = 0.0; emit = vec3(0.0);

    if (matId == ch10_MAT_WHITE) {
        rough = 0.24; cc = 0.45;
        return ch10_srgbToLin(vec3(0.88, 0.92, 0.97));
    } else if (matId == ch10_MAT_PANEL) {
        rough = 0.22; cc = 0.55;
        vec3 col = ch10_srgbToLin(vec3(0.04, 0.08, 0.18));
        // Etched spectrometer horizontal intensity rules on dark baffle
        float gridY = 1.0 - smoothstep(0.008, 0.018, abs(fract(p.y * 2.5) - 0.5));
        col += ch10_srgbToLin(vec3(0.08, 0.32, 0.62)) * gridY * 0.45;
        return col;
    } else if (matId == ch10_MAT_COBALT) {
        rough = 0.15; cc = 0.92;
        return ch10_srgbToLin(vec3(0.04, 0.38, 1.0));
    } else if (matId == ch10_MAT_TANGERINE) {
        rough = 0.15; cc = 0.92;
        return ch10_srgbToLin(vec3(1.0, 0.36, 0.05));
    } else if (matId == ch10_MAT_METAL) {
        rough = 0.18; metal = 0.92;
        return vec3(0.78, 0.84, 0.92);
    } else if (matId == ch10_MAT_NAVY) {
        rough = 0.22; cc = 0.50;
        return ch10_srgbToLin(vec3(0.06, 0.12, 0.25));
    } else if (matId == ch10_MAT_EMIT_A) {
        emit = bbCol * (3.2 + 3.0 * radBoost);
        return bbCol;
    } else if (matId == ch10_MAT_EMIT_B) {
        float lamPeak = clamp(2897770.0 / T, 200.0, 1600.0);
        vec3 pkCol = mix(ch10_wavelengthToRGB(lamPeak), bbCol, 0.25);
        emit = pkCol * 3.4;
        return pkCol;
    } else if (matId == ch10_MAT_SPEC) {
        float u = clamp((p.x + 0.30) / 2.52, 0.0, 1.0);
        float lamNm = mix(200.0, 1600.0, u);
        vec3 sCol = ch10_wavelengthToRGB(lamNm);
        rough = 0.16; cc = 0.85;
        float hGlow = smoothstep(0.26, 1.35, p.y);
        emit = sCol * (0.45 + 2.1 * hGlow * clamp(radBoost, 0.45, 2.2));
        return sCol;
    }
    return vec3(0.8);
}

vec3 ch10_lessonGlow(vec3 ro, vec3 rd, float tMax) {
    float T = clamp(uParam, 2000.0, 9000.0);
    vec3 bbCol = ch10_blackbodyColor(T);
    float radBoost = clamp(pow(T / 5000.0, 1.5), 0.55, 2.3);
    vec3 glow = vec3(0.0);

    float lamPeak = clamp(2897770.0 / T, 200.0, 1600.0);
    float xPeak = mix(-0.30, 2.22, (lamPeak - 200.0) / 1400.0);
    float hPeak = 0.24 + ch10_planckHeight(lamPeak, T) + 0.22;

    // 1. Vivid collimated thermal beam from furnace aperture into spectral stage
    vec3 beamStart = vec3(-0.98, 0.78, 0.05);
    vec3 beamEnd   = vec3(xPeak, min(0.75, hPeak - 0.15), 0.02);
    vec2 beam = ch10_raySegDist(ro, rd, beamStart, beamEnd);
    if (beam.y < tMax) {
        glow += bbCol * (exp(-beam.x * 16.0) * 1.35 + exp(-beam.x * 4.5) * 0.28) * radBoost;
    }

    // 2. SPECIFIC FIX: Unmistakable traveling thermal photon packets along the optical path
    float pktSpeed = 0.55 + 0.25 * clamp((T - 2000.0) / 7000.0, 0.0, 1.0);
    for (int i = 0; i < 6; i++) {
        float fi = float(i);
        float ph = fract(uTime * pktSpeed + fi * 0.1667);
        vec3 pt = mix(beamStart, beamEnd, ph);
        // Transverse quantum wave-packet oscillation
        pt.y += sin(ph * 18.0 - uTime * 9.0 + fi) * 0.065;
        pt.z += cos(ph * 14.0 - uTime * 7.0 + fi * 2.0) * 0.045;
        vec2 dp = ch10_rayPointDist(ro, rd, pt);
        if (dp.y < tMax) {
            float env = smoothstep(0.0, 0.10, ph) * (1.0 - smoothstep(0.88, 1.0, ph));
            vec3 pktCol = mix(bbCol, vec3(1.0, 0.96, 0.90), 0.45);
            glow += (pktCol * exp(-dp.x * 24.0) * 3.4 + bbCol * exp(-dp.x * 8.5) * 0.85) * radBoost * env;
        }
    }

    // 3. Furnace mouth thermal halo
    vec2 mouth = ch10_rayPointDist(ro, rd, beamStart);
    if (mouth.y < tMax) {
        glow += bbCol * exp(-mouth.x * 5.0) * 0.95 * radBoost;
    }

    // 4. Wien peak beacon halo
    vec2 bp = ch10_rayPointDist(ro, rd, vec3(xPeak, hPeak, 0.02));
    if (bp.y < tMax) {
        vec3 pkCol = mix(ch10_wavelengthToRGB(lamPeak), bbCol, 0.25);
        glow += pkCol * exp(-bp.x * 8.0) * 1.35;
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
