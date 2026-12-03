#version 300 es
// Kinetic Atlas | 22 | Mass–spring oscillator
// A spring four times stiffer makes the same mass oscillate twice as fast.
// ω = √(k / m),  x(t) = A cos(ωt)
// uParam: Spring Stiffness k (N/m), default 25.0, range 5.0 to 80.0.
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

// ==================== LESSON 1: MASS-SPRING OSCILLATOR (SHM) ===============
float ch05_shmK() { return clamp(uParam, 5.0, 80.0); }
float ch05_shmOmega(float k) { return sqrt(k); } // m = 1.0 kg
float ch05_shmPos(float t, float k) { return 0.68 * cos(ch05_shmOmega(k) * t); }

vec3 ch05_boundsMin() { return vec3(-2.15, -0.02, -0.85); }
vec3 ch05_boundsMax() { return vec3( 2.15,  1.65,  0.85); }

vec2 ch05_map(vec3 p) {
    float k = ch05_shmK();
    float x = ch05_shmPos(uTime, k);
    float wireR = mix(0.025, 0.048, (k - 5.0) / 75.0);

    vec2 res = vec2(1e4, ch05_MAT_WHITE_ARCH);

    // Raised resonator bench: dark-navy track deck framed by sunny ice-white curb
    float curb  = ch05_sdRoundBox(p - vec3(0.0, 0.08, 0.0), vec3(2.04, 0.08, 0.58), 0.025);
    float deck  = ch05_sdRoundBox(p - vec3(0.0, 0.14, 0.0), vec3(1.94, 0.06, 0.48), 0.02);
    res = ch05_opU(res, vec2(curb, ch05_MAT_WHITE_ARCH));
    res = ch05_opU(res, vec2(deck, ch05_MAT_DARK_NAVY));

    // Sleek dark-navy oscilloscope monolith behind the track with sunny ice-white trim
    float panel = ch05_sdRoundBox(p - vec3(0.0, 0.88, -0.58), vec3(1.88, 0.66, 0.04), 0.02);
    float trim  = ch05_sdRoundBox(p - vec3(0.0, 0.88, -0.60), vec3(1.93, 0.71, 0.03), 0.02);
    res = ch05_opU(res, vec2(trim, ch05_MAT_WHITE_ARCH));
    res = ch05_opU(res, vec2(panel, ch05_MAT_BACKPANEL));

    // Heavy cobalt anchor bulkhead on the left + end stop on right
    float wall = ch05_sdRoundBox(p - vec3(-1.78, 0.58, 0.0), vec3(0.16, 0.42, 0.44), 0.03);
    float brace = ch05_sdRoundBox(p - vec3(-1.94, 0.34, 0.0), vec3(0.14, 0.20, 0.34), 0.02);
    float endStop = ch05_sdRoundBox(p - vec3(1.84, 0.36, 0.0), vec3(0.09, 0.18, 0.42), 0.02);
    res = ch05_opU(res, vec2(min(min(wall, brace), endStop), ch05_MAT_COBALT));

    // Twin stainless guide rails
    vec3 qz = vec3(p.x, p.y, abs(p.z));
    float rail = ch05_sdCapsule(qz, vec3(-1.68, 0.30, 0.24), vec3(1.80, 0.30, 0.24), 0.030);
    res = ch05_opU(res, vec2(rail, ch05_MAT_STEEL));

    // Gleaming 3D helical spring connecting bulkhead (-1.62) to block left face (x - 0.28)
    float dSpring = ch05_sdHelixX(p, -1.62, x - 0.28, vec2(0.58, 0.0), 8.5, 0.17, wireR);
    res = ch05_opU(res, vec2(dSpring, ch05_MAT_STEEL));

    // Glossy tangerine mass carriage gliding on rails
    vec3 pb = p - vec3(x, 0.58, 0.0);
    float body = ch05_sdRoundBox(pb, vec3(0.28, 0.26, 0.29), 0.04);
    float sled = ch05_sdRoundBox(p - vec3(x, 0.31, 0.0), vec3(0.32, 0.068, 0.32), 0.02);
    float accent = ch05_sdRoundBox(pb - vec3(0.0, 0.12, 0.0), vec3(0.292, 0.028, 0.302), 0.01);
    res = ch05_opU(res, vec2(body, ch05_MAT_TANGERINE));
    res = ch05_opU(res, vec2(sled, ch05_MAT_DARK_NAVY));
    res = ch05_opU(res, vec2(accent, ch05_MAT_GLOW_CYAN));

    // Luminous restoring force arrow F = -k*x above the carriage
    float fNorm = clamp(-x * (0.48 + 0.52 * (k / 80.0)), -0.95, 0.95);
    if (abs(fNorm) > 0.05) {
        vec3 aStart = vec3(x, 1.02, 0.0);
        vec3 aEnd   = vec3(x + fNorm, 1.02, 0.0);
        float dArrow = ch05_sdArrow(p, aStart, aEnd, 0.025, 0.068);
        res = ch05_opU(res, vec2(dArrow, ch05_MAT_GLOW_CYAN));
    }

    return res;
}

vec3 ch05_floorPattern(vec2 xz) {
    float x = ch05_shmPos(uTime, ch05_shmK());
    float inStrip = (1.0 - smoothstep(1.15, 1.25, abs(xz.y))) * (1.0 - smoothstep(2.10, 2.25, abs(xz.x)));
    float tick = (1.0 - smoothstep(0.004, 0.014, abs(fract(xz.x * 4.0 + 0.5) - 0.5) / 4.0)) * (1.0 - smoothstep(0.72, 1.10, abs(xz.y))) * inStrip;
    float zeroLine = (1.0 - smoothstep(0.006, 0.022, abs(xz.x))) * (1.0 - smoothstep(1.15, 1.25, abs(xz.y)));
    float cursor = (1.0 - smoothstep(0.025, 0.08, length(xz - vec2(x, 0.76))));
    return vec3(tick * 0.65, zeroLine, cursor);
}

vec4 ch05_vfxOverlay(vec3 ro, vec3 rd, float tMax) {
    // High-contrast glowing x(t) sinusoidal trace right in front of the dark monolith (z = -0.52)
    float t = (-0.52 - ro.z) / (rd.z + 1e-7);
    if (t <= 0.0 || t >= tMax) return vec4(0.0);
    vec3 q = ro + rd * t;
    if (abs(q.x) > 1.82 || q.y < 0.28 || q.y > 1.50) return vec4(0.0);

    float k = ch05_shmK();
    float omega = ch05_shmOmega(k);
    float age = (1.62 - q.x) * 0.95;
    float yCurve = 0.88 + 0.44 * cos(omega * (uTime - max(age, 0.0)));
    float dCurve = abs(q.y - yCurve);
    float fade = (1.0 - smoothstep(1.52, 1.80, abs(q.x))) * step(q.x, 1.65);
    float core = (1.0 - smoothstep(0.006, 0.030, dCurve)) * fade;
    float halo = exp(-dCurve * 16.0) * 0.65 * fade;

    // Subtle oscilloscope grid & zero axis
    float axis = (1.0 - smoothstep(0.003, 0.012, abs(q.y - 0.88))) * 0.45 * fade;
    float vGrid = (1.0 - smoothstep(0.003, 0.010, abs(fract(q.x * 2.0 + 0.5) - 0.5) / 2.0)) * 0.18 * fade;
    float dotNow = (1.0 - smoothstep(0.022, 0.085, length(q.xy - vec2(1.62, 0.88 + 0.44 * cos(omega * uTime)))));

    vec3 c = vec3(0.08, 0.98, 1.95) * (core + halo + axis)
           + vec3(0.15, 0.35, 0.65) * vGrid
           + vec3(2.10, 0.62, 0.08) * dotNow;
    return vec4(c, clamp(core + halo * 0.7 + dotNow, 0.0, 1.0));
}

void ch05_camera(out vec3 ro, out vec3 ta) {
    float yaw = 0.38 + uYaw;
    float dist = 3.85;
    ta = vec3(-0.04, 0.64, -0.08);
    ro = ta + vec3(sin(yaw) * dist, 1.65, cos(yaw) * dist);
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
