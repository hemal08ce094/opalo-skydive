// Copyright © 2026 Hemal Modi. All rights reserved.

import Foundation
import MetalKit
import simd

/// What the stone looks like for one frame.
struct OpalLook {
    var tilt = SIMD2<Float>(0.18,-0.12)
    /// Brightness of the filament in the big piece, then the small one.
    var lit = SIMD2<Float>(0.3,0.3)
    var color = SIMD3<Float>(1,1,1)
    /// 0 keeps every opal colour, 1 is all state colour.
    var amount: Float = 0
    var gap: Float = 0
    var drain: Float = 0
    var time: Float = 0
    /// Canvas half-width in stone units. The stone itself reaches about 0.8.
    var zoom: Float = 1.7
    var lift: Float = 0
    var glow: Float = 1
    var small = false
    var samples: Float = 1

    fileprivate func packed(_ size: SIMD2<Float>) -> [SIMD4<Float>] {
        [SIMD4(size.x,size.y,tilt.x,tilt.y),SIMD4(lit.x,lit.y,amount,gap),SIMD4(color,drain),
         SIMD4(time,small ? 1 : 0,zoom,samples),SIMD4(lift,glow,0,0)]
    }
}

extension OpalLook {
    /// Seconds for one full turn.
    static let turn: Float = 14
    /// The stone spins like a model on a stand. `turn` counts full turns.
    /// It slows as it faces forward, so the logo stays readable, and hurries round the back.
    static func turned(_ turn: Float) -> SIMD2<Float> {
        let angle = (turn-turn.rounded(.down))*2 * .pi
        return [0.10+angle-0.6*sin(angle),-0.10+0.09*sin(angle)]
    }
    /// The turn at which the stone faces `yaw`, so the slow spin can pick up from where a finger left it.
    static func turn(facing yaw: Float) -> Float {
        let full = 2 * Float.pi, goal = yaw-0.10-((yaw-0.10)/full).rounded(.down)*full
        var low: Float = 0, high = full
        for _ in 0..<24 {
            let middle = (low+high)/2
            if middle-0.6*sin(middle) < goal { low = middle } else { high = middle }
        }
        return low/full
    }
    /// The same direction as `angle`, but the short way round from `now`.
    static func nearest(_ angle: Float, to now: Float) -> Float {
        angle + ((now-angle)/(2 * .pi)).rounded()*2 * .pi
    }
}

final class SkydiveGlass {
    nonisolated static func load(device: MTLDevice) async throws -> sending SkydiveGlass {
        try SkydiveGlass(device:device)
    }
    private let pipeline: MTLRenderPipelineState
    let queue: MTLCommandQueue

    init(device: MTLDevice) throws {
        let library = try device.makeLibrary(source:Self.metal,options:nil)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name:"cover")
        descriptor.fragmentFunction = library.makeFunction(name:"opal")
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        pipeline = try device.makeRenderPipelineState(descriptor:descriptor)
        guard let queue = device.makeCommandQueue() else { throw CocoaError(.coderInvalidValue) }
        self.queue = queue
    }

    func draw(_ encoder: MTLRenderCommandEncoder, look: OpalLook, size: SIMD2<Float>) {
        let values = look.packed(size)
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(values,length:values.count*MemoryLayout<SIMD4<Float>>.stride,index:0)
        encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
        encoder.endEncoding()
    }

    private static let metal = """
    #include <metal_stdlib>
    using namespace metal;
    typedef float2 vec2; typedef float3 vec3; typedef float4 vec4; typedef float2x2 mat2;
    #define INOUT(t) thread t&
    static float mod(float a,float b) { return a-b*floor(a/b); }
    struct Opal {
    vec2 R,tilt,lit; vec3 st; float amt,gap,drain,T,small,zoom,aa,lift,glow;
    """ + "\n" + opal + """
    };
    struct Edge { float4 at [[position]]; };
    vertex Edge cover(uint i [[vertex_id]]) {
        return { float4(i == 1 ? 3 : -1,i == 2 ? 3 : -1,0,1) };
    }
    fragment float4 opal(Edge e [[stage_in]],constant float4 *u [[buffer(0)]]) {
        Opal o;
        o.R = u[0].xy; o.tilt = u[0].zw; o.lit = u[1].xy; o.amt = u[1].z; o.gap = u[1].w;
        o.st = u[2].xyz; o.drain = u[2].w; o.T = u[3].x; o.small = u[3].y; o.zoom = u[3].z; o.aa = u[3].w;
        o.lift = u[4].x; o.glow = u[4].y;
        return o.paint(float2(e.at.x,o.R.y-e.at.y));
    }
    """

    private static let opal = """
    /* One opal in two pieces, each with a lit filament inside. Light leaves the filament, tints the milk and flakes,
       spills on the floor and lands on the other piece. Shared by Metal and WebGL: the wrappers supply the types. */
    #define S(a,b,x) smoothstep(a,b,x)
    mat2 rot(float a){float c=cos(a),s=sin(a);return mat2(c,-s,s,c);}
    vec3 h3(vec3 p){p=fract(p*vec3(.1031,.1030,.0973));p+=dot(p,p.yxz+33.33);return fract((p.xxy+p.yxx)*p.zyx);}
    float ns(vec3 p){vec3 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);float r=0.;
     for(int k=0;k<8;k++){vec3 o=vec3(mod(float(k),2.),mod(floor(float(k)/2.),2.),floor(float(k)/4.));vec3 w=mix(1.-f,f,o);r+=w.x*w.y*w.z*h3(i+o).x;}return r;}
    float seg(vec2 p,vec2 a,vec2 b,INOUT(float) s){vec2 e=b-a,w=p-a,q=w-e*clamp(dot(w,e)/dot(e,e),0.,1.);
     bool x=p.y>=a.y,y=p.y<b.y,z=e.x*w.y>e.y*w.x;if((x&&y&&z)||(!x&&!y&&!z))s=-s;return dot(q,q);}
    float four(vec2 p,vec2 a,vec2 b,vec2 c,vec2 d,float r){float s=1.;float m=seg(p,a,d,s);m=min(m,seg(p,b,a,s));m=min(m,seg(p,c,b,s));m=min(m,seg(p,d,c,s));return s*sqrt(m)-r;}
    float five(vec2 p,vec2 a,vec2 b,vec2 c,vec2 d,vec2 e,float r){float s=1.;float m=seg(p,a,e,s);m=min(m,seg(p,b,a,s));m=min(m,seg(p,c,b,s));m=min(m,seg(p,d,c,s));m=min(m,seg(p,e,d,s));return s*sqrt(m)-r;}
    float pillow(float d,float z,float h,float r){vec2 q=vec2(d+r,abs(z)-h+r);return min(max(q.x,q.y),0.)+length(max(q,vec2(0.)))-r;}
    float smax(float a,float b,float k){float h=max(k-abs(a-b),0.)/k;return max(a,b)+h*h*k*.25;}
    vec2 apart(){return gap*vec2(.92,-.39);}
    float big(vec2 p){return five(p,vec2(-.62,.04),vec2(-.22,.62),vec2(.27,.56),vec2(-.13,-.46),vec2(-.50,-.38),.16);}
    float little(vec2 p){return four(p-apart(),vec2(.55,.26),vec2(.71,-.10),vec2(.38,-.64),vec2(.225,-.56),.14);}
    /* Distance to the big piece, then the small one. */
    vec2 pieces(vec3 p){float dome=length(p-vec3(-.03,.03,-.78))-1.17;
     return vec2(smax(pillow(big(p.xy),p.z,.44,.34),dome,.16),smax(pillow(little(p.xy),p.z+.03,.38,.28),dome,.16));}
    float map(vec3 p){vec2 d=pieces(p);return min(d.x,d.y);}
    vec3 nrm(vec3 p){vec2 e=vec2(.0035,-.0035);return normalize(e.xyy*map(p+e.xyy)+e.yyx*map(p+e.yyx)+e.yxy*map(p+e.yxy)+e.xxx*map(p+e.xxx));}
    /* Filament ends: big piece, then small. Both lean with the cut. */
    vec3 wire(int i){if(i==0)return vec3(-.30,-.25,-.10);if(i==1)return vec3(-.27,.0,-.02);if(i==2)return vec3(-.15,.22,-.02);if(i==3)return vec3(.05,.37,-.10);
     vec3 o=vec3(apart(),0.);if(i==4)return o+vec3(.39,-.42,-.08);if(i==5)return o+vec3(.50,-.23,-.05);return o+vec3(.54,.0,-.08);}
    /* Closest approach of a ray to a piece of filament. */
    float near(vec3 p,vec3 r,vec3 a,vec3 b){vec3 u=b-a,w=p-a;float A=dot(u,u),B=dot(u,r),C=dot(u,w),D=dot(r,w);
     float s=clamp((C-B*D)/max(A-B*B,.0001),0.,1.);float t=max(B*s-D,0.);return length(w+r*t-u*s);}
    /* Where a point of the turned stone lands on screen. */
    vec2 seen(vec3 w){w.xz=w.xz*rot(tilt.x);w.yz=w.yz*rot(tilt.y);return w.xy;}
    float flat2(vec2 p,vec2 a,vec2 b){vec2 e=b-a,w=p-a;return length(w-e*clamp(dot(w,e)/dot(e,e),0.,1.));}
    vec3 spec(float h){vec3 c=clamp(.5+.72*cos(6.2832*(h+vec3(0.,.33,.67))),0.,1.);return c*c*(3.-2.*c)*vec3(1.,.86,1.08);}
    vec3 fire(vec3 q,vec3 hv,float f,float seed){
     /* Flakes keep catching light however far the stone turns. */
     hv.xy*=min(1.,.42/max(length(hv.xy),.001));hv.z=sqrt(max(1.-dot(hv.xy,hv.xy),0.));
     vec3 w=q*f+seed;w+=.55*vec3(ns(w*1.3),ns(w*1.3+7.),ns(w*1.3+13.));w.z*=.7;
     vec3 g=floor(w),u=fract(w);float a=9.,b=9.;vec3 id=vec3(0.);
     for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++)for(int k=-1;k<=1;k++){vec3 o=vec3(float(i),float(j),float(k)),c=h3(g+o);vec3 r=o+c-u;float d=dot(r,r);if(d<a){b=a;a=d;id=g+o;}else if(d<b)b=d;}
     vec3 c=h3(id+3.7);vec3 fn=normalize(vec3(c.xy*2.-1.,.9+c.z));
     float al=dot(fn,hv);float fl=pow(clamp(al,0.,1.),16.);
     float edge=S(-.02,.26,sqrt(b)-sqrt(a));
     vec2 sd=normalize(c.yz-.5);float str=.90+.10*sin(dot(q.xy,sd)*(70.+60.*c.x)+c.x*30.);
     float hue=c.y*1.05+(1.-al)*2.2+q.x*.18;
     vec3 col=mix(spec(hue),st*(.35+.9*c.y)+spec(hue)*.07,amt*(.80+.20*c.x));
     return col*fl*edge*str*(.10+1.55*S(.22,.75,c.z));}
    vec3 env(vec3 r){vec3 c=mix(vec3(.012,.016,.03),vec3(.09,.11,.16),S(-.4,1.,r.y));
     vec3 a=normalize(vec3(-.52,.66,.55));vec3 x=normalize(cross(vec3(0.,1.,0.),a)),y=cross(a,x);vec2 b=vec2(dot(r,x),dot(r,y));
     float box=S(.10,-.06,length(max(abs(b)-vec2(.20,.05),vec2(0.)))-.05)*step(0.,dot(r,a));
     return c+vec3(1.,.98,.95)*box*2.6;}
    vec3 tone(vec3 c){c=c*(2.51*c+.03)/(c*(2.43*c+.59)+.14);return pow(clamp(c,0.,1.),vec3(.80));}
    vec3 lamp(){return mix(vec3(.30,.62,1.),st,min(amt*3.,1.));}
    /* Light thrown on point p with normal n by one filament, sampled at three places. */
    float thrown(vec3 p,vec3 n,vec3 a,vec3 m,vec3 b){float e=0.;for(int i=0;i<3;i++){vec3 l=(i==0?a:i==1?m:b)-p;float d=dot(l,l);e+=max(dot(n,l)/sqrt(d)*.75+.25,0.)/(.05+d);}return e/3.;}
    /* Neon around each piece: a tight bright rim, then a wide soft spill. */
    float spill(float d){d=max(d,0.);return .50*exp(-d*13.)+.42*exp(-d*4.6);}
    /* With no state colour the opal throws its own: cyan, violet and pink, drifting slowly round the stone. */
    vec3 neon(vec2 uv){float a=.5+.5*sin(atan2(uv.y,uv.x)+T*.35+.6),b=.5+.5*sin(atan2(uv.y,uv.x)*2.+1.9-T*.22);
     vec3 own=mix(mix(vec3(.02,.70,1.),vec3(.46,.16,1.),b),vec3(1.,.10,.72),a*a);return mix(own,st*st*(1.25-.25*st),min(amt*3.,1.));}
    /* The air and the floor: no blur, only distance from each filament. */
    vec3 air(vec2 uv,vec2 cv){
     vec2 o=apart(),w2=seen(wire(2));float a=min(flat2(uv,seen(wire(0)),w2),flat2(uv,w2,seen(wire(3)))),b=flat2(uv,seen(wire(4)),seen(wire(6)));
     float g=lit.x*(.030/(a*a+.03)+.030/(a+.15))+lit.y*(.020/(b*b+.03)+.021/(b+.15));
     float fl=0.,h=-.70,dy=h-uv.y;
     if(dy>0.&&small<.5){float z=.55-dy*1.7;vec3 f=vec3(uv.x*(1.+dy*.25),h,z);
      float ia=thrown(f,vec3(0.,1.,0.),wire(0),wire(1),wire(3)),ib=thrown(f,vec3(0.,1.,0.),wire(4),wire(5),wire(6));
      float grain=.93+.14*ns(vec3(f.x*5.,f.z*7.,2.));
      /* A dull mirror of the filament in the floor. */
      float mx=uv.x+.12;float my=dy-.34;float mir=lit.x*.05/(mx*mx*1.5+my*my*5.+.16)+lit.y*.03/((uv.x-.46-o.x)*(uv.x-.46-o.x)*1.8+(dy-.30)*(dy-.30)*5.+.14);
      fl=(lit.x*ia+lit.y*ib)*.115*grain*S(0.,.62,dy)+mir*.07*S(0.,.55,dy);}
     float w=S(1.,.12,length(cv));
     return lamp()*(g*.45+fl)*w*(1.-drain);}
    /* Added after the tone curve, which would crush the faint end into a hard edge. */
    vec3 emitted(vec2 uv,vec2 cv,vec2 far){float e=pow(max(lit.x,0.),.6)*spill(far.x)+pow(max(lit.y,0.),.6)*spill(far.y)*.8;
     return neon(uv)*(1.-exp(-1.15*e))*S(1.,.35,length(cv))*(1.-drain)*glow;}
    vec4 stone(vec2 uv,vec2 cv,float px){
     vec3 ro=vec3(uv*.985,3.),rd=normalize(vec3(uv*.12,-3.));
     mat2 rx=rot(tilt.y),ry=rot(tilt.x);ro.yz=rx*ro.yz;rd.yz=rx*rd.yz;ro.xz=ry*ro.xz;rd.xz=ry*rd.xz;
     float t=1.8,d=1.,m=9.,tm=0.;
     vec2 gone=vec2(9.);
     for(int i=0;i<56;i++){vec2 e=pieces(ro+rd*t);gone=min(gone,e);d=min(e.x,e.y);if(d<m){m=d;tm=t;}if(d<.0012||t>4.4)break;t+=d*.92;}
     vec3 back=tone(air(uv,cv)*glow),beam=clamp(emitted(uv,cv,gone),0.,1.);back=1.-(1.-back)*(1.-beam);
     float cover=1.-S(.0015,.0015+px*1.6,m);
     if(cover<=0.)return vec4(back,max(back.x,max(back.y,back.z)));
     vec3 p=ro+rd*tm,n=nrm(p),v=-rd;float nv=clamp(dot(n,v),0.,1.);
     vec3 L=normalize(vec3(-.5,.75,.75));L.yz=rx*L.yz;L.xz=ry*L.xz;vec3 hv=normalize(L*.45+v);
     float side=step(0.,dot(p.xy-vec2(.335+gap*.5,.0),normalize(vec2(.96,-.40))));
     float own=mix(lit.x,lit.y,side),far=mix(lit.y,lit.x,side);
     vec3 la=lamp();
     vec3 rf=refract(rd,n,.70);
     vec3 bend=vec3(ns(p*3.1+2.),ns(p*3.1+8.),.5)-.5;vec3 pw=p+bend*.16;
     float dl=side<.5?min(near(pw,rf,wire(0),wire(1)),min(near(pw,rf,wire(1),wire(2)),near(pw,rf,wire(2),wire(3)))):min(near(pw,rf,wire(4),wire(5)),near(pw,rf,wire(5),wire(6)));
     vec3 f=vec3(0.);float thick=0.;
     for(int i=0;i<5;i++){float s=.03+float(i)*.115;vec3 q=p+rf*s;float in_=S(.0,-.03,map(q));thick+=in_;
      if(i<(small>.5?3:4))f+=fire(q,hv,(i==0?2.5:i==1?5.2:i==2?3.1:4.0)*mix(1.,.62,small),float(i)*11.3)*in_*exp(-float(i)*.42)*1.35;}
     thick/=5.;
     float cl=ns(p*2.1+vec3(4.,T*.05,0.)),cl2=ns(p*5.+9.),dif=.5+.5*dot(n,L);
     /* How much of the filament's light reaches this depth of milk. */
     float r2=dl*dl,core=exp(-r2*2600.)+exp(-r2*420.)*.16,tube=.0065/(r2+.0065),milk=.035/(r2+.06);
     vec3 deep=mix(vec3(.010,.030,.10),vec3(.045,.020,.12),cl);deep=mix(deep,la*la*.05,amt);
     float mk=S(.35,1.05,cl*.62+cl2*.16+(1.-thick)*.75+dif*.10);
     vec3 mc=mix(mix(vec3(.30,.48,.78),vec3(.86,.80,.90),dif),la*.60+.02,amt*.95);
     float amb=mix(1.,.42,amt)*(1.-.35*drain);
     vec3 c=mix(deep,mc*.42,mk*.55)*(.16+.80*dif*dif)*amb;
     c+=f*(amb*(.35+.75*dif)+own*(1.9*tube+1.25*milk));
     c+=la*own*(tube*1.5*(.72+.56*cl2)+milk*(.30+.45*cl));
     c+=mix(la,vec3(1.,.97,.93),.80)*core*own*7.;
     /* The neighbour's light lands on the side that faces it. */
     float ex=side<.5?thrown(p,n,wire(4),wire(5),wire(6)):thrown(p,n,wire(0),wire(1),wire(3));
     c+=la*far*ex*(.05+.10*pow(1.-nv,1.5))*(1.+1.5*dot(f,vec3(.33)));
     float veil=S(.30,.80,ns(p*1.6+vec3(1.,3.,T*.04)));
     c=mix(c,mix(vec3(.42,.62,1.),la*.8,amt*.95)*(.10+.32*dif*dif)*amb,(.06+.22*veil)*(1.-.4*thick)*(1.-.6*milk*own));
     float gy=dot(c,vec3(.3,.55,.15));c=mix(c,vec3(gy)*vec3(.62,.66,.72)*1.5,drain*.90);
     float F=.035+.965*pow(1.-nv,5.);vec3 r=reflect(rd,n);vec3 rw=r;rw.xz=rw.xz*ry;rw.yz=rw.yz*rx;
     c+=env(rw)*(F+.07)*(1.-.35*drain);
     c+=mix(vec3(.55,.78,1.),la,amt)*pow(1.-nv,2.4)*(.16+.30*own)*(1.-.75*drain);
     c=tone(c);{float l=dot(c,vec3(.3,.59,.11));c=clamp(mix(vec3(l),c,1.16+.22*amt),0.,1.);}
     c=mix(back,c,cover);float a=max(cover,max(back.x,max(back.y,back.z)));return vec4(c,a);}
    /* px is a pixel's width in stone units. The dither hides banding in the long falloff. */
    vec4 paint(vec2 at){float half_=.5*min(R.x,R.y),px=zoom/half_;vec4 a=vec4(0.);
     for(int i=0;i<3;i++)for(int j=0;j<3;j++){if(float(i)>=aa||float(j)>=aa)continue;vec2 o=(vec2(float(i),float(j))+.5)/aa-.5;vec2 cv=(at+o-.5*R)/half_;a+=stone(cv*zoom-vec2(0.,lift),cv,px/aa);}
     a/=aa*aa;float n=(fract(52.9829189*fract(dot(floor(at),vec2(.06711056,.00583715))))-.5)/255.;
     if(a.w>.004)a=clamp(a+vec4(vec3(n),n),0.,1.);return vec4(min(a.xyz,vec3(a.w)),a.w);}
    """
}
