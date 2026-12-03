#version 300 es
// Kinetic Atlas | 30 | Doppler effect
// The faster source catches up with earlier wavefronts, crowding them together ahead.
// f ahead = f₀ / (1 − vₛ/c) for vₛ < c;   sin θ = c/vₛ for vₛ > c
// uParam: Mach number, vₛ / c (unitless), default 0.65, range 0.0 to 1.4.
// uResolution: framebuffer size in pixels. uTime: elapsed seconds. uYaw: camera offset in radians.
// Sources and notices: https://github.com/gokayfem/kinetic-atlas/tree/main/licenses

precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime, uParam, uYaw;
out vec4 outColor;

const float ch06_PI  = 3.14159265359;
const float ch06_TAU = 6.28318530718;

// Material IDs
const float ch06_MAT_FLOOR     = 1.0;
const float ch06_MAT_WHITE     = 2.0;
const float ch06_MAT_NAVY      = 3.0;
const float ch06_MAT_COBALT    = 4.0;
const float ch06_MAT_CYAN      = 5.0;
const float ch06_MAT_TANGERINE = 6.0;
const float ch06_MAT_STEEL     = 7.0;
const float ch06_MAT_WATER     = 8.0;

// -----------------------------------------------------------------------------
// Shared Math & SDF Primitives
// -----------------------------------------------------------------------------

vec2 ch06_opU(vec2 a, vec2 b) {
    return (a.x < b.x) ? a : b;
}

float ch06_sdBox(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}

float ch06_sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

float ch06_sdCylinderY(vec3 p, float r, float h) {
    vec2 d = abs(vec2(length(p.xz), p.y)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float ch06_sdCylinderX(vec3 p, float r, float h) {
    vec2 d = abs(vec2(length(p.yz), p.x)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float ch06_sdCylinderZ(vec3 p, float r, float h) {
    vec2 d = abs(vec2(length(p.xy), p.z)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float ch06_sdCapsule(vec3 p, vec3 a, vec3 b, float r) {
    vec3 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
    return length(pa - ba * h) - r;
}

float ch06_sdTorusY(vec3 p, vec2 t) {
    vec2 q = vec2(length(p.xz) - t.x, p.y);
    return length(q) - t.y;
}

float ch06_sdTorusX(vec3 p, vec2 t) {
    vec2 q = vec2(length(p.yz) - t.x, p.x);
    return length(q) - t.y;
}

float ch06_sdConeTriX(vec3 p, float w, float h, float d) {
    float qx = abs(p.x);
    float qy = p.y;
    float tri = max(qx * h + qy * w - w * h, -qy);
    tri /= max(sqrt(w * w + h * h), 1e-5);
    return max(tri, abs(p.z) - d);
}

vec2 ch06_iBox(vec3 ro, vec3 rd, vec3 boxMin, vec3 boxMax) {
    vec3 invR = 1.0 / (rd + sign(rd + 1e-7) * 1e-7);
    vec3 t0 = (boxMin - ro) * invR;
    vec3 t1 = (boxMax - ro) * invR;
    vec3 tmin = min(t0, t1);
    vec3 tmax = max(t0, t1);
    float tn = max(max(tmin.x, tmin.y), tmin.z);
    float tf = min(min(tmax.x, tmax.y), tmax.z);
    return vec2(tn, tf);
}

// -----------------------------------------------------------------------------
// High-Contrast Midnight-Cobalt Stadium Arena Environment & Materials
// -----------------------------------------------------------------------------

vec3 ch06_env(vec3 rd) {
    vec3 d = normalize(rd);
    float y = clamp(d.y, -1.0, 1.0);

    // Deep midnight-cobalt stadium sky with crisp sunlit ice-white upper cyclorama
    vec3 deepHorizon = vec3(0.04, 0.09, 0.22);
    vec3 midCobalt   = vec3(0.10, 0.24, 0.52);
    vec3 brightCrown = vec3(0.76, 0.86, 0.98);
    vec3 col = mix(deepHorizon, midCobalt, smoothstep(-0.05, 0.24, y));
    col = mix(col, brightCrown, smoothstep(0.24, 0.78, y));

    // Crisp overhead stadium softbox light strips for glossy clearcoat reflections
    if (y > 0.04) {
        vec2 skyUV = d.xz / max(y + 0.14, 0.14);
        float strip1 = (1.0 - smoothstep(0.05, 0.24, abs(skyUV.x - 0.52))) *
                       (1.0 - smoothstep(0.25, 1.9, abs(skyUV.y)));
        float strip2 = (1.0 - smoothstep(0.05, 0.22, abs(skyUV.x + 0.72))) *
                       (1.0 - smoothstep(0.25, 1.9, abs(skyUV.y - 0.15)));
        col += vec3(1.15, 1.18, 1.25) * (0.95 * strip1 + 0.65 * strip2) * smoothstep(0.12, 0.40, y);
    }

    vec3 keyDir = normalize(vec3(0.45, 0.82, 0.35));
    float keySpec = pow(max(dot(d, keyDir), 0.0), 64.0);
    col += vec3(1.4, 1.32, 1.18) * keySpec;
    return col;
}

float ch06_gridLine(float coord, float stepSize, float halfWidth, float fw) {
    float g = abs(fract(coord / stepSize + 0.5) - 0.5) * stepSize;
    return 1.0 - smoothstep(halfWidth, halfWidth + fw, g);
}

// Purposeful midnight-cobalt inset sports arena floor with sunny ice-white perimeter & livery stripes
vec3 ch06_arenaFloor(vec2 p, float fw, float scrollX, vec2 insetHalfSize) {
    vec2 sp = vec2(p.x + scrollX, p.y);
    float dBox = max(abs(p.x) - insetHalfSize.x, abs(p.y) - insetHalfSize.y);

    // Deep midnight-cobalt inset arena core vs sunny ice-white outer architectural deck
    vec3 arenaDeep   = vec3(0.025, 0.060, 0.155);
    vec3 arenaMid    = vec3(0.045, 0.110, 0.260);
    vec3 outerWhite  = vec3(0.82, 0.88, 0.96);

    float radial = smoothstep(insetHalfSize.x * 1.15, 0.8, length(p));
    vec3 innerCol = mix(arenaDeep, arenaMid, radial * 0.65);

    // Crisp etched lane grid inside the midnight-cobalt arena
    float gxMaj = ch06_gridLine(sp.x, 1.0, 0.011, fw);
    float gzMaj = ch06_gridLine(sp.y, 1.0, 0.011, fw);
    float maj = max(gxMaj, gzMaj);
    float gxMin = ch06_gridLine(sp.x, 0.5, 0.005, fw);
    float gzMin = ch06_gridLine(sp.y, 0.5, 0.005, fw);
    float minG = max(gxMin, gzMin) * (1.0 - smoothstep(3.0, 10.0, length(p)));

    innerCol = mix(innerCol, vec3(0.08, 0.24, 0.52), minG * 0.42);
    innerCol = mix(innerCol, vec3(0.08, 0.52, 0.86), maj * 0.48);

    // Center tactical axis stripe
    float centerAxis = 1.0 - smoothstep(0.018, 0.018 + fw, abs(p.y));
    innerCol = mix(innerCol, vec3(0.06, 0.72, 0.96), centerAxis * 0.35);

    // Outer sunny ice-white architectural perimeter with clean navy expansion joints
    float oGrid = max(ch06_gridLine(sp.x, 2.0, 0.014, fw), ch06_gridLine(sp.y, 2.0, 0.014, fw));
    vec3 outerCol = mix(outerWhite, vec3(0.20, 0.32, 0.52), oGrid * 0.28);

    // Blend inset arena -> brushed steel curb -> tangerine/cobalt team livery stripe -> white perimeter
    float isOuter = smoothstep(-fw, fw, dBox);
    vec3 col = mix(innerCol, outerCol, isOuter);

    // Brushed steel lip at dBox = 0
    float steelLip = 1.0 - smoothstep(0.065, 0.065 + fw, abs(dBox));
    col = mix(col, vec3(0.58, 0.66, 0.78), steelLip);

    // Saturated Rocket League tangerine accent stripe just inside the steel lip
    float tangStripe = 1.0 - smoothstep(0.045, 0.045 + fw, abs(dBox + 0.16));
    col = mix(col, vec3(0.96, 0.34, 0.03), tangStripe * 0.95);

    // Saturated cobalt accent stripe just outside the steel lip
    float cobStripe = 1.0 - smoothstep(0.055, 0.055 + fw, abs(dBox - 0.17));
    col = mix(col, vec3(0.04, 0.32, 0.92), cobStripe * 0.92);

    return col;
}

vec3 ch06_shade(vec3 p, vec3 n, vec3 rd, float matId, float ao, float sha, vec3 overrideAlbedo, float emissive) {
    vec3 V = normalize(-rd);
    vec3 L1 = normalize(vec3(0.45, 0.82, 0.35));
    vec3 L2 = normalize(vec3(-0.65, 0.42, -0.55));
    vec3 R = reflect(rd, n);

    vec3 albedo = overrideAlbedo;
    float metal = 0.0;
    float rough = 0.34;
    float clearcoat = 0.0;

    if (matId < 1.5) {
        // ARENA FLOOR
        rough = 0.32;
        clearcoat = 0.28;
    } else if (matId < 2.5) {
        // WHITE sunny architectural ceramic/enamel
        albedo = vec3(0.90, 0.94, 0.99);
        rough = 0.22;
        clearcoat = 0.45;
    } else if (matId < 3.5) {
        // DEEP MIDNIGHT NAVY anodized aluminum
        albedo = vec3(0.022, 0.052, 0.135);
        metal = 0.68;
        rough = 0.26;
        clearcoat = 0.42;
    } else if (matId < 4.5) {
        // SATURATED ROCKET LEAGUE COBALT enamel
        albedo = vec3(0.02, 0.24, 0.92);
        metal = 0.12;
        rough = 0.16;
        clearcoat = 0.95;
    } else if (matId < 5.5) {
        // ELECTRIC CYAN energy / enamel
        albedo = vec3(0.02, 0.84, 1.00);
        metal = 0.08;
        rough = 0.14;
        clearcoat = 0.85;
    } else if (matId < 6.5) {
        // SATURATED ROCKET LEAGUE TANGERINE-ORANGE enamel
        albedo = vec3(1.00, 0.30, 0.015);
        metal = 0.10;
        rough = 0.16;
        clearcoat = 0.95;
    } else {
        // BRUSHED STEEL precision rail
        albedo = vec3(0.68, 0.75, 0.85);
        metal = 0.88;
        rough = 0.20;
        clearcoat = 0.30;
    }

    float ndl1 = max(dot(n, L1), 0.0);
    float ndl2 = max(dot(n, L2), 0.0);
    float ndv  = max(dot(n, V), 0.0);

    // Crisp deep midnight-navy contact shadows (#060E20 - #0B1933)
    vec3 shadowCol = mix(vec3(0.025, 0.055, 0.145), vec3(1.0), sha);
    vec3 keyLight  = vec3(1.38, 1.32, 1.24) * ndl1 * shadowCol;
    vec3 fillLight = vec3(0.22, 0.42, 0.82) * ndl2 * (0.35 + 0.65 * ao);

    // Deep directional hemisphere ambient (no white washout)
    vec3 hemi = mix(vec3(0.03, 0.06, 0.15), vec3(0.30, 0.44, 0.68), 0.5 + 0.5 * n.y);
    vec3 diffuse = albedo * (1.0 - metal * 0.78) * (keyLight + fillLight * 0.45 + hemi * 0.55 * ao);

    // Controlled metallic/dielectric specular
    vec3 H1 = normalize(L1 + V);
    float specExp = mix(200.0, 18.0, rough * rough);
    float spec1 = pow(max(dot(n, H1), 0.0), specExp) * (0.25 + 0.75 * sha);
    vec3 F0 = mix(vec3(0.04), albedo, metal);
    float fres = pow(clamp(1.0 - ndv, 0.0, 1.0), 5.0);
    vec3 F = F0 + (1.0 - F0) * fres;

    vec3 envRefl = ch06_env(R);
    vec3 specCol = F * (spec1 * vec3(1.35, 1.30, 1.22) + envRefl * (0.16 + 0.36 * metal) * (0.30 + 0.70 * ao));

    // Crisp glossy clearcoat highlight (keeps base hue deeply saturated)
    float ccSpec = pow(max(dot(n, H1), 0.0), 240.0) * (0.20 + 0.80 * sha);
    float ccFres = 0.03 + 0.97 * fres;
    vec3 coatCol = clearcoat * (ccSpec * 1.15 + envRefl * ccFres * 0.42 * (0.35 + 0.65 * ao));

    // Sharp rim backlight for sculptural silhouette separation
    float rim = pow(clamp(1.0 - ndv, 0.0, 1.0), 3.4) * smoothstep(-0.2, 0.75, n.y);
    vec3 rimCol = mix(vec3(0.18, 0.65, 1.0), albedo * 1.5, 0.40) * rim * (0.20 + 0.28 * metal) * ao;

    return diffuse + specCol + coatCol + rimCol + albedo * emissive;
}

vec3 ch06_tonemap(vec3 x) {
    x = max(x, vec3(0.0));
    float a = 2.51;
    float b = 0.03;
    float c = 2.43;
    float d = 0.59;
    float e = 0.14;
    vec3 mapped = clamp((x * (a * x + b)) / max(x * (c * x + d) + e, vec3(1e-5)), 0.0, 1.0);
    return pow(mapped, vec3(1.0 / 2.2));
}

mat3 ch06_cameraMatrix(vec3 ro, vec3 ta) {
    vec3 cw = normalize(ta - ro);
    vec3 cu = normalize(cross(cw, vec3(0.0, 1.0, 0.0)));
    vec3 cv = cross(cu, cw);
    return mat3(cu, cv, cw);
}


vec2 ch06_map(vec3 p) {
    float mach = clamp(uParam, 0.0, 1.4);
    float cWave = 1.65;
    float vSrc = mach * cWave;
    vec2 res = vec2(1e5, 0.0);

    // Sleek magnetic monorail track along z = 0 with glowing cobalt edge trim
    float railBase = ch06_sdBox(p - vec3(0.0, 0.08, 0.0), vec3(18.0, 0.08, 0.28));
    float railTop  = ch06_sdBox(p - vec3(0.0, 0.18, 0.0), vec3(18.0, 0.032, 0.10));
    res = ch06_opU(res, vec2(railBase, ch06_MAT_NAVY));
    res = ch06_opU(res, vec2(railTop, ch06_MAT_STEEL));

    // Aerodynamic Tangerine & Cobalt Emitter Pod centered at (0, 0.58, 0) (Lipschitz-safe)
    vec3 ep = p - vec3(0.0, 0.58, 0.0);
    vec3 sp = vec3(ep.x * 0.52, ep.y, ep.z);
    float hull   = (length(sp) - 0.34) * 0.72;
    float fins   = ch06_sdRoundBox(vec3(ep.x + 0.14, ep.y + 0.02, abs(ep.z) - 0.28), vec3(0.32, 0.04, 0.22), 0.015);
    float beacon = ch06_sdTorusY(ep - vec3(0.02, 0.30, 0.0), vec2(0.16, 0.046));
    float strut  = ch06_sdRoundBox(p - vec3(0.0, 0.31, 0.0), vec3(0.28, 0.15, 0.08), 0.02);

    res = ch06_opU(res, vec2(hull, ch06_MAT_TANGERINE));
    res = ch06_opU(res, vec2(fins, ch06_MAT_COBALT));
    res = ch06_opU(res, vec2(beacon, ch06_MAT_CYAN));
    res = ch06_opU(res, vec2(strut, ch06_MAT_NAVY));

    // Scrolling stationary observer microphone pylons along z = ±2.20 (continuous, no skip artifacts)
    float scrollX = vSrc * uTime;
    float tile = 5.0;
    float wx = p.x + scrollX;
    float id = floor(wx / tile + 0.5);
    float lx = wx - id * tile;
    vec3 pp = vec3(lx, p.y, abs(p.z) - 2.20);
    float pylonBase = ch06_sdCylinderY(pp - vec3(0.0, 0.08, 0.0), 0.18, 0.08);
    float pylon     = ch06_sdCylinderY(pp - vec3(0.0, 0.48, 0.0), 0.075, 0.48);
    float micHead   = length(pp - vec3(0.0, 1.02, 0.0)) - 0.135;
    res = ch06_opU(res, vec2(min(pylonBase, pylon), ch06_MAT_NAVY));
    float ahead = (p.x > 0.0) ? ch06_MAT_CYAN : ch06_MAT_TANGERINE;
    res = ch06_opU(res, vec2(micHead, ahead));

    return res;
}

vec3 ch06_calcNormal(vec3 p) {
    const float h = 0.002;
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * ch06_map(p + k.xyy * h).x +
        k.yyx * ch06_map(p + k.yyx * h).x +
        k.yxy * ch06_map(p + k.yxy * h).x +
        k.xxx * ch06_map(p + k.xxx * h).x
    );
}

float ch06_softShadow(vec3 ro, vec3 rd, float mint, float maxt) {
    float res = 1.0;
    float t = mint;
    for (int i = 0; i < 28; i++) {
        float h = ch06_map(ro + rd * t).x;
        res = min(res, 11.0 * h / max(t, 0.001));
        t += clamp(h, 0.03, 0.35);
        if (res < 0.01 || t > maxt) break;
    }
    return clamp(res, 0.0, 1.0);
}

float ch06_calcAO(vec3 pos, vec3 nor) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 4; i++) {
        float h = 0.03 + 0.14 * float(i);
        float d = ch06_map(pos + h * nor).x;
        occ += (h - d) * sca;
        sca *= 0.72;
    }
    return clamp(1.0 - 2.0 * occ, 0.0, 1.0);
}

// Exact retarded-time Doppler wavefront rings & Mach shock cone (high-contrast bright core + halo)
vec4 ch06_l4_wavefronts(vec2 xz, float mach, float fw) {
    float cWave = 1.65;
    float vSrc = mach * cWave;
    float period = 0.42;
    float phase = mod(uTime, period);

    vec3 accCol = vec3(0.0);
    float accAlpha = 0.0;

    for (int i = 0; i < 10; i++) {
        float age = phase + float(i) * period;
        float cx = -vSrc * age;
        float R  = cWave * age;
        vec2 dv = xz - vec2(cx, 0.0);
        float dist = length(dv);
        float ringD = abs(dist - R);

        float fade = (1.0 - smoothstep(0.30, 4.2, age)) * smoothstep(0.02, 0.15, age);
        float core = smoothstep(0.048 + fw, 0.012, ringD) * fade;
        float halo = smoothstep(0.18 + fw, 0.02, ringD) * fade * 0.42;
        float strength = core + halo;

        if (strength > 0.001) {
            float cosA = dv.x / max(dist, 0.001);
            float shift = clamp(0.5 + 0.5 * cosA * clamp(mach, 0.25, 1.0), 0.0, 1.0);
            vec3 cBack  = vec3(1.00, 0.34, 0.03);
            vec3 cMid   = vec3(0.06, 0.46, 1.00);
            vec3 cFront = vec3(0.05, 0.96, 1.00);
            vec3 rCol = (shift < 0.5)
                ? mix(cBack, cMid, shift * 2.0)
                : mix(cMid, cFront, (shift - 0.5) * 2.0);

            accCol += rCol * (core * 1.85 + halo * 0.75) + vec3(0.85, 0.96, 1.0) * core * 0.45;
            accAlpha = clamp(accAlpha + core * 0.88 + halo * 0.35, 0.0, 0.98);
        }
    }

    // Razor-sharp supersonic Mach shock cone when mach >= 1.0 (sin(theta) = 1 / mach)
    if (mach > 0.98 && xz.x <= 0.18) {
        float sinT = 1.0 / max(mach, 1.0);
        float cosT = sqrt(max(1.0 - sinT * sinT, 0.0));
        vec2 rayDir = vec2(-cosT, sinT);
        vec2 q = vec2(xz.x, abs(xz.y));
        float proj = max(dot(q, rayDir), 0.0);
        float coneD = length(q - rayDir * proj);
        float coneFade = (1.0 - smoothstep(0.4, 7.2, proj)) * smoothstep(0.98, 1.04, mach);
        float coneCore = smoothstep(0.065 + fw, 0.010, coneD) * coneFade;
        float coneHalo = smoothstep(0.26 + fw, 0.02, coneD) * coneFade * 0.50;
        accCol += vec3(0.15, 0.96, 1.0) * (coneCore * 2.4 + coneHalo * 0.9) + vec3(1.0) * coneCore * 0.65;
        accAlpha = clamp(accAlpha + coneCore * 0.95 + coneHalo * 0.45, 0.0, 0.99);
    }

    return vec4(accCol, accAlpha);
}

vec3 study(vec2 fragCoord) {
    float scale = max(min(uResolution.x, uResolution.y), 1.0);
    vec2 uv = (fragCoord - 0.5 * uResolution) / scale;

    float mach = clamp(uParam, 0.0, 1.4);
    float cWave = 1.65;
    float scrollX = mach * cWave * uTime;

    // Closer high-oblique Voidlight tracking camera over supersonic arena
    float yaw = 0.38 + uYaw;
    vec3 ta = vec3(-0.45, 0.45, 0.0);
    vec3 ro = ta + vec3(sin(yaw) * 6.05, 4.45, cos(yaw) * 6.05);
    mat3 ca = ch06_cameraMatrix(ro, ta);
    vec3 rd = normalize(ca * vec3(uv, 1.24));

    vec3 col = ch06_env(rd);
    float tBest = 50.0;
    float matId = 0.0;

    if (rd.y < -1e-4) {
        float tf = -ro.y / rd.y;
        if (tf > 0.0 && tf < tBest) {
            tBest = tf;
            matId = ch06_MAT_FLOOR;
        }
    }

    vec2 bb = ch06_iBox(ro, rd, vec3(-14.0, 0.0, -2.75), vec3(14.0, 1.35, 2.75));
    if (bb.y > max(bb.x, 0.0)) {
        float t = max(bb.x, 0.01);
        float tEnd = min(bb.y, tBest);
        for (int i = 0; i < 80; i++) {
            vec3 p = ro + rd * t;
            vec2 h = ch06_map(p);
            if (h.x < 0.0016) {
                tBest = t;
                matId = h.y;
                break;
            }
            t += max(0.004, h.x * 0.78);
            if (t > tEnd) break;
        }
    }

    if (matId > 0.5) {
        vec3 p = ro + rd * tBest;
        float fw = max(0.002, tBest * 2.2 / scale);
        vec3 L1 = normalize(vec3(0.45, 0.82, 0.35));
        vec3 n = (matId < 1.5) ? vec3(0.0, 1.0, 0.0) : ch06_calcNormal(p);
        float ao = ch06_calcAO(p, n);
        float sha = ch06_softShadow(p + n * 0.014, L1, 0.03, 9.0);

        vec3 alb = vec3(0.9);
        float emis = 0.0;

        if (matId < 1.5) {
            // Wide midnight-cobalt supersonic runway inset with sunny ice-white stadium curbing
            alb = ch06_arenaFloor(p.xz, fw, scrollX, vec2(24.0, 3.65));
            // Subtle luminous floor reflection of acoustic wavefronts
            vec4 wfFloor = ch06_l4_wavefronts(p.xz, mach, fw);
            alb += wfFloor.rgb * 0.28;
        } else if (matId > 4.5 && matId < 5.5) {
            emis = 1.10;
        }

        col = ch06_shade(p, n, rd, matId, ao, sha, alb, emis);
    }

    // Elevated glowing 3D Doppler wavefront shells on emitter plane (y = 0.56)
    if (abs(rd.y) > 1e-4) {
        float ty = (0.56 - ro.y) / rd.y;
        if (ty > 0.0 && ty < tBest) {
            vec3 py = ro + rd * ty;
            if (length(py.xz) < 9.5) {
                float fw = max(0.003, ty * 2.4 / scale);
                vec4 wf = ch06_l4_wavefronts(py.xz, mach, fw);
                float edgeFade = (1.0 - smoothstep(6.2, 9.5, length(py.xz)));
                float a = wf.a * edgeFade;
                col = mix(col, wf.rgb, clamp(a * 0.88, 0.0, 0.94));
            }
        }
    }

    return ch06_tonemap(col);
}

void main() {
    // Keep the full apparatus in frame in a narrow viewport.
    vec2 center = 0.5 * uResolution;
    float fit = max(1.0, 1.60 * uResolution.y / uResolution.x);
    outColor = vec4(study((gl_FragCoord.xy - center) * fit + center), 1.0);
}
