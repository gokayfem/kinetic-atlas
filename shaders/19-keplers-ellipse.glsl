#version 300 es
// Kinetic Atlas | 19 | Kepler’s ellipse
// The planet moves fastest near the star, sweeping equal areas in equal times.
// r(θ) = a(1 − e²) / (1 + e cos θ),  dA/dt = L / 2m
// uParam: Eccentricity (unitless), default 0.55, range 0.0 to 0.78.
// uResolution: framebuffer size in pixels. uTime: elapsed seconds. uYaw: camera offset in radians.
// Sources and notices: https://github.com/gokayfem/kinetic-atlas/tree/main/licenses

precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime, uParam, uYaw;
out vec4 outColor;

const float ch04_PI  = 3.14159265359;
const float ch04_TAU = 6.28318530718;

// -----------------------------------------------------------------------------
// Shared Math, Hash, SDF Primitives & Analytic Bounds
// -----------------------------------------------------------------------------

mat2 ch04_rot2(float a) {
    float c = cos(a);
    float s = sin(a);
    return mat2(c, s, -s, c);
}

// Integer PCG hash (no sine hashes)
float ch04_hash12(vec2 p) {
    uvec2 q = uvec2(ivec2(floor(p))) * uvec2(1597334673u, 3812015801u);
    uint n = (q.x ^ q.y) * 1597334673u;
    n = (n ^ (n >> 16u)) * 2246822519u;
    return float(n) * (1.0 / 4294967295.0);
}

vec2 ch04_opU(vec2 a, vec2 b) {
    return (a.x < b.x) ? a : b;
}

float ch04_sdSphere(vec3 p, float r) {
    return length(p) - r;
}

float ch04_sdBox(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}

float ch04_sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

float ch04_sdCylinder(vec3 p, float r, float h) {
    vec2 d = abs(vec2(length(p.xz), p.y)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float ch04_sdCylinderX(vec3 p, float r, float h) {
    vec2 d = abs(vec2(length(p.yz), p.x)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float ch04_sdCapsule(vec3 p, vec3 a, vec3 b, float r) {
    vec3 pa = p - a;
    vec3 ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
    return length(pa - ba * h) - r;
}

float ch04_sdTorus(vec3 p, vec2 t) {
    vec2 q = vec2(length(p.xz) - t.x, p.y);
    return length(q) - t.y;
}

float ch04_sdTriPrism(vec3 p, vec2 h) {
    vec3 q = abs(p);
    return max(q.z - h.y, max(q.x * 0.8660254 + p.y * 0.5, -p.y) - h.x * 0.5);
}

float ch04_sdConeArrow(vec3 p, vec3 a, vec3 b, float rShaft, float rHead, float headLen) {
    vec3 ba = b - a;
    float len = length(ba);
    if (len < 1e-4) return 1e5;
    vec3 dir = ba / len;
    vec3 pa = p - a;
    float proj = dot(pa, dir);
    float shaftEnd = max(len - headLen, 0.0);
    float dShaft = length(pa - dir * clamp(proj, 0.0, shaftEnd)) - rShaft;
    float h = clamp((proj - shaftEnd) / max(headLen, 1e-4), 0.0, 1.0);
    float rAt = mix(rHead, 0.005, h);
    float radial = length(pa - dir * proj);
    float dHead = max(radial - rAt, max(shaftEnd - proj, proj - len));
    return min(dShaft, dHead * 0.85);
}

// Analytic sphere bounding intersection
vec2 ch04_iSphere(vec3 ro, vec3 rd, vec3 ce, float ra) {
    vec3 oc = ro - ce;
    float b = dot(oc, rd);
    float c = dot(oc, oc) - ra * ra;
    float h = b * b - c;
    if (h < 0.0) return vec2(-1.0);
    h = sqrt(max(h, 0.0));
    return vec2(-b - h, -b + h);
}

// Analytic closest distance from ray (ro, rd) to a point c, returning (dist, rayT)
vec2 ch04_rayPointDist(vec3 ro, vec3 rd, vec3 c) {
    float t = dot(c - ro, rd);
    vec3 q = ro + rd * max(t, 0.0);
    return vec2(length(q - c), t);
}

// Analytic closest distance between ray (ro, rd) and line segment (a, b)
vec2 ch04_raySegDist(vec3 ro, vec3 rd, vec3 a, vec3 b) {
    vec3 u = rd;
    vec3 v = b - a;
    vec3 w = ro - a;
    float uu = dot(u, u);
    float uv = dot(u, v);
    float vv = dot(v, v);
    float uw = dot(u, w);
    float vw = dot(v, w);
    float denom = max(uu * vv - uv * uv, 1e-6);
    float tc = clamp((uu * vw - uv * uw) / denom, 0.0, 1.0);
    float sc = max((uv * tc - uw) / max(uu, 1e-6), 0.0);
    vec3 dp = (ro + u * sc) - (a + v * tc);
    return vec2(length(dp), sc);
}

// Distance-filtered grid & ring masks (no derivatives needed)
float ch04_gridLine(float coord, float spacing, float width, float fw) {
    float x = abs(fract(coord / spacing + 0.5) - 0.5) * spacing;
    float aa = max(fw * 1.15, 0.002);
    return 1.0 - smoothstep(width - aa, width + aa, x);
}

float ch04_ringLine(float r, float targetR, float halfW, float fw) {
    float aa = max(fw * 1.25, 0.002);
    return 1.0 - smoothstep(halfW - aa, halfW + aa, abs(r - targetR));
}

// -----------------------------------------------------------------------------
// Color, Punchy AgX Tonemapping & High-Contrast Stadium Lighting
// -----------------------------------------------------------------------------

vec3 ch04_tonemapAgXPunchy(vec3 c) {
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
    c = pow(max(c, 0.0), vec3(1.24));
    float luma = dot(c, vec3(0.2126, 0.7152, 0.0722));
    c = luma + 1.28 * (c - luma);
    c = outset * c;
    return pow(max(c, 0.0), vec3(2.2));
}

vec3 ch04_linearToSrgb(vec3 c) {
    c = clamp(c, 0.0, 1.0);
    return mix(c * 12.92, 1.055 * pow(max(c, 0.0), vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// High-contrast Planetarium / Stadium Architectural Dome (deep navy backdrop + crisp white light-strips)
vec3 ch04_sky(vec3 rd, vec3 sunDir) {
    float y = clamp(rd.y, -0.2, 1.0);
    // Deep midnight-navy observatory dome transitioning to crisp cobalt zenith
    vec3 lowerWall = vec3(0.015, 0.036, 0.095);
    vec3 midDome   = vec3(0.032, 0.075, 0.195);
    vec3 zenith    = vec3(0.065, 0.165, 0.380);
    vec3 col = mix(lowerWall, midDome, smoothstep(-0.02, 0.22, y));
    col = mix(col, zenith, smoothstep(0.25, 0.88, y));

    // Architectural stadium wall ribs & sunny ice-white upper gallery ring
    float az = atan(rd.z, rd.x);
    float wallBand = smoothstep(0.01, 0.035, y) * (1.0 - smoothstep(0.14, 0.19, y));
    float ribs = smoothstep(0.76, 0.92, abs(sin(az * 10.0)));
    col = mix(col, vec3(0.10, 0.22, 0.44), wallBand * (0.45 + 0.35 * ribs));

    // Bright sunny ice-white horizontal stadium fascia band & cobalt/tangerine accent trim
    float fascia = smoothstep(0.16, 0.175, y) * (1.0 - smoothstep(0.21, 0.23, y));
    col = mix(col, vec3(0.78, 0.86, 0.96), fascia * 0.85);
    float accentStrip = smoothstep(0.145, 0.153, y) * (1.0 - smoothstep(0.158, 0.165, y));
    vec3 teamAccent = (sin(az * 2.0) > 0.0) ? vec3(0.05, 0.55, 1.40) : vec3(1.50, 0.42, 0.05);
    col += teamAccent * accentStrip * 0.65;

    // Crisp overhead stadium softbox light-strips (razor-sharp clearcoat & chrome reflections)
    float strip1 = smoothstep(0.46, 0.52, y) * (1.0 - smoothstep(0.57, 0.62, y));
    float stripMod = smoothstep(0.25, 0.42, cos(az * 4.0));
    col += vec3(1.65, 1.80, 2.05) * strip1 * stripMod;

    // Warm key stadium sun highlight
    float sDot = max(dot(rd, sunDir), 0.0);
    col += vec3(1.55, 1.32, 1.05) * (0.24 * pow(sDot, 10.0) + 2.20 * pow(sDot, 160.0));

    return col;
}

vec3 ch04_fresnelSchlick(float u, vec3 f0) {
    float m = clamp(1.0 - u, 0.0, 1.0);
    float m2 = m * m;
    return f0 + (1.0 - f0) * (m2 * m2 * m);
}

float ch04_ggxSpec(vec3 n, vec3 v, vec3 l, float rough) {
    vec3 h = normalize(v + l);
    float NoH = max(dot(n, h), 0.0);
    float NoL = max(dot(n, l), 0.0);
    float NoV = max(dot(n, v), 1e-4);
    float a = max(rough * rough, 0.002);
    float a2 = a * a;
    float d = NoH * NoH * (a2 - 1.0) + 1.0;
    float D = a2 / (ch04_PI * d * d);
    float gv = NoL * sqrt(NoV * NoV * (1.0 - a2) + a2);
    float gl = NoV * sqrt(NoL * NoL * (1.0 - a2) + a2);
    float V = 0.5 / max(gv + gl, 1e-5);
    return ch04_PI * D * V * NoL;
}

// High-contrast PBR + Clearcoat shader with deep midnight-navy contact shadows
vec3 ch04_shadeSurface(
    vec3 p, vec3 n, vec3 v,
    vec3 albedo, float rough, float metal, float clearcoat, vec3 emissive,
    vec3 sunDir, float shadow, float ao
) {
    vec3 sunCol = vec3(2.15, 2.02, 1.88);
    // Deep midnight-navy shadows (#060E20 range) instead of washed-out grey
    vec3 shadowTint = mix(vec3(0.025, 0.055, 0.145), vec3(1.0), shadow);
    vec3 f0 = mix(vec3(0.04), albedo, metal);

    float NoL = max(dot(n, sunDir), 0.0);
    float NoV = max(dot(n, v), 1e-4);
    vec3 Fv = ch04_fresnelSchlick(NoV, f0);

    // Key light diffuse + specular
    vec3 diff = albedo * (1.0 - metal) * (1.0 - Fv) * NoL;
    vec3 spec = ch04_ggxSpec(n, v, sunDir, rough) * Fv;
    vec3 key = (diff + spec) * sunCol * shadowTint;

    // Controlled deep cobalt/navy hemisphere fill (preserves dramatic shadow contrast)
    vec3 hemi = mix(vec3(0.035, 0.065, 0.140), vec3(0.175, 0.290, 0.500), 0.5 + 0.5 * n.y);
    vec3 amb = albedo * (1.0 - metal) * hemi * ao;

    // Strong back-side electric-cyan stadium rim for silhouette separation
    vec3 rimDir = normalize(vec3(-sunDir.x, 0.32, -sunDir.z));
    float rimNoL = max(dot(n, rimDir), 0.0);
    float fresRim = pow(clamp(1.0 - NoV, 0.0, 1.0), 3.0);
    vec3 rimLight = vec3(0.18, 0.58, 1.25) * (0.34 * rimNoL + 0.28 * fresRim) * ao;

    // Environment reflection
    vec3 refl = reflect(-v, n);
    vec3 envCol = ch04_sky(refl, sunDir);
    vec3 envSpec = envCol * Fv * mix(1.05, 0.16, rough) * ao;

    // Glossy clearcoat layer for saturated Rocket League enamel pop
    vec3 coat = vec3(0.0);
    if (clearcoat > 0.01) {
        float cSpec = ch04_ggxSpec(n, v, sunDir, 0.065);
        float cFres = 0.04 + 0.96 * pow(clamp(1.0 - NoV, 0.0, 1.0), 5.0);
        coat = clearcoat * (cSpec * sunCol * shadow + envCol * cFres * 0.72 * ao);
    }

    return key + amb + rimLight * mix(albedo, vec3(1.0), 0.35) + envSpec + coat + emissive;
}

// Saturated Rocket League & Precision Planetarium Material Palette (linear space)
void ch04_baseMaterial(
    float matId,
    out vec3 albedo, out float rough, out float metal, out float clearcoat, out vec3 emissive
) {
    albedo = vec3(0.018, 0.042, 0.110);
    rough = 0.26;
    metal = 0.08;
    clearcoat = 0.55;
    emissive = vec3(0.0);

    if (matId < 1.5) {
        // 1: Brushed machined steel / chrome
        albedo = vec3(0.76, 0.83, 0.92);
        rough = 0.17;
        metal = 0.90;
        clearcoat = 0.30;
    } else if (matId < 2.5) {
        // 2: Deep anodized midnight-navy housing
        albedo = vec3(0.018, 0.044, 0.118);
        rough = 0.24;
        metal = 0.32;
        clearcoat = 0.72;
    } else if (matId < 3.5) {
        // 3: Intense Rocket League Cobalt enamel
        albedo = vec3(0.006, 0.19, 0.95);
        rough = 0.13;
        metal = 0.06;
        clearcoat = 1.0;
    } else if (matId < 4.5) {
        // 4: Vivid Rocket League Tangerine-Orange enamel
        albedo = vec3(0.98, 0.17, 0.008);
        rough = 0.13;
        metal = 0.06;
        clearcoat = 1.0;
    } else if (matId < 5.5) {
        // 5: Electric Cyan emissive (sharp bright core)
        albedo = vec3(0.04, 0.75, 1.0);
        rough = 0.15;
        metal = 0.0;
        clearcoat = 0.35;
        emissive = vec3(0.22, 1.85, 3.10);
    } else if (matId < 6.5) {
        // 6: Blazing Tangerine/Gold emissive
        albedo = vec3(1.0, 0.52, 0.06);
        rough = 0.15;
        metal = 0.0;
        clearcoat = 0.35;
        emissive = vec3(3.40, 1.45, 0.18);
    } else if (matId < 7.5) {
        // 7: Midnight-navy inset planetarium / turntable deck
        albedo = vec3(0.014, 0.036, 0.098);
        rough = 0.26;
        metal = 0.10;
        clearcoat = 0.65;
    } else {
        // 8: Sunny ice-white architectural curbing / housing accent
        albedo = vec3(0.84, 0.89, 0.95);
        rough = 0.26;
        metal = 0.05;
        clearcoat = 0.45;
    }
}

// Camera ray generator using uYaw and safe framing for 1.36:1 mobile, 16:9 wide, and 1:1
void ch04_makeCamera(
    vec2 fragCoord, vec3 target, float dist, float pitch, float baseYaw, float focal,
    out vec3 ro, out vec3 rd, out float pxScale
) {
    float minDim = min(uResolution.x, uResolution.y);
    vec2 uv = (2.0 * fragCoord - uResolution) / max(minDim, 1.0);
    pxScale = 2.0 / max(minDim * focal, 1.0);

    float yaw = baseYaw + uYaw;
    float cp = cos(pitch);
    float sp = sin(pitch);
    ro = target + dist * vec3(sin(yaw) * cp, sp, cos(yaw) * cp);

    vec3 fwd = normalize(target - ro);
    vec3 right = normalize(cross(fwd, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(right, fwd);
    rd = normalize(fwd * focal + right * uv.x + up * uv.y);
}

// Purposeful Planetarium / Sports-Arena Floor:
// Deep midnight-navy inset well inside wellRad, brushed-steel lip, sunny ice-white outer deck with cobalt/orange livery
vec3 ch04_arenaFloorAlbedo(vec2 p, float fw, float wellRad, out float floorRough, out float floorCoat) {
    float r = length(p);
    float ang = atan(p.y, p.x);

    // Inner midnight-navy inset planetarium / turntable deck
    vec3 wellCol = mix(vec3(0.014, 0.035, 0.098), vec3(0.024, 0.058, 0.155), smoothstep(0.0, wellRad, r));
    // Crisp dark-cobalt radial & cartesian measurement grid inside the well
    float gFine = max(ch04_gridLine(p.x, 0.5, 0.007, fw), ch04_gridLine(p.y, 0.5, 0.007, fw));
    float gMaj  = max(ch04_gridLine(p.x, 1.0, 0.012, fw), ch04_gridLine(p.y, 1.0, 0.012, fw));
    wellCol = mix(wellCol, vec3(0.045, 0.145, 0.340), gFine * 0.35);
    wellCol = mix(wellCol, vec3(0.080, 0.270, 0.620), gMaj * 0.50);

    // Outer sunny ice-white architectural perimeter deck
    vec3 outerCol = vec3(0.76, 0.83, 0.91);
    float outGrid = max(ch04_gridLine(p.x, 1.5, 0.014, fw), ch04_gridLine(p.y, 1.5, 0.014, fw));
    outerCol = mix(outerCol, vec3(0.45, 0.58, 0.74), outGrid * 0.42 * (1.0 - smoothstep(8.0, 22.0, r)));

    // Rocket League cobalt & tangerine team livery perimeter stripes outside the steel lip
    float liveryBand = smoothstep(wellRad + 0.16, wellRad + 0.22, r) * (1.0 - smoothstep(wellRad + 0.46, wellRad + 0.52, r));
    float halfSide = smoothstep(-0.08, 0.08, cos(ang));
    vec3 liveryCol = mix(vec3(0.012, 0.26, 0.92), vec3(0.96, 0.22, 0.015), halfSide);
    outerCol = mix(outerCol, liveryCol, liveryBand * 0.92);

    // Subtle dark-navy stadium outer boundary ring
    float farRing = ch04_ringLine(r, wellRad + 1.85, 0.045, fw);
    outerCol = mix(outerCol, vec3(0.03, 0.08, 0.22), farRing * 0.75);

    // Blend between midnight-navy well and sunny ice-white perimeter with steel curbing band
    float inWell = 1.0 - smoothstep(wellRad - max(fw, 0.01), wellRad + max(fw, 0.01), r);
    vec3 col = mix(outerCol, wellCol, inWell);

    // Brushed steel lip ring at boundary
    float steelLip = ch04_ringLine(r, wellRad + 0.06, 0.065, fw);
    col = mix(col, vec3(0.68, 0.76, 0.86), steelLip * 0.90);

    // Degree tick marks just inside the midnight well rim
    if (r > wellRad - 0.26 && r < wellRad - 0.04) {
        float ticks = smoothstep(0.91, 0.97, abs(cos(ang * 18.0)));
        col = mix(col, vec3(0.24, 0.65, 1.0), ticks * 0.65);
    }

    floorRough = mix(0.30, 0.22, inWell);
    floorCoat  = mix(0.25, 0.70, inWell);
    return col;
}


// Solve Kepler's equation M = E - e sin(E) via Newton-Raphson
float ch04_l3_solveE(float M, float e) {
    float E = M + e * sin(M);
    for (int i = 0; i < 6; i++) {
        float f = E - e * sin(E) - M;
        float fp = max(1.0 - e * cos(E), 0.1);
        E -= f / fp;
    }
    return E;
}

void ch04_l3_orbitState(out float e, out float a, out float b, out vec2 planetXZ, out vec2 velXZ) {
    e = clamp(uParam, 0.0, 0.78);
    a = 2.15;
    b = a * sqrt(max(1.0 - e * e, 0.01));
    float M = mod(uTime * 0.95, ch04_TAU);
    float E = ch04_l3_solveE(M, e);
    planetXZ = vec2(a * (cos(E) - e), b * sin(E));
    float denom = max(1.0 - e * cos(E), 0.15);
    velXZ = vec2(-a * sin(E), b * cos(E)) / denom;
}

vec2 ch04_map(vec3 p) {
    float e, a, b;
    vec2 pXZ, vXZ;
    ch04_l3_orbitState(e, a, b, pXZ, vXZ);

    // Midnight-navy recessed celestial orrery basin + brushed steel observatory bezel
    vec3 pt = p - vec3(-0.75 * a * e, 0.0, 0.0);
    float dTable = ch04_sdCylinder(pt - vec3(0.0, 0.06, 0.0), 3.35, 0.06);
    float dTableRim = ch04_sdTorus(pt - vec3(0.0, 0.13, 0.0), vec2(3.34, 0.048));
    vec2 res = vec2(dTable, 7.0);
    res = ch04_opU(res, vec2(dTableRim, 1.0));

    // Blazing Sun sphere at primary focus (0, 0.62, 0) + metallic gimbal ring & stem
    vec3 pSun = p - vec3(0.0, 0.62, 0.0);
    float dSun = ch04_sdSphere(pSun, 0.36);
    float dSunStem = ch04_sdCylinder(p - vec3(0.0, 0.30, 0.0), 0.06, 0.22);
    float dSunBase = ch04_sdCylinder(p - vec3(0.0, 0.14, 0.0), 0.26, 0.045);
    float dGimbal = ch04_sdTorus(pSun, vec2(0.48, 0.022));
    res = ch04_opU(res, vec2(dSun, 6.0));
    res = ch04_opU(res, vec2(min(dSunStem, dSunBase), 2.0));
    res = ch04_opU(res, vec2(dGimbal, 1.0));

    // Perihelion and aphelion marker pylons on the basin
    vec3 pPeri = p - vec3(a * (1.0 - e), 0.20, 0.0);
    vec3 pAph  = p - vec3(-a * (1.0 + e), 0.20, 0.0);
    float dMark = min(ch04_sdCylinder(pPeri, 0.06, 0.09), ch04_sdCylinder(pAph, 0.06, 0.09));
    res = ch04_opU(res, vec2(dMark, 8.0));

    // Orbiting Cobalt planet sphere at (pXZ.x, 0.62, pXZ.y)
    vec3 pPlan = p - vec3(pXZ.x, 0.62, pXZ.y);
    float dPlan = ch04_sdSphere(pPlan, 0.23);
    float dPlanRing = ch04_sdTorus(pPlan, vec2(0.29, 0.020));
    res = ch04_opU(res, vec2(dPlan, 3.0));
    res = ch04_opU(res, vec2(dPlanRing, 1.0));

    // Bold 3D tangential velocity vector arrow (length = true orbital speed!)
    float speed = length(vXZ);
    vec3 vDir = vec3(vXZ.x, 0.0, vXZ.y) / max(speed, 1e-4);
    float arrowLen = clamp(speed * 0.28, 0.34, 1.50);
    vec3 aStart = vec3(pXZ.x, 0.62, pXZ.y) + vDir * 0.25;
    vec3 aEnd   = aStart + vDir * arrowLen;
    float dVelArr = ch04_sdConeArrow(p, aStart, aEnd, 0.032, 0.088, 0.18);
    res = ch04_opU(res, vec2(dVelArr, 5.0));

    return res;
}

// Check if point xz is inside the equal-time Kepler wedge [M0, M1]
float ch04_l3_inWedge(vec2 xz, float e, float a, float b, float M0, float M1) {
    float r = length(xz);
    float th = mod(atan(xz.y, xz.x), ch04_TAU);
    float E0 = ch04_l3_solveE(mod(M0, ch04_TAU), e);
    float E1 = ch04_l3_solveE(mod(M1, ch04_TAU), e);
    vec2 p0 = vec2(a * (cos(E0) - e), b * sin(E0));
    vec2 p1 = vec2(a * (cos(E1) - e), b * sin(E1));
    float th0 = mod(atan(p0.y, p0.x), ch04_TAU);
    float th1 = mod(atan(p1.y, p1.x), ch04_TAU);
    float span = mod(th1 - th0, ch04_TAU);
    float rel  = mod(th - th0, ch04_TAU);
    float rEll = a * (1.0 - e * e) / max(1.0 + e * cos(th), 0.15);
    float inAng = smoothstep(0.0, 0.022, rel) * smoothstep(span, span - 0.022, rel);
    float inRad = smoothstep(rEll + 0.02, rEll - 0.02, r) * smoothstep(0.10, 0.16, r);
    return inAng * inRad;
}

vec3 ch04_lessonFloor(vec2 p, float fw, out float fRough, out float fCoat) {
    float e, a, b;
    vec2 pXZ, vXZ;
    ch04_l3_orbitState(e, a, b, pXZ, vXZ);

    // Center the midnight-navy planetarium basin around the ellipse midpoint
    vec2 pBasin = p - vec2(-0.75 * a * e, 0.0);
    vec3 col = ch04_arenaFloorAlbedo(pBasin, fw, 3.35, fRough, fCoat);

    // Vividly contrasting equal-area swept wedges (identical dM = 0.55 rad!) on dark midnight basin
    float wPeri = ch04_l3_inWedge(p, e, a, b, ch04_TAU - 0.275, 0.275);
    float wAph  = ch04_l3_inWedge(p, e, a, b, ch04_PI - 0.275, ch04_PI + 0.275);
    col = mix(col, vec3(0.95, 0.30, 0.04), wPeri * 0.72);
    col = mix(col, vec3(0.04, 0.58, 0.98), wAph * 0.72);

    // Crisp illuminated ellipse projection on the midnight basin
    vec2 pe = vec2((p.x + a * e) / a, p.y / b);
    float ellD = abs(length(pe) - 1.0) * min(a, b);
    float ellLine = 1.0 - smoothstep(0.015, 0.015 + max(fw * 1.4, 0.008), ellD);
    col = mix(col, vec3(0.35, 0.85, 1.0), ellLine * 0.90);

    // Warm sun focus ring on the basin
    float rF = length(p);
    float sunCross = ch04_ringLine(rF, 0.50, 0.022, fw);
    col = mix(col, vec3(1.0, 0.52, 0.08), sunCross * 0.85);
    return col;
}

vec3 ch04_lessonVfx(vec3 ro, vec3 rd, float tMax) {
    vec3 glow = vec3(0.0);
    float e, a, b;
    vec2 pXZ, vXZ;
    ch04_l3_orbitState(e, a, b, pXZ, vXZ);

    // Controlled solar corona glow around focus star (0, 0.62, 0)
    vec2 sd = ch04_rayPointDist(ro, rd, vec3(0.0, 0.62, 0.0));
    if (sd.y > 0.0 && sd.y < tMax + 0.45) {
        glow += vec3(2.85, 1.35, 0.24) * exp(-sd.x * 4.2) * 0.85;
        glow += vec3(1.20, 0.38, 0.05) * exp(-sd.x * 1.8) * 0.30;
    }

    // Razor-sharp glowing elliptical orbit rail + live sweeping sector at y = 0.62
    if (abs(rd.y) > 1e-4) {
        float tY = (0.62 - ro.y) / rd.y;
        if (tY > 0.0 && tY < tMax) {
            vec3 q = ro + rd * tY;
            vec2 pe = vec2((q.x + a * e) / a, q.z / b);
            float ellD = abs(length(pe) - 1.0) * min(a, b);
            float trackCore = exp(-ellD * 42.0);
            float trackHalo = exp(-ellD * 12.0);
            glow += vec3(0.35, 1.70, 2.95) * trackCore + vec3(0.06, 0.45, 1.30) * trackHalo * 0.40;

            // Live sweeping sector trailing the planet
            float Mnow = mod(uTime * 0.95, ch04_TAU);
            float wLive = ch04_l3_inWedge(q.xz, e, a, b, Mnow - 0.55, Mnow);
            glow += vec3(0.14, 0.85, 1.75) * wLive * 0.28;
        }
    }

    // Luminous golden radius tether from Sun to Planet
    vec2 seg = ch04_raySegDist(ro, rd, vec3(0.0, 0.62, 0.0), vec3(pXZ.x, 0.62, pXZ.y));
    if (seg.y > 0.0 && seg.y < tMax) {
        glow += vec3(2.80, 1.25, 0.20) * exp(-seg.x * 42.0) * 0.90;
        glow += vec3(1.20, 0.40, 0.05) * exp(-seg.x * 14.0) * 0.35;
    }
    return glow;
}

void ch04_lessonCamera(vec2 fragCoord, out vec3 ro, out vec3 rd, out float pxScale, out vec3 bCenter, out float bRad) {
    float e = clamp(uParam, 0.0, 0.78);
    vec3 target = vec3(-0.68 * 2.15 * e, 0.34, 0.0);
    // Tight elevated 3/4 planetarium framing
    ch04_makeCamera(fragCoord, target, 5.75, 0.72, 0.32, 1.65, ro, rd, pxScale);
    bCenter = vec3(-0.75 * 2.15 * e, 0.55, 0.0);
    bRad = 3.85;
}


// -----------------------------------------------------------------------------
// Shared Raymarcher, Normals, Shadows, AO & Main Entry Point
// -----------------------------------------------------------------------------

vec3 ch04_calcNormal(vec3 p, float eps) {
    vec2 e = vec2(eps, -eps);
    return normalize(
        e.xyy * ch04_map(p + e.xyy).x +
        e.yyx * ch04_map(p + e.yyx).x +
        e.yxy * ch04_map(p + e.yxy).x +
        e.xxx * ch04_map(p + e.xxx).x
    );
}

float ch04_calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 4; i++) {
        float h = 0.04 + 0.14 * float(i);
        float d = ch04_map(p + n * h).x;
        occ += (h - d) * sca;
        sca *= 0.65;
    }
    return clamp(1.0 - 1.85 * occ, 0.12, 1.0);
}

float ch04_softShadow(vec3 ro, vec3 rd, float mint, float maxt, float k) {
    float res = 1.0;
    float t = mint;
    for (int i = 0; i < 24; i++) {
        float h = ch04_map(ro + rd * t).x;
        if (h < 0.001) return 0.0;
        res = min(res, k * h / max(t, 1e-4));
        t += clamp(h, 0.03, 0.35);
        if (t > maxt) break;
    }
    return clamp(res, 0.0, 1.0);
}

vec2 ch04_march(vec3 ro, vec3 rd, float tmin, float tmax) {
    float t = tmin;
    float matId = -1.0;
    for (int i = 0; i < 72; i++) {
        vec2 h = ch04_map(ro + rd * t);
        if (h.x < 0.0012 * max(t, 0.5)) {
            matId = h.y;
            return vec2(t, matId);
        }
        t += h.x;
        if (t > tmax) break;
    }
    return vec2(-1.0, -1.0);
}

vec3 study(vec2 fragCoord) {
    vec3 ro, rd, bCenter;
    float pxScale, bRad;
    ch04_lessonCamera(fragCoord, ro, rd, pxScale, bCenter, bRad);

    vec3 sunDir = normalize(vec3(0.60, 0.74, 0.30));
    vec3 skyCol = ch04_sky(rd, sunDir);

    // Analytic floor plane at y = 0
    float tFloor = (rd.y < -1e-4) ? (-ro.y / rd.y) : 1e5;
    float tMax = min(tFloor, 46.0);

    // Bounded raymarch inside hero apparatus bounding sphere
    vec2 hit = vec2(-1.0);
    vec2 bSpan = ch04_iSphere(ro, rd, bCenter, bRad);
    if (bSpan.y > 0.0) {
        float t0 = max(bSpan.x, 0.05);
        float t1 = min(bSpan.y, tMax);
        if (t0 < t1) {
            hit = ch04_march(ro, rd, t0, t1);
        }
    }

    vec3 col = skyCol;
    float tScene = tMax;

    if (hit.x > 0.0) {
        tScene = hit.x;
        vec3 p = ro + rd * hit.x;
        vec3 n = ch04_calcNormal(p, max(0.0008 * hit.x, 0.0012));
        vec3 albedo, emissive;
        float rough, metal, clearcoat;
        ch04_baseMaterial(hit.y, albedo, rough, metal, clearcoat, emissive);
        if (hit.y > 6.5 && hit.y < 7.5 && n.y > 0.85) {
            albedo = ch04_lessonFloor(p.xz, hit.x * pxScale, rough, clearcoat);
        }

        float ao = ch04_calcAO(p, n);
        float sh = ch04_softShadow(p + n * 0.015, sunDir, 0.02, 7.5, 16.0);
        col = ch04_shadeSurface(p, n, -rd, albedo, rough, metal, clearcoat, emissive, sunDir, sh, ao);
    } else if (tFloor < 46.0) {
        tScene = tFloor;
        vec3 p = ro + rd * tFloor;
        vec3 n = vec3(0.0, 1.0, 0.0);
        float fw = tFloor * pxScale;
        float fRough, fCoat;
        vec3 floorAlb = ch04_lessonFloor(p.xz, fw, fRough, fCoat);

        // Crisp dark-navy shadow cast by the hero apparatus onto the arena floor
        float sh = 1.0;
        vec2 sb = ch04_iSphere(p + n * 0.02, sunDir, bCenter, bRad);
        if (sb.y > 0.0) {
            sh = ch04_softShadow(p + n * 0.02, sunDir, max(sb.x, 0.02), min(sb.y, 9.5), 14.0);
        }
        float ao = ch04_calcAO(p, n);
        col = ch04_shadeSurface(p, n, -rd, floorAlb, fRough, 0.05, fCoat, vec3(0.0), sunDir, sh, ao);

        // Distant horizon transition ONLY far past the stadium perimeter (no foreground white fog!)
        float farFade = smoothstep(18.0, 44.0, tFloor);
        col = mix(col, skyCol, farFade);
    }

    // Add high-contrast luminous 3D physics VFX (occluded cleanly at tScene)
    col += ch04_lessonVfx(ro, rd, tScene);

    // Subtle photographic vignette, exposure, Punchy AgX tonemap, sRGB encode, TPDF dither
    vec2 uvN = (2.0 * fragCoord - uResolution) / max(min(uResolution.x, uResolution.y), 1.0);
    float vig = clamp(1.0 - 0.065 * dot(uvN, uvN), 0.76, 1.0);
    col *= 1.08 * vig;
    col = ch04_tonemapAgXPunchy(col);
    col = ch04_linearToSrgb(col);
    float dither = (ch04_hash12(fragCoord) + ch04_hash12(fragCoord + 17.3) - 1.0) / 255.0;
    return clamp(col + dither, 0.0, 1.0);
}

void main() {
    // Keep the full apparatus in frame in a narrow viewport.
    vec2 center = 0.5 * uResolution;
    float fit = max(1.0, 1.60 * uResolution.y / uResolution.x);
    outColor = vec4(study((gl_FragCoord.xy - center) * fit + center), 1.0);
}
