#version 300 es
// Kinetic Atlas | 25 | Coupled oscillators
// A stiffer coupling spring passes motion between the two blocks more frequently.
// ω₁ = √(k / m),  ω₂ = √((k + 2k_c) / m)
// uParam: Coupling Stiffness k_c (N/m), default 3.0, range 0.0 to 12.0.
// uResolution: framebuffer size in pixels. uTime: elapsed seconds. uYaw: camera offset in radians.
// Sources and notices: https://github.com/gokayfem/kinetic-atlas/tree/main/licenses

precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime, uParam, uYaw;
out vec4 outColor;

const float ch05_PI  = 3.14159265;
const float ch05_TAU = 6.28318531;

// Material IDs
const float ch05_MAT_FLOOR      = 0.0;
const float ch05_MAT_WHITE_ARCH = 1.0;
const float ch05_MAT_COBALT     = 2.0;
const float ch05_MAT_TANGERINE  = 3.0;
const float ch05_MAT_CYAN       = 4.0;
const float ch05_MAT_STEEL      = 5.0;
const float ch05_MAT_DARK_NAVY  = 6.0;
const float ch05_MAT_GLOW_CYAN  = 7.0;
const float ch05_MAT_GLOW_ORG   = 8.0;
const float ch05_MAT_BACKPANEL  = 9.0;

// ---------------------------------------------------------------------------
// Math & SDF primitives (all prefixed ch05_)
// ---------------------------------------------------------------------------
mat2 ch05_rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

vec2 ch05_opU(vec2 a, vec2 b) {
    return (a.x < b.x) ? a : b;
}

float ch05_sdBox(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}

float ch05_sdRoundBox(vec3 p, vec3 b, float r) {
    return ch05_sdBox(p, b - vec3(r)) - r;
}

float ch05_sdBox2(vec2 p, vec2 b) {
    vec2 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0);
}

float ch05_sdCapsule(vec3 p, vec3 a, vec3 b, float r) {
    vec3 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
    return length(pa - ba * h) - r;
}

float ch05_sdCylinderY(vec3 p, float r, float h) {
    vec2 d = abs(vec2(length(p.xz), p.y)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float ch05_sdCylinderZ(vec3 p, float r, float h) {
    vec2 d = abs(vec2(length(p.xy), p.z)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float ch05_sdTorusZ(vec3 p, vec2 t) {
    vec2 q = vec2(length(p.xy) - t.x, p.z);
    return length(q) - t.y;
}

float ch05_sdTorusY(vec3 p, vec2 t) {
    vec2 q = vec2(length(p.xz) - t.x, p.y);
    return length(q) - t.y;
}

float ch05_sdArrow(vec3 p, vec3 a, vec3 b, float shaftR, float headR) {
    vec3 ba = b - a;
    float L = length(ba);
    if (L < 0.03) return 1e4;
    vec3 dir = ba / L;
    float headLen = min(L * 0.38, headR * 2.5);
    vec3 neck = b - dir * headLen;
    float dShaft = ch05_sdCapsule(p, a, neck, shaftR);
    vec3 pn = p - neck;
    float h = clamp(dot(pn, dir) / max(headLen, 1e-4), 0.0, 1.0);
    float rHead = mix(headR, 0.008, h);
    float dHead = length(pn - dir * (h * headLen)) - rHead;
    return min(dShaft, dHead * 0.85);
}

// Continuous helical spring along X from x0 to x1
float ch05_sdHelixX(vec3 p, float x0, float x1, vec2 yzCenter, float turns, float coilR, float wireR) {
    float len = max(x1 - x0, 0.06);
    float pitch = len / turns;
    vec3 q = vec3(p.x - x0, p.y - yzCenter.x, p.z - yzCenter.y);
    vec3 qa = vec3(clamp(q.x, 0.0, len), 0.0, 0.0);
    float bound = length(q - qa) - (coilR + wireR + 0.06);
    if (bound > 0.25) return bound;

    float ang = atan(q.z, q.y + 1e-7) / ch05_TAU;
    float guess = q.x / max(pitch, 1e-4);
    float winding = floor(guess - ang + 0.5);
    float d = 1e4;
    for (int k = -1; k <= 1; k++) {
        float t = clamp(winding + ang + float(k), 0.0, turns);
        float a = ch05_TAU * t;
        vec3 tang = vec3(pitch, -ch05_TAU * coilR * sin(a), ch05_TAU * coilR * cos(a));
        vec3 cen  = vec3(pitch * t, coilR * cos(a), coilR * sin(a));
        t = clamp(t + dot(q - cen, tang) / max(dot(tang, tang), 1e-5), 0.0, turns);
        a = ch05_TAU * t;
        cen = vec3(pitch * t, coilR * cos(a), coilR * sin(a));
        d = min(d, length(q - cen) - wireR);
    }
    return d;
}

// Continuous helical spring along Y from y0 to y1
float ch05_sdHelixY(vec3 p, float y0, float y1, vec2 xzCenter, float turns, float coilR, float wireR) {
    return ch05_sdHelixX(vec3(p.y, p.x, p.z), y0, y1, xzCenter, turns, coilR, wireR);
}

// Integer PCG hash for dithering (no sine hash)
float ch05_hash12(vec2 p) {
    uvec2 q = uvec2(ivec2(p)) * uvec2(1597334673u, 3812015801u);
    uint n = (q.x ^ q.y) * 1597334673u;
    return float(n) * (1.0 / 4294967295.0);
}

// Ray-AABB intersection
vec2 ch05_intersectAABB(vec3 ro, vec3 rd, vec3 bMin, vec3 bMax) {
    vec3 invR = 1.0 / (rd + sign(rd) * 1e-7 + vec3(1e-8));
    vec3 t0 = (bMin - ro) * invR;
    vec3 t1 = (bMax - ro) * invR;
    vec3 tMin = min(t0, t1);
    vec3 tMax = max(t0, t1);
    float tNear = max(max(tMin.x, tMin.y), tMin.z);
    float tFar  = min(min(tMax.x, tMax.y), tMax.z);
    return vec2(tNear, tFar);
}

// ---------------------------------------------------------------------------
// Lesson-specific physics, apparatus SDF, floor markings, and 3D VFX panels
// ---------------------------------------------------------------------------

// ==================== LESSON 4: COUPLED OSCILLATORS ========================
float ch05_coupKc() { return clamp(uParam, 0.0, 12.0); }

void ch05_coupPos(float t, float kc, out float xA, out float xB, out float eA, out float eB) {
    float k0 = 16.0;
    float w1 = sqrt(k0);
    float w2 = sqrt(k0 + 2.0 * kc);
    float A = 0.42;
    xA = 0.5 * A * (cos(w1 * t) + cos(w2 * t));
    xB = 0.5 * A * (cos(w1 * t) - cos(w2 * t));
    float beat = 0.5 * (w2 - w1) * t;
    eA = cos(beat) * cos(beat);
    eB = sin(beat) * sin(beat);
}

vec3 ch05_boundsMin() { return vec3(-2.35, -0.02, -0.85); }
vec3 ch05_boundsMax() { return vec3( 2.35,  1.65,  0.85); }

vec2 ch05_map(vec3 p) {
    float kc = ch05_coupKc();
    float xA, xB, eA, eB;
    ch05_coupPos(uTime, kc, xA, xB, eA, eB);

    float posA = -0.78 + xA;
    float posB =  0.78 + xB;
    float kcWire = mix(0.018, 0.038, kc / 12.0);

    vec2 res = vec2(1e4, ch05_MAT_WHITE_ARCH);

    // Symmetrical cantilevered bridge: dark-navy deck framed by sunny ice-white curb
    float curb = ch05_sdRoundBox(p - vec3(0.0, 0.08, 0.0), vec3(2.26, 0.08, 0.58), 0.025);
    float deck = ch05_sdRoundBox(p - vec3(0.0, 0.14, 0.0), vec3(2.16, 0.06, 0.48), 0.02);
    res = ch05_opU(res, vec2(curb, ch05_MAT_WHITE_ARCH));
    res = ch05_opU(res, vec2(deck, ch05_MAT_DARK_NAVY));

    // Wide dark-navy acoustic display wall behind the bridge with sunny ice-white trim
    float panel = ch05_sdRoundBox(p - vec3(0.0, 0.90, -0.56), vec3(2.06, 0.66, 0.04), 0.02);
    float trim  = ch05_sdRoundBox(p - vec3(0.0, 0.90, -0.58), vec3(2.11, 0.71, 0.03), 0.02);
    res = ch05_opU(res, vec2(trim, ch05_MAT_WHITE_ARCH));
    res = ch05_opU(res, vec2(panel, ch05_MAT_BACKPANEL));

    // Twin outer cobalt anchor bulkheads
    vec3 qx = vec3(abs(p.x), p.y, p.z);
    float wall = ch05_sdRoundBox(qx - vec3(2.10, 0.56, 0.0), vec3(0.14, 0.40, 0.44), 0.03);
    res = ch05_opU(res, vec2(wall, ch05_MAT_COBALT));

    // Twin stainless guide rails
    vec3 qz = vec3(p.x, p.y, abs(p.z));
    float rail = ch05_sdCapsule(qz, vec3(-1.98, 0.30, 0.24), vec3(1.98, 0.30, 0.24), 0.028);
    res = ch05_opU(res, vec2(rail, ch05_MAT_STEEL));

    // Outer springs A & B
    float sL = ch05_sdHelixX(p, -1.96, posA - 0.22, vec2(0.58, 0.0), 6.0, 0.14, 0.028);
    float sR = ch05_sdHelixX(p, posB + 0.22, 1.96,  vec2(0.58, 0.0), 6.0, 0.14, 0.028);
    res = ch05_opU(res, vec2(min(sL, sR), ch05_MAT_STEEL));

    // Central coupling spring kc
    if (kc > 0.05) {
        float sC = ch05_sdHelixX(p, posA + 0.22, posB - 0.22, vec2(0.58, 0.0), 7.0, 0.13, kcWire);
        res = ch05_opU(res, vec2(sC, ch05_MAT_GLOW_CYAN));
    }

    // Mass A (Tangerine) & Mass B (Electric Cyan)
    float bodyA = ch05_sdRoundBox(p - vec3(posA, 0.58, 0.0), vec3(0.22, 0.24, 0.26), 0.038);
    float sledA = ch05_sdRoundBox(p - vec3(posA, 0.31, 0.0), vec3(0.25, 0.06, 0.29), 0.02);
    float bodyB = ch05_sdRoundBox(p - vec3(posB, 0.58, 0.0), vec3(0.22, 0.24, 0.26), 0.038);
    float sledB = ch05_sdRoundBox(p - vec3(posB, 0.31, 0.0), vec3(0.25, 0.06, 0.29), 0.02);
    res = ch05_opU(res, vec2(bodyA, ch05_MAT_TANGERINE));
    res = ch05_opU(res, vec2(bodyB, ch05_MAT_CYAN));
    res = ch05_opU(res, vec2(min(sledA, sledB), ch05_MAT_DARK_NAVY));

    // Front live energy transfer bars (tangerine for A, cyan for B)
    float lenA = max(0.06, 0.92 * eA);
    float lenB = max(0.06, 0.92 * eB);
    float barA = ch05_sdRoundBox(p - vec3(-0.78, 0.17, 0.45), vec3(lenA * 0.5, 0.036, 0.036), 0.014);
    float barB = ch05_sdRoundBox(p - vec3( 0.78, 0.17, 0.45), vec3(lenB * 0.5, 0.036, 0.036), 0.014);
    res = ch05_opU(res, vec2(barA, ch05_MAT_GLOW_ORG));
    res = ch05_opU(res, vec2(barB, ch05_MAT_GLOW_CYAN));

    return res;
}

vec3 ch05_floorPattern(vec2 xz) {
    float eqA = (1.0 - smoothstep(0.006, 0.022, abs(xz.x + 0.78))) * (1.0 - smoothstep(1.15, 1.25, abs(xz.y)));
    float eqB = (1.0 - smoothstep(0.006, 0.022, abs(xz.x - 0.78))) * (1.0 - smoothstep(1.15, 1.25, abs(xz.y)));
    float center = (1.0 - smoothstep(0.004, 0.016, abs(xz.x))) * (1.0 - smoothstep(1.05, 1.15, abs(xz.y))) * 0.55;
    return vec3(center, eqA + eqB, 0.0);
}

vec4 ch05_vfxOverlay(vec3 ro, vec3 rd, float tMax) {
    // High-contrast dual beating waveform panel right in front of the dark wall (z = -0.50)
    float t = (-0.50 - ro.z) / (rd.z + 1e-7);
    if (t <= 0.0 || t >= tMax) return vec4(0.0);
    vec3 q = ro + rd * t;
    if (abs(q.x) > 2.00 || q.y < 0.28 || q.y > 1.52) return vec4(0.0);

    float kc = ch05_coupKc();
    float age = (1.82 - q.x) * 1.15;
    float xA, xB, eA, eB;
    ch05_coupPos(uTime - max(age, 0.0), kc, xA, xB, eA, eB);

    float fade = (1.0 - smoothstep(1.72, 1.98, abs(q.x))) * step(q.x, 1.85);
    float yA = 1.18 + xA * 0.62;
    float yB = 0.66 + xB * 0.62;
    float dA = abs(q.y - yA);
    float dB = abs(q.y - yB);

    float maskA = ((1.0 - smoothstep(0.006, 0.028, dA)) + exp(-dA * 17.0) * 0.58) * fade;
    float maskB = ((1.0 - smoothstep(0.006, 0.028, dB)) + exp(-dB * 17.0) * 0.58) * fade;
    float axes = ((1.0 - smoothstep(0.003, 0.011, abs(q.y - 1.18))) + (1.0 - smoothstep(0.003, 0.011, abs(q.y - 0.66)))) * 0.35 * fade;

    vec3 c = vec3(2.10, 0.62, 0.08) * maskA
           + vec3(0.08, 0.98, 1.95) * maskB
           + vec3(0.32, 0.52, 0.85) * axes;
    return vec4(c, clamp(maskA + maskB + axes, 0.0, 1.0));
}

void ch05_camera(out vec3 ro, out vec3 ta) {
    float yaw = 0.34 + uYaw;
    float dist = 4.25;
    ta = vec3(0.0, 0.64, -0.08);
    ro = ta + vec3(sin(yaw) * dist, 1.75, cos(yaw) * dist);
}

// ---------------------------------------------------------------------------
// Lighting, Midnight-Cobalt Resonator Stage Environment, Shadows & Tone Mapping
// ---------------------------------------------------------------------------
vec3 ch05_calcNormal(vec3 p) {
    const float e = 0.0012;
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * ch05_map(p + k.xyy * e).x +
        k.yyx * ch05_map(p + k.yyx * e).x +
        k.yxy * ch05_map(p + k.yxy * e).x +
        k.xxx * ch05_map(p + k.xxx * e).x
    );
}

float ch05_softShadow(vec3 ro, vec3 rd, float mint, float maxt, float k) {
    float res = 1.0;
    float t = mint;
    for (int i = 0; i < 28; i++) {
        float h = ch05_map(ro + rd * t).x;
        res = min(res, k * h / max(t, 1e-4));
        if (res < 0.01 || t > maxt) break;
        t += clamp(h, 0.018, 0.28);
    }
    return clamp(res, 0.0, 1.0);
}

float ch05_calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 1; i <= 4; i++) {
        float h = 0.045 * float(i) * float(i);
        float d = ch05_map(p + n * h).x;
        occ += (h - d) * sca;
        sca *= 0.62;
    }
    return clamp(1.0 - 1.75 * occ, 0.22, 1.0);
}

float ch05_lightCard(vec3 r, vec3 dir, vec2 halfSize, float blur) {
    vec3 w = normalize(dir);
    vec3 up = abs(w.y) > 0.95 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0);
    vec3 u = normalize(cross(up, w));
    vec3 v = cross(w, u);
    float fwd = dot(r, w);
    vec2 q = vec2(dot(r, u), dot(r, v)) / max(fwd, 0.02);
    return (1.0 - smoothstep(-blur, blur, ch05_sdBox2(q, halfSize))) * smoothstep(0.05, 0.25, fwd);
}

// Theatrical midnight-cobalt acoustic arena dome with crisp studio light bays
vec3 ch05_stadiumEnv(vec3 rd, float rough) {
    float blur = 0.05 + rough * 0.50;
    float h = clamp(rd.y, -0.25, 1.0);
    vec3 sky = mix(vec3(0.016, 0.034, 0.082), vec3(0.052, 0.098, 0.205), smoothstep(-0.10, 0.72, h));
    // Architectural acoustic ribs in the deep cobalt upper dome
    float az = atan(rd.z, rd.x + 1e-7);
    float rib = (1.0 - smoothstep(0.015, 0.07, abs(fract(az * 3.82 + 0.5) - 0.5))) * (1.0 - smoothstep(0.04, 0.52, abs(rd.y - 0.16)));
    sky = mix(sky, vec3(0.095, 0.165, 0.31), rib * 0.55 * (1.0 - rough * 0.7));
    // Crisp high-contrast overhead softboxes for chrome & clearcoat pop
    sky += vec3(2.85, 2.75, 2.58) * ch05_lightCard(rd, vec3(0.55, 0.85, 0.45), vec2(0.75, 0.22), blur);
    sky += vec3(0.65, 1.55, 2.45) * ch05_lightCard(rd, vec3(-0.80, 0.48, -0.35), vec2(0.85, 0.26), blur);
    sky += vec3(1.85, 0.82, 0.30) * ch05_lightCard(rd, vec3(0.32, 0.32, -0.90), vec2(0.65, 0.11), blur) * 0.55;
    return sky;
}

vec3 ch05_shadeSurface(vec3 p, vec3 n, vec3 rd, float matId) {
    vec3 keyDir  = normalize(vec3(0.55, 0.86, 0.48));
    vec3 fillDir = normalize(vec3(-0.74, 0.44, -0.36));

    vec3 albedo = vec3(0.86, 0.90, 0.95);
    float rough = 0.24;
    float metal = 0.04;
    float clearcoat = 0.0;
    vec3 emissive = vec3(0.0);

    if (matId == ch05_MAT_FLOOR) {
        // Theatrical midnight-cobalt resonator stage deck with warm spotlight pool
        float spot = exp(-0.085 * dot(p.xz, p.xz));
        albedo = mix(vec3(0.022, 0.046, 0.105), vec3(0.048, 0.092, 0.185), spot);
        // Recessed architectural bay tiles + bright ice-white outer stage perimeter ring
        vec2 g = abs(fract(p.xz * 0.75 + 0.5) - 0.5);
        float tile = (1.0 - smoothstep(0.004, 0.016, min(g.x, g.y)));
        albedo = mix(albedo, vec3(0.09, 0.16, 0.30), tile * 0.55 * spot);
        // Lesson-specific etched floor ticks & live indicators
        vec3 fp = ch05_floorPattern(p.xz);
        albedo = mix(albedo, vec3(0.72, 0.82, 0.95), clamp(fp.x, 0.0, 1.0) * 0.65);
        albedo = mix(albedo, vec3(0.06, 0.72, 1.00), clamp(fp.y, 0.0, 1.0) * 0.85);
        emissive += vec3(0.08, 0.88, 1.55) * fp.y * 0.45 + vec3(1.85, 0.56, 0.08) * fp.z * 1.15;
        rough = 0.28;
        clearcoat = 0.35;
    } else if (matId == ch05_MAT_WHITE_ARCH) {
        // Sunny ice-white architectural curbing & framing
        albedo = vec3(0.86, 0.91, 0.96);
        rough = 0.20;
        clearcoat = 0.45;
    } else if (matId == ch05_MAT_COBALT) {
        // Saturated Rocket League cobalt enamel
        albedo = vec3(0.020, 0.13, 0.58);
        rough = 0.18;
        clearcoat = 0.80;
    } else if (matId == ch05_MAT_TANGERINE) {
        // Vivid Rocket League tangerine-orange enamel
        albedo = vec3(0.98, 0.21, 0.014);
        rough = 0.16;
        clearcoat = 0.90;
    } else if (matId == ch05_MAT_CYAN) {
        // Electric cyan enamel
        albedo = vec3(0.012, 0.56, 0.92);
        rough = 0.18;
        clearcoat = 0.85;
    } else if (matId == ch05_MAT_STEEL) {
        // Gleaming brushed chrome coils & rails
        albedo = vec3(0.78, 0.84, 0.90);
        rough = 0.13;
        metal = 0.94;
    } else if (matId == ch05_MAT_DARK_NAVY) {
        // Deep anodized navy-slate mechanical housing
        albedo = vec3(0.032, 0.056, 0.105);
        rough = 0.30;
        metal = 0.22;
    } else if (matId == ch05_MAT_BACKPANEL) {
        // Matte midnight-navy acoustic telemetry panel (maximizes luminous curve contrast)
        albedo = vec3(0.014, 0.028, 0.068);
        rough = 0.48;
        metal = 0.08;
    } else if (matId == ch05_MAT_GLOW_CYAN) {
        albedo = vec3(0.06, 0.65, 0.95);
        emissive = vec3(0.12, 1.15, 2.05);
        rough = 0.12;
    } else if (matId == ch05_MAT_GLOW_ORG) {
        albedo = vec3(0.98, 0.32, 0.04);
        emissive = vec3(2.15, 0.64, 0.10);
        rough = 0.12;
    }

    float sh = ch05_softShadow(p + n * 0.008, keyDir, 0.03, 5.5, 11.0);
    float ao = ch05_calcAO(p, n);

    float ndlKey  = max(dot(n, keyDir), 0.0);
    float ndlFill = max(dot(n, fillDir), 0.0);
    float ndv = max(dot(n, -rd), 0.0);

    // High-contrast theatrical lighting with rich midnight-navy shadows
    vec3 shadowTint = vec3(0.04, 0.08, 0.18);
    vec3 directKey = vec3(1.55, 1.50, 1.44) * ndlKey * mix(shadowTint, vec3(1.0), sh);
    vec3 fillLight = vec3(0.14, 0.26, 0.48) * (0.25 + 0.75 * ndlFill) * ao;
    vec3 upBounce  = vec3(0.08, 0.13, 0.24) * (0.5 + 0.5 * n.y) * ao;

    vec3 diff = albedo * (1.0 - metal) * (directKey + fillLight + upBounce);

    // Metallic + Fresnel specular reflection from high-contrast dome
    vec3 reflDir = reflect(rd, n);
    vec3 envRefl = ch05_stadiumEnv(reflDir, rough);
    float fres = pow(1.0 - clamp(ndv, 0.0, 1.0), 5.0);
    vec3 f0 = mix(vec3(0.04), albedo, metal);
    vec3 spec = envRefl * mix(f0, vec3(1.0), fres) * (0.40 + 0.60 * ao);

    // Crisp clearcoat specular highlight
    if (clearcoat > 0.01) {
        vec3 halfV = normalize(keyDir - rd);
        float specDot = pow(max(dot(n, halfV), 0.0), 112.0);
        vec3 coatEnv = ch05_stadiumEnv(reflDir, 0.05);
        spec += clearcoat * (coatEnv * (0.04 + 0.42 * fres) + vec3(1.85) * specDot * sh);
    }

    return diff + spec + emissive;
}

vec3 ch05_acesToneMap(vec3 x) {
    x = max(x, vec3(0.0));
    return clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), 0.0, 1.0);
}

vec3 study(vec2 fragCoord) {
    vec2 uv = (2.0 * fragCoord - uResolution) / max(min(uResolution.x, uResolution.y), 1.0);

    vec3 ro, ta;
    ch05_camera(ro, ta);

    vec3 fwd = normalize(ta - ro);
    vec3 right = normalize(cross(fwd, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(right, fwd);
    vec3 rd = normalize(fwd * 2.05 + right * uv.x + up * uv.y);

    // Analytic ground plane y = 0
    float tFloor = (rd.y < -1e-4) ? (-ro.y / rd.y) : 1e5;
    float tMax = min(tFloor, 26.0);

    // Bounded raymarch inside hero apparatus AABB
    vec2 boxT = ch05_intersectAABB(ro, rd, ch05_boundsMin(), ch05_boundsMax());
    float tHit = -1.0;
    float matId = ch05_MAT_FLOOR;

    if (boxT.y > max(boxT.x, 0.0) && boxT.x < tMax) {
        float t = max(boxT.x, 0.0);
        float tStop = min(boxT.y, tMax);
        for (int i = 0; i < 84; i++) {
            vec2 h = ch05_map(ro + rd * t);
            if (h.x < 0.0012) {
                tHit = t;
                matId = h.y;
                break;
            }
            t += max(h.x * 0.88, 0.002);
            if (t > tStop) break;
        }
    }

    vec3 col;
    float sceneT = 26.0;

    if (tHit > 0.0) {
        sceneT = tHit;
        vec3 p = ro + rd * tHit;
        vec3 n = ch05_calcNormal(p);
        col = ch05_shadeSurface(p, n, rd, matId);
    } else if (tFloor > 0.0 && tFloor < 26.0) {
        sceneT = tFloor;
        vec3 p = ro + rd * tFloor;
        col = ch05_shadeSurface(p, vec3(0.0, 1.0, 0.0), rd, ch05_MAT_FLOOR);
        // Smooth blend into deep midnight-cobalt horizon (no white fog)
        float horizonBlend = 1.0 - exp(-0.008 * tFloor * tFloor);
        col = mix(col, ch05_stadiumEnv(rd, 0.35), clamp(horizonBlend, 0.0, 1.0));
    } else {
        col = ch05_stadiumEnv(rd, 0.25);
    }

    // Additive luminous 3D scientific trace overlay (depth-occluded by sceneT)
    vec4 vfx = ch05_vfxOverlay(ro, rd, sceneT);
    col += vfx.rgb;

    // Subtle theatrical vignette + ACES + sRGB gamma + PCG dither
    float vig = 1.0 - 0.16 * dot(uv * 0.55, uv * 0.55);
    col *= 1.05 * vig;
    col = ch05_acesToneMap(col);
    col = pow(col, vec3(1.0 / 2.2));
    col += (ch05_hash12(fragCoord) - 0.5) / 255.0;

    return clamp(col, 0.0, 1.0);
}

void main() {
    // Keep the full apparatus in frame in a narrow viewport.
    vec2 center = 0.5 * uResolution;
    float fit = max(1.0, 1.60 * uResolution.y / uResolution.x);
    outColor = vec4(study((gl_FragCoord.xy - center) * fit + center), 1.0);
}
