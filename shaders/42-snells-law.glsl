#version 300 es
// Kinetic Atlas | 42 | Snell’s law
// A higher refractive index bends the incoming ray closer to the surface normal.
// n₁ sin θ₁ = n₂ sin θ₂
// uParam: Refractive index (unitless), default 1.5, range 1.0 to 2.4.
// uResolution: framebuffer size in pixels. uTime: elapsed seconds. uYaw: camera offset in radians.
// Sources and notices: https://github.com/gokayfem/kinetic-atlas/tree/main/licenses

precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime, uParam, uYaw;
out vec4 outColor;

const float ch09_PI      = 3.14159265359;
const float ch09_TAU     = 6.28318530718;
const float ch09_DEG2RAD = 0.01745329252;

const float ch09_MAT_FLOOR      = 0.0;
const float ch09_MAT_RAIL       = 1.0;
const float ch09_MAT_COBALT     = 2.0;
const float ch09_MAT_TANGERINE  = 3.0;
const float ch09_MAT_MIRROR     = 4.0;
const float ch09_MAT_DARKMETAL  = 5.0;
const float ch09_MAT_BREADBOARD = 6.0;
const float ch09_MAT_SCREEN     = 7.0;
const float ch09_MAT_CYAN       = 8.0;
const float ch09_MAT_WHITE_TRIM = 9.0;

// ----------------------------------------------------------------------------
// Shared Math & SDF Primitives
// ----------------------------------------------------------------------------

mat2 ch09_rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

vec2 ch09_opU(vec2 a, vec2 b) {
    return (a.x < b.x) ? a : b;
}

float ch09_sdBox(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}

float ch09_sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

float ch09_sdCylY(vec3 p, float h, float r) {
    vec2 d = abs(vec2(length(p.xz), p.y)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float ch09_sdCylX(vec3 p, float h, float r) {
    vec2 d = abs(vec2(length(p.yz), p.x)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float ch09_sdCylZ(vec3 p, float h, float r) {
    vec2 d = abs(vec2(length(p.xy), p.z)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float ch09_sdTorusY(vec3 p, vec2 t) {
    vec2 q = vec2(length(p.xz) - t.x, p.y);
    return length(q) - t.y;
}

float ch09_sdTorusX(vec3 p, vec2 t) {
    vec2 q = vec2(length(p.yz) - t.x, p.x);
    return length(q) - t.y;
}

float ch09_sdCapsule(vec3 p, vec3 a, vec3 b, float r) {
    vec3 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
    return length(pa - ba * h) - r;
}

// Analytic closest approach between ray (ro, rd) and 3D segment (a, b)
float ch09_raySeg(vec3 ro, vec3 rd, vec3 a, vec3 b, out float tRay, out float sSeg) {
    vec3 v = b - a;
    vec3 w = ro - a;
    float bb = dot(rd, v);
    float cc = max(dot(v, v), 1e-7);
    float dd = dot(rd, w);
    float ee = dot(v, w);
    float denom = cc - bb * bb;
    if (denom < 1e-6) {
        sSeg = clamp(-ee / cc, 0.0, 1.0);
        tRay = max(0.0, dot(a + v * sSeg - ro, rd));
    } else {
        sSeg = clamp((ee - bb * dd) / denom, 0.0, 1.0);
        tRay = bb * sSeg - dd;
        if (tRay < 0.0) {
            tRay = 0.0;
            sSeg = clamp(dot(ro - a, v) / cc, 0.0, 1.0);
        }
    }
    vec3 pR = ro + rd * tRay;
    vec3 pS = a + v * sSeg;
    return length(pR - pS);
}

// Luminous 3D laser beam with sharp hot core, rich colored halo & traveling photon pulses
void ch09_addBeam(
    vec3 ro, vec3 rd, float tHit,
    vec3 a, vec3 b, float radius,
    vec3 col, float intensity, float pulseSpeed, float pulseFreq,
    inout vec3 acc
) {
    if (intensity <= 0.001) return;
    float tRay, sSeg;
    float d = ch09_raySeg(ro, rd, a, b, tRay, sSeg);
    float vis = smoothstep(tRay - 0.035, tRay + 0.035, tHit) * smoothstep(0.02, 0.08, tRay);
    if (vis <= 0.001) return;
    float segLen = length(b - a);
    float dNorm = d / max(radius, 0.004);
    float core = exp(-(dNorm * dNorm));
    float halo = exp(-d / max(radius * 4.2, 0.018)) * 0.52;
    float phase = fract(sSeg * segLen * pulseFreq - uTime * pulseSpeed);
    float pOff = (phase - 0.5) * 4.8;
    float pulse = exp(-(pOff * pOff));
    float endFade = smoothstep(0.0, 0.018, sSeg) * (1.0 - smoothstep(0.982, 1.0, sSeg));
    vec3 rad = col * (halo + 1.15 * core)
             + vec3(1.0, 0.98, 0.94) * core * (0.45 + 0.65 * pulse)
             + col * pulse * core * 0.95;
    acc += vis * intensity * (0.25 + 0.75 * endFade) * rad;
}

// Dashed 3D reference vector / virtual ray
void ch09_addDashedBeam(
    vec3 ro, vec3 rd, float tHit,
    vec3 a, vec3 b, float radius,
    vec3 col, float intensity, float dashFreq,
    inout vec3 acc
) {
    if (intensity <= 0.001) return;
    float tRay, sSeg;
    float d = ch09_raySeg(ro, rd, a, b, tRay, sSeg);
    float vis = smoothstep(tRay - 0.035, tRay + 0.035, tHit) * smoothstep(0.02, 0.08, tRay);
    if (vis <= 0.001) return;
    float segLen = length(b - a);
    float dash = smoothstep(0.38, 0.50, fract(sSeg * segLen * dashFreq));
    float dNorm = d / max(radius, 0.004);
    float core = exp(-(dNorm * dNorm));
    float halo = exp(-d / max(radius * 3.2, 0.014)) * 0.34;
    acc += vis * intensity * dash * (col * (halo + 1.1 * core) + vec3(0.95) * core * 0.35);
}

// 3D optical hotspot flare at a point
void ch09_addFlare(vec3 ro, vec3 rd, float tHit, vec3 pt, float radius, vec3 col, float intensity, inout vec3 acc) {
    float t = dot(pt - ro, rd);
    if (t < 0.05) return;
    float vis = smoothstep(t - 0.05, t + 0.05, tHit);
    if (vis <= 0.001) return;
    float d = length((ro + rd * t) - pt);
    float dNorm = d / max(radius, 0.005);
    float core = exp(-(dNorm * dNorm));
    float glow = exp(-d / max(radius * 3.8, 0.02)) * 0.55;
    acc += vis * intensity * (col * (glow + 1.1 * core) + vec3(1.0) * core * 0.75);
}

// Analytic ray-box intersection returning (tEnter, tExit) and normals
bool ch09_rayBox(vec3 ro, vec3 rd, vec3 bMin, vec3 bMax, out float t0, out float t1, out vec3 n0, out vec3 n1) {
    vec3 invD = 1.0 / (rd + vec3(lessThan(abs(rd), vec3(1e-7))) * 1e-7);
    vec3 tA = (bMin - ro) * invD;
    vec3 tB = (bMax - ro) * invD;
    vec3 tSmall = min(tA, tB);
    vec3 tBig   = max(tA, tB);
    t0 = max(tSmall.x, max(tSmall.y, tSmall.z));
    t1 = min(tBig.x, min(tBig.y, tBig.z));
    if (t1 < max(t0, 0.0)) return false;
    vec3 sgn = -sign(rd);
    n0 = sgn * step(tSmall.yzx, tSmall.xyz) * step(tSmall.zxy, tSmall.xyz);
    n1 = -sgn * step(tBig.xyz, tBig.yzx) * step(tBig.xyz, tBig.zxy);
    return true;
}

// Analytic ray-sphere intersection
bool ch09_raySphere(vec3 ro, vec3 rd, vec3 center, float r, out float t0, out float t1) {
    vec3 oc = ro - center;
    float b = dot(oc, rd);
    float c = dot(oc, oc) - r * r;
    float h = b * b - c;
    if (h < 0.0) return false;
    h = sqrt(h);
    t0 = -b - h;
    t1 = -b + h;
    return t1 > 0.0;
}

// ----------------------------------------------------------------------------
// High-Contrast Architectural Optical Stadium Environment (No White Fog Washout)
// ----------------------------------------------------------------------------

vec3 ch09_envSky(vec3 rd) {
    float y = clamp(rd.y, -1.0, 1.0);
    // Deep rich cobalt-navy architectural vault transitioning to bright stadium softboxes
    vec3 horizon = vec3(0.08, 0.16, 0.32);
    vec3 zenith  = vec3(0.03, 0.08, 0.20);
    vec3 ground  = vec3(0.04, 0.07, 0.15);
    vec3 col = (y >= 0.0)
        ? mix(horizon, zenith, pow(y, 0.65))
        : mix(horizon, ground, pow(-y, 0.55));

    // Architectural stadium steel ribs & sunny ice-white cyclorama band near horizon
    float az = atan(rd.z, rd.x);
    float arch = smoothstep(0.04, 0.55, y);
    float rib = smoothstep(0.93, 0.985, abs(cos(az * 6.0))) * arch;
    col = mix(col, vec3(0.24, 0.38, 0.62), rib * 0.55);

    // Bright sunny ice-white architectural perimeter band at low elevation
    float wallBand = smoothstep(-0.02, 0.03, y) * (1.0 - smoothstep(0.14, 0.24, y));
    col = mix(col, vec3(0.84, 0.90, 0.97), wallBand * 0.55);

    // Crisp stadium softbox strips for glossy clearcoat & mirror reflections
    vec3 d1 = normalize(vec3(0.45, 0.78, 0.42));
    vec3 d2 = normalize(vec3(-0.62, 0.65, -0.38));
    vec3 d3 = normalize(vec3(0.0, 0.94, -0.25));
    float s1 = smoothstep(0.89, 0.97, dot(rd, d1));
    float s2 = smoothstep(0.91, 0.98, dot(rd, d2));
    float s3 = smoothstep(0.93, 0.99, dot(rd, d3));
    col += vec3(1.55, 1.48, 1.35) * s1;
    col += vec3(0.45, 0.88, 1.45) * s2 * 0.95;
    col += vec3(1.20, 1.28, 1.40) * s3 * 0.85;

    // Tangerine & cobalt accent stadium strips in reflections
    float stripT = exp(-abs(y - 0.19) * 55.0) * smoothstep(0.2, 0.8, cos(az - 0.6));
    float stripC = exp(-abs(y - 0.19) * 55.0) * smoothstep(0.2, 0.8, cos(az + 2.4));
    col += vec3(1.2, 0.42, 0.04) * stripT * 0.55 + vec3(0.06, 0.78, 1.2) * stripC * 0.55;
    return col;
}

// Machined dark-navy anodized optical breadboard pattern (M6 tapped holes + subtle metric grid)
void ch09_breadboardPattern(vec2 xz, out vec3 col, out float rough) {
    // Rich anodized midnight-cobalt optical table
    col = vec3(0.028, 0.055, 0.115);
    rough = 0.28;

    // 0.25m tapped mounting hole matrix
    vec2 cell = fract(xz * 4.0) - 0.5;
    float rHole = length(cell);
    float hole = 1.0 - smoothstep(0.065, 0.105, rHole);
    float bevel = (1.0 - smoothstep(0.10, 0.145, rHole)) * smoothstep(0.075, 0.105, rHole);
    col = mix(col, vec3(0.008, 0.015, 0.035), hole * 0.85);
    col = mix(col, vec3(0.12, 0.22, 0.38), bevel * 0.55);

    // Subtle 1.0m engraved cobalt alignment rules
    vec2 gMaj = abs(fract(xz + 0.5) - 0.5);
    float lineMaj = 1.0 - smoothstep(0.006, 0.016, min(gMaj.x, gMaj.y));
    col = mix(col, vec3(0.07, 0.22, 0.46), lineMaj * 0.65);
}

// Surrounding inset midnight-cobalt optical arena + sunny ice-white perimeter curbing
void ch09_baseFloor(vec2 xz, out vec3 col, out float rough) {
    float r = length(xz);
    // Large inset dark-navy optical arena (r < 4.6) surrounded by sunny ice-white architectural deck
    if (r < 4.55) {
        ch09_breadboardPattern(xz, col, rough);
        // Inner cobalt & tangerine team livery rings near arena curb
        float ringCobalt = 1.0 - smoothstep(0.025, 0.06, abs(r - 4.32));
        float ringOrange = 1.0 - smoothstep(0.018, 0.045, abs(r - 4.18));
        col = mix(col, vec3(0.04, 0.46, 0.98), ringCobalt * 0.85);
        col = mix(col, vec3(0.98, 0.32, 0.03), ringOrange * 0.80);
    } else if (r < 4.72) {
        // Brushed steel raised perimeter lip
        col = vec3(0.56, 0.64, 0.74);
        rough = 0.22;
    } else {
        // Sunny ice-white architectural stadium perimeter deck
        col = vec3(0.76, 0.83, 0.91);
        rough = 0.32;
        vec2 g = abs(fract(xz * 0.5 + 0.5) - 0.5);
        float line = 1.0 - smoothstep(0.006, 0.018, min(g.x, g.y));
        col = mix(col, vec3(0.45, 0.56, 0.70), line * 0.45);
    }
}

// ACES-inspired filmic tonemapper with rich saturation preservation
vec3 ch09_tonemap(vec3 x) {
    x = max(x, vec3(0.0));
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

vec3 ch09_cameraRay(vec2 uv, vec3 ro, vec3 ta, float focal) {
    vec3 f = normalize(ta - ro);
    vec3 r = normalize(cross(f, vec3(0.0, 1.0, 0.0)));
    vec3 u = cross(r, f);
    return normalize(f * focal + r * uv.x + u * uv.y);
}

// Helper: Laser emitter cannon geometry oriented in XZ plane at pos, aiming along dirXZ
float ch09_sdLaserEmitter(vec3 p, vec3 pos, vec2 dirXZ) {
    vec3 q = p - pos;
    float ang = atan(dirXZ.x, dirXZ.y);
    q.xz = ch09_rot2(-ang) * q.xz;
    float body = ch09_sdCylZ(q - vec3(0.0, 0.0, -0.14), 0.24, 0.115);
    float nozzle = ch09_sdCylZ(q - vec3(0.0, 0.0, 0.12), 0.075, 0.070);
    float post = ch09_sdCylY(q - vec3(0.0, -0.36, -0.16), 0.34, 0.058);
    float base = ch09_sdRoundBox(q - vec3(0.0, -0.64, -0.16), vec3(0.17, 0.055, 0.19), 0.02);
    return min(min(body, nozzle), min(post, base));
}

// ============================================================================
// LESSON SELECTION (#if LESSON == 0 .. 4)
// ============================================================================

// ============================================================================
// LESSON 1: Snell Refraction (Dark Optical Breadboard, Crystal Slab & Shift)
// ============================================================================

void ch09_snellGeom(out float n2, out float th1, out float th2, out vec3 pEmit, out vec3 p1, out vec3 p2, out vec3 p3, out vec3 pGhost) {
    n2 = clamp(uParam, 1.0, 2.4);
    th1 = 50.0 * ch09_DEG2RAD;
    float sin2 = clamp(sin(th1) / n2, 0.0, 0.995);
    th2 = asin(sin2);
    float yB = 0.78;
    float zFront = 0.65;
    float zBack  = -0.65;
    float zDet   = -2.12;
    p1 = vec3(-0.68, yB, zFront);
    float tan1 = tan(th1);
    float tan2 = tan(th2);
    pEmit  = vec3(p1.x - 1.50 * tan1, yB, zFront + 1.50);
    p2     = vec3(p1.x + (zFront - zBack) * tan2, yB, zBack);
    p3     = vec3(p2.x + (zBack - zDet) * tan1, yB, zDet);
    pGhost = vec3(p1.x + (zFront - zDet) * tan1, yB, zDet);
}

vec4 ch09_boundSphere() {
    return vec4(0.18, 0.72, -0.05, 4.3);
}

void ch09_camera(out vec3 ro, out vec3 ta, out float focal) {
    float yaw = 0.30 + uYaw;
    ta = vec3(0.20, 0.56, -0.10);
    vec2 horiz = ch09_rot2(yaw) * vec2(0.0, 4.95);
    ro = ta + vec3(horiz.x, 3.25, horiz.y);
    focal = 1.15;
}

vec2 ch09_map(vec3 p) {
    float n2, th1, th2;
    vec3 pEmit, p1, p2, p3, pGhost;
    ch09_snellGeom(n2, th1, th2, pEmit, p1, p2, p3, pGhost);

    // Dark anodized optical breadboard beneath slab
    float bench = ch09_sdRoundBox(p - vec3(0.15, 0.09, 0.0), vec3(2.38, 0.09, 0.98), 0.03);
    vec2 res = vec2(bench, ch09_MAT_BREADBOARD);

    // Brushed steel curb along breadboard edges
    float curb = ch09_sdRoundBox(vec3(p.x - 0.15, p.y - 0.17, abs(p.z) - 0.94), vec3(2.36, 0.025, 0.045), 0.012);
    res = ch09_opU(res, vec2(curb, ch09_MAT_RAIL));

    // Cobalt end-clamps holding the dielectric slab at x = +-1.96
    vec3 pc = vec3(abs(p.x - 0.15) - 1.98, p.y, p.z);
    float clampSide = ch09_sdRoundBox(pc - vec3(0.0, 0.72, 0.0), vec3(0.11, 0.56, 0.72), 0.03);
    res = ch09_opU(res, vec2(clampSide, ch09_MAT_COBALT));

    // Ice-white trim strips on end-clamps
    float trim = ch09_sdRoundBox(pc - vec3(0.0, 1.26, 0.0), vec3(0.12, 0.04, 0.70), 0.015);
    res = ch09_opU(res, vec2(trim, ch09_MAT_WHITE_TRIM));

    // Machined aluminum rail strips along slab base
    float rail = ch09_sdRoundBox(vec3(p.x - 0.15, p.y - 0.20, abs(p.z) - 0.70), vec3(2.05, 0.04, 0.05), 0.015);
    res = ch09_opU(res, vec2(rail, ch09_MAT_RAIL));

    // Fixed tangerine laser emitter at pEmit
    vec2 dir1 = normalize(p1.xz - pEmit.xz);
    float emitter = ch09_sdLaserEmitter(p, pEmit, dir1);
    res = ch09_opU(res, vec2(emitter, ch09_MAT_TANGERINE));

    // Wide rear sensor screen bar at z = -2.20 to catch lateral shift
    float rearBar = ch09_sdRoundBox(p - vec3(1.25, 0.68, -2.22), vec3(1.65, 0.56, 0.06), 0.025);
    res = ch09_opU(res, vec2(rearBar, ch09_MAT_COBALT));

    float rearFace = ch09_sdBox(p - vec3(1.25, 0.68, -2.15), vec3(1.52, 0.44, 0.015));
    res = ch09_opU(res, vec2(rearFace, ch09_MAT_DARKMETAL));

    // Twin feet for rear sensor screen
    vec3 pf = vec3(abs(p.x - 1.25) - 1.35, p.y, p.z + 2.22);
    float foot = ch09_sdRoundBox(pf - vec3(0.0, 0.10, 0.0), vec3(0.12, 0.10, 0.24), 0.02);
    res = ch09_opU(res, vec2(foot, ch09_MAT_RAIL));

    return res;
}

void ch09_floorDecor(vec2 xz, inout vec3 col, inout float rough, inout vec3 emissive) {
    float n2, th1, th2;
    vec3 pEmit, p1, p2, p3, pGhost;
    ch09_snellGeom(n2, th1, th2, pEmit, p1, p2, p3, pGhost);

    // Vivid glowing lateral displacement indicator bar along z = -1.72 between p3.x and pGhost.x
    float minX = min(p3.x, pGhost.x);
    float maxX = max(p3.x, pGhost.x);
    float inShift = smoothstep(minX - 0.02, minX + 0.02, xz.x) * (1.0 - smoothstep(maxX - 0.02, maxX + 0.02, xz.x));
    float barZ = 1.0 - smoothstep(0.032, 0.065, abs(xz.y + 1.72));
    emissive += vec3(1.0, 0.36, 0.04) * inShift * barZ * 1.45;

    // End ticks at p3.x and pGhost.x
    float tickZ = smoothstep(-1.90, -1.86, xz.y) * (1.0 - smoothstep(-1.58, -1.54, xz.y));
    float tickA = 1.0 - smoothstep(0.016, 0.035, abs(xz.x - p3.x));
    float tickB = 1.0 - smoothstep(0.016, 0.035, abs(xz.x - pGhost.x));
    emissive += vec3(0.05, 0.84, 1.0) * tickA * tickZ * 1.35;
    emissive += vec3(0.75, 0.85, 1.0) * tickB * tickZ * 0.85;

    // Normal dashed guide at front face x = p1.x
    float nLine = (1.0 - smoothstep(0.012, 0.026, abs(xz.x - p1.x)))
                * smoothstep(-0.65, -0.60, xz.y) * (1.0 - smoothstep(1.65, 1.70, xz.y));
    float dash = smoothstep(0.35, 0.50, fract(xz.y * 4.0));
    emissive += vec3(0.24, 0.65, 1.0) * nLine * dash * 0.80;
}

void ch09_surfaceTint(vec3 p, vec3 n, float matId, inout vec3 col, inout vec3 emissive) {
    float n2, th1, th2;
    vec3 pEmit, p1, p2, p3, pGhost;
    ch09_snellGeom(n2, th1, th2, pEmit, p1, p2, p3, pGhost);
    if (matId == ch09_MAT_DARKMETAL) {
        // Millimeter scale ticks along sensor bar
        float tick = 1.0 - smoothstep(0.012, 0.025, abs(fract(p.x * 4.0) - 0.5));
        float band = smoothstep(0.26, 0.28, p.y) * (1.0 - smoothstep(0.40, 0.42, p.y));
        emissive += vec3(0.25, 0.62, 0.95) * tick * band * 0.65;
        // Active refracted hit hotspot
        float dHit = length(p.xy - p3.xy);
        emissive += vec3(0.05, 0.88, 1.0) * exp(-dHit * 10.0) * 2.8;
        // Undeflected reference marker
        float dGh = length(p.xy - pGhost.xy);
        emissive += vec3(1.0, 0.44, 0.08) * exp(-dGh * 16.0) * 0.95;
    }
}

void ch09_overlayVFX(vec3 ro, vec3 rd, float tHit, inout vec3 col) {
    float n2, th1, th2;
    vec3 pEmit, p1, p2, p3, pGhost;
    ch09_snellGeom(n2, th1, th2, pEmit, p1, p2, p3, pGhost);

    // Analytic transparent dielectric glass slab
    vec3 bMin = vec3(-1.75, 0.20, -0.65);
    vec3 bMax = vec3( 2.05, 1.32,  0.65);
    float t0, t1;
    vec3 n0, n1;
    bool hitGlass = ch09_rayBox(ro, rd, bMin, bMax, t0, t1, n0, n1) && (t0 < tHit);

    // Faint undeflected ghost line
    ch09_addDashedBeam(ro, rd, tHit, p1, pGhost, 0.015, vec3(0.68, 0.82, 1.0), 0.65, 3.5, col);
    // Incident beam (vivid tangerine)
    ch09_addBeam(ro, rd, tHit, pEmit, p1, 0.032, vec3(1.0, 0.36, 0.03), 1.95, 1.3, 1.4, col);
    // Internal refracted beam (electric cyan-white, slower speed ~ 1/n2)
    ch09_addBeam(ro, rd, tHit, p1, p2, 0.036, vec3(0.10, 0.92, 1.0), 2.25, 1.3 / n2, 1.4 * n2, col);
    // Exit refracted beam (electric cyan)
    ch09_addBeam(ro, rd, tHit, p2, p3, 0.032, vec3(0.03, 0.82, 1.0), 1.95, 1.3, 1.4, col);

    // Fresnel partial reflection off front face
    float r0 = (n2 - 1.0) / (n2 + 1.0);
    float reflStr = clamp(r0 * r0 * 5.5, 0.0, 1.15);
    vec3 pRefl = p1 + vec3(1.35 * sin(th1), 0.0, 1.35 * cos(th1));
    ch09_addBeam(ro, rd, tHit, p1, pRefl, 0.020, vec3(1.0, 0.48, 0.10), reflStr, 1.3, 1.4, col);

    // Surface normal at p1
    ch09_addDashedBeam(ro, rd, tHit, p1 - vec3(0.0, 0.0, 0.8), p1 + vec3(0.0, 0.0, 0.95), 0.013, vec3(0.40, 0.74, 1.0), 0.70, 4.5, col);

    // Composite crystal dielectric slab with index-dependent Fresnel & crisp cyan edge sparkle
    if (hitGlass) {
        float tIn = max(t0, 0.0);
        float tOut = min(t1, tHit);
        float thickness = max(tOut - tIn, 0.0);
        float idxNorm = clamp((n2 - 1.0) / 1.4, 0.0, 1.0);

        // Rich crystal blue-cyan body glow against dark breadboard
        vec3 glassBody = mix(vec3(0.06, 0.16, 0.28), vec3(0.10, 0.36, 0.62), idxNorm);
        col += glassBody * clamp(thickness * 0.28, 0.0, 0.42);

        // Front-face Schlick Fresnel reflection
        float f0 = mix(0.04, 0.28, idxNorm * idxNorm);
        float cosV = clamp(abs(dot(-rd, n0)), 0.0, 1.0);
        float fres = f0 + (1.0 - f0) * pow(1.0 - cosV, 4.0);
        vec3 reflCol = ch09_envSky(reflect(rd, n0));

        // Crisp specular highlight on glass
        vec3 L = normalize(vec3(0.5, 0.85, 0.4));
        vec3 H = normalize(L - rd);
        float spec = pow(max(dot(n0, H), 0.0), 96.0) * (0.55 + 1.15 * idxNorm);

        // Sharp beveled crystal edge glow
        vec3 pIn = ro + rd * tIn;
        vec3 dEdge = min(abs(pIn - bMin), abs(pIn - bMax));
        float edgeDist = min(max(dEdge.x, dEdge.y), min(max(dEdge.y, dEdge.z), max(dEdge.z, dEdge.x)));
        float edgeGlow = exp(-edgeDist * 42.0) * (0.35 + 0.75 * idxNorm);

        col = mix(col, reflCol, clamp(fres * (0.35 + 0.45 * idxNorm), 0.0, 0.72));
        col += vec3(0.95, 0.99, 1.0) * spec + vec3(0.25, 0.82, 1.0) * edgeGlow;
    }

    // Interface strike flares
    ch09_addFlare(ro, rd, tHit, p1, 0.06, vec3(1.0, 0.68, 0.22), 1.15 + 0.55 * clamp(n2 - 1.0, 0.0, 1.0), col);
    ch09_addFlare(ro, rd, tHit, p2, 0.06, vec3(0.10, 0.90, 1.0), 1.25, col);
    ch09_addFlare(ro, rd, tHit, p3, 0.065, vec3(0.05, 0.88, 1.0), 1.45, col);
}


// ============================================================================
// Shared Bounded Raymarcher, Normals, Soft Shadows, AO & PBR/Clearcoat Shading
// ============================================================================

vec2 ch09_march(vec3 ro, vec3 rd, float tMax) {
    vec4 bs = ch09_boundSphere();
    float b0, b1;
    if (!ch09_raySphere(ro, rd, bs.xyz, bs.w, b0, b1)) {
        return vec2(tMax + 1.0, -1.0);
    }
    float t = max(b0, 0.02);
    float tEnd = min(b1, tMax);
    float matId = -1.0;
    for (int i = 0; i < 84; i++) {
        if (t > tEnd) break;
        vec2 h = ch09_map(ro + rd * t);
        if (h.x < 0.0015) {
            matId = h.y;
            return vec2(t, matId);
        }
        t += h.x * 0.92;
    }
    return vec2(tMax + 1.0, -1.0);
}

vec3 ch09_normal(vec3 p) {
    vec2 e = vec2(0.0018, -0.0018);
    return normalize(
        e.xyy * ch09_map(p + e.xyy).x +
        e.yyx * ch09_map(p + e.yyx).x +
        e.yxy * ch09_map(p + e.yxy).x +
        e.xxx * ch09_map(p + e.xxx).x
    );
}

float ch09_shadow(vec3 ro, vec3 rd, float tMin, float tMax, float k) {
    vec4 bs = ch09_boundSphere();
    float b0, b1;
    if (!ch09_raySphere(ro, rd, bs.xyz, bs.w, b0, b1)) return 1.0;
    float res = 1.0;
    float t = max(tMin, b0);
    float tEnd = min(tMax, b1);
    for (int i = 0; i < 32; i++) {
        if (t > tEnd) break;
        float h = ch09_map(ro + rd * t).x;
        if (h < 0.001) return 0.0;
        res = min(res, k * h / t);
        t += clamp(h, 0.03, 0.35);
    }
    return clamp(res, 0.0, 1.0);
}

float ch09_ao(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 4; i++) {
        float h = 0.03 + 0.11 * float(i);
        float d = ch09_map(p + n * h).x;
        d = min(d, p.y + n.y * h);
        occ += (h - d) * sca;
        sca *= 0.65;
    }
    return clamp(1.0 - 2.4 * occ, 0.0, 1.0);
}

vec3 ch09_shade(vec3 ro, vec3 rd, vec3 p, vec3 n, float matId) {
    vec3 albedo = vec3(0.03, 0.06, 0.12);
    float rough = 0.28;
    float metal = 0.0;
    float clearcoat = 0.0;
    vec3 emissive = vec3(0.0);

    if (matId == ch09_MAT_FLOOR) {
        ch09_baseFloor(p.xz, albedo, rough);
        ch09_floorDecor(p.xz, albedo, rough, emissive);
    } else if (matId == ch09_MAT_BREADBOARD) {
        ch09_breadboardPattern(p.xz, albedo, rough);
        clearcoat = 0.35;
        if (n.y > 0.7) {
            ch09_floorDecor(p.xz, albedo, rough, emissive);
        }
    } else if (matId == ch09_MAT_WHITE_TRIM) {
        albedo = vec3(0.86, 0.91, 0.97);
        rough = 0.20;
        clearcoat = 0.55;
    } else if (matId == ch09_MAT_RAIL) {
        albedo = vec3(0.66, 0.74, 0.84);
        rough = 0.24;
        metal = 0.86;
    } else if (matId == ch09_MAT_COBALT) {
        albedo = vec3(0.015, 0.20, 0.84);
        rough = 0.16;
        clearcoat = 0.90;
    } else if (matId == ch09_MAT_TANGERINE) {
        albedo = vec3(0.98, 0.22, 0.015);
        rough = 0.14;
        clearcoat = 0.95;
    } else if (matId == ch09_MAT_CYAN) {
        albedo = vec3(0.02, 0.74, 0.98);
        rough = 0.16;
        clearcoat = 0.88;
    } else if (matId == ch09_MAT_MIRROR) {
        albedo = vec3(0.72, 0.84, 0.98);
        rough = 0.025;
        metal = 0.98;
    } else if (matId == ch09_MAT_DARKMETAL) {
        albedo = vec3(0.04, 0.07, 0.14);
        rough = 0.30;
        metal = 0.60;
    } else if (matId == ch09_MAT_SCREEN) {
        albedo = vec3(0.02, 0.04, 0.09);
        rough = 0.78;
    }

    ch09_surfaceTint(p, n, matId, albedo, emissive);

    // High-contrast stadium directional lighting: strong key sun + cool rim + crisp dark-navy shadows
    vec3 L1 = normalize(vec3(0.52, 0.80, 0.36));
    vec3 L2 = normalize(vec3(-0.65, 0.48, -0.58));
    vec3 V  = -rd;
    vec3 R  = reflect(rd, n);

    float ndl1 = max(dot(n, L1), 0.0);
    float ndl2 = max(dot(n, L2), 0.0);
    float sh   = (ndl1 > 0.001) ? ch09_shadow(p + n * 0.012, L1, 0.03, 8.0, 14.0) : 0.0;
    float ao   = ch09_ao(p, n);

    // Crisp deep-navy contact shadows (#060E20) & deep AO
    vec3 shadowTint = mix(vec3(0.03, 0.07, 0.16), vec3(1.0), sh);
    vec3 aoTint     = mix(vec3(0.04, 0.09, 0.20), vec3(1.0), ao);

    vec3 diff = albedo * (1.0 - metal * 0.88);
    vec3 lit  = diff * (vec3(1.55, 1.48, 1.38) * ndl1 * shadowTint + vec3(0.24, 0.44, 0.78) * ndl2 * 0.45 * ao);

    // Controlled hemisphere bounce (no washed-out white ambient!)
    vec3 hemi = mix(vec3(0.04, 0.08, 0.18), vec3(0.26, 0.42, 0.68), 0.5 + 0.5 * n.y);
    lit += diff * hemi * 0.38 * aoTint;

    // Specular + Fresnel + clearcoat + metallic reflection
    float cosV = clamp(dot(n, V), 0.0, 1.0);
    vec3 F0 = mix(vec3(0.04), albedo, metal);
    vec3 F  = F0 + (1.0 - F0) * pow(1.0 - cosV, 5.0);

    vec3 H1 = normalize(L1 + V);
    float shininess = mix(160.0, 16.0, rough * rough);
    float spec1 = pow(max(dot(n, H1), 0.0), shininess) * (0.30 + 1.25 * (1.0 - rough)) * sh;
    vec3 envRefl = ch09_envSky(R) * mix(0.25, 1.0, ao);

    lit += F * envRefl * mix(0.95, 0.25, rough) + mix(vec3(1.0), albedo, metal) * spec1 * 0.95;

    if (clearcoat > 0.01) {
        float ccFres = 0.04 + 0.96 * pow(1.0 - cosV, 5.0);
        float ccSpec = pow(max(dot(n, H1), 0.0), 180.0) * sh;
        lit += clearcoat * (envRefl * ccFres * 0.62 + vec3(1.0, 0.98, 0.94) * ccSpec * 1.10);
    }

    lit += emissive;
    return lit;
}

// ============================================================================
// Host Entry Point
// ============================================================================

vec3 study(vec2 fragCoord) {
    vec2 uv = (fragCoord - 0.5 * uResolution) / min(uResolution.x, uResolution.y);

    vec3 ro, ta;
    float focal;
    ch09_camera(ro, ta, focal);
    vec3 rd = ch09_cameraRay(uv, ro, ta, focal);

    // Analytic floor plane y = 0
    float tFloor = 1e5;
    if (rd.y < -1e-4) {
        float tf = -ro.y / rd.y;
        if (tf > 0.0) tFloor = tf;
    }

    // Bounded SDF raymarch for hero apparatus
    float tMax = min(tFloor, 40.0);
    vec2 hit = ch09_march(ro, rd, tMax);

    float tHit = 1e5;
    vec3 col;

    if (hit.y >= 0.0 && hit.x < tFloor) {
        tHit = hit.x;
        vec3 p = ro + rd * tHit;
        vec3 n = ch09_normal(p);
        col = ch09_shade(ro, rd, p, n, hit.y);
    } else if (tFloor < 1e4) {
        tHit = tFloor;
        vec3 p = ro + rd * tHit;
        col = ch09_shade(ro, rd, p, vec3(0.0, 1.0, 0.0), ch09_MAT_FLOOR);
        // Subtle far-distance horizon blend (starts far out at 14m, NO foreground white fog!)
        float fog = 1.0 - exp(-max(tHit - 14.0, 0.0) * 0.032);
        col = mix(col, ch09_envSky(vec3(rd.x, max(rd.y, 0.02), rd.z)), clamp(fog, 0.0, 0.72));
    } else {
        col = ch09_envSky(rd);
    }

    // Transparent optics + luminous 3D beams + photon pulses
    ch09_overlayVFX(ro, rd, tHit, col);

    // Subtle studio vignette framing
    float vig = 1.0 - 0.16 * dot(uv, uv);
    col *= vig;

    // Exposure -> Filmic Tonemap -> sRGB gamma
    col = ch09_tonemap(col * 1.05);
    col = pow(max(col, vec3(0.0)), vec3(1.0 / 2.2));
    return clamp(col, 0.0, 1.0);
}

void main() {
    // Keep the full apparatus in frame in a narrow viewport.
    vec2 center = 0.5 * uResolution;
    float fit = max(1.0, 1.60 * uResolution.y / uResolution.x);
    outColor = vec4(study((gl_FragCoord.xy - center) * fit + center), 1.0);
}
