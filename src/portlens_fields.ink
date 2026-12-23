module StudioLensFields;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "rig.ink" as r;
import "portlens_area.ink" as area;
import "geometry_math.ink" as g;

// Bounded optical-depth map. The host supplies density samples in ray
// order. Match Float32Array rounding on every coefficient update.
record Cone {axes:r.Matrix,tangent:f64,}
pub fn cone(forward:r.Point,angle:f64)->Cone {
    let seed=if g.abs(forward.y)<0.98f64 {r.point(0f64,1f64,0f64)} else {r.point(0f64,0f64,1f64)};
    let right=area.unit(r.cross(seed,forward));
    return Cone{axes:r.axes(right,r.cross(forward,right),forward),tangent:m.tan(angle*3.141592653589793f64/180f64)};
}
record Interval {ray:r.Point,entry:f64,depth:f64,}
pub fn interval(c:Cone,at:r.Point,a:r.Point,b:r.Point,col:f64,row:f64,res:f64,radius:f64)->Interval {
    let u=(2f64*col/res-1f64)*c.tangent;
    let v=(2f64*row/res-1f64)*c.tangent;
    let ray=area.unit(r.add(r.add(c.axes.z,r.scale(c.axes.x,u)),r.scale(c.axes.y,v)));
    let span=area.intersection(at,ray,a,b,radius);
    return Interval{ray:ray,entry:span.lo,depth:if span.hit {span.hi-span.lo} else {0f64}};
}
pub fn positions(at:r.Point,span:Interval,samples:f64)->List<r.Point> {
    let step=span.depth/samples;
    var points:Buffer<r.Point>=Buffer.empty();
    for i in 0..128 {
        let j=f64_from_u32(i);
        if j<samples {points=points.push(area.position(at,span.ray,span.entry+(j+0.5f64)*step));}
    }
    return points.freeze();
}
pub fn weights(samples:f64,harmonics:f64)->List<f64> {
    var w:Buffer<f64>=Buffer.empty();
    for i in 0..128 {
        if f64_from_u32(i)<samples {
            for k in 0..12 {
                if f64_from_u32(k)<harmonics {
                    let f=(f64_from_u32(k)+1f64)*3.141592653589793f64;
                    w=w.push(2f64*m.cos(f*(f64_from_u32(i)+0.5f64)/samples)/f);
                }
            }
        }
    }
    return w.freeze();
}
record Profile {near:f64,inverse:f64,total:f64,coeff:List<f64>,}
pub fn profile(span:Interval,amounts:List<f64>,weights:List<f64>,count:f64)->Profile {
    var total:f64=0f64;
    for amount in amounts {total=total+amount;}
    var coeff:Buffer<f64>=Buffer.empty();
    for k in 0..12 {
        if f64_from_u32(k)<count {
            var sum:f64=0f64;
            var i:f64=f64_from_u32(k);
            for value in amounts {
                sum=m.fround(sum+weights.at_or(n.uint32(i),0f64)*value);
                i=i+count;
            }
            coeff=coeff.push(sum);
        }
    }
    return Profile{near:m.fround(span.entry),inverse:m.fround(1f64/span.depth),total:m.fround(total),coeff:coeff.freeze()};
}
record Query {index:f64,u:f64,v:f64,d:f64,}
pub fn query(c:Cone,at:r.Point,p:r.Point,res:f64)->Query {
    let delta=r.sub(p,at);
    let d=r.apply(c.axes,delta);
    let scale=1f64/(d.z*c.tangent);
    let u=(scale*d.x+1f64)*res/2f64;
    let v=(scale*d.y+1f64)*res/2f64;
    if d.z<=0f64 || u<0f64 || u>res || v<0f64 || v>res {return Query{index:-1f64,u:0f64,v:0f64,d:0f64};}
    let col=m.min(res-1f64,floor(u));
    let row=m.min(res-1f64,floor(v));
    return Query{index:row*(res+1f64)+col,u:u-col,v:v-row,d:area.magnitude(delta)};
}
fn mix(a:f64,b:f64,t:f64)->f64 {return a+(b-a)*t;}
fn depth(profile:Profile,d:f64)->f64 {
    let t=(d-profile.near)*profile.inverse;
    if t<=0f64 || profile.total==0f64 {return 0f64;}
    if t>=1f64 {return profile.total;}
    let phase=t*4096f64;
    let bin=floor(phase);
    var sum:f64=profile.total*t;
    var k:f64=1f64;
    for coefficient in profile.coeff {
        let f=k*3.141592653589793f64;
        let a=m.fround(m.sin(f*bin/4096f64));
        let b=m.fround(m.sin(f*(bin+1f64)/4096f64));
        sum=sum+coefficient*mix(a,b,phase-bin);
        k=k+1f64;
    }
    return m.max(0f64,m.min(profile.total,sum));
}
pub fn transmission(q:Query,a:Profile,b:Profile,c:Profile,d:Profile)->f64 {
    let x=mix(depth(a,q.d),depth(b,q.d),q.u);
    let y=mix(depth(c,q.d),depth(d,q.d),q.u);
    return m.exp(-mix(x,y,q.v));
}

pub fn march(step:f64,anisotropy:f64,gain:f64)->Bool {
    return step>0f64 && step<=100f64 && g.abs(anisotropy)<=0.85f64 && gain>=0f64 && gain<=64f64;
}
pub fn edge(width:f64,first:f64,next:f64)->Bool {return width>0f64 && width<=next-first+2.220446049250313e-16f64;}
pub fn band(stops:List<f64>,rim:f64,value:f64)->f64 {
    let start=stops.at_or(0,0f64);
    if !is_finite(value) || value<start {return -1f64;}
    if rim>0f64 && value<start+rim {return f64_from_u32(length(stops));}
    var i:f64=-1f64;
    for stop in stops {
        if value>=stop {i=i+1f64;}
    }
    return i;
}
pub fn shape(sample:Bool,kind:String)->f64 {
    if sample {return 0f64;}
    if kind=="path" {return 1f64;}
    if kind=="sdf" {return 2f64;}
    if kind=="terrain" {return 3f64;}
    return -1f64;
}
fn clamp(x:f64)->f64 {return m.max(0f64,m.min(1f64,x));}
pub fn color(rgb:r.Point)->r.Point {return r.point(clamp(rgb.x),clamp(rgb.y),clamp(rgb.z));}
pub fn unpack(c:f64)->r.Point {
    let bits=n.uint32(c);
    return g.divide(r.point(f64_from_u32(wrapping_shr(bits,16)&255),f64_from_u32(wrapping_shr(bits,8)&255),f64_from_u32(bits&255)),255f64);
}
record Medium {extinction:f64,tint:r.Point,}
pub fn medium(absorption:f64,scattering:f64,bounce:f64,scale:f64,tint:r.Point,reflection:r.Point)->Medium {
    let extinction=absorption+scattering+bounce;
    let rgb=if extinction==0f64 {r.zero()} else {g.divide(r.add(r.scale(tint,scattering),r.scale(reflection,bounce)),extinction)};
    return Medium{extinction:extinction*scale,tint:rgb};
}
pub fn shaft(a:r.Point,b:r.Point)->r.Point {return r.sub(b,a);}
pub fn magnitude(a:r.Point)->f64 {return m.hypot_all([a.x,a.y,a.z]);}
pub fn divide(a:r.Point,d:f64)->r.Point {return g.divide(a,d);}
pub fn dot(a:r.Point,b:r.Point)->f64 {return r.dot(a,b);}
pub fn cosine(angle:f64)->f64 {return m.cos(angle*0.017453292519943295f64);}
pub fn peak(c:r.Point)->f64 {return m.max(c.x,m.max(c.y,c.z));}

// Preserve insertion order and decide which branch owns each dynamic key.
record Key {name:String,changed:Bool,}
pub fn mergeKeys(base:List<String>,changes:List<String>)->List<Key> {
    var output:Buffer<Key>=Buffer.empty();
    for key in base {
        var found:Bool=false;
        for name in changes {if name==key {found=true;}}
        output=output.push(Key{name:key,changed:found});
    }
    for key in changes {
        var found:Bool=false;
        for name in base {if name==key {found=true;}}
        if !found {output=output.push(Key{name:key,changed:true});}
    }
    return output.freeze();
}
pub fn strategy(key:String,kind:String,nested:Bool,array:Bool)->f64 {
    if key=="lut" && kind=="colorLut" {return 1f64;}
    if key=="stack" && kind=="colorStack" {return 2f64;}
    if nested && key=="lightingRamp" {return 3f64;}
    if nested {return 4f64;}
    if array {return 5f64;}
    return 0f64;
}
