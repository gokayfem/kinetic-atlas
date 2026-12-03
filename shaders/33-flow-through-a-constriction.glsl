#version 300 es
// Kinetic Atlas | 33 | Flow through a constriction
// Halving the throat diameter quadruples water speed, keeping the volume flow rate constant.
// A₁v₁ = A₂v₂,   v₂ / v₁ = (D₁ / D₂)²
// uParam: Throat Diameter (m), default 0.5, range 0.3 to 1.0.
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


float ch07_l2_erf(float x) {
    float s = sign(x);
    float a = abs(x);
    float t = 1.0 / (1.0 + 0.3275911 * a);
    float y = 1.0 - (((((1.061405429 * t - 1.453152027) * t) + 1.421413741) * t
              - 0.284496736) * t + 0.254829592) * t * exp(-a * a);
    return s * y;
}

float ch07_l2_pipeR(float x, float D2) {
    float R1 = 0.52;
    float R2 = 0.52 * D2;
    float u = x / 0.85;
    return R1 - (R1 - R2) * exp(-u * u);
}

float ch07_l2_tau(float x, float D2) {
    float d = 1.0 - D2;
    float w = 0.85;
    float sqPi = 1.77245385;
    float e1 = ch07_l2_erf(x / w);
    float e2 = ch07_l2_erf(x * 1.41421356 / w);
    return x - d * w * sqPi * e1 + 0.5 * d * d * w * (sqPi * 0.70710678) * e2;
}

float ch07_l2_pressureH(int idx, float D2) {
    if (idx == 1) {
        float drop = 0.96 * (1.0 - pow(D2, 2.5));
        return clamp(1.22 - drop, 0.14, 1.22);
    }
    return 1.22;
}

vec2 ch07_l2_mapSolid(vec3 p) {
    float D2 = clamp(uParam, 0.30, 1.00);
    float yC = 1.15;
    vec2 res = vec2(1e5, 0.0);

    // Dark Midnight-Navy Inspection Window Backdrop behind Venturi & manometers
    float backWall = ch07_sdRoundBox(p - vec3(0.0, 1.72, -1.15), vec3(2.65, 1.72, 0.09), 0.03);
    float backCap  = ch07_sdRoundBox(p - vec3(0.0, 3.46, -1.11), vec3(2.70, 0.07, 0.14), 0.02);
    res = ch07_opU(res, vec2(backWall, 7.0));
    res = ch07_opU(res, vec2(backCap, 2.0));

    // Twin architectural cradle supports at x = -1.65, +1.65
    vec3 pc = vec3(abs(p.x) - 1.65, p.y, p.z);
    float base = ch07_sdRoundBox(pc - vec3(0.0, 0.12, 0.0), vec3(0.26, 0.12, 0.66), 0.025);
    float stem = ch07_sdRoundBox(pc - vec3(0.0, 0.44, 0.0), vec3(0.15, 0.34, 0.40), 0.02);
    float collar = ch07_sdTorusX(pc - vec3(0.0, yC, 0.0), vec2(0.56, 0.058));
    res = ch07_opU(res, vec2(min(min(base, stem), collar), 1.0));

    // Inlet/outlet machined aluminum end-flanges at x = +-2.15
    vec3 pf = vec3(abs(p.x) - 2.15, p.y - yC, p.z);
    float flange = ch07_sdCylinderX(pf, 0.065, 0.66);
    float hole = ch07_sdCylinderX(pf, 0.12, 0.49);
    res = ch07_opU(res, vec2(max(flange, -hole), 2.0));

    // Throat measurement ring collar (vivid tangerine)
    float rThroat = ch07_l2_pipeR(0.0, D2);
    float tRing = ch07_sdTorusX(p - vec3(0.0, yC, 0.0), vec2(rThroat + 0.068, 0.034));
    res = ch07_opU(res, vec2(tRing, 3.0));

    // 3 Vertical piezometer manometer liquid columns & collars
    for (int i = 0; i < 3; i++) {
        float xm = (float(i) - 1.0) * 1.55;
        float rPipe = ch07_l2_pipeR(xm, D2);
        float yBase = yC + rPipe;
        float hCol = ch07_l2_pressureH(i, D2);
        float boss = ch07_sdCylinderY(p - vec3(xm, yBase + 0.04, 0.0), 0.055, 0.105);
        float cap  = ch07_sdTorusY(p - vec3(xm, yBase + 1.42, 0.0), vec2(0.082, 0.022));
        res = ch07_opU(res, vec2(min(boss, cap), 2.0));

        float liq = ch07_sdCylinderY(p - vec3(xm, yBase + 0.05 + 0.5 * hCol, 0.0), 0.5 * hCol, 0.062);
        res = ch07_opU(res, vec2(liq, (i == 1) ? 4.0 : 5.0));
    }

    // Internal glowing streamline tracer capsules advecting with EXACT continuity speed
    if (abs(p.x) < 2.15 && length(p.yz - vec2(yC, 0.0)) < 0.54) {
        float R = ch07_l2_pipeR(p.x, D2);
        float tau = ch07_l2_tau(p.x, D2);
        float spd = (0.52 / R) * (0.52 / R);
        for (int s = 0; s < 5; s++) {
            float radFrac = (s == 0) ? 0.0 : 0.56;
            float ang = float(s) * (ch07_TAU * 0.25) + 0.4;
            vec2 off = vec2(cos(ang), sin(ang)) * (radFrac * R);
            vec2 dp = p.yz - (vec2(yC, 0.0) + off);
            float phase = tau * 1.15 - uTime * 1.55 + float(s) * 0.37;
            float cell = (fract(phase) - 0.5) / (1.15 * max(spd * 0.35, 0.35));
            float dBead = length(vec3(cell * 0.30, dp)) - 0.058;
            res = ch07_opU(res, vec2(dBead, 6.0));
        }
    }

    return res;
}

vec3 ch07_l2_normal(vec3 p, float t) {
    float e = max(0.0012, 0.0006 * t);
    vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * ch07_l2_mapSolid(p + k.xyy * e).x +
        k.yyx * ch07_l2_mapSolid(p + k.yyx * e).x +
        k.yxy * ch07_l2_mapSolid(p + k.yxy * e).x +
        k.xxx * ch07_l2_mapSolid(p + k.xxx * e).x
    );
}

float ch07_l2_shadow(vec3 ro, vec3 rd) {
    float res = 1.0;
    float t = 0.04;
    for (int i = 0; i < 22; i++) {
        float h = ch07_l2_mapSolid(ro + rd * t).x;
        res = min(res, 12.0 * h / t);
        t += clamp(h, 0.03, 0.35);
        if (res < 0.02 || t > 6.0) break;
    }
    return clamp(res, 0.0, 1.0);
}

float ch07_l2_ao(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 4; i++) {
        float hr = 0.04 + 0.11 * float(i);
        float d = ch07_l2_mapSolid(p + n * hr).x;
        occ += (hr - d) * sca;
        sca *= 0.65;
    }
    return clamp(1.0 - 2.4 * occ, 0.10, 1.0);
}

float ch07_l2_sdGlassPipe(vec3 p, float D2) {
    float r = ch07_l2_pipeR(p.x, D2) + 0.036;
    vec2 d = vec2(length(p.yz - vec2(1.15, 0.0)) - r, abs(p.x) - 2.12);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

vec3 ch07_render(vec2 uv, vec2 fragCoord) {
    float D2 = clamp(uParam, 0.30, 1.00);

    // Closer elevated 3/4 hero camera
    float yaw = uYaw + 0.24;
    vec3 ta = vec3(0.0, 1.48, -0.15);
    vec3 ro = ta + vec3(sin(yaw) * 4.55, 1.65, cos(yaw) * 4.55);
    vec3 rd = ch07_camRay(uv, ro, ta, 1.56);

    vec3 col = ch07_sky(rd);
    float tBest = 1e5;

    // Analytic inset pressure-lab floor
    if (rd.y < -1e-4) {
        float tf = -ro.y / rd.y;
        if (tf > 0.0 && tf < 40.0) {
            tBest = tf;
            vec3 fp = ro + rd * tf;
            float sh = ch07_l2_shadow(fp + vec3(0.0, 0.01, 0.0), normalize(vec3(0.55, 0.82, 0.45)));
            float ao = ch07_l2_ao(fp, vec3(0.0, 1.0, 0.0));
            float throatGlow = exp(-length(fp.xz) * 1.4) * 0.22;
            col = ch07_floorColor(fp, rd, sh, ao, vec3(0.02, 0.58, 1.0) * throatGlow, vec2(3.1, 2.0));
        }
    }

    // Bounded raymarch for solid apparatus, tracer beads & inspection wall
    vec2 bb = ch07_iBox(ro, rd, vec3(-2.78, 0.0, -1.32), vec3(2.78, 3.60, 0.90));
    if (bb.x >= 0.0 && bb.x < tBest) {
        float t = bb.x;
        float tMax = min(bb.y, tBest);
        float mat = -1.0;
        for (int i = 0; i < 68; i++) {
            vec2 d = ch07_l2_mapSolid(ro + rd * t);
            if (d.x < 0.0009 * t) {
                mat = d.y;
                break;
            }
            t += d.x * 0.78;
            if (t > tMax) break;
        }
        if (mat > 0.0) {
            tBest = t;
            vec3 p = ro + rd * t;
            vec3 n = ch07_l2_normal(p, t);
            vec3 keyDir = normalize(vec3(0.55, 0.82, 0.45));
            float sh = ch07_l2_shadow(p + n * 0.015, keyDir);
            float ao = ch07_l2_ao(p, n);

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
                albedo = vec3(0.98, 0.24, 0.01);
                rough = 0.14; metal = 0.14; cc = 0.95;
                emis = vec3(0.45, 0.10, 0.01);
            } else if (mat < 4.5) {
                albedo = vec3(1.0, 0.30, 0.02);
                rough = 0.10; metal = 0.0; cc = 1.0;
                emis = vec3(2.25, 0.54, 0.04);
            } else if (mat < 5.5) {
                albedo = vec3(0.01, 0.56, 1.0);
                rough = 0.10; metal = 0.0; cc = 1.0;
                emis = vec3(0.06, 0.78, 1.65);
            } else if (mat < 6.5) {
                float R = ch07_l2_pipeR(p.x, D2);
                float spdNorm = clamp(((0.52 / R) * (0.52 / R) - 1.0) / 4.5, 0.0, 1.0);
                vec3 cSlow = vec3(0.02, 0.52, 1.00);
                vec3 cMid  = vec3(0.15, 0.94, 1.00);
                vec3 cFast = vec3(1.00, 0.34, 0.02);
                albedo = (spdNorm < 0.5) ? mix(cSlow, cMid, spdNorm * 2.0) : mix(cMid, cFast, (spdNorm - 0.5) * 2.0);
                rough = 0.10; metal = 0.0; cc = 1.0;
                emis = albedo * (1.15 + 1.55 * spdNorm);
            } else {
                albedo = ch07_inspectionPanelColor(p, 0.0, 3.44, 2.65, rough, metal, emis);
            }
            col = ch07_shadePBR(n, -rd, albedo, rough, metal, cc, sh, ao, emis);
        }
    }

    // Crisp Fresnel glass Venturi pipe shell + translucent cobalt fluid glow
    vec2 gb = ch07_iBox(ro, rd, vec3(-2.16, 0.55, -0.60), vec3(2.16, 1.75, 0.60));
    if (gb.x >= 0.0 && gb.x < tBest) {
        float tg = gb.x;
        float tEnd = min(gb.y, tBest);
        for (int i = 0; i < 36; i++) {
            float dg = ch07_l2_sdGlassPipe(ro + rd * tg, D2);
            if (dg < 0.002) {
                vec3 gp = ro + rd * tg;
                float e = 0.003;
                vec3 gn = normalize(vec3(
                    ch07_l2_sdGlassPipe(gp + vec3(e, 0.0, 0.0), D2) - ch07_l2_sdGlassPipe(gp - vec3(e, 0.0, 0.0), D2),
                    ch07_l2_sdGlassPipe(gp + vec3(0.0, e, 0.0), D2) - ch07_l2_sdGlassPipe(gp - vec3(0.0, e, 0.0), D2),
                    ch07_l2_sdGlassPipe(gp + vec3(0.0, 0.0, e), D2) - ch07_l2_sdGlassPipe(gp - vec3(0.0, 0.0, e), D2)
                ));
                float fres = pow(clamp(1.0 - abs(dot(gn, -rd)), 0.0, 1.0), 2.2);
                vec3 refl = ch07_sky(reflect(rd, gn));
                col = mix(col, vec3(0.01, 0.34, 0.78), 0.24);
                col = mix(col, refl * vec3(0.65, 0.92, 1.20), clamp(0.08 + 0.70 * fres, 0.0, 0.84));
                col += vec3(0.18, 0.85, 1.45) * fres * 0.55;
                break;
            }
            tg += dg * 0.85;
            if (tg > tEnd) break;
        }
    }

    // Analytic glass piezometer tubes on top of pipe
    for (int i = 0; i < 3; i++) {
        float xm = (float(i) - 1.0) * 1.55;
        float yBase = 1.15 + ch07_l2_pipeR(xm, D2);
        vec2 th = ch07_iCylY(ro, rd, vec2(xm, 0.0), 0.082, yBase + 0.04, yBase + 1.42);
        if (th.x > 0.0 && th.x < tBest) {
            vec3 gp = ro + rd * th.x;
            vec3 gn = normalize(vec3(gp.x - xm, 0.0, gp.z));
            float fres = pow(clamp(1.0 - abs(dot(gn, -rd)), 0.0, 1.0), 2.2);
            col = mix(col, ch07_sky(reflect(rd, gn)) * vec3(0.75, 0.95, 1.2), clamp(0.10 + 0.65 * fres, 0.0, 0.78));
            col += vec3(0.25, 0.85, 1.35) * fres * 0.35;
        }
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
