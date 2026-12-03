#version 300 es
// Kinetic Atlas | 10 | Terminal velocity
// With four times the drag coefficient, the falling probe reaches half the terminal speed.
// vₜ = √[2mg / (ρ Cᴅ A)]
// uParam: Drag coefficient Cᴅ (unitless), default 0.8, range 0.2 to 2.0.
// uResolution: framebuffer size in pixels. uTime: elapsed seconds. uYaw: camera offset in radians.
// Sources and notices: https://github.com/gokayfem/kinetic-atlas/tree/main/licenses

precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime, uParam, uYaw;
out vec4 outColor;

const float ch02_PI  = 3.14159265359;
const float ch02_TAU = 6.28318530718;
const float ch02_G   = 9.81;

// --- High-Contrast Pit-Testing Bay Palette (linear RGB) ---
const vec3 ch02_COL_ICE       = vec3(0.72, 0.78, 0.86);
const vec3 ch02_COL_PIT_DEEP  = vec3(0.008, 0.019, 0.052);
const vec3 ch02_COL_PIT_MID   = vec3(0.016, 0.038, 0.098);
const vec3 ch02_COL_NAVY      = vec3(0.010, 0.024, 0.068);
const vec3 ch02_COL_SLATE     = vec3(0.055, 0.082, 0.135);
const vec3 ch02_COL_METAL     = vec3(0.46, 0.52, 0.62);
const vec3 ch02_COL_COBALT    = vec3(0.008, 0.125, 0.88);
const vec3 ch02_COL_CYAN      = vec3(0.02, 0.78, 1.00);
const vec3 ch02_COL_TANG      = vec3(0.96, 0.19, 0.008);
const vec3 ch02_COL_AMBER     = vec3(1.00, 0.50, 0.03);

// --- Math & Color Utilities ---

mat2 ch02_rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

float ch02_hash12(vec2 p) {
    uvec2 q = uvec2(ivec2(floor(p)));
    q = q * uvec2(1664525u, 1013904223u) + uvec2(1013904223u, 1664525u);
    q.x += q.y * 1664525u;
    q.y += q.x * 1664525u;
    q ^= q >> 16u;
    q.x += q.y * 1664525u;
    return float(q.x) * (1.0 / 4294967296.0);
}

float ch02_dither(vec2 fc) {
    float r1 = ch02_hash12(fc + vec2(0.0, 0.0));
    float r2 = ch02_hash12(fc + vec2(17.0, 31.0));
    return (r1 + r2 - 1.0) / 255.0;
}

vec3 ch02_tonemapAgX(vec3 x) {
    const mat3 m1 = mat3(
        0.842479062253094,  0.0423282422610123, 0.0423756549057051,
        0.0784335999999992, 0.878468636469772,  0.0784336,
        0.0792237451477643, 0.0791661274605434, 0.879142973793104
    );
    const mat3 m2 = mat3(
         1.19687900512017,   -0.0528968517574562, -0.0529716355144438,
        -0.0980208811401368,  1.15190312990417,   -0.0980434501171241,
        -0.0990297440797205, -0.0989611768448433,  1.15107367264116
    );
    vec3 v = m1 * max(x, vec3(0.0));
    v = clamp((log2(max(v, vec3(1e-6))) + 12.47393) / 16.5, 0.0, 1.0);
    vec3 v2 = v * v;
    vec3 v4 = v2 * v2;
    vec3 o = 15.5 * v4 * v2 - 40.14 * v4 * v + 31.96 * v4 - 6.868 * v2 * v + 0.4298 * v2 + 0.1191 * v - 0.00232;
    o = clamp(m2 * o, 0.0, 1.0);
    // Punchy contrast & rich saturation without washing out shadows
    o = pow(max(o, vec3(1e-6)), vec3(1.06));
    vec3 lum = vec3(dot(o, vec3(0.2126, 0.7152, 0.0722)));
    o = mix(lum, o, 1.18);
    // AgX polynomial is display-encoded. Return linear light to the common sRGB stage.
    return pow(clamp(o, 0.0, 1.0), vec3(2.2));
}

vec3 ch02_linearToSrgb(vec3 c) {
    c = clamp(c, 0.0, 1.0);
    vec3 lo = c * 12.92;
    vec3 hi = 1.055 * pow(max(c, vec3(1e-6)), vec3(1.0 / 2.4)) - 0.055;
    return mix(lo, hi, step(vec3(0.0031308), c));
}

// --- SDF Primitives ---

float ch02_sdSphere(vec3 p, float r) {
    return length(p) - r;
}

float ch02_sdBox(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}

float ch02_sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

float ch02_sdCylinderY(vec3 p, float r, float h) {
    vec2 d = abs(vec2(length(p.xz), p.y)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float ch02_sdCylinderX(vec3 p, float r, float h) {
    vec2 d = abs(vec2(length(p.yz), p.x)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float ch02_sdCapsule(vec3 p, vec3 a, vec3 b, float r) {
    vec3 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
    return length(pa - ba * h) - r;
}

float ch02_sdRoundCone(vec3 p, vec3 a, vec3 b, float r1, float r2) {
    vec3 ba = b - a;
    float l2 = dot(ba, ba);
    if (l2 < 1e-6) return length(p - a) - max(r1, r2);
    float rr = r1 - r2;
    float a2 = l2 - rr * rr;
    float il2 = 1.0 / l2;
    vec3 pa = p - a;
    float y = dot(pa, ba);
    float z = y - l2;
    vec3 x = pa * l2 - ba * y;
    float x2 = dot(x, x);
    float y2 = y * y * l2;
    float z2 = z * z * l2;
    float k = sign(rr) * rr * rr * x2;
    if (sign(z) * a2 * z2 > k) return sqrt(max(x2 + z2, 0.0)) * il2 - r2;
    if (sign(y) * a2 * y2 < k) return sqrt(max(x2 + y2, 0.0)) * il2 - r1;
    return (sqrt(max(x2 * a2 * il2, 0.0)) + y * rr) * il2 - r1;
}

float ch02_sdArrow(vec3 p, vec3 a, vec3 b, float shaftR, float headR, float headLen) {
    vec3 ba = b - a;
    float len = length(ba);
    if (len < 0.04) return 1e5;
    vec3 dir = ba / len;
    float hl = min(headLen, len * 0.45);
    vec3 neck = b - dir * hl;
    float dShaft = ch02_sdCapsule(p, a, neck, shaftR);
    float dHead = ch02_sdRoundCone(p, neck, b, headR, 0.010);
    return min(dShaft, dHead);
}

vec2 ch02_opU(vec2 a, vec2 b) {
    return (a.x < b.x) ? a : b;
}

// --- Analytic Intersections & Ray Queries ---

vec2 ch02_iBox(vec3 ro, vec3 rd, vec3 center, vec3 halfSize) {
    vec3 m = 1.0 / (rd + sign(rd) * 1e-7 + vec3(1e-7) * step(abs(rd), vec3(1e-7)));
    vec3 n = m * (ro - center);
    vec3 k = abs(m) * halfSize;
    vec3 t1 = -n - k;
    vec3 t2 = -n + k;
    float tN = max(max(t1.x, t1.y), t1.z);
    float tF = min(min(t2.x, t2.y), t2.z);
    if (tN > tF || tF < 0.0) return vec2(-1.0);
    return vec2(max(tN, 0.0), tF);
}

float ch02_iPlaneY(vec3 ro, vec3 rd, float yLevel) {
    if (abs(rd.y) < 1e-5) return -1.0;
    float t = (yLevel - ro.y) / rd.y;
    return (t > 0.0) ? t : -1.0;
}

vec3 ch02_raySegQuery(vec3 ro, vec3 rd, vec3 a, vec3 b) {
    vec3 u = rd;
    vec3 v = b - a;
    vec3 w = ro - a;
    float aDot = dot(u, u);
    float bDot = dot(u, v);
    float cDot = dot(v, v);
    float dDot = dot(u, w);
    float eDot = dot(v, w);
    float denom = max(aDot * cDot - bDot * bDot, 1e-6);
    float tc = clamp((aDot * eDot - bDot * dDot) / denom, 0.0, 1.0);
    float sc = max(dot(a + v * tc - ro, u), 0.0);
    vec3 dp = (ro + u * sc) - (a + v * tc);
    return vec3(dot(dp, dp), sc, tc);
}

// --- Filtered Surface Patterns (anti-aliased via ray footprint, no derivatives) ---

float ch02_filteredLine1D(float x, float period, float width, float footprint) {
    float p = x / period;
    float fw = max(footprint / period, 1e-4);
    float w = max(width / period, fw * 0.65);
    float fracP = abs(fract(p + 0.5) - 0.5);
    float aa = 1.0 - smoothstep(w * 0.5 - fw * 0.5, w * 0.5 + fw * 0.5, fracP);
    float fade = 1.0 - smoothstep(0.35, 0.85, fw);
    return aa * fade;
}

float ch02_filteredGrid(vec2 p, float period, float width, float footprint) {
    float gx = ch02_filteredLine1D(p.x, period, width, footprint);
    float gz = ch02_filteredLine1D(p.y, period, width, footprint);
    return max(gx, gz);
}

// --- High-Contrast Architectural Stadium Sky & Clearcoat PBR ---

vec3 ch02_sky(vec3 rd) {
    float up = clamp(rd.y, 0.0, 1.0);
    // Crisp sunlit architectural cyclorama — rich sky-cobalt zenith, sunny ice-white horizon
    vec3 horizon = vec3(0.62, 0.75, 0.92);
    vec3 zenith  = vec3(0.14, 0.30, 0.62);
    vec3 col = mix(horizon, zenith, pow(up, 0.55));

    // Crisp overhead stadium light bars for metallic & clearcoat edge sparkle
    if (rd.y > 0.08) {
        vec2 sp = rd.xz / (rd.y + 0.08);
        float strip1 = (1.0 - smoothstep(0.03, 0.14, abs(sp.x - 0.90))) * (1.0 - smoothstep(1.5, 2.2, abs(sp.y)));
        float strip2 = (1.0 - smoothstep(0.03, 0.14, abs(sp.x + 1.05))) * (1.0 - smoothstep(1.3, 2.0, abs(sp.y)));
        col += vec3(0.95, 0.98, 1.05) * (strip1 + strip2) * 0.75 * smoothstep(0.08, 0.30, rd.y);
    }

    vec3 sunDir = normalize(vec3(0.58, 0.78, 0.42));
    float sunAmt = max(dot(rd, sunDir), 0.0);
    col += vec3(1.0, 0.92, 0.80) * pow(sunAmt, 32.0) * 0.65;
    return col;
}

float ch02_ggx(float NoH, float rough) {
    float a = rough * rough;
    float a2 = a * a;
    float d = NoH * NoH * (a2 - 1.0) + 1.0;
    return a2 / max(ch02_PI * d * d, 1e-5);
}

vec3 ch02_shadePBR(vec3 p, vec3 n, vec3 v, vec3 albedo, float rough, float metal,
                   float clearcoat, vec3 emissive, float shadow, float ao) {
    vec3 sunDir = normalize(vec3(0.58, 0.78, 0.42));
    vec3 rimDir = normalize(vec3(-0.68, 0.36, -0.58));
    vec3 sunCol = vec3(2.35, 2.22, 2.02);
    vec3 rimCol = vec3(0.12, 0.52, 1.05);

    float NoV = clamp(dot(n, v), 1e-4, 1.0);
    float NoL = max(dot(n, sunDir), 0.0);
    vec3 h = normalize(sunDir + v);
    float NoH = max(dot(n, h), 0.0);
    float HoV = clamp(dot(h, v), 0.0, 1.0);

    vec3 f0 = mix(vec3(0.04), albedo, metal);
    vec3 F = f0 + (1.0 - f0) * pow(1.0 - HoV, 5.0);
    float D = ch02_ggx(NoH, max(rough, 0.04));
    float k = (rough + 1.0) * (rough + 1.0) * 0.125;
    float G = (NoV / (NoV * (1.0 - k) + k)) * (NoL / (NoL * (1.0 - k) + k));
    vec3 specDirect = (D * G * F) / max(4.0 * NoV * NoL, 1e-4);

    vec3 kD = (1.0 - F) * (1.0 - metal);
    vec3 diffDirect = kD * albedo / ch02_PI;

    vec3 direct = (diffDirect + specDirect) * sunCol * NoL * shadow;

    // Sharp clearcoat specular highlight from key sun
    if (clearcoat > 0.01) {
        float Dc = ch02_ggx(NoH, 0.06);
        float Fc = 0.04 + 0.96 * pow(1.0 - HoV, 5.0);
        direct += vec3(Dc * Fc * 0.34) * sunCol * NoL * shadow * clearcoat;
    }

    // Controlled deep-navy shadow fill so shadowed faces stay rich & never wash out
    vec3 skyFill = mix(vec3(0.025, 0.055, 0.14), vec3(0.20, 0.32, 0.56), n.y * 0.5 + 0.5);
    vec3 indirectDiff = albedo * (1.0 - metal) * skyFill * 0.42 * ao;

    // Grazing clearcoat / metallic reflection (Fresnel-concentrated at edges so midtones stay saturated)
    vec3 refl = reflect(-v, n);
    vec3 envCol = ch02_sky(refl);
    float fresEdge = pow(1.0 - NoV, 4.2);
    vec3 Fenv = mix(f0 * 0.25, vec3(0.85), fresEdge);
    vec3 indirectSpec = envCol * Fenv * mix(0.22, 0.85, metal) * ao;
    if (clearcoat > 0.01) {
        indirectSpec += envCol * (0.03 + 0.52 * fresEdge) * clearcoat * ao;
    }

    // Crisp cobalt-cyan rim highlight for silhouette separation
    float rimNoL = max(dot(n, rimDir), 0.0);
    vec3 rim = rimCol * (0.14 * rimNoL + 0.32 * fresEdge) * ao;

    return direct + indirectDiff + indirectSpec + rim + emissive;
}

// Purposeful 3D Forces Pit-Testing Bay Floor:
// Midnight-cobalt inset testing pit + brushed steel curbing + tangerine/cobalt livery + sunny ice-white perimeter
vec3 ch02_shadePitFloor(vec3 p, vec3 v, float tFloor, float fp, float sh, float ao, vec2 bayHalf) {
    vec3 n = vec3(0.0, 1.0, 0.0);
    vec2 q = abs(p.xz) - bayHalf;
    float dBay = max(q.x, q.y);

    vec3 albedo;
    float rough;
    float metal;
    float coat;
    vec3 emis = vec3(0.0);

    if (dBay < 0.0) {
        // Inside midnight-cobalt inset pit bay
        float gMajor = ch02_filteredGrid(p.xz, 1.6, 0.024, fp);
        float gMinor = ch02_filteredGrid(p.xz, 0.4, 0.012, fp) * 0.4;
        albedo = mix(ch02_COL_PIT_DEEP, ch02_COL_PIT_MID, 0.45);
        albedo = mix(albedo, vec3(0.05, 0.16, 0.34), max(gMajor * 0.85, gMinor * 0.45));
        rough = 0.26;
        metal = 0.14;
        coat = 0.55;

        // Crisp tangerine & cobalt livery stripes along the pit inset border
        float innerEdge = -dBay;
        float tangStripe = (1.0 - smoothstep(0.15, 0.18, innerEdge)) * smoothstep(0.05, 0.08, innerEdge);
        float cyanPin    = (1.0 - smoothstep(0.25, 0.28, innerEdge)) * smoothstep(0.21, 0.24, innerEdge);
        albedo = mix(albedo, ch02_COL_TANG, tangStripe * 0.92);
        emis += ch02_COL_TANG * tangStripe * 0.22 + ch02_COL_CYAN * cyanPin * 0.55;
    } else if (dBay < 0.26) {
        // Brushed steel pit curb lip with subtle industrial chevron markings
        float chev = ch02_filteredLine1D(p.x + p.z, 0.75, 0.16, fp);
        albedo = mix(ch02_COL_METAL * 0.85, ch02_COL_NAVY, chev * 0.38);
        rough = 0.22;
        metal = 0.82;
        coat = 0.25;
    } else {
        // Sunny ice-white architectural stadium apron perimeter
        float apronGrid = ch02_filteredGrid(p.xz, 2.5, 0.030, fp);
        albedo = mix(ch02_COL_ICE, vec3(0.36, 0.46, 0.62), apronGrid * 0.55);
        // Outer cobalt accent ring around the bay
        float outerPin = (1.0 - smoothstep(0.52, 0.56, dBay)) * smoothstep(0.38, 0.42, dBay);
        albedo = mix(albedo, ch02_COL_COBALT, outerPin * 0.85);
        rough = 0.34;
        metal = 0.04;
        coat = 0.32;
    }

    vec3 col = ch02_shadePBR(p, n, v, albedo, rough, metal, coat, emis, sh, ao);
    // Subtle far-distance horizon blend ONLY far beyond the pit bay (no near-field white fog!)
    float farFade = smoothstep(26.0, 58.0, tFloor);
    return mix(col, ch02_sky(normalize(vec3(p.x, 0.18 * tFloor, p.z))), farFade * 0.65);
}

// Elevated 3/4 camera with balanced framing for both 1.36:1 mobile and 16:9 wide
void ch02_makeCamera(vec2 fragCoord, vec3 target, float dist, float elev, float yawOffset,
                     out vec3 ro, out vec3 rd, out float focal) {
    vec2 uv = (2.0 * fragCoord - uResolution.xy) / uResolution.y;
    float aspect = uResolution.x / max(uResolution.y, 1.0);
    focal = mix(1.48, 1.88, clamp((aspect - 1.0) / 0.78, 0.0, 1.0));

    float yaw = yawOffset + uYaw;
    vec3 offset = vec3(
        cos(elev) * sin(yaw),
        sin(elev),
        cos(elev) * cos(yaw)
    ) * dist;
    ro = target + offset;

    vec3 fwd = normalize(target - ro);
    vec3 right = normalize(cross(fwd, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(right, fwd);
    rd = normalize(fwd * focal + right * uv.x + up * uv.y);
}


struct ch02_State4 {
    float cd;
    float vt;
    float vNow;
    float yFall;
    float fdRatio;
    float flapAngle;
    float probeY;
};

ch02_State4 ch02_getState4() {
    ch02_State4 s;
    s.cd = clamp(uParam, 0.2, 2.0);
    float m = 2.0;
    float rho = 1.225;
    float area = 0.25;
    s.vt = sqrt((2.0 * m * ch02_G) / (rho * s.cd * area));

    float T = 6.5;
    float tPhase = mod(uTime, T);
    float u = (ch02_G * tPhase) / s.vt;
    float th = tanh(u);
    s.vNow = s.vt * th;
    float logCosh = u + log(0.5 * (1.0 + exp(-2.0 * min(u, 20.0))));
    s.yFall = (s.vt * s.vt / ch02_G) * logCosh;
    s.fdRatio = th * th;
    s.flapAngle = mix(0.20, 1.32, (s.cd - 0.2) / 1.8);
    // Centered inside the bounded drop tower (y = 0.35..4.55 -> center ~ 2.45)
    s.probeY = 2.38 + 0.24 * (1.0 - s.fdRatio);
    return s;
}

vec2 ch02_map(vec3 p, ch02_State4 s) {
    vec2 res = vec2(1e5, 0.0);

    // 1. Bounded Architectural Wind-Tunnel Drop Tower (complete from y=0 base to y=4.68 crown)
    float basePlenum = ch02_sdCylinderY(p - vec3(0.0, 0.16, 0.0), 2.35, 0.16) - 0.03;
    float crownCap   = ch02_sdCylinderY(p - vec3(0.0, 4.62, 0.0), 2.25, 0.14) - 0.03;
    // Hollow out center of crown cap for top airflow vent
    float crownRing  = max(crownCap, -(length(p.xz) - 1.55));
    res = ch02_opU(res, vec2(basePlenum, 2.0));
    res = ch02_opU(res, vec2(crownRing, 1.0));

    // 4 Bounded Vertical Steel Structural Columns (y = 0.25 .. 4.55)
    vec2 ar = ch02_rot2(ch02_PI * 0.25) * p.xz;
    vec2 absAr = abs(ar);
    vec2 colP = (absAr.x > absAr.y) ? vec2(absAr.x - 1.98, absAr.y) : vec2(absAr.y - 1.98, absAr.x);
    float cols = ch02_sdRoundBox(vec3(colP.x, p.y - 2.40, colP.y), vec3(0.11, 2.18, 0.13), 0.025);
    res = ch02_opU(res, vec2(cols, 4.0));

    // Dark Midnight-Navy Rear Half-Cylinder Backdrop Shell (open in front so camera sees right inside!)
    float rCyl = length(p.xz);
    float angBack = (rCyl > 1e-4) ? atan(p.z, p.x) : 0.0;
    if (p.y > 0.24 && p.y < 4.54 && p.z < 0.15) {
        float backShell = max(abs(rCyl - 2.02) - 0.05, max(0.32 - p.y, p.y - 4.48));
        backShell = max(backShell, p.z - 0.05);
        res = ch02_opU(res, vec2(backShell, 10.0));
    }

    // Rushing Luminous Altitude Calibration Rings clipped cleanly inside tower (y = 0.45 .. 4.35)
    if (p.y > 0.35 && p.y < 4.45 && rCyl > 1.35) {
        float ringSpace = 1.25;
        float yShift = p.y - s.yFall * 0.26;
        float yMod = mod(yShift + 0.5 * ringSpace, ringSpace) - 0.5 * ringSpace;
        float ring = max(abs(rCyl - 1.88) - 0.045, abs(yMod) - 0.042) - 0.01;
        ring = max(ring, max(0.45 - p.y, p.y - 4.35));
        res = ch02_opU(res, vec2(ring, 11.0));
    }

    // 2. Hero Aerodynamic Drop Probe at (0, s.probeY, 0)
    vec3 q = p - vec3(0.0, s.probeY, 0.0);
    float body = ch02_sdRoundCone(q, vec3(0.0, -0.68, 0.0), vec3(0.0, 0.44, 0.0), 0.13, 0.39);
    float dome = ch02_sdSphere(q - vec3(0.0, 0.42, 0.0), 0.39);
    float probe = min(body, dome);
    float belt = ch02_sdCylinderY(q - vec3(0.0, 0.15, 0.0), 0.41, 0.065) - 0.015;
    res = ch02_opU(res, vec2(probe, 5.0));
    res = ch02_opU(res, vec2(belt, 6.0));

    // 4 Articulated Tangerine Drogue Drag Flaps flaring wider with Cd
    vec3 fq = q - vec3(0.0, 0.38, 0.0);
    float ang = (length(fq.xz) > 1e-5) ? atan(fq.z, fq.x) : 0.0;
    float sector = round(ang / (ch02_PI * 0.5)) * (ch02_PI * 0.5);
    vec2 rz = ch02_rot2(-sector) * fq.xz;
    vec3 fp = vec3(rz.x - 0.32, fq.y, rz.y);
    fp.xy = ch02_rot2(-s.flapAngle) * fp.xy;
    float flap = ch02_sdRoundBox(fp - vec3(0.0, 0.30, 0.0), vec3(0.032, 0.30, 0.17), 0.012);
    res = ch02_opU(res, vec2(flap, 6.0));

    // 3. Bold Live 3D Force Vectors
    // Downward Weight Vector Fg = mg (constant length, vivid tangerine)
    float arrG = ch02_sdArrow(p,
        vec3(0.0, s.probeY - 0.78, 0.0),
        vec3(0.0, s.probeY - 1.88, 0.0),
        0.042, 0.108, 0.26);
    res = ch02_opU(res, vec2(arrG, 8.0));

    // Upward Aerodynamic Drag Vector Fd (grows from 0 to match Fg at terminal velocity)
    float dragLen = 1.10 * s.fdRatio;
    if (dragLen > 0.08) {
        float arrD = ch02_sdArrow(p,
            vec3(0.0, s.probeY + 0.82, 0.0),
            vec3(0.0, s.probeY + 0.82 + dragLen, 0.0),
            0.042, 0.108, 0.26);
        res = ch02_opU(res, vec2(arrD, 7.0));
    }

    // 4. Vertical Speedometer Column mounted cleanly inside left tower bay
    float gaugeBar = ch02_sdRoundBox(p - vec3(-1.42, 2.40, -0.58), vec3(0.11, 1.55, 0.06), 0.02);
    res = ch02_opU(res, vec2(gaugeBar, 9.0));

    return res;
}

vec3 ch02_calcNormal(vec3 p, float eps, ch02_State4 s) {
    vec2 e = vec2(1.0, -1.0) * eps;
    return normalize(
        e.xyy * ch02_map(p + e.xyy, s).x +
        e.yyx * ch02_map(p + e.yyx, s).x +
        e.yxy * ch02_map(p + e.yxy, s).x +
        e.xxx * ch02_map(p + e.xxx, s).x
    );
}

float ch02_softShadow(vec3 ro, vec3 rd, float tmin, float tmax, float k, ch02_State4 s) {
    float res = 1.0;
    float t = tmin;
    for (int i = 0; i < 28; i++) {
        float h = ch02_map(ro + rd * t, s).x;
        res = min(res, k * h / max(t, 1e-4));
        if (res < 0.002 || t > tmax) break;
        t += clamp(h, 0.03, 0.45);
    }
    return clamp(res, 0.0, 1.0);
}

float ch02_calcAO(vec3 p, vec3 n, ch02_State4 s) {
    float occ = 0.0, sca = 1.0;
    for (int i = 0; i < 5; i++) {
        float h = 0.05 + 0.12 * float(i);
        float d = ch02_map(p + n * h, s).x;
        occ += (h - d) * sca;
        sca *= 0.72;
    }
    return clamp(1.0 - 2.0 * occ, 0.14, 1.0);
}

vec3 ch02_render(vec3 ro, vec3 rd, float focal) {
    ch02_State4 s = ch02_getState4();
    vec3 col = ch02_sky(rd);
    float tHit = 1e5;

    float tFloor = ch02_iPlaneY(ro, rd, 0.0);
    if (tFloor > 0.0 && tFloor < 65.0) tHit = tFloor;

    // Exact bounded AABB wrapping the ENTIRE drop tower (y = 0.0 .. 4.90)
    vec2 box = ch02_iBox(ro, rd, vec3(0.0, 2.45, 0.0), vec3(2.65, 2.50, 2.65));
    float matId = 0.0;
    if (box.y > 0.0) {
        float t = max(box.x, 0.01);
        float tEnd = min(box.y, tHit);
        for (int i = 0; i < 84; i++) {
            vec3 p = ro + rd * t;
            vec2 h = ch02_map(p, s);
            float eps = max(0.0006, 0.0008 * t);
            if (h.x < eps) {
                tHit = t;
                matId = h.y;
                break;
            }
            t += h.x;
            if (t > tEnd) break;
        }
    }

    vec3 sunDir = normalize(vec3(0.58, 0.78, 0.42));
    float pxBase = 2.0 / (uResolution.y * focal);

    if (matId > 0.5) {
        vec3 p = ro + rd * tHit;
        float eps = max(0.0006, 0.0008 * tHit);
        vec3 n = ch02_calcNormal(p, eps, s);
        float fp = tHit * pxBase;
        float sh = ch02_softShadow(p + n * 0.006, sunDir, 0.03, 10.0, 14.0, s);
        float ao = ch02_calcAO(p, n, s);

        vec3 albedo = ch02_COL_ICE;
        float rough = 0.26, metal = 0.15, coat = 0.45;
        vec3 emis = vec3(0.0);

        if (matId < 1.5) {
            albedo = ch02_COL_ICE; rough = 0.24; metal = 0.18; coat = 0.55;
        } else if (matId < 2.5) {
            albedo = ch02_COL_NAVY; rough = 0.24; metal = 0.40; coat = 0.55;
        } else if (matId < 4.5) {
            albedo = ch02_COL_METAL; rough = 0.18; metal = 0.90; coat = 0.25;
        } else if (matId < 5.5) {
            albedo = ch02_COL_COBALT; rough = 0.18; metal = 0.12; coat = 0.95;
        } else if (matId < 6.5) {
            albedo = ch02_COL_TANG; rough = 0.18; metal = 0.10; coat = 0.95;
        } else if (matId < 7.5) {
            albedo = ch02_COL_CYAN; rough = 0.14; metal = 0.10; coat = 0.5;
            emis = ch02_COL_CYAN * 2.6;
        } else if (matId < 8.5) {
            albedo = ch02_COL_TANG; rough = 0.14; metal = 0.10; coat = 0.5;
            emis = ch02_COL_TANG * 2.8;
        } else if (matId < 9.5) {
            // Speedometer column: fills to vNow/26.5, bright tangerine ceiling at vt/26.5
            float yNorm = clamp((p.y - 0.90) / 3.00, 0.0, 1.0);
            float vNorm = clamp(s.vNow / 26.5, 0.0, 1.0);
            float vtNorm = clamp(s.vt / 26.5, 0.0, 1.0);
            albedo = ch02_COL_NAVY; rough = 0.22; metal = 0.25; coat = 0.65;
            if (yNorm <= vNorm) {
                emis += ch02_COL_CYAN * 2.5;
            }
            float vtMark = (1.0 - smoothstep(0.008, 0.032, abs(yNorm - vtNorm)));
            emis += ch02_COL_TANG * vtMark * 3.6;
        } else if (matId < 10.5) {
            // Dark midnight-navy inner wind-tunnel backdrop shell
            float g = ch02_filteredLine1D(p.y, 0.5, 0.016, fp);
            albedo = mix(ch02_COL_PIT_DEEP, vec3(0.03, 0.08, 0.20), g * 0.70);
            rough = 0.34; metal = 0.22; coat = 0.35;
        } else {
            // Rushing luminous altitude calibration rings
            albedo = ch02_COL_METAL; rough = 0.20; metal = 0.65; coat = 0.4;
            emis = ch02_COL_CYAN * 0.85;
        }

        col = ch02_shadePBR(p, n, -rd, albedo, rough, metal, coat, emis, sh, ao);
    } else if (tFloor > 0.0 && tFloor < 65.0) {
        vec3 p = ro + rd * tFloor;
        vec3 n = vec3(0.0, 1.0, 0.0);
        float fp = tFloor * pxBase;
        float sh = ch02_softShadow(p + n * 0.01, sunDir, 0.04, 14.0, 14.0, s);
        float ao = ch02_calcAO(p, n, s);
        col = ch02_shadePitFloor(p, -rd, tFloor, fp, sh, ao, vec2(3.6, 3.6));
    }

    // 6 Vivid Electric-Cyan Aerodynamic Airflow Streamlines rushing upward inside the tower
    float flareR = 0.64 + 0.42 * sin(s.flapAngle);
    for (int i = 0; i < 6; i++) {
        float ang = float(i) * (ch02_TAU / 6.0) + 0.35;
        vec2 dirXZ = vec2(cos(ang), sin(ang));
        vec3 a = vec3(dirXZ * (0.50 + 0.14 * float(i & 1)), 0.55).xzy;
        vec3 b = vec3(dirXZ * (flareR + 0.18 * float(i & 1)), 4.25).xzy;
        vec3 qSeg = ch02_raySegQuery(ro, rd, a, b);
        if (qSeg.y < tHit) {
            float d = sqrt(max(qSeg.x, 0.0));
            float pulse = 0.50 + 0.50 * sin(qSeg.z * 14.0 - s.yFall * 1.65 + float(i) * 1.7);
            float streak = exp(-d * 20.0) * pulse * (0.35 + 1.05 * s.fdRatio);
            col += mix(ch02_COL_CYAN, vec3(0.95, 0.99, 1.0), 0.25) * streak * 1.55;
        }
    }

    return col;
}

vec3 ch02_scene(vec2 fragCoord) {
    vec3 ro, rd;
    float focal;
    // Framed cleanly so the ENTIRE drop tower (base y=0 to crown y=4.76) fits with margin in 1.36:1 and 16:9
    ch02_makeCamera(fragCoord, vec3(0.0, 2.38, 0.0), 8.5, 0.22, 0.28, ro, rd, focal);
    return ch02_render(ro, rd, focal);
}


// ============================================================================
// HOST ENTRY POINT
// ============================================================================
vec3 study(vec2 fragCoord) {
    vec3 hdr = ch02_scene(fragCoord);
    vec3 mapped = ch02_tonemapAgX(hdr * 1.02);
    vec3 srgb = ch02_linearToSrgb(mapped) + ch02_dither(fragCoord);
    return clamp(srgb, 0.0, 1.0);
}

void main() {
    // Keep the full apparatus in frame in a narrow viewport.
    vec2 center = 0.5 * uResolution;
    float fit = max(1.0, 1.60 * uResolution.y / uResolution.x);
    outColor = vec4(study((gl_FragCoord.xy - center) * fit + center), 1.0);
}
