module Studio.RenderRelightRows;

import "rig.ink" as r;
import "js_number.ink" as js;
import "js_math.ink" as math;
import "splats_frames.ink" as posed;
import "render_shadow_art.ink" as art;
import "render_stage_select.ink" as names;
import "lighting_schedule.ink" as factors;
import "render_relight_frame.ink" as light;
import "render_relight_settings.ink" as lamps;

// splat-relighting.js rows(). The target table is shared with the color
// stages. A point light has its own selector in addition to the global
// selector. All 32 possible matches fit a single word per target group.
record Pose {normal:Option<r.Point>,position:r.Point,}
record Live {positions:List<r.Point>,alpha:List<f32>,}
record Scene {count:u32,world:posed.World,targets:names.Selection,live:Option<Live>,}
record Pass {scene:Scene,rig:light.Rig,indexed:Bool,}
record Decision {keep:Bool,bits:u32,}
record Entry {group:art.Group,receipt:Decision,}
record State {cache:Map<u64,Entry>,out:Buffer<f32>,active:Bool,}
record Request {state:State,allowed:Decision,}
record Radiance {rgb:r.Point,changed:Bool,}

pub fn scene(w:posed.World,targets:names.Selection)->Scene {
    return Scene{count:quot_or(length(w.data),16,0),world:w,targets:targets,live:None};
}
fn indexed(rig:light.Rig)->Bool {
    return rig.select!=None || foldl(rig.lamps,false,fn(a)=>fn(found)=>found || a.select!=None);
}
fn pass(s:Scene,q:light.Rig)->Pass {return Pass{scene:s,rig:q,indexed:indexed(q)};}
fn accepts(rule:Option<art.Rule>,n:names.Name)->Bool {
    return rule.fold(fn(q)=>foldl(q.fields,true,fn(a)=>fn(ok)=>ok && names.matches(n,a)),fn(unit)=>true);
}
fn decision(q:light.Rig,n:names.Name)->Decision {
    if !accepts(q.select,n) {return Decision{keep:false,bits:0};}
    var bits:u32=0;
    var index:u32=0;
    for lamp in q.lamps {
        if accepts(lamp.select,n) {bits=bits | wrapping_shl(1,index);}
        index=index+1;
    }
    return Decision{keep:true,bits:bits};
}
fn target(s:State,p:Pass,i:u32)->Request {
    if !p.indexed {return Request{state:s,allowed:Decision{keep:true,bits:4294967295}};}
    let group=art.group(p.scene.targets.meta,p.scene.world.surfaceData,i);
    let key=names.Key{index:group,glass:false};
    let hash=names.fingerprint(key);
    let empty=Entry{group:group,receipt:Decision{keep:false,bits:0}};
    if s.cache.contains(hash) {
        let hit=s.cache.get_or(hash,empty);
        if hit.group==group {return Request{state:s,allowed:hit.receipt};}
    }
    let allowed=decision(p.rig,names.identify(p.scene.targets,key));
    let next=s.cache.set(hash,Entry{group:group,receipt:allowed});
    return Request{state:State{cache:next,out:s.out,active:s.active},allowed:allowed};
}
fn visible(s:Scene,i:u32)->Bool {
    let d=s.world.data;
    let a=d.at_or(i*16+3,0.0);
    let alpha=s.live.fold(fn(frame)=>frame.alpha.at_or(i,a),fn(unit)=>a);
    // Emissive, additive and glass carriers keep their own shading.
    return alpha>0.0 && (js.uint32(js.round(posed.value(d,i*16+11))) & 352)==0;
}
fn request(s:State,p:Pass,i:u32)->Request {
    if !visible(p.scene,i) {return Request{state:s,allowed:Decision{keep:false,bits:0}};}
    return target(s,p,i);
}
fn local(position:r.Point,normal:r.Point,rig:light.Rig,bits:u32)->r.Point {
    var color:r.Point=r.zero();
    var index:u32=0;
    for a in rig.lamps {
        if (bits & wrapping_shl(1,index))!=0 {
            let gain=factors.lamp(normal,position,a.at,a.reach,a.reach2,a.intensity);
            color=r.add(color,r.scale(a.color,gain));
        }
        index=index+1;
    }
    return color;
}
fn sun(source:Option<lamps.Sun>,normal:r.Point)->r.Point {
    return source.fold(fn(q)=>r.scale(q.color,factors.direct(normal,q.direction,q.intensity)),fn(unit)=>r.zero());
}
fn amount(rig:light.Rig,before:f64,after:f64,point:f64)->f64 {
    return factors.factor(rig.referenceAmbient,before,1f64,rig.ambient,after,1f64,point,rig.strength);
}
fn radiance(rig:light.Rig,position:r.Point,normal:r.Point,bits:u32)->Radiance {
    let extra=local(position,normal,rig,bits);
    let a=sun(rig.reference,normal);
    let b=sun(rig.sun,normal);
    let x=amount(rig,a.x,b.x,extra.x);
    let y=amount(rig,a.y,b.y,extra.y);
    let z=amount(rig,a.z,b.z,extra.z);
    let changed=math.abs(x-1f64)>1e-6f64 || math.abs(y-1f64)>1e-6f64 || math.abs(z-1f64)>1e-6f64;
    return Radiance{rgb:r.point(x,y,z),changed:changed};
}
fn write(s:State,index:u32,rgb:r.Point,changed:Bool)->State {
    let offset=index*4;
    let out=s.out.set(offset,f32_from_f64(rgb.x)).set(offset+1,f32_from_f64(rgb.y))
        .set(offset+2,f32_from_f64(rgb.z)).set(offset+3,if changed {1.0} else {0.0});
    return State{cache:s.cache,out:out,active:s.active || changed};
}
fn paint(q:Request,p:Pass,i:u32,pose:Pose)->State {
    let xyz=p.scene.live.fold(fn(frame)=>frame.positions.at_or(i,pose.position),fn(unit)=>pose.position);
    if pose.normal==None || xyz.y< -30f64 {return write(q.state,i,r.zero(),false);}
    let color=radiance(p.rig,xyz,pose.normal.fold(fn(n)=>n,fn(none)=>r.zero()),q.allowed.bits);
    return write(q.state,i,color.rgb,color.changed);
}
fn step(q:Request,p:Pass,i:u32,sample:fn(u32)->Pose)->State {
    if !q.allowed.keep {return write(q.state,i,r.zero(),false);}
    return paint(q,p,i,sample(i));
}
fn start(n:u32,reuse:Buffer<f32>)->State {
    let output=if reuse.len()==n*4 {reuse} else {buffer_fill(n*4,0.0)};
    return State{cache:Map.empty(),out:output,active:false};
}
fn finish(s:State)->Option<List<f32>> {
    if !s.active {return None;}
    return Some(s.out.freeze());
}
fn bake(p:Pass,sample:fn(u32)->Pose,reuse:Buffer<f32>)->Option<List<f32>> {
    let n=p.scene.count;
    return finish(repeat_until(n,start(n,reuse),fn(s)=>false,fn(i)=>fn(s)=>step(request(s,p,i),p,i,sample)));
}
fn disabled()->light.Rig {
    return light.Rig{ambient:1f64,referenceAmbient:1f64,strength:0f64,sun:None,reference:None,select:None,lamps:[]};
}
// KIT.splatRelighting.rows
pub fn rows(s:Scene,rig:Option<light.Rig>,sample:fn(u32)->Pose,reuse:Buffer<f32>)->Option<List<f32>> {
    if s.count==0 || s.count>quot_or(length(s.world.data),16,0) {return None;}
    if rig==None {return None;}
    let q=rig.fold(fn(value)=>value,fn(unit)=>disabled());
    return bake(pass(s,q),sample,reuse);
}
fn posedRow(w:posed.World,time:f64,i:u32)->Pose {
    let q=posed.sample(w,time,i);
    return Pose{normal:q.normal,position:q.position};
}
pub fn render(s:Scene,rig:Option<light.Rig>,time:f64,reuse:Buffer<f32>)->Option<List<f32>> {
    return rows(s,rig,fn(i)=>posedRow(s.world,time,i),reuse);
}
