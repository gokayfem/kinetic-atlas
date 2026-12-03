#version 300 es
// Kinetic Atlas | 28 | Two-source interference
// Moving the dippers farther apart creates more quiet bands where their waves oppose.
// Δd = mλ  (in phase),   Δd = (m + ½)λ  (opposite phase)
// uParam: Source Separation (m), default 1.8, range 0.6 to 3.6.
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


float ch06_l2_height(vec2 xz, float sep) {
    vec2 s1 = vec2(-0.5 * sep, -1.10);
    vec2 s2 = vec2( 0.5 * sep, -1.10);
    float d1 = length(xz - s1);
    float d2 = length(xz - s2);
    float k = ch06_TAU / 0.72;
    float w = 5.4;

    float w1 = sin(k * d1 - w * uTime) / sqrt(d1 + 0.34);
    float w2 = sin(k * d2 - w * uTime) / sqrt(d2 + 0.34);

    float damp = (1.0 - smoothstep(2.08, 2.58, abs(xz.x))) * (1.0 - smoothstep(1.40, 1.88, abs(xz.y)));
    return 0.105 * (w1 + w2) * damp;
}

vec3 ch06_l2_waterNormal(vec2 xz, float sep) {
    float e = 0.014;
    float hx = ch06_l2_height(xz + vec2(e, 0.0), sep) - ch06_l2_height(xz - vec2(e, 0.0), sep);
    float hz = ch06_l2_height(xz + vec2(0.0, e), sep) - ch06_l2_height(xz - vec2(0.0, e), sep);
    return normalize(vec3(-hx, 2.0 * e, -hz));
}

vec2 ch06_map(vec3 p) {
    float sep = clamp(uParam, 0.6, 3.6);
    vec2 res = vec2(1e5, 0.0);

    // Pedestal base under tank
    float base = ch06_sdRoundBox(p - vec3(0.0, 0.09, 0.0), vec3(3.10, 0.09, 2.40), 0.04);
    res = ch06_opU(res, vec2(base, ch06_MAT_NAVY));

    // Sunny ice-white ceramic outer tank walls (strictly enclosing water basin)
    float outerBox = ch06_sdRoundBox(p - vec3(0.0, 0.45, 0.0), vec3(2.88, 0.33, 2.18), 0.035);
    float innerCut = ch06_sdBox(p - vec3(0.0, 0.56, 0.0), vec3(2.60, 0.38, 1.90));
    float basin = max(outerBox, -innerCut);
    res = ch06_opU(res, vec2(basin, ch06_MAT_WHITE));

    // Brushed navy corner bumpers + cobalt accent caps
    vec3 cp = vec3(abs(p.x) - 2.82, p.y - 0.46, abs(p.z) - 2.12);
    float corner = ch06_sdRoundBox(cp, vec3(0.15, 0.36, 0.15), 0.025);
    res = ch06_opU(res, vec2(corner, ch06_MAT_NAVY));

    // Overhead dual-actuator gantry bridge at z = -1.10
    vec3 gp = vec3(abs(p.x) - 2.82, p.y - 1.06, p.z + 1.10);
    float gLeg = ch06_sdRoundBox(gp, vec3(0.10, 0.62, 0.12), 0.02);
    float gBar = ch06_sdRoundBox(p - vec3(0.0, 1.62, -1.10), vec3(2.92, 0.09, 0.12), 0.025);
    res = ch06_opU(res, vec2(min(gLeg, gBar), ch06_MAT_NAVY));

    // Synchronized tangerine dipper pistons at (±sep/2, -1.10)
    float dipY = 0.58 + 0.09 * sin(-5.4 * uTime);
    vec3 dp = vec3(abs(p.x) - 0.5 * sep, p.y, p.z + 1.10);
    float carriage = ch06_sdRoundBox(dp - vec3(0.0, 1.62, 0.0), vec3(0.18, 0.14, 0.18), 0.025);
    float piston   = ch06_sdCylinderY(dp - vec3(0.0, 0.5 * (1.55 + dipY), 0.0), 0.036, 0.5 * (1.55 - dipY));
    float dipTip   = length(dp - vec3(0.0, dipY, 0.0)) - 0.13;
    res = ch06_opU(res, vec2(carriage, ch06_MAT_COBALT));
    res = ch06_opU(res, vec2(piston, ch06_MAT_STEEL));
    res = ch06_opU(res, vec2(dipTip, ch06_MAT_TANGERINE));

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
        t += clamp(h, 0.03, 0.32);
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

vec3 study(vec2 fragCoord) {
    float scale = max(min(uResolution.x, uResolution.y), 1.0);
    vec2 uv = (fragCoord - 0.5 * uResolution) / scale;

    float sep = clamp(uParam, 0.6, 3.6);

    // Closer high-oblique 3/4 optical tank camera
    float yaw = 0.34 + uYaw;
    vec3 ta = vec3(0.0, 0.46, 0.08);
    vec3 ro = ta + vec3(sin(yaw) * 5.65, 4.45, cos(yaw) * 5.65);
    mat3 ca = ch06_cameraMatrix(ro, ta);
    vec3 rd = normalize(ca * vec3(uv, 1.28));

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

    vec2 bb = ch06_iBox(ro, rd, vec3(-3.2, 0.0, -2.5), vec3(3.2, 1.85, 2.5));
    if (bb.y > max(bb.x, 0.0)) {
        float t = max(bb.x, 0.01);
        float tEnd = min(bb.y, tBest);
        for (int i = 0; i < 72; i++) {
            vec3 p = ro + rd * t;
            vec2 h = ch06_map(p);
            if (h.x < 0.0016) {
                tBest = t;
                matId = h.y;
                break;
            }
            t += h.x * 0.85;
            if (t > tEnd) break;
        }
    }

    // Strictly bounded water heightfield inside inner tank walls (±2.58, ±1.88)
    vec2 wb = ch06_iBox(ro, rd, vec3(-2.58, 0.18, -1.88), vec3(2.58, 0.78, 1.88));
    if (wb.y > max(wb.x, 0.0)) {
        float tw = max(wb.x, 0.01);
        float twEnd = min(wb.y, tBest);
        float prevH = 0.0;
        float prevT = tw;
        bool hasPrev = false;
        for (int i = 0; i < 60; i++) {
            vec3 pw = ro + rd * tw;
            float surfY = 0.54 + ch06_l2_height(pw.xz, sep);
            float diff = pw.y - surfY;
            if (diff < 0.0) {
                if (hasPrev) {
                    float frac = clamp(prevH / max(prevH - diff, 1e-5), 0.0, 1.0);
                    tBest = mix(prevT, tw, frac);
                } else {
                    tBest = tw;
                }
                matId = ch06_MAT_WATER;
                break;
            }
            prevH = diff;
            prevT = tw;
            hasPrev = true;
            tw += max(0.016, diff * 0.52);
            if (tw > twEnd) break;
        }
    }

    if (matId > 0.5) {
        vec3 p = ro + rd * tBest;
        float fw = max(0.002, tBest * 2.2 / scale);
        vec3 L1 = normalize(vec3(0.45, 0.82, 0.35));

        if (matId > 7.5) {
            // Deep midnight-navy optical tank bed with blazing cyan caustics & sharp nodal contrast
            vec3 n = ch06_l2_waterNormal(p.xz, sep);
            float hVal = ch06_l2_height(p.xz, sep);

            vec3 refrDir = refract(rd, n, 0.75);
            float dtFloor = (0.18 - p.y) / min(refrDir.y, -0.15);
            vec2 floorXZ = p.xz + refrDir.xz * dtFloor;

            float d1 = length(p.xz - vec2(-0.5 * sep, -1.10));
            float d2 = length(p.xz - vec2( 0.5 * sep, -1.10));
            float k = ch06_TAU / 0.72;
            float interEnv = abs(cos(0.5 * k * (d1 - d2)));
            float nodalBand = (1.0 - smoothstep(0.06, 0.28, interEnv));

            // Deep midnight-navy optical floor with etched cyan-blue measurement grid
            vec3 bedCol = vec3(0.015, 0.042, 0.115);
            float bedGrid = max(ch06_gridLine(floorXZ.x, 0.5, 0.009, fw),
                                ch06_gridLine(floorXZ.y, 0.5, 0.009, fw));
            bedCol = mix(bedCol, vec3(0.06, 0.24, 0.52), bedGrid * 0.55);

            // Intense constructive caustic ribbons & glowing wave crests vs pitch-calm nodal hyperbolas
            float crest = smoothstep(0.005, 0.14, hVal);
            float caustic = pow(interEnv, 2.0) * (0.35 + 1.35 * crest);
            bedCol = mix(bedCol, vec3(0.006, 0.016, 0.050), nodalBand * 0.85);
            bedCol += vec3(0.02, 0.84, 1.00) * caustic * 1.15;
            bedCol += vec3(0.06, 0.32, 0.96) * pow(interEnv, 1.5) * 0.28;

            // Warm tangerine glow halo right around the two active dipper entry points
            float dipGlow = exp(-6.5 * d1 * d1) + exp(-6.5 * d2 * d2);
            bedCol += vec3(1.0, 0.36, 0.04) * dipGlow * 0.95;

            float sha = ch06_softShadow(p + vec3(0.0, 0.03, 0.0), L1, 0.04, 6.0);
            bedCol *= mix(vec3(0.35, 0.45, 0.65), vec3(1.0), sha);

            float ndv = max(dot(n, -rd), 0.0);
            float fres = 0.03 + 0.97 * pow(clamp(1.0 - ndv, 0.0, 1.0), 4.5);
            vec3 reflCol = ch06_env(reflect(rd, n));
            vec3 H1 = normalize(L1 - rd);
            float spec = pow(max(dot(n, H1), 0.0), 220.0) * (0.25 + 0.75 * sha);

            col = mix(bedCol, reflCol, clamp(fres * 0.62, 0.04, 0.72)) + vec3(1.35, 1.38, 1.45) * spec;
        } else {
            vec3 n = (matId < 1.5) ? vec3(0.0, 1.0, 0.0) : ch06_calcNormal(p);
            float ao = ch06_calcAO(p, n);
            float sha = ch06_softShadow(p + n * 0.014, L1, 0.03, 8.0);
            vec3 alb = (matId < 1.5) ? ch06_arenaFloor(p.xz, fw, 0.0, vec2(4.4, 3.5)) : vec3(0.9);
            if (matId > 1.5 && matId < 2.5 && p.y > 0.76) {
                float rimTick = ch06_gridLine(p.x, 0.25, 0.008, fw) + ch06_gridLine(p.z, 0.25, 0.008, fw);
                alb = mix(vec3(0.90, 0.94, 0.99), vec3(0.08, 0.22, 0.48), clamp(rimTick, 0.0, 1.0) * 0.55);
            }
            col = ch06_shade(p, n, rd, matId, ao, sha, alb, 0.0);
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
