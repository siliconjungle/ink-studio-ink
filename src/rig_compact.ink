module Studio.RigCompact;
import "rig.ink" as r;
import "rig_deform.ink" as rig;
import "geometry_math.ink" as m;

// A small rotation or shape delta uses signed 11/11/10-bit lanes in
// radians or scale units. Clamp before packing so one outlier cannot
// carry into a neighbouring axis. A zero word is the rest pose.
fn channel(v:f64,half:f64)->u32 {
    let q=m.clamp(floor(v*2048f64+0.5f64),-half,half-1f64);
    return u32_from_f64(choose(q<0f64,q+2f64*half,q)).fold(fn(n)=>n,fn(unit)=>0);
}
pub fn pack(x:f64,y:f64,z:f64)->u32 {
    return channel(x,1024f64) | wrapping_shl(channel(y,1024f64),11) | wrapping_shl(channel(z,512f64),22);
}
pub fn read(word:u32)->r.Point {
    let q=word^0x80200400;
    return r.point((f64_from_u32(q&2047)-1024f64)/2048f64,
        (f64_from_u32(wrapping_shr(q,11)&2047)-1024f64)/2048f64,
        (f64_from_u32(wrapping_shr(q,22))-512f64)/2048f64);
}
// The local scale acts before the authored Z/X/Y rotation. Blend the
// child with its parent in bind space so both inherit the same motion.
pub fn joint(p:r.Point,pivot:r.Point,turn:u32,size:r.Point,weight:f64)->r.Point {
    let local=rig.sizedAt(pivot,pivot,read(turn),size);
    return m.lerp(p,r.place(local,p),r.sat(weight));
}
// Recover a station on a folded rest path when a painted sample has
// no stored joint index. Compare segment distances in bind space only.
record Station {u:f64,distance:f64,}
pub fn station(p:r.Point,rest:List<r.Point>)->Station {
    var best:Station=Station{u:0f64,distance:1e30f64};
    var i:u32=0;
    var prev:r.Point=r.zero();
    for q in rest {
        if i>0 {
            let line=r.sub(q,prev);
            let f=r.sat(f64_div(r.dot(r.sub(p,prev),line),m.clamp(r.dot(line,line),1e-12f64,1e30f64)));
            let d=m.dist(p,m.lerp(prev,q,f));
            if d<best.distance {
                best=Station{u:f64_div(f64_from_u32(i-1)+f,f64_from_u32(length(rest)-1)),distance:d};
            }
        }
        prev=q;
        i=i+1;
    }
    return best;
}
// Apply a local turn to a rest chord, without constructing an unstable
// moving tangent frame at a hooked tip.
pub fn chord(delta:r.Point,bearing:f64,angles:r.Point)->r.Point {
    let local=r.apply(r.rotate_y(-bearing),delta);
    let turn=rig.rotateAt(r.zero(),angles);
    return r.apply(r.rotate_y(bearing),r.place(turn,local));
}
graphics {
    record CompactArc {a:Vec3<f32>,b:Vec3<f32>,c:Vec3<f32>,d:Vec3<f32>,e:Vec3<f32>,}
    fn compactKnot(arc:CompactArc,i:u32)->Vec3<f32> {
        if i==0u {return arc.a;}
        if i==1u {return arc.b;}
        if i==2u {return arc.c;}
        if i==3u {return arc.d;}
        return arc.e;
    }
    fn compactStation(p:Vec3<f32>,arc:CompactArc)->Vec2<f32> {
        var start=arc.a;
        var nearest=1e30;
        var u=0.0;
        var i=1u;
        while i<=4u {
            let q=compactKnot(arc,i);
            let line=q-start;
            let f=clamp(dot(p-start,line)/max(1e-12,dot(line,line)),0.0,1.0);
            let offset=p-(start+line*f);
            let d=dot(offset,offset);
            if d<nearest {nearest=d;u=(f32(i-1u)+f)*0.25;}
            start=q;
            i=i+1u;
        }
        return Vec2<f32>(u,sqrt(nearest));
    }
    fn compactChord(delta:Vec3<f32>,axis:Vec2<f32>,angles:Vec3<f32>)->Vec3<f32> {
        let local=Vec3<f32>(axis.y*delta.x-axis.x*delta.z,delta.y,dot(axis,delta.xz));
        let axes=rig.rigRotateAt(Vec3<f32>(0.0),angles);
        let q=rig.rigPoint(axes,local);
        return Vec3<f32>(axis.y*q.x+axis.x*q.z,q.y,axis.y*q.z-axis.x*q.x);
    }
    fn compactRead(word:u32)->Vec3<f32> {
        let q=word^0x80200400u;
        return (Vec3<f32>(f32(q&2047u),f32((q>>11u)&2047u),f32(q>>22u))-
            Vec3<f32>(1024.0,1024.0,512.0))/2048.0;
    }
    fn compactJoint(p:Vec3<f32>,pivot:Vec3<f32>,turn:u32,size:Vec3<f32>,weight:f32)->Vec3<f32> {
        let axes=rig.rigRotateAt(Vec3<f32>(0.0),compactRead(turn));
        return mix(p,pivot+rig.rigPoint(axes,(p-pivot)*size),clamp(weight,0.0,1.0));
    }
}
