#version 300 es
// Kinetic Atlas | 01 | Uniform motion
// Doubling the sled’s speed doubles the distance between its half-second marks.
// Δx = v Δt
// uParam: Sled speed (m/s), default 4, range 2 to 10.
// uResolution: framebuffer size in pixels. uTime: elapsed seconds. uYaw: camera offset in radians.
// Sources and notices: https://github.com/gokayfem/kinetic-atlas/tree/main/licenses

precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime, uParam, uYaw;
out vec4 outColor;

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: intersect ----
vec2 iBox(vec3 ro, vec3 rd, vec3 b) {
    vec3 m = 1.0 / rd;
    vec3 n = m * ro;
    vec3 k = abs(m) * b;
    vec3 t1 = -n - k;
    vec3 t2 = -n + k;
    float tN = max(max(t1.x, t1.y), t1.z);
    float tF = min(min(t2.x, t2.y), t2.z);
    if (tN > tF || tF < 0.0) return vec2(-1.0);
    return vec2(tN, tF);
}

// ---- shader-skills library: camera ----
mat3 cameraMatrix(vec3 ro, vec3 ta, float roll) {
    vec3 w = normalize(ta - ro);
    vec3 up = vec3(sin(roll), cos(roll), 0.0);
    vec3 u = normalize(cross(w, up));
    vec3 v = cross(u, w);
    return mat3(u, v, w);
}
vec3 cameraRay(mat3 cam, vec2 uv, float focal) {
    return normalize(cam * vec3(uv, focal));
}

// ---- shader-skills library: color ----
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader-skills library: tonemap ----
vec3 tonemapNeutral(vec3 c) {
    const float startCompression = 0.76;
    const float desaturation = 0.15;
    c = max(c, 0.0);
    float x = min(c.r, min(c.g, c.b));
    float offset = x < 0.08 ? x - 6.25 * x * x : 0.04;
    c -= offset;
    float peak = max(c.r, max(c.g, c.b));
    if (peak < startCompression) return c;
    const float d = 1.0 - startCompression;
    float newPeak = 1.0 - d * d / (peak + d - startCompression);
    c *= newPeak / peak;
    float g = 1.0 - 1.0 / (desaturation * (peak - newPeak) + 1.0);
    return mix(c, vec3(newPeak), g);
}

// ---- shader ----

// The camera travels at the sled's speed. All geometry lives in its moving reference frame.
// The paint, sensors and half-second timing stencils live in the laboratory frame.
const vec3 bluePaint=vec3(.009,.098,.74), orangePaint=vec3(1.0,.19,.014);
const vec3 ceramic=vec3(.79,.84,.91), graphite=vec3(.026,.039,.065);
float sledBox(vec3 p,vec3 b,float r){
    vec3 v=abs(p)-b+r;
    return length(max(v,0.))+min(max(v.x,max(v.y,v.z)),0.)-r;
}
vec2 nearestPart(vec2 a,float d,float id){return d<a.x?vec2(d,id):a;}
float axle(vec3 p,float rad,float len){return max(length(p.xy)-rad,abs(p.z)-len);}
vec2 sled(vec3 p){
    vec3 q=p;q.z=abs(q.z);
    // Monocoque tapers toward the nose. Two cut planes define the hood and sill.
    vec3 b=q-vec3(0.,.62,0.);
    b.z+=.18*max(b.x-.08,0.);
    float hull=sledBox(b,vec3(2.35,.32,.80),.18);
    hull=max(hull,.94*b.y+.16*b.x-.38);
    vec2 h=vec2(hull,1.);
    vec3 canopy=p-vec3(-.24,.93,0.);
    float shell=(length(canopy/vec3(1.14,.53,.64))-1.)*.53;
    h=nearestPart(h,shell,2.);
    // The canopy glazing sits within a thin cobalt frame.
    float glass=max(shell-.012,max(abs(canopy.z)-.575,abs(canopy.x+.02)-.97));
    glass=max(glass,.035-abs(canopy.x+.42));
    h=nearestPart(h,glass,3.);
    // Low aero fenders leave the centre of the tire and brake visible.
    vec3 arch=q-vec3(0.,.40,1.00);arch.x=abs(arch.x)-1.43;
    float fairing=max(abs(length(arch.xy)-.435)-.060,abs(arch.z)-.215);
    fairing=max(fairing,-arch.y+.09);
    h=nearestPart(h,fairing,1.);
    vec3 runner=q-vec3(.06,.33,.88);
    float pod=sledBox(runner,vec3(2.27,.20,.29),.13);
    pod=max(pod,runner.x+.55*runner.y+.60*runner.z-2.24);
    h=nearestPart(h,pod,4.);
    h=nearestPart(h,sledBox(q-vec3(.24,.405,1.12),vec3(1.8,.029,.035),.02),6.);
    // Carbon intake throat and the visible split vanes on each shoulder.
    h=nearestPart(h,sledBox(q-vec3(-.10,.69,.777),vec3(.73,.16,.089),.07),5.);
    vec3 fin=q-vec3(-.12,.70,.864);
    fin.x+=.45*fin.y;
    float fins=max(sledBox(vec3(mod(fin.x+.10,.20)-.10,fin.y,fin.z),vec3(.021,.115,.034),.012),abs(fin.x)-.56);
    h=nearestPart(h,fins,7.);
    vec3 nose=q-vec3(2.02,.42,0.);
    nose.z+=max(nose.x,0.)*.62;
    h=nearestPart(h,sledBox(nose,vec3(.49,.061,.93),.046),5.);
    vec3 wheel=q-vec3(0.,.40,1.);
    wheel.x=abs(wheel.x)-1.43;
    h=nearestPart(h,axle(wheel,.377,.235)-.021,5.);
    h=nearestPart(h,axle(wheel,.27,.256)-.012,7.);
    h=nearestPart(h,axle(wheel,.11,.273)-.012,4.);
    // Levitating spoiler profile, twin struts and end plates.
    h=nearestPart(h,sledBox(q-vec3(-1.77,1.026,.50),vec3(.10,.36,.065),.032),5.);
    vec3 wing=q-vec3(-1.87,1.34,0.);wing.y-=.12*wing.x;
    h=nearestPart(h,sledBox(wing,vec3(.34,.055,1.22),.036),4.);
    h=nearestPart(h,sledBox(q-vec3(-1.89,1.36,1.19),vec3(.32,.10,.032),.025),1.);
    h=nearestPart(h,sledBox(q-vec3(1.72,.64,.67),vec3(.39,.048,.043),.031),6.);
    return h;
}
vec3 sledNormal(vec3 p){
    vec2 e=vec2(.0014,0.);
    return normalize(vec3(sled(p+e.xyy).x-sled(p-e.xyy).x,
                          sled(p+e.yxy).x-sled(p-e.yxy).x,
                          sled(p+e.yyx).x-sled(p-e.yyx).x));
}
vec3 lightHall(vec3 r,vec3 p){
    vec3 t=normalize(r+.05*p);
    float horizon=smoothstep(-.1,.5,t.y);
    vec3 c=mix(vec3(.065,.11,.21),vec3(.51,.69,.96),horizon);
    float window=smoothstep(.14,.19,t.y)*(1.-smoothstep(.82,.91,t.y));
    float beam=abs(fract(atan(t.z,t.x+.00001)*2.5+.1)-.5);
    c+=window*(vec3(.81,.90,1.15)+vec3(1.3)*smoothstep(.34,.42,beam));
    c+=vec3(2.4,1.64,.73)*exp(-24.*pow(abs(t.y-.22),2.)-12.*pow(abs(t.z+.58),2.));
    return c;
}
float ink(float d,float px){return 1.-smoothstep(-px,px,d);}
float band(float x,float mid,float halfWidth,float px){return ink(abs(x-mid)-halfWidth,px);}
float repeatLine(float x,float spacing){return abs(mod(x+.5*spacing,spacing)-.5*spacing);}
float fieldNoise(vec2 p){
    uvec2 v=uvec2(ivec2(floor(p)));uint h=v.x*747796405u+v.y*2891336453u;
    h=(h^(h>>16u))*2246822519u;return float(h>>8u)*(1./16777216.);
}
vec3 track(vec3 p,vec3 rd,float shift,float px){
    vec2 w=vec2(p.x+shift,p.z);
    float z=abs(w.y),pix=clamp(px,.002,.15);
    float side=smoothstep(2.70-pix,2.70+pix,z);
    vec3 c=mix(vec3(.108,.167,.23),ceramic,side);
    float apron=smoothstep(3.50,3.55,z)*(1.-smoothstep(4.92,4.98,z));
    c=mix(c,mix(bluePaint,vec3(.017,.062,.23),.22),apron);
    // Six-metre composite floor panels and narrow caulk reveals.
    float panel=min(repeatLine(w.x+floor((w.y+1.35)/2.7)*1.5,6.),repeatLine(w.y+1.35,2.7));
    c*=mix(.50,1.,smoothstep(.009-pix,.022+pix,panel));
    c*=.965+.036*fieldNoise(w*114.)+.014*sin(w.x*145.);
    c=mix(c,graphite,band(z,3.15,.30,pix));
    float hazard=step(.52,fract((w.x+w.y*1.3)*1.1));
    c=mix(c,mix(orangePaint,ceramic,hazard),band(z,3.15,.20,pix)*.93);
    c=mix(c,bluePaint,band(z,2.37,.155,pix));
    c=mix(c,ceramic,band(z,2.06,.035,pix));
    c=mix(c,vec3(.09,.14,.20),band(z,.97,.15,pix)*.58);
    c=mix(c,ceramic,band(z,.97,.023,pix));
    // A fixed steel rule. Major ticks are metres, minor ticks are 20 cm.
    float ruler=band(z,1.82,.07,pix)*ink(repeatLine(w.x,.2)-.013,pix)
               +band(z,1.72,.15,pix)*ink(repeatLine(w.x,1.)-.022,pix);
    c=mix(c,ceramic,clamp(ruler,0.,1.));
    // Each orange twin mark is a position measured at an exact half-second tick.
    float spacing=.5*uParam;
    float sampled=floor(uTime*2.)*spacing;
    float prior=step(w.x,sampled+.13)*step(-.15,w.x);
    float dist=repeatLine(w.x,spacing);
    float sampleInk=prior*ink(dist-.052,pix)*band(z,1.39,.22,pix);
    c=mix(c,orangePaint*1.25,sampleInk);
    float chevron=ink(abs(mod(w.x-.84*z+1.5,3.)-1.5)-.11,pix)*band(z,4.35,.57,pix);
    c=mix(c,ceramic,chevron*.85);
    // Countersunk fasteners in the rear ceramic walkway.
    vec2 stud=vec2(repeatLine(w.x,1.5),repeatLine(z-3.64,1.4));
    c=mix(c,graphite,side*.75*ink(length(stud)-.036,pix));
    // Cut-glass timing gates cast real, short shadows across their footings.
    vec2 gateShadow=vec2(repeatLine(w.x-.23,6.),min(abs(w.y-2.82),abs(w.y+2.51)));
    c*=1.-.41*exp(-14.*gateShadow.x-4.*gateShadow.y);
    // Sun passes through widely spaced truss bays above the arena.
    float roof=repeatLine(w.x-.46*w.y,18.);
    float sun=1.-smoothstep(.14,.34,abs(roof-2.00));
    c*=mix(vec3(1.),vec3(.69,.78,.91),sun);
    float fine=fieldNoise(floor(w*vec2(5.,126.)));
    float rubber=band(z,.98,.25,pix)*(.52+.48*fine);
    c*=1.-.27*rubber;
    float under=exp(-.63*pow(abs(p.x/2.25),4.)-.85*pow(abs(p.z/1.14),4.));
    vec2 shadow=p.xz-vec2(.45,.48);
    float castShadow=exp(-.7*pow(abs(shadow.x/2.25),4.)-.75*pow(abs(shadow.y/1.02),4.));
    c*=1.-.42*under;
    c*=mix(vec3(1.),vec3(.35,.43,.56),castShadow*.88);
    return c*(.86+.14*smoothstep(-4.,2.,w.y));
}
vec3 podium(vec3 ro,vec3 rd,float shift,float px,inout float hit){
    vec3 color=vec3(.70,.80,.97);
    // Sloped grandstand is observed edge-on beyond the track.
    float den=rd.y+.49*rd.z;
    float t=-(ro.y+.49*(ro.z+6.))/den;
    if(t>0.&&t<hit&&ro.z+t*rd.z< -6.){
        hit=t;vec3 p=ro+t*rd;
        float row=(-6.-p.z)*1.18,seat=fract((p.x+shift)*1.54+floor(row)*.5);
        float groove=smoothstep(.05,.12,fract(row))*(1.-smoothstep(.79,1.,fract(row)));
        float chair=smoothstep(.03,.13,seat)*(1.-smoothstep(.86,1.,seat));
        color=mix(graphite,mix(bluePaint*.93,ceramic,.1+.12*fieldNoise(vec2(floor((p.x+shift)*1.54),floor(row)))),groove*chair);
        color=mix(color,ceramic,1.-smoothstep(.35,.52,repeatLine(p.x+shift-.32*row,11.)));
        color=mix(color,vec3(.65,.77,.91),.22+.48*smoothstep(15.,75.,t));
    }
    float wall=(-5.75-ro.z)/rd.z;
    if(wall>0.&&wall<hit){
        vec3 p=ro+wall*rd;
        if(p.y>=0.&&p.y<1.14){
            hit=wall;float x=p.x+shift;
            color=mix(ceramic,bluePaint,smoothstep(.74,.77,p.y));
            color=mix(color,orangePaint,band(p.y,.24,.037,px));
            float edge=repeatLine(x+.22*p.y,3.);
            color*=mix(.32,1.,smoothstep(.012,.035,edge));
            color*=.72+.22*p.y;
        }
    }
    return color;
}
// Slotted steel timing posts, repeated in the track frame, remain stationary in the lab.
vec3 gates(vec3 ro,vec3 rd,float shift,inout float depth,vec3 scene){
    for(int side=0;side<2;side++){
        float z=side==0?-2.79:2.79;
        float h=side==0?.76:.29;
        if(abs(rd.z)<.001)continue;
        float tMid=(z-ro.z)/rd.z;
        if(tMid<0.)continue;
        float x=6.*floor((ro.x+rd.x*tMid+shift)/6.+.5)-shift;
        vec3 center=vec3(x,h,z),halfSize=vec3(.105,h,.14);
        vec2 iv=iBox(ro-center,rd,halfSize);
        if(iv.x<=0.||iv.x>=depth)continue;
        depth=iv.x;vec3 p=ro+rd*depth-center,rel=abs(p)/halfSize;
        vec3 n=rel.x>rel.y&&rel.x>rel.z?vec3(sign(p.x),0.,0.):rel.y>rel.z?vec3(0.,sign(p.y),0.):vec3(0.,0.,sign(p.z));
        float y=p.y+h,iy=y/(2.*h);
        scene=mix(graphite,bluePaint,.22)*(.65+.65*max(0.,dot(n,normalize(vec3(-.5,.84,-.45)))));
        scene=mix(scene,ceramic*.86,step(.08,iy)*(1.-step(.55,iy)));
        scene=mix(scene,orangePaint,step(.56,iy)*(1.-step(.71,iy)));
        scene+=vec3(.1,.9,1.4)*band(iy,.82,.031,.006);
        float edge=smoothstep(.81,.99,min(rel.x,rel.z));scene+=vec3(.35)*edge;
    }
    return scene;
}
float badge(vec2 uv){
    // Zero and one, painted on the forward fairing.
    float ring=abs(length(vec2(max(abs(uv.x+.29)-.11,0.),max(abs(uv.y)-.19,0.)))-.09)-.043;
    float one=max(abs(uv.x-.24)-.045,abs(uv.y)-.28);
    return 1.-smoothstep(-.02,.02,min(ring,one));
}
vec3 study(vec2 fragCoord){
    vec2 screen=(2.*fragCoord-uResolution)/uResolution.y;
    float a=.50+uYaw;
    vec3 target=vec3(-.46,.37,0.);
    float radius=7.65*max(1.,1.32*uResolution.y/uResolution.x);
    vec3 ro=target+vec3(radius*sin(a),radius*.72,radius*cos(a));
    vec3 rd=cameraRay(cameraMatrix(ro,target,0.),screen,2.45);
    float shift=uTime*uParam;
    float ground=-ro.y/min(rd.y,-1.e-5);
    float hit=(rd.y<-.0001)?ground:1500.;
    float px=clamp(hit/uResolution.y*.56,.002,.1);
    vec3 c=rd.y<-.0001?track(ro+hit*rd,rd,shift,px):lightHall(rd,vec3(0.));
    float old=hit;vec3 back=podium(ro,rd,shift,px,hit);if(hit<old)c=back;
    c=gates(ro,rd,shift,hit,c);
    vec2 span=iBox(ro-vec3(0.,.75,0.),rd,vec3(2.52,.81,1.33));
    if(span.y>0.){
        float t=max(0.,span.x);vec2 part=vec2(1.);
        for(int i=0;i<80;i++){part=sled(ro+t*rd);if(part.x<.0018||t>min(hit,span.y))break;t+=max(.001,part.x*.84);}
        if(part.x<.0018 && t<hit && t<=span.y){
            vec3 p=ro+t*rd,n=sledNormal(p),refl=reflect(rd,n);float id=part.y;
            vec3 albedo=bluePaint;float metal=.30;
            if(id==3.) {albedo=vec3(.013,.037,.08);metal=.61;}
            if(id==4.) {albedo=orangePaint;metal=.21;}
            if(id==5.) {albedo=graphite*.38;metal=.13;}
            if(id==6.) {albedo=vec3(.58,.91,1.);metal=.20;}
            if(id==7.) {albedo=vec3(.41,.47,.57);metal=.88;}
            if(id==1.){
                float stripe=band(abs(p.z+.15),.15,.045,.008)+band(p.z,-.38,.023,.008);
                albedo=mix(albedo,ceramic,clamp(stripe,0.,1.)*smoothstep(.55,.76,p.y));
                float vent=band(p.x,-1.37,.36,.025)*band(abs(p.z),.55,.13,.023)*smoothstep(.38,.48,fract((p.x+.28*p.z)*9.));
                albedo=mix(albedo,graphite,vent);
                float seam=band(p.x+.17*abs(p.z),.96,.014,.006);
                albedo*=1.-.45*seam;
            }
            if(id==1.&&n.y>.45){
                vec2 hood=vec2(p.z-.20,p.x-1.55)/.46;
                albedo=mix(albedo,ceramic,badge(hood));
            }
            if(id==5.){
                float tread=sin((p.x+.62*abs(p.z))*102.+uTime*uParam*45.);
                albedo*=.82+.13*tread;
            }
            if(id==7.){
                vec2 wheel=vec2(abs(p.x)-1.43,p.y-.4);
                float spin=uTime*uParam/.398;
                float rib=cos(8.*(atan(wheel.y,wheel.x+.0001)+spin));
                float ring=length(wheel);
                albedo=mix(graphite*.44,albedo,smoothstep(-.34,.22,rib));
                albedo=mix(albedo,vec3(.67,.72,.76),band(ring,.242,.016,.002));
                albedo=mix(albedo,orangePaint,band(ring,.152,.018,.002));
            }
            vec3 ld=normalize(vec3(-.49,.84,-.45));
            float nl=max(0.,dot(n,ld)),fres=pow(1.-clamp(dot(n,-rd),0.,1.),5.);
            float ao=1.;
            for(int j=1;j<4;j++){float s=float(j)*.09;ao-=.22*clamp(1.-sled(p+n*s).x/s,0.,1.);}
            c=albedo*(1.-.73*metal)*(.31+.75*nl)*ao;
            c+=lightHall(refl,p)*mix(mix(vec3(.055),albedo,metal),vec3(.93),fres)*(.76+.24*ao);
            c+=vec3(2.4)*pow(max(dot(reflect(-ld,n),-rd),0.),86.);
            if(id==6.)c+=vec3(.40,.94,1.3);
        }
    }
    return linearToSrgb(tonemapNeutral(max(c,0.)));
}

void main() {
    // Keep the full apparatus in frame in a narrow viewport.
    vec2 center = 0.5 * uResolution;
    float fit = max(1.0, 1.60 * uResolution.y / uResolution.x);
    outColor = vec4(study((gl_FragCoord.xy - center) * fit + center), 1.0);
}
