module Studio.SculptStage;

import "splat_builder.ink" as b;
import "sculpt_capture.ink" as capture;
import "gaussian.ink" as g;
import "rig.ink" as r;
import "animation_raised.ink" as effects;

// Slate physics/character.js: capture, reserve, bind and publish into
// an existing 16-word scene. All offsets are rows relative to first.
record Motes {dust:u32,streak:u32,blade:u32,bolt:u32,}
record Ring {count:u32,width:f64,color:u32,}
record Spec {
    motes:Motes,rings:List<Ring>,dust:u32,streak:u32,fx:u32,pmap:List<u32>,
    controllerOnly:Bool,compactBody:Bool,emitRows:Bool,
}
record Layout {dust:u32,streak:u32,blade:u32,bolt:u32,rings:u32,shadow:u32,total:u32,}
record Material {joint:u32,flashes:Bool,nx:f32,nz:f32,}
record Actor {
    first:u32,layout:Layout,bodyRows:u32,points:List<g.SkinPoint>,
    colors:List<u32>,white:u32,materials:List<Material>,
}
record Reservation {scene:b.Builder,actor:Actor,}
record Pose {
    bones:List<r.Bone>,light:r.RigLight,hidden:List<Bool>,flash:Bool,
    size:f32,origin:Vec3<f32>,
}
record Frame {data:Buffer<f32>,valid:Bool,}
record Life {born:f64,dead:f64,ground:f64,mirror:Bool,}

pub fn defaults(m:Motes)->Spec {
    return Spec{motes:m,rings:[],dust:0,streak:0,fx:0,pmap:[],
        controllerOnly:false,compactBody:false,emitRows:true};
}
fn fallback(x:u32,d:u32)->u32 {return if x==0 {d} else {x};}
fn color(s:Spec,i:u32)->u32 {return s.pmap.at_or(i,i);}
fn ramp(s:Spec,p:g.SkinPoint)->g.SkinPoint {
    let v=p.palette;
    return g.SkinPoint{..p,palette:vec4(color(s,v.x),color(s,v.y),color(s,v.z),color(s,v.w))};
}
fn layout(n:u32,s:Spec)->Layout {
    let m=s.motes;
    let streak=n+m.dust;
    let blade=streak+m.streak;
    let bolt=blade+m.blade;
    let rings=bolt+m.bolt;
    let shadow=foldl(s.rings,rings,fn(q)=>fn(at)=>at+fallback(q.count,20));
    return Layout{dust:n,streak:streak,blade:blade,bolt:bolt,rings:rings,shadow:shadow,total:shadow+1};
}
fn slots(q:b.Builder,n:u32,index:u32,width:f64,alpha:f64,flags:u32)->b.Builder {
    let paint=b.Paint{..b.swatch(q.settings,index,alpha),flags:flags};
    let p=r.point(0f64,-50f64,0f64);
    return repeat_until(n,q,fn(v)=>false,fn(i)=>fn(v)=>b.iso(v,p,width,paint));
}
// Material emission is per captured point, independent of the palette.
// Rings already name world colors. Body and effect colors use the map.
pub fn reserve(q:b.Builder,points:List<g.SkinPoint>,emission:List<Bool>,s:Spec)->Reservation {
    let options=q.settings;
    let colors=options.palette.map_indexed(fn(i)=>fn(h)=>b.swatch(options,i,3f64).rgb);
    let rows:List<g.SkinPoint>=if s.compactBody {[]} else {points.map(fn(p)=>ramp(s,p))};
    let a=Actor{first:q.count,layout:layout(length(rows),s),
        bodyRows:if s.controllerOnly {0} else {length(rows)},points:rows,
        colors:colors,white:color(s,6),materials:rows.map_indexed(fn(i)=>fn(p)=>
            Material{joint:p.joints.x,flashes:p.tones>1||!emission.at_or(i,false),nx:p.normal.x,nz:p.normal.z})};
    // A compact guest replaces iso with a no-op. It still reports its
    // effect span so a private buffer can be bound at a later time.
    if !s.emitRows {return Reservation{scene:q,actor:a};}
    var scene:b.Builder=q;
    var i:u32=0;
    for p in rows {
        scene=slots(scene,1,p.palette.x,0.02f64,3f64,if emission.at_or(i,false) {48} else {0});
        i=i+1;
    }
    let fx=fallback(s.fx,6);
    scene=slots(scene,s.motes.dust,color(s,fallback(s.dust,5)),0.02f64,0f64,16);
    scene=slots(scene,s.motes.streak,color(s,fallback(s.streak,fx)),0.02f64,0f64,16);
    scene=slots(scene,s.motes.blade+s.motes.bolt,color(s,fx),0.02f64,3f64,48);
    for ring in s.rings {
        let width=if ring.width==0f64 {0.02f64} else {ring.width};
        scene=slots(scene,fallback(ring.count,20),ring.color,width,3f64,48);
    }
    return Reservation{scene:slots(scene,1,color(s,1),0.1f64,3f64,16),actor:a};
}
pub fn create(sculpt:capture.Sculpt,q:b.Builder,emission:List<Bool>,s:Spec)->Reservation {
    if s.compactBody {return reserve(q,[],[],s);}
    let result=capture.bake(sculpt,q);
    return reserve(result.scene,result.points,emission,s);
}
pub fn bind(a:Actor,first:u32)->Actor {return Actor{..a,first:first};}

// scene.js separates the controller's last upload row from the FX pool.
// Already aligned scenes do not need an extra page.
pub fn align(q:b.Builder,page:u32)->b.Builder {
    let used=rem_or(q.count,page,0);
    if used==0 {return q;}
    return slots(q,page-used,0,0.001f64,0f64,0);
}

fn component(center:f32,value:f32,delta:f64,k:f64)->f32 {
    let origin=f64_from_f32(center);
    return f32_from_f64(origin+(f64_from_f32(value)+delta-origin)*k);
}
fn scaled(value:f32,scale:f64)->f32 {return f32_from_f64(f64_from_f32(value)*scale);}
fn write(data:Buffer<f32>,at:u32,v:g.WorldGaussian,pose:Pose,rgb:u32,age:f64,life:Life,i:u32,m:Material)->Buffer<f32> {
    let o=pose.origin;
    let p=v.position;
    let k=if pose.size==0.0 {1f64} else {f64_from_f32(pose.size)};
    var x:f32=p.x;
    var y:f32=p.y;
    var z:f32=p.z;
    var scale:f64=k*k;
    if age>=0f64 {
        let nx=f64_from_f32(m.nx);
        let launch=effects.dissolveLaunch(f64_from_u32(i),if life.mirror {-nx} else {nx},f64_from_f32(m.nz));
        let shrink=1f64-age/launch.life;
        if shrink<=0f64 {return data.set(at+1,-50.0);}
        scale=scale*(shrink*shrink);
        x=component(o.x,p.x,launch.vx*age,k);
        z=component(o.z,p.z,launch.vz*age,k);
        let up=r.max(life.ground+0.03f64,f64_from_f32(p.y)+(launch.vy*age-9f64*age*age));
        y=component(o.y,0.0,up,k);
    }
    if age<0f64&&k!=1f64 {
        x=component(o.x,p.x,0f64,k);
        y=component(o.y,p.y,0f64,k);
        z=component(o.z,p.z,0f64,k);
    }
    let c=v.covariance0;
    let d=v.covariance1;
    let out=data.set(at,x).set(at+1,y).set(at+2,z).set(at+7,f32_from_u32(rgb));
    return out.set(at+4,scaled(c.x,scale)).set(at+5,scaled(c.y,scale)).set(at+6,scaled(c.z,scale))
        .set(at+8,scaled(d.x,scale)).set(at+9,scaled(d.y,scale)).set(at+10,scaled(d.z,scale));
}
// CPU publication. Preserve flags, opacity, motion words, adjacent
// actors and every independently animated mote. Hiding only moves Y.
pub fn publish(a:Actor,data:Buffer<f32>,pose:Pose)->Frame {
    return publishLife(a,data,pose,Life{born:1f64,dead:-1f64,ground:0f64,mirror:false});
}
pub fn publishLife(a:Actor,data:Buffer<f32>,pose:Pose,life:Life)->Frame {
    let n=quot_or(data.len(),16,0);
    if rem_or(data.len(),16,0)!=0||a.first>n||a.layout.total>n-a.first {
        return Frame{data:data,valid:false};
    }
    if a.bodyRows==0 {return Frame{data:data,valid:true};}
    let age=if life.dead>=0f64 {life.dead} else {if life.born<0.7f64 {(0.7f64-life.born)*0.8f64} else {-1f64}};
    let posed=g.skin_world(a.points,pose.bones,pose.light);
    var out:Buffer<f32>=data;
    var i:u32=0;
    for p in posed {
        let at=(a.first+i)*16;
        let m=a.materials.at_or(i,Material{joint:0,flashes:false,nx:0.0,nz:0.0});
        if pose.hidden.at_or(m.joint,false) {
            out=out.set(at+1,-50.0);
        } else {
            let flash=pose.flash&&m.flashes;
            let index=if flash {a.white} else {p.rgb};
            out=write(out,at,p,pose,a.colors.at_or(index,0),age,life,i,m);
        }
        i=i+1;
    }
    return Frame{data:out,valid:true};
}
