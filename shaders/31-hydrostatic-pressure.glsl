#version 300 es
// Kinetic Atlas | 31 | Hydrostatic pressure
// Four times the water depth gives twice the exit speed at the nozzle.
// P = P₀ + ρgh,   v = √(2gh)
// uParam: Water Depth (m), default 2.0, range 0.4 to 4.0.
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

// =============================================================================
// LESSON 0: HYDROSTATIC PRESSURE (Torricelli Standpipe & Jet Range)
// =============================================================================

float ch07_l0_jetDist(vec3 p, float h, out float sOut) {
    float R = 0.55 * 2.0 * sqrt(h * 1.5);
    float x0 = -1.12;
    float y0 = 0.98;
    float drop = 0.82;
    float u = clamp((p.x - x0) / max(R, 0.05), 0.0, 1.0);
    for (int i = 0; i < 2; i++) {
        float px = x0 + u * R;
        float py = y0 - u * u * drop;
        float dx = px - p.x;
        float dy = py - p.y;
        float dpx = R;
        float dpy = -2.0 * u * drop;
        float f  = dx * dpx + dy * dpy;
        float fp = dpx * dpx + dpy * dpy + dy * (-2.0 * drop);
        u = clamp(u - f / max(fp, 0.05), 0.0, 1.0);
    }
    sOut = u;
    vec3 q = vec3(x0 + u * R, y0 - u * u * drop, 0.0);
    float rad = mix(0.082, 0.056, u) * (0.93 + 0.07 * sin(u * 26.0 - uTime * (6.0 + 4.0 * sqrt(h))));
    return length(p - q) - rad;
}

vec2 ch07_l0_map(vec3 p) {
    float h = clamp(uParam, 0.4, 4.0);
    float ySurf = 0.98 + 0.55 * h;
    float R = 0.55 * 2.0 * sqrt(h * 1.5);
    float xImpact = -1.12 + R;

    vec2 res = vec2(1e5, 0.0);

    // Dark Midnight-Navy Inspection Window Wall directly behind standpipe & jet
    float backWall = ch07_sdRoundBox(p - vec3(0.0, 1.80, -1.08), vec3(2.45, 1.80, 0.09), 0.03);
    float backFrame = ch07_sdRoundBox(p - vec3(0.0, 3.62, -1.04), vec3(2.50, 0.07, 0.14), 0.02);
    res = ch07_opU(res, vec2(backWall, 8.0));
    res = ch07_opU(res, vec2(backFrame, 2.0));

    // Standpipe base pedestal (x = -1.65)
    vec3 pt = p - vec3(-1.65, 0.0, 0.0);
    float ped = ch07_sdCylinderY(pt - vec3(0.0, 0.14, 0.0), 0.14, 0.66);
    float pedTop = ch07_sdCylinderY(pt - vec3(0.0, 0.30, 0.0), 0.04, 0.58);
    res = ch07_opU(res, vec2(min(ped, pedTop), 1.0));

    // Top crown ring & nozzle clamp ring
    float topRing = ch07_sdTorusY(pt - vec3(0.0, 3.32, 0.0), vec2(0.51, 0.048));
    float midRing = ch07_sdTorusY(pt - vec3(0.0, 0.98, 0.0), vec2(0.52, 0.040));
    res = ch07_opU(res, vec2(min(topRing, midRing), 2.0));

    // 2 vertical structural tie rods
    float rod1 = ch07_sdCylinderY(pt - vec3(-0.53, 1.80, -0.18), 1.52, 0.024);
    float rod2 = ch07_sdCylinderY(pt - vec3(-0.53, 1.80,  0.18), 1.52, 0.024);
    res = ch07_opU(res, vec2(min(rod1, rod2), 2.0));

    // Machined tangerine side nozzle assembly at (-1.12, 0.98, 0.0)
    float nozBase = ch07_sdCylinderX(p - vec3(-1.17, 0.98, 0.0), 0.10, 0.12);
    float nozTip  = ch07_sdCylinderX(p - vec3(-1.07, 0.98, 0.0), 0.055, 0.085);
    res = ch07_opU(res, vec2(min(nozBase, nozTip), 3.0));

    // Pressure gauge housing & glowing tangerine piezo bar
    vec3 pg = p - vec3(-1.65, 0.0, 0.62);
    float gaugeRail = ch07_sdRoundBox(pg - vec3(0.0, 1.55, 0.0), vec3(0.08, 1.26, 0.045), 0.016);
    res = ch07_opU(res, vec2(gaugeRail, 1.0));
    float pFill = clamp((h - 0.4) / 3.6, 0.06, 1.0) * 2.25;
    float gaugeBar = ch07_sdRoundBox(pg - vec3(0.0, 0.36 + 0.5 * pFill, 0.038), vec3(0.048, 0.5 * pFill, 0.028), 0.012);
    res = ch07_opU(res, vec2(gaugeBar, 4.0));

    // Inner cobalt-cyan water column inside standpipe + bright meniscus rim
    float wH = max(ySurf - 0.34, 0.05);
    float ripple = 0.010 * sin(length(pt.xz) * 18.0 - uTime * 3.8);
    float wCol = ch07_sdCylinderY(pt - vec3(0.0, 0.34 + 0.5 * wH, 0.0), 0.5 * wH + ripple, 0.455);
    res = ch07_opU(res, vec2(wCol, 5.0));

    // Parabolic Torricelli water jet
    float sJet = 0.0;
    float dJet = ch07_l0_jetDist(p, h, sJet);
    res = ch07_opU(res, vec2(dJet, 6.0));

    // Calibrated catch channel extending from x = -1.25 to x = 2.05
    float troughOuter = ch07_sdRoundBox(p - vec3(0.40, 0.12, 0.0), vec3(1.68, 0.12, 0.50), 0.025);
    float troughInner = ch07_sdBox(p - vec3(0.40, 0.21, 0.0), vec3(1.60, 0.08, 0.39));
    float trough = max(troughOuter, -troughInner);
    res = ch07_opU(res, vec2(trough, 1.0));

    // Deep cobalt pool inside catch channel
    float pool = ch07_sdBox(p - vec3(0.40, 0.14, 0.0), vec3(1.59, 0.026, 0.38));
    res = ch07_opU(res, vec2(pool, 7.0));

    // Glowing tangerine landing range marker ring
    float impactRing = ch07_sdTorusY(p - vec3(xImpact, 0.18, 0.0), vec2(0.16, 0.028));
    res = ch07_opU(res, vec2(impactRing, 4.0));

    return res;
}

vec3 ch07_l0_normal(vec3 p, float t) {
    float e = max(0.0012, 0.0006 * t);
    vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * ch07_l0_map(p + k.xyy * e).x +
        k.yyx * ch07_l0_map(p + k.yyx * e).x +
        k.yxy * ch07_l0_map(p + k.yxy * e).x +
        k.xxx * ch07_l0_map(p + k.xxx * e).x
    );
}

float ch07_l0_shadow(vec3 ro, vec3 rd) {
    float res = 1.0;
    float t = 0.04;
    for (int i = 0; i < 24; i++) {
        float h = ch07_l0_map(ro + rd * t).x;
        res = min(res, 12.0 * h / t);
        t += clamp(h, 0.03, 0.35);
        if (res < 0.02 || t > 6.5) break;
    }
    return clamp(res, 0.0, 1.0);
}

float ch07_l0_ao(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 4; i++) {
        float hr = 0.04 + 0.12 * float(i);
        float d = ch07_l0_map(p + n * hr).x;
        occ += (hr - d) * sca;
        sca *= 0.65;
    }
    return clamp(1.0 - 2.4 * occ, 0.10, 1.0);
}

vec3 ch07_render(vec2 uv, vec2 fragCoord) {
    float h = clamp(uParam, 0.4, 4.0);
    float ySurf = 0.98 + 0.55 * h;
    float R = 0.55 * 2.0 * sqrt(h * 1.5);
    float xImpact = -1.12 + R;

    // Closer elevated 3/4 hero camera
    float yaw = uYaw + 0.34;
    vec3 ta = vec3(-0.18, 1.48, -0.15);
    vec3 ro = ta + vec3(sin(yaw) * 4.55, 1.95, cos(yaw) * 4.55);
    vec3 rd = ch07_camRay(uv, ro, ta, 1.58);

    vec3 col = ch07_sky(rd);
    float tBest = 1e5;

    // Analytic inset pressure-lab floor
    if (rd.y < -1e-4) {
        float tf = -ro.y / rd.y;
        if (tf > 0.0 && tf < 42.0) {
            tBest = tf;
            vec3 fp = ro + rd * tf;
            float sh = ch07_l0_shadow(fp + vec3(0.0, 0.01, 0.0), normalize(vec3(0.55, 0.82, 0.45)));
            float ao = ch07_l0_ao(fp, vec3(0.0, 1.0, 0.0));
            float impGlow = exp(-length(fp.xz - vec2(xImpact, 0.0)) * 1.6) * 0.32;
            col = ch07_floorColor(fp, rd, sh, ao, vec3(1.0, 0.32, 0.04) * impGlow, vec2(3.0, 2.0));
        }
    }

    // Bounded raymarch against apparatus + inspection wall AABB
    vec2 bb = ch07_iBox(ro, rd, vec3(-2.60, 0.0, -1.25), vec3(2.60, 3.78, 1.05));
    if (bb.x >= 0.0 && bb.x < tBest) {
        float t = bb.x;
        float tMax = min(bb.y, tBest);
        float mat = -1.0;
        for (int i = 0; i < 68; i++) {
            vec2 d = ch07_l0_map(ro + rd * t);
            if (d.x < 0.0009 * t) {
                mat = d.y;
                break;
            }
            t += d.x * 0.92;
            if (t > tMax) break;
        }
        if (mat > 0.0) {
            tBest = t;
            vec3 p = ro + rd * t;
            vec3 n = ch07_l0_normal(p, t);
            vec3 keyDir = normalize(vec3(0.55, 0.82, 0.45));
            float sh = ch07_l0_shadow(p + n * 0.015, keyDir);
            float ao = ch07_l0_ao(p, n);

            vec3 albedo = vec3(0.5);
            float rough = 0.24; float metal = 0.0; float cc = 0.4;
            vec3 emis = vec3(0.0);

            if (mat < 1.5) {
                albedo = vec3(0.025, 0.055, 0.13);
                rough = 0.24; metal = 0.62; cc = 0.45;
                if (p.y > 0.20 && p.y < 0.26 && abs(p.z) > 0.36 && p.x > -1.15) {
                    float mPos = (p.x + 1.12) / 0.55;
                    float tick = 1.0 - smoothstep(0.03, 0.07, abs(fract(mPos + 0.5) - 0.5));
                    float halfTick = 1.0 - smoothstep(0.04, 0.09, abs(fract(mPos * 2.0 + 0.5) - 0.5));
                    albedo = mix(albedo, vec3(0.85, 0.94, 1.0), max(tick, halfTick * 0.45));
                    emis = vec3(0.10, 0.52, 0.88) * tick * 0.45;
                }
            } else if (mat < 2.5) {
                albedo = vec3(0.76, 0.84, 0.92);
                rough = 0.16; metal = 0.90; cc = 0.25;
            } else if (mat < 3.5) {
                albedo = vec3(0.96, 0.22, 0.01);
                rough = 0.14; metal = 0.12; cc = 0.95;
                emis = vec3(0.35, 0.07, 0.0);
            } else if (mat < 4.5) {
                albedo = vec3(1.0, 0.32, 0.02);
                rough = 0.12; metal = 0.0; cc = 0.9;
                emis = vec3(2.4, 0.58, 0.04);
            } else if (mat < 5.5) {
                // Deep saturated cobalt-cyan water column with bright glowing meniscus rim
                float depthFrac = clamp((ySurf - p.y) / max(0.55 * h, 0.2), 0.0, 1.0);
                float menis = exp(-abs(p.y - ySurf) * 24.0);
                albedo = mix(vec3(0.01, 0.58, 0.98), vec3(0.005, 0.14, 0.65), depthFrac);
                rough = 0.06; metal = 0.0; cc = 1.0;
                emis = mix(vec3(0.04, 0.55, 1.15), vec3(0.01, 0.16, 0.52), depthFrac) + vec3(0.55, 1.25, 1.65) * menis;
            } else if (mat < 6.5) {
                // Electric cyan-white parabolic jet with travelling velocity pulses
                float sJet = clamp((p.x + 1.12) / max(R, 0.05), 0.0, 1.0);
                float pulse = 0.5 + 0.5 * sin(sJet * 22.0 - uTime * (6.5 + 4.5 * sqrt(h)));
                albedo = mix(vec3(0.01, 0.62, 1.0), vec3(0.65, 0.96, 1.0), pulse * 0.75);
                rough = 0.05; metal = 0.0; cc = 1.0;
                emis = vec3(0.10, 0.92, 1.65) * (0.75 + 1.15 * pulse * pulse);
            } else if (mat < 7.5) {
                // Catch channel pool with vivid concentric cyan ripples & tangerine impact glow
                float dImp = length(p.xz - vec2(xImpact, 0.0));
                float rip = sin(dImp * 26.0 - uTime * 9.0) * exp(-dImp * 2.0);
                n = normalize(n + vec3(p.x - xImpact, 0.0, p.z) * rip * 0.42);
                albedo = vec3(0.008, 0.28, 0.76);
                rough = 0.06; metal = 0.0; cc = 1.0;
                float ringGlow = max(0.0, rip) * 0.85;
                emis = vec3(0.04, 0.45, 0.92) * (0.28 + ringGlow) + vec3(1.1, 0.35, 0.04) * exp(-dImp * 5.0);
            } else {
                albedo = ch07_inspectionPanelColor(p, 0.0, 3.60, 2.45, rough, metal, emis);
            }
            col = ch07_shadePBR(n, -rd, albedo, rough, metal, cc, sh, ao, emis);
        }
    }

    // Analytic crisp Fresnel glass standpipe wall with bright etched meter ticks
    vec2 gHit = ch07_iCylY(ro, rd, vec2(-1.65, 0.0), 0.505, 0.32, 3.32);
    if (gHit.x > 0.0 && gHit.x < tBest) {
        vec3 gp = ro + rd * gHit.x;
        vec3 gn = normalize(vec3(gp.x + 1.65, 0.0, gp.z));
        float fres = pow(clamp(1.0 - abs(dot(gn, -rd)), 0.0, 1.0), 2.4);
        vec3 refl = ch07_sky(reflect(rd, gn));

        float hTick = (gp.y - 0.98) / 0.55;
        float majTick = (1.0 - smoothstep(0.015, 0.04, abs(fract(hTick + 0.5) - 0.5))) * step(0.0, hTick);
        float frontArc = smoothstep(0.25, 0.65, gn.z);
        float tickMask = majTick * frontArc;

        col = mix(col, refl * vec3(0.70, 0.92, 1.15), clamp(0.06 + 0.72 * fres, 0.0, 0.82));
        col += vec3(0.25, 0.85, 1.35) * fres * 0.45;
        col += vec3(0.85, 0.95, 1.0) * tickMask * 0.95;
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
