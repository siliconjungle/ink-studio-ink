module Studio.RenderSplatFields;

import "render_splat_settings.ink" as s;
import "render_splat_presets.ink" as presets;
import "render_effect_births.ink" as births;
import "splats_fields.ink" as splat;
import "geometry_routes.ink" as routes;
import "geometry_math.ink" as g;
import "rig.ink" as r;

// KIT.splatFields.compile(...).write and frame. Preserve the packed 16-word
// stride, including all six covariance terms and the reserved zero tail.
// The optional birth IDs are exact serial numbers, not positions in a
// compressed list. Travel receives the source point before any drift.
record Frame {data:List<f32>,birthIds:Option<List<f64>>,}
record Travel {position:r.Point,birth:f64,time:f64,}
record Wind {dx:f64,dz:f64,}
record Spawn {origin:splat.Source,next:u32,}
record Particle {birth:births.Birth,spawn:Spawn,alpha:f64,}
record Target {data:Buffer<f32>,ids:Buffer<f64>,recording:Bool,}

pub fn still()->Wind {return Wind{dx:0f64,dz:0f64};}
fn dice(seed:u32,i:u32)->r.Point {
    return r.point(splat.draw(seed,i),splat.draw(seed,i+1),splat.draw(seed,i+2));
}
fn onRoute(route:routes.Route,shape:presets.Shape,elapsed:f64,rng:births.Dice)->Option<Spawn> {
    let ribbon=shape.kind=="ribbon";
    if !ribbon && !shape.loop && elapsed>shape.duration {return None;}
    let u=if ribbon {splat.draw(rng.seed,rng.index)} else {splat.routeTime(elapsed,shape.duration,shape.loop)};
    let i=rng.index+choose(ribbon,1,0);
    let frame=routes.sample(route,u);
    let height=splat.draw(rng.seed,i);
    let depth=splat.draw(rng.seed,i+1);
    let p=splat.routePoint(frame.point,shape.at,frame.side,frame.normal,shape.depth,shape.height,ribbon,height,depth);
    return Some(Spawn{origin:splat.Source{p:p,tangent:frame.tangent,u:u},next:i+2});
}
fn position(f:s.Field,q:births.Birth)->Option<Spawn> {
    let shape=f.form.shape;
    let random=q.random;
    if shape.kind=="box" {
        let p=splat.box(shape.at,shape.extent,dice(random.seed,random.index));
        let t=splat.draw(random.seed,random.index+3);
        return Some(Spawn{origin:splat.Source{p:p,u:t,tangent:r.identity().z},next:random.index+4});
    }
    return match f.route {
        Some(route)=>onRoute(route,shape,q.birth-f.form.life.clock.start,random),
        None=>None,
    };
}
fn launch(f:s.Field,q:births.Birth,rows:Buffer<Particle>)->Buffer<Particle> {
    let life=f.form.life;
    let alpha=splat.alpha(f.form.style.opacity,q.phase,life.fadeIn,life.fadeOut);
    if alpha<=0f64 {return rows;}
    return match position(f,q) {
        None=>rows,
        Some(spawn)=>rows.push(Particle{birth:q,spawn:spawn,alpha:alpha}),
    };
}
fn particles(f:s.Field,time:f64)->List<Particle> {
    let b=births.births(f.form.life.clock,time);
    let active=births.page(b,b.first);
    var entries:Buffer<Particle>=Buffer.empty();
    for q in active.live {entries=launch(f,q,entries);}
    return entries.freeze();
}
fn travel(p:Particle,t:f64)->Travel {
    return Travel{position:p.spawn.origin.p,birth:p.birth.birth,time:t};
}
fn entry(f:s.Field,p:Particle,w:Wind,first:u32,time:f64)->splat.Row {
    let birth=p.birth;
    let random=dice(birth.random.seed,p.spawn.next);
    let size=splat.draw(birth.random.seed,p.spawn.next+3);
    let elapsed=time-f.form.life.clock.start;
    return splat.packed(f.form.motion,f.form.style.paint,p.spawn.origin,random,size,w.dx,w.dz,birth.age,elapsed,
        birth.phase,p.alpha,f64_from_u32(first),birth.serial,f64_from_u32(f.capacity));
}
fn store(target:Target,row:splat.Row,serial:f64)->Target {
    let index=g.unsigned(row.slot);
    let base=index*16;
    let data=repeat(12,target.data,fn(i)=>fn(out)=>out.set(base+i,f32_from_f64(row.data.at_or(i,0f64))));
    let ids=if target.recording {target.ids.set(index,serial)} else {target.ids};
    return Target{data:data,ids:ids,recording:target.recording};
}
fn put(t:Target,f:s.Field,live:List<Particle>,wind:List<Wind>,first:u32,time:f64)->Target {
    var out:Target=t;
    var i:u32=0;
    for p in live {
        let q=entry(f,p,wind.at_or(i,still()),first,time);
        out=store(out,q,p.birth.serial);
        i=i+1;
    }
    return out;
}
fn valid(p:s.Plan,first:u32,time:f64,out:Frame)->Bool {
    let n=length(out.data);
    if !is_finite(time) || g.abs(time)>1e9f64 || p.count>16384 || first>268435455-p.count || n<(first+p.count)*16 {
        return false;
    }
    return out.birthIds.fold(fn(rows)=>length(rows)>=first+p.count,fn(e)=>true);
}
fn reset(a:List<f32>,offset:u32,size:u32)->Buffer<f32> {
    let z:f32=0.0;
    if length(a)==size {return buffer_fill(size,z);}
    return repeat_until(size,buffer(a),fn(b)=>false,fn(i)=>fn(b)=>b.set(offset+i,z));
}
fn labels(a:List<f64>,first:u32,n:u32)->Buffer<f64> {
    let missing=f64_from_bits(9221120237041090560);
    if length(a)==n {return buffer_fill(n,missing);}
    return repeat_until(n,buffer(a),fn(b)=>false,fn(i)=>fn(b)=>b.set(first+i,missing));
}
fn begin(dst:Frame,first:u32,n:u32)->Target {
    let data=reset(dst.data,first*16,n*16);
    let ids:Buffer<f64>=match dst.birthIds {
        None=>Buffer.empty(),
        Some(rows)=>labels(rows,first,n),
    };
    return Target{data:data,ids:ids,recording:dst.birthIds!=None};
}
fn finish(t:Target)->Frame {
    let ids=t.ids.freeze();
    return Frame{data:t.data.freeze(),birthIds:if t.recording {Some(ids)} else {None}};
}
pub fn write(p:s.Plan,first:u32,time:f64,dst:Frame,wind:fn(Travel)->Wind)->Result<Frame,String> {
    if !valid(p,first,time,dst) {return Err("Invalid splat field time, frame or birth ID target");}
    var out:Target=begin(dst,first,p.count);
    var offset:u32=first;
    for field in p.fields {
        let live=particles(field,time);
        let travelRows:List<Wind>=if field.form.motion.wind==0f64 {[]} else {live.map(fn(q)=>wind(travel(q,time)))};
        out=put(out,field,live,travelRows,offset,time);
        offset=offset+field.capacity;
    }
    return Ok(finish(out));
}
pub fn blank(p:s.Plan,recording:Bool)->Frame {
    let z:f32=0.0;
    let ids:Option<List<f64>>=if recording {Some(buffer_fill(p.count,0f64).freeze())} else {None};
    return Frame{data:buffer_fill(p.count*16,z).freeze(),birthIds:ids};
}
pub fn frame(p:s.Plan,time:f64)->Result<Frame,String> {
    if !is_finite(time) || g.abs(time)>1e9f64 || p.count>16384 {return Err("Invalid splat field time or count");}
    let zero:f32=0.0;
    var out:Target=Target{data:buffer_fill(p.count*16,zero),ids:Buffer.empty(),recording:false};
    var offset:u32=0;
    for field in p.fields {
        out=put(out,field,particles(field,time),[],offset,time);
        offset=offset+field.capacity;
    }
    return Ok(finish(out));
}
