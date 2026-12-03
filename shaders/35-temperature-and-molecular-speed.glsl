#version 300 es
// Kinetic Atlas | 35 | Temperature and molecular speed
// Quadrupling absolute temperature doubles the root-mean-square speed of molecules inside the chamber.
// v_rms = √(3 k_B T / m),   P ∝ T
// uParam: Gas Temperature (K), default 300, range 100 to 900.
// uResolution: framebuffer size in pixels. uTime: elapsed seconds. uYaw: camera offset in radians.
// Sources and notices: https://github.com/gokayfem/kinetic-atlas/tree/main/licenses

precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime, uParam, uYaw;
out vec4 outColor;

const float ch07_PI  = 3.14159265359;
const float ch07_TAU = 6.28318530718;

// -----------------------------------------------------------------------------
// Pure integer PCG hashes (no sine hashes)
// -----------------------------------------------------------------------------
uint ch07_pcg(uint v) {
    uint state = v * 747796405u + 2891336453u;
    uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
    return (word >> 22u) ^ word;
}

float ch07_hash11(uint n) {
    return float(ch07_pcg(n)) * (1.0 / 4294967296.0);
}

vec3 ch07_hash31(uint n) {
    uint a = ch07_pcg(n * 3u + 11u);
    uint b = ch07_pcg(n * 3u + 23u);
    uint c = ch07_pcg(n * 3u + 37u);
    return vec3(a, b, c) * (1.0 / 4294967296.0);
}

float ch07_hash12(uvec2 p) {
    return float(ch07_pcg(p.x + ch07_pcg(p.y))) * (1.0 / 4294967296.0);
}

// -----------------------------------------------------------------------------
// Math, Camera & Analytic Intersections
// -----------------------------------------------------------------------------
mat2 ch07_rot2(float a) {
    float c = cos(a);
    float s = sin(a);
    return mat2(c, -s, s, c);
}

vec3 ch07_camRay(vec2 uv, vec3 ro, vec3 ta, float fl) {
    vec3 cw = normalize(ta - ro);
    vec3 cu = normalize(cross(cw, vec3(0.0, 1.0, 0.0)));
    vec3 cv = cross(cu, cw);
    return normalize(uv.x * cu + uv.y * cv + fl * cw);
}

vec2 ch07_iBox(vec3 ro, vec3 rd, vec3 bmin, vec3 bmax) {
    vec3 invR = 1.0 / (rd + vec3(lessThan(abs(rd), vec3(1e-6))) * 1e-6);
    vec3 t0 = (bmin - ro) * invR;
    vec3 t1 = (bmax - ro) * invR;
    vec3 tmin = min(t0, t1);
    vec3 tmax = max(t0, t1);
    float tn = max(max(tmin.x, tmin.y), tmin.z);
    float tf = min(min(tmax.x, tmax.y), tmax.z);
    if (tn > tf || tf < 0.0) return vec2(-1.0);
    return vec2(max(tn, 0.0), tf);
}

vec2 ch07_iSphere(vec3 ro, vec3 rd, vec3 ce, float ra) {
    vec3 oc = ro - ce;
    float b = dot(oc, rd);
    float c = dot(oc, oc) - ra * ra;
    float h = b * b - c;
    if (h < 0.0) return vec2(-1.0);
    h = sqrt(h);
    return vec2(-b - h, -b + h);
}

vec2 ch07_iCylY(vec3 ro, vec3 rd, vec2 cxz, float r, float y0, float y1) {
    vec2 o = ro.xz - cxz;
    vec2 d = rd.xz;
    float a = dot(d, d);
    if (a < 1e-7) return vec2(-1.0);
    float b = dot(o, d);
    float c = dot(o, o) - r * r;
    float h = b * b - a * c;
    if (h < 0.0) return vec2(-1.0);
    h = sqrt(h);
    float t0 = (-b - h) / a;
    float t1 = (-b + h) / a;
    float yA = ro.y + rd.y * t0;
    float yB = ro.y + rd.y * t1;
    if (t0 < 0.0 || yA < y0 || yA > y1) t0 = -1.0;
    if (t1 < 0.0 || yB < y0 || yB > y1) t1 = -1.0;
    return vec2(t0, t1);
}

// -----------------------------------------------------------------------------
// Exact SDF Primitives
// -----------------------------------------------------------------------------
float ch07_sdBox(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}

float ch07_sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

float ch07_sdCylinderY(vec3 p, float h, float r) {
    vec2 d = abs(vec2(length(p.xz), p.y)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float ch07_sdCylinderX(vec3 p, float h, float r) {
    vec2 d = abs(vec2(length(p.yz), p.x)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float ch07_sdCapsule(vec3 p, vec3 a, vec3 b, float r) {
    vec3 pa = p - a;
    vec3 ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
    return length(pa - ba * h) - r;
}

float ch07_sdTorusY(vec3 p, vec2 t) {
    vec2 q = vec2(length(p.xz) - t.x, p.y);
    return length(q) - t.y;
}

float ch07_sdTorusX(vec3 p, vec2 t) {
    vec2 q = vec2(length(p.yz) - t.x, p.x);
    return length(q) - t.y;
}

float ch07_sdConeY(vec3 p, float r0, float r1, float h) {
    vec2 q = vec2(length(p.xz), p.y);
    vec2 k1 = vec2(r1, h);
    vec2 k2 = vec2(r1 - r0, 2.0 * h);
    vec2 ca = vec2(q.x - min(q.x, (q.y < 0.0) ? r0 : r1), abs(q.y) - h);
    vec2 cb = q - k1 + k2 * clamp(dot(k1 - q, k2) / max(dot(k2, k2), 1e-6), 0.0, 1.0);
    float s = (cb.x < 0.0 && ca.y < 0.0) ? -1.0 : 1.0;
    return s * sqrt(max(min(dot(ca, ca), dot(cb, cb)), 0.0));
}

vec2 ch07_opU(vec2 a, vec2 b) {
    return (a.x < b.x) ? a : b;
}

// -----------------------------------------------------------------------------
// High-Contrast Fluid Pressure-Lab Stadium Environment, PBR & Filmic Tonemap
// -----------------------------------------------------------------------------
vec3 ch07_sky(vec3 rd) {
    float y = clamp(rd.y, -0.2, 1.0);
    // Crisp stadium cyclorama: deep cobalt upper dome, luminous ice-white horizon ring
    vec3 horizon = vec3(0.46, 0.62, 0.84);
    vec3 midSky  = vec3(0.11, 0.24, 0.50);
    vec3 zenith  = vec3(0.04, 0.10, 0.25);
    vec3 col = mix(horizon, midSky, smoothstep(0.0, 0.32, y));
    col = mix(col, zenith, smoothstep(0.28, 0.85, y));

    // Architectural stadium ribs & sunny ice-white overhead skylight strips
    float az = atan(rd.z, rd.x);
    float rib = smoothstep(0.90, 0.99, abs(sin(az * 6.0)));
    float band = smoothstep(0.06, 0.22, y) * (1.0 - smoothstep(0.55, 0.88, y));
    col = mix(col, vec3(0.86, 0.93, 1.0), rib * band * 0.42);

    // Key stadium sun light panel & cool cyan rim panel (creates sharp glass reflections)
    vec3 sunDir = normalize(vec3(0.55, 0.82, 0.45));
    float sun = pow(max(dot(rd, sunDir), 0.0), 40.0);
    col += vec3(2.8, 2.65, 2.35) * sun;

    float rimPanel = pow(max(dot(rd, normalize(vec3(-0.68, 0.42, -0.58))), 0.0), 18.0);
    col += vec3(0.25, 0.78, 1.45) * rimPanel * 0.65;

    float accentPanel = pow(max(dot(rd, normalize(vec3(0.75, 0.28, -0.60))), 0.0), 22.0);
    col += vec3(1.35, 0.42, 0.08) * accentPanel * 0.35;
    return col;
}

vec3 ch07_shadePBR(vec3 n, vec3 v, vec3 albedo, float rough, float metal,
                   float clearcoat, float shadow, float ao, vec3 emissive) {
    vec3 keyDir = normalize(vec3(0.55, 0.82, 0.45));
    vec3 rimDir = normalize(vec3(-0.68, 0.42, -0.58));
    vec3 keyCol = vec3(2.85, 2.75, 2.55);
    vec3 rimCol = vec3(0.35, 0.78, 1.35);

    float NoV = max(dot(n, v), 0.001);
    float NoL = max(dot(n, keyDir), 0.0);

    // GGX specular
    vec3 h = normalize(keyDir + v);
    float NoH = max(dot(n, h), 0.0);
    float VoH = max(dot(v, h), 0.0);
    float a = max(rough * rough, 0.008);
    float a2 = a * a;
    float denom = NoH * NoH * (a2 - 1.0) + 1.0;
    float D = a2 / max(ch07_PI * denom * denom, 1e-5);
    vec3 f0 = mix(vec3(0.04), albedo, metal);
    vec3 F = f0 + (1.0 - f0) * pow(clamp(1.0 - VoH, 0.0, 1.0), 5.0);
    float k = (rough + 1.0) * (rough + 1.0) * 0.125;
    float G = (NoL / (NoL * (1.0 - k) + k)) * (NoV / (NoV * (1.0 - k) + k));
    vec3 spec = (D * F * G) / max(4.0 * NoL * NoV, 0.001);

    // Clearcoat glossy specular lobe
    float ccSpec = 0.0;
    if (clearcoat > 0.01) {
        float ca = 0.032;
        float ca2 = ca * ca;
        float cd = NoH * NoH * (ca2 - 1.0) + 1.0;
        float cD = ca2 / max(ch07_PI * cd * cd, 1e-5);
        float cF = 0.04 + 0.96 * pow(clamp(1.0 - VoH, 0.0, 1.0), 5.0);
        ccSpec = clearcoat * cD * cF * 0.32;
    }

    vec3 diff = albedo * (1.0 - metal) * (1.0 / ch07_PI);
    // Deep crisp midnight-navy contact shadow tint (no milky washout!)
    vec3 shadowTint = mix(vec3(0.03, 0.07, 0.18), vec3(1.0), shadow);
    vec3 direct = (diff + spec + vec3(ccSpec)) * keyCol * NoL * shadowTint;

    // Controlled deep navy-to-sky hemisphere fill so darks stay rich
    vec3 skyFill = mix(vec3(0.03, 0.06, 0.13), vec3(0.18, 0.30, 0.50), 0.5 + 0.5 * n.y);
    vec3 amb = albedo * (1.0 - metal) * skyFill * mix(0.14, 1.0, ao);

    // Grazing reflection & crisp rim
    vec3 refl = reflect(-v, n);
    vec3 env = ch07_sky(refl);
    vec3 fres = f0 + (max(vec3(1.0 - rough), f0) - f0) * pow(clamp(1.0 - NoV, 0.0, 1.0), 5.0);
    vec3 envSpec = env * (fres * (0.28 + 0.65 * metal) + vec3(clearcoat * 0.24 * pow(clamp(1.0 - NoV, 0.0, 1.0), 4.0))) * (0.35 + 0.65 * ao);

    float rim = pow(clamp(1.0 - NoV, 0.0, 1.0), 3.0) * max(dot(n, rimDir) * 0.5 + 0.5, 0.0);
    vec3 rimTerm = rimCol * rim * (0.35 + 0.45 * metal) * ao;

    return direct + amb + envSpec + rimTerm + emissive;
}

// Inset Midnight-Cobalt Fluid Pressure-Lab Arena Floor + Ice-White Stadium Perimeter
vec3 ch07_floorColor(vec3 p, vec3 rd, float shadow, float ao, vec3 localGlow, vec2 bayHalf) {
    vec2 qBay = abs(p.xz) - bayHalf;
    float dBay = length(max(qBay, 0.0)) + min(max(qBay.x, qBay.y), 0.0);

    float insideBay = 1.0 - smoothstep(-0.04, 0.04, dBay);
    float steelCurb = 1.0 - smoothstep(0.04, 0.16, abs(dBay));
    float orangeStripe = 1.0 - smoothstep(0.015, 0.065, abs(dBay - 0.24));
    float cyanInner = 1.0 - smoothstep(0.015, 0.055, abs(dBay + 0.18));

    // Etched metric grid lines inside dark cobalt bay and outer ice-white deck
    vec2 g1 = abs(fract(p.xz - 0.5) - 0.5);
    vec2 g2 = abs(fract(p.xz * 4.0 - 0.5) - 0.5);
    float distFade = exp(-dot(p.xz, p.xz) * 0.015);
    float majLine = (1.0 - smoothstep(0.010, 0.025, min(g1.x, g1.y))) * distFade;
    float minLine = (1.0 - smoothstep(0.022, 0.055, min(g2.x, g2.y))) * distFade * 0.35;

    // Deep midnight-cobalt inset bay vs sunny ice-white architectural stadium perimeter
    vec3 bayAlbedo   = mix(vec3(0.018, 0.048, 0.125), vec3(0.05, 0.26, 0.58), clamp(majLine * 0.65 + minLine * 0.30, 0.0, 0.85));
    vec3 deckAlbedo  = mix(vec3(0.68, 0.77, 0.88), vec3(0.14, 0.30, 0.55), clamp(majLine * 0.45 + minLine * 0.18, 0.0, 0.70));
    vec3 albedo = mix(deckAlbedo, bayAlbedo, insideBay);

    // Brushed steel curb lip + saturated tangerine & cyan team livery stripes
    albedo = mix(albedo, vec3(0.55, 0.64, 0.76), steelCurb * 0.85);
    albedo = mix(albedo, vec3(0.96, 0.26, 0.02), orangeStripe * 0.92);
    albedo = mix(albedo, vec3(0.02, 0.76, 0.98), cyanInner * 0.85);

    float rough = mix(0.26, 0.18, insideBay);
    float metal = mix(0.06, 0.24, insideBay) + steelCurb * 0.65;
    vec3 emis = localGlow + vec3(0.02, 0.38, 0.68) * cyanInner * 0.35 + vec3(0.75, 0.18, 0.01) * orangeStripe * 0.18;

    vec3 col = ch07_shadePBR(vec3(0.0, 1.0, 0.0), -rd, albedo, rough, metal, 0.55, shadow, ao, emis);

    // Gentle distant horizon blend only far away (NO foreground/midground white fog!)
    float fog = smoothstep(10.0, 32.0, length(p.xz));
    return mix(col, ch07_sky(vec3(rd.x, max(rd.y, 0.03), rd.z)), fog * 0.85);
}

// Shared Dark Midnight-Navy Inspection Window Backdrop Shading
vec3 ch07_inspectionPanelColor(vec3 p, float yMin, float yMax, float xHalf, out float rough, out float metal, out vec3 emis) {
    // Deep matte-satin navy inspection glass/slate with subtle calibrated reticle grid
    vec3 base = vec3(0.014, 0.034, 0.088);
    float hLine = 1.0 - smoothstep(0.008, 0.022, abs(fract(p.y * 2.0) - 0.5));
    float vLine = 1.0 - smoothstep(0.008, 0.022, abs(fract(p.x * 2.0) - 0.5));
    float grid = max(hLine * 0.55, vLine * 0.35);

    // Border livery accent strips near top/bottom of inspection window
    float topStrip = 1.0 - smoothstep(0.02, 0.07, abs(p.y - (yMax - 0.10)));
    float sideEdge = smoothstep(xHalf - 0.14, xHalf - 0.04, abs(p.x));

    vec3 col = mix(base, vec3(0.05, 0.22, 0.48), grid * 0.65);
    col = mix(col, vec3(0.95, 0.26, 0.02), topStrip * 0.85);
    col = mix(col, vec3(0.72, 0.82, 0.92), sideEdge * 0.75);

    rough = mix(0.22, 0.14, sideEdge);
    metal = mix(0.28, 0.78, sideEdge);
    emis  = vec3(0.01, 0.16, 0.36) * grid * 0.35 + vec3(0.75, 0.20, 0.02) * topStrip * 0.28;
    return col;
}

// High-contrast saturation-preserving ACES-style filmic tonemapper
vec3 ch07_tonemap(vec3 x) {
    x = max(x, 0.0);
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

vec3 ch07_linearToSrgb(vec3 c) {
    c = clamp(c, 0.0, 1.0);
    vec3 lo = c * 12.92;
    vec3 hi = 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055;
    return mix(lo, hi, step(vec3(0.0031308), c));
}

float ch07_dither(vec2 fc) {
    uvec2 p = uvec2(fc);
    float r1 = ch07_hash12(p);
    float r2 = ch07_hash12(p + uvec2(17u, 59u));
    return (r1 + r2 - 1.0) * (0.75 / 255.0);
}


vec3 ch07_l4_bounce(vec3 x, vec3 b) {
    vec3 p = mod(x + b, 4.0 * b);
    return b - abs(p - 2.0 * b);
}

vec3 ch07_l4_bounceVel(vec3 x, vec3 v, vec3 b) {
    vec3 p = mod(x + b, 4.0 * b);
    vec3 s = mix(vec3(1.0), vec3(-1.0), step(2.0 * b, p));
    return v * s;
}

void ch07_l4_particle(int i, float vScale, out vec3 pos, out vec3 vel, out float spd) {
    uint id = uint(i) + 101u;
    vec3 p0 = (ch07_hash31(id) * 2.0 - 1.0) * vec3(0.70, 0.74, 0.70);
    vec3 dir = normalize(ch07_hash31(id + 73u) * 2.0 - 1.0 + vec3(0.01));
    float sRel = 0.55 + 1.15 * ch07_hash11(id + 149u);
    spd = sRel * vScale;
    vec3 b = vec3(0.72, 0.78, 0.72);
    vec3 raw = p0 + dir * (spd * 1.18 * uTime);
    pos = ch07_l4_bounce(raw, b) + vec3(0.0, 1.44, 0.0);
    vel = ch07_l4_bounceVel(raw, dir, b);
}

vec2 ch07_l4_mapFrame(vec3 p) {
    float T = clamp(uParam, 100.0, 900.0);
    float tNorm = (T - 100.0) / 800.0;
    vec2 res = vec2(1e5, 0.0);

    // Dark Midnight-Navy Inspection Window Backdrop behind gas chamber
    float backWall = ch07_sdRoundBox(p - vec3(0.0, 1.65, -1.62), vec3(2.15, 1.65, 0.09), 0.03);
    float backCap  = ch07_sdRoundBox(p - vec3(0.0, 3.32, -1.58), vec3(2.20, 0.07, 0.14), 0.02);
    res = ch07_opU(res, vec2(backWall, 5.0));
    res = ch07_opU(res, vec2(backCap, 2.0));

    // Base pedestal & thermal ring
    float base = ch07_sdCylinderY(p - vec3(0.0, 0.16, 0.0), 0.16, 1.38);
    float baseLip = ch07_sdTorusY(p - vec3(0.0, 0.34, 0.0), vec2(1.24, 0.068));
    res = ch07_opU(res, vec2(min(base, baseLip), 1.0));

    // Glowing thermal base plate inside chamber
    float plate = ch07_sdCylinderY(p - vec3(0.0, 0.35, 0.0), 0.04, 1.10);
    res = ch07_opU(res, vec2(plate, 3.0));

    // Top crown cap & rim
    float crown = ch07_sdCylinderY(p - vec3(0.0, 2.58, 0.0), 0.09, 1.30);
    float crownRing = ch07_sdTorusY(p - vec3(0.0, 2.50, 0.0), vec2(1.24, 0.058));
    res = ch07_opU(res, vec2(min(crown, crownRing), 1.0));

    // 4 sleek vertical brushed-aluminum tie rods
    vec2 rXZ = abs(p.xz) - vec2(0.92);
    float tieRod = ch07_sdCylinderY(vec3(rXZ.x, p.y - 1.44, rXZ.y), 1.14, 0.040);
    res = ch07_opU(res, vec2(tieRod, 2.0));

    // Top-mounted linear pressure bar gauge (P proportional to T)
    float gCase = ch07_sdRoundBox(p - vec3(0.0, 2.86, 0.0), vec3(0.88, 0.15, 0.17), 0.035);
    res = ch07_opU(res, vec2(gCase, 1.0));
    float barLen = 0.12 + 0.64 * tNorm;
    float gBar = ch07_sdRoundBox(p - vec3(-0.76 + barLen, 2.86, 0.15), vec3(barLen, 0.072, 0.042), 0.015);
    res = ch07_opU(res, vec2(gBar, 4.0));

    return res;
}

vec3 ch07_l4_normal(vec3 p, float t) {
    float e = max(0.0012, 0.0006 * t);
    vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * ch07_l4_mapFrame(p + k.xyy * e).x +
        k.yyx * ch07_l4_mapFrame(p + k.yyx * e).x +
        k.yxy * ch07_l4_mapFrame(p + k.yxy * e).x +
        k.xxx * ch07_l4_mapFrame(p + k.xxx * e).x
    );
}

float ch07_l4_shadow(vec3 ro, vec3 rd) {
    float res = 1.0;
    float t = 0.04;
    for (int i = 0; i < 20; i++) {
        float h = ch07_l4_mapFrame(ro + rd * t).x;
        res = min(res, 12.0 * h / t);
        t += clamp(h, 0.04, 0.35);
        if (res < 0.02 || t > 6.0) break;
    }
    return clamp(res, 0.0, 1.0);
}

float ch07_l4_ao(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 4; i++) {
        float hr = 0.04 + 0.11 * float(i);
        float d = ch07_l4_mapFrame(p + n * hr).x;
        occ += (hr - d) * sca;
        sca *= 0.65;
    }
    return clamp(1.0 - 2.4 * occ, 0.10, 1.0);
}

vec3 ch07_l4_speedColor(float spd) {
    float s = clamp((spd - 0.45) / 1.85, 0.0, 1.0);
    vec3 cCold = vec3(0.02, 0.46, 1.00);
    vec3 cMid  = vec3(0.08, 0.92, 1.00);
    vec3 cHot  = vec3(1.00, 0.32, 0.02);
    return (s < 0.5) ? mix(cCold, cMid, s * 2.0) : mix(cMid, cHot, (s - 0.5) * 2.0);
}

vec3 ch07_render(vec2 uv, vec2 fragCoord) {
    float T = clamp(uParam, 100.0, 900.0);
    float tNorm = (T - 100.0) / 800.0;
    float vScale = sqrt(T / 300.0);
    vec3 thermalCol = mix(vec3(0.02, 0.66, 1.0), vec3(1.0, 0.28, 0.02), tNorm);

    // Closer elevated 3/4 hero camera
    float yaw = uYaw + 0.34;
    vec3 ta = vec3(0.0, 1.52, -0.10);
    vec3 ro = ta + vec3(sin(yaw) * 4.30, 1.78, cos(yaw) * 4.30);
    vec3 rd = ch07_camRay(uv, ro, ta, 1.60);

    vec3 col = ch07_sky(rd);
    float tBest = 1e5;

    // Analytic inset pressure-lab floor
    if (rd.y < -1e-4) {
        float tf = -ro.y / rd.y;
        if (tf > 0.0 && tf < 40.0) {
            tBest = tf;
            vec3 fp = ro + rd * tf;
            float sh = ch07_l4_shadow(fp + vec3(0.0, 0.01, 0.0), normalize(vec3(0.55, 0.82, 0.45)));
            float ao = ch07_l4_ao(fp, vec3(0.0, 1.0, 0.0));
            float baseGlow = exp(-max(length(fp.xz) - 1.35, 0.0) * 1.4) * 0.28;
            col = ch07_floorColor(fp, rd, sh, ao, thermalCol * baseGlow, vec2(2.6, 2.3));
        }
    }

    // Bounded raymarch for chamber frame, base plate, pressure bar & inspection wall
    vec2 bb = ch07_iBox(ro, rd, vec3(-2.30, 0.0, -1.80), vec3(2.30, 3.45, 1.48));
    if (bb.x >= 0.0 && bb.x < tBest) {
        float t = bb.x;
        float tMax = min(bb.y, tBest);
        float mat = -1.0;
        for (int i = 0; i < 60; i++) {
            vec2 d = ch07_l4_mapFrame(ro + rd * t);
            if (d.x < 0.0009 * t) {
                mat = d.y;
                break;
            }
            t += d.x * 0.94;
            if (t > tMax) break;
        }
        if (mat > 0.0) {
            tBest = t;
            vec3 p = ro + rd * t;
            vec3 n = ch07_l4_normal(p, t);
            vec3 keyDir = normalize(vec3(0.55, 0.82, 0.45));
            float sh = ch07_l4_shadow(p + n * 0.015, keyDir);
            float ao = ch07_l4_ao(p, n);

            vec3 albedo = vec3(0.5);
            float rough = 0.24; float metal = 0.0; float cc = 0.4;
            vec3 emis = vec3(0.0);

            if (mat < 1.5) {
                albedo = vec3(0.025, 0.055, 0.14);
                rough = 0.22; metal = 0.62; cc = 0.45;
            } else if (mat < 2.5) {
                albedo = vec3(0.76, 0.84, 0.92);
                rough = 0.16; metal = 0.90; cc = 0.25;
            } else if (mat < 3.5) {
                float ring = 0.5 + 0.5 * sin(length(p.xz) * 18.0 - uTime * (1.8 + 3.4 * tNorm));
                albedo = mix(vec3(0.02, 0.06, 0.14), thermalCol, 0.45 + 0.45 * ring);
                rough = 0.16; metal = 0.30; cc = 0.9;
                emis = thermalCol * (0.45 + 0.95 * ring);
            } else if (mat < 4.5) {
                albedo = thermalCol;
                rough = 0.12; metal = 0.0; cc = 0.95;
                emis = thermalCol * 2.25;
            } else {
                albedo = ch07_inspectionPanelColor(p, 0.0, 3.30, 2.15, rough, metal, emis);
            }
            col = ch07_shadePBR(n, -rd, albedo, rough, metal, cc, sh, ao, emis);
        }
    }

    // Analytic intersection of 24 vivid gas molecules + luminous velocity trails
    vec2 chBox = ch07_iBox(ro, rd, vec3(-1.18, 0.40, -1.18), vec3(1.18, 2.48, 1.18));
    vec3 trailGlow = vec3(0.0);
    if (chBox.x >= 0.0 && chBox.x < tBest) {
        int hitIdx = -1;
        vec3 hitCenter = vec3(0.0);
        float hitSpd = 0.0;

        for (int i = 0; i < 24; i++) {
            vec3 pPos, pVel;
            float pSpd;
            ch07_l4_particle(i, vScale, pPos, pVel, pSpd);

            vec2 sh = ch07_iSphere(ro, rd, pPos, 0.112);
            if (sh.x > 0.0 && sh.x < tBest) {
                tBest = sh.x;
                hitIdx = i;
                hitCenter = pPos;
                hitSpd = pSpd;
            }

            vec3 tailEnd = pPos - pVel * (0.18 + 0.24 * pSpd);
            vec3 ab = tailEnd - pPos;
            float ab2 = max(dot(ab, ab), 1e-5);
            vec3 aoVec = pPos - ro;
            float dRay = dot(rd, ab);
            float denom = max(ab2 - dRay * dRay, 1e-4);
            float uSeg = clamp((dot(rd, aoVec) * dRay - dot(ab, aoVec)) / denom, 0.0, 1.0);
            vec3 closestSeg = pPos + ab * uSeg;
            float tRay = dot(closestSeg - ro, rd);
            if (tRay > 0.0 && tRay < tBest) {
                float dist2 = dot(ro + rd * tRay - closestSeg, ro + rd * tRay - closestSeg);
                float g = exp(-dist2 * 320.0) * (1.0 - uSeg);
                trailGlow += ch07_l4_speedColor(pSpd) * g * (0.75 + 0.85 * pSpd);
            }
        }

        if (hitIdx >= 0) {
            vec3 hp = ro + rd * tBest;
            vec3 hn = normalize(hp - hitCenter);
            vec3 sc = ch07_l4_speedColor(hitSpd);
            col = ch07_shadePBR(hn, -rd, sc, 0.08, 0.18, 1.0, 1.0, 0.92, sc * (0.85 + 0.85 * hitSpd));
        }
        col += trailGlow;
    }

    // Crisp Fresnel glass pressure cylinder shell
    vec2 gHit = ch07_iCylY(ro, rd, vec2(0.0, 0.0), 1.18, 0.36, 2.50);
    if (gHit.x > 0.0 && gHit.x < tBest) {
        vec3 gp = ro + rd * gHit.x;
        vec3 gn = normalize(vec3(gp.x, 0.0, gp.z));
        float fres = pow(clamp(1.0 - abs(dot(gn, -rd)), 0.0, 1.0), 2.4);
        vec3 refl = ch07_sky(reflect(rd, gn));
        float pulse = 0.5 + 0.5 * sin(gp.y * 12.0 - uTime * (2.2 + 6.0 * tNorm));
        col = mix(col, refl * vec3(0.70, 0.92, 1.18), clamp(0.05 + 0.66 * fres, 0.0, 0.78));
        col += thermalCol * fres * (0.28 + 0.45 * pulse * tNorm);
    }

    return col;
}


// =============================================================================
// Public Host Entry Point
// =============================================================================
vec3 study(vec2 fragCoord) {
    float scale = max(min(uResolution.x, uResolution.y), 1.0);
    vec2 uv = (2.0 * fragCoord - uResolution.xy) / scale;

    vec3 hdr = ch07_render(uv, fragCoord);
    float vig = 1.0 - 0.08 * dot(uv, uv) * 0.25;
    vec3 mapped = ch07_tonemap(hdr * 0.95 * vig);
    vec3 srgb = ch07_linearToSrgb(mapped) + ch07_dither(fragCoord);
    return clamp(srgb, 0.0, 1.0);
}

void main() {
    // Keep the full apparatus in frame in a narrow viewport.
    vec2 center = 0.5 * uResolution;
    float fit = max(1.0, 1.60 * uResolution.y / uResolution.x);
    outColor = vec4(study((gl_FragCoord.xy - center) * fit + center), 1.0);
}
