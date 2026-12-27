module Studio.SandBlast;

import "sand_state.ink" as st;
import "sand_grid.ink" as g;
import "sand_materials.ink" as mat;
import "geometry_profile.ink" as seq;
import "js_number.ink" as n;
import "js_math.ink" as math;
import "rig.ink" as r;

// kq-sandbox.js ee23e527. Particle coordinates and velocities are in
// cells and cells per step. Only the event sent to the scene is in metres.
fn single(p:r.Point)->r.Point {return r.point(g.single(p.x),g.single(p.y),g.single(p.z));}
fn particle(p:r.Point,v:r.Point,m:u32,temp:f64)->g.Particle {
    return g.Particle{p:single(p),v:single(v),material:m&255,temp:g.single(temp)};
}
pub fn fling(s:st.Live,p:r.Point,v:r.Point,m:u32,temp:f64)->st.Live {
    if length(s.flying)>=6000 {return s;}
    return st.Live{..s,flying:s.flying.concat([particle(p,v,m,temp)]),ages:s.ages.concat([0]),flyDirty:true};
}
fn ix(dim:g.Size,p:r.Point)->u32 {
    if !(p.x>=1f64 && p.y>=1f64 && p.z>=1f64 && p.x<f64_from_u32(dim.x-1) &&
         p.y<f64_from_u32(dim.y-1) && p.z<f64_from_u32(dim.z-1)) {return 0;}
    return g.index(dim,n.uint32(p.x),n.uint32(p.y),n.uint32(p.z));
}
fn free(spec:g.Spec,m:u32)->Bool {
    let state=st.kind(spec,m);
    return state==0 || state==5 || state==6;
}
fn deposit(s:st.Live,i:u32,p:g.Particle)->st.Live {
    let row=st.row(s.spec,p.material);
    let life=choose(row.life1!=0,row.life0,0);
    let rng=mat.next(s.rng);
    let placed=st.Live{..s,material:s.material.set(i,p.material),temp:s.temp.set(i,p.temp),
        life:s.life.set(i,life),tone:s.tone.set(i,mat.tone(rng)),rng:rng};
    return st.wakeAt(placed,i);
}
fn land(s:st.Live,p:g.Particle)->st.Live {
    let dim=s.spec.field.n;
    let count=g.volume(dim);
    var i:u32=ix(dim,p.p);
    if i==0 {return s;}
    // The original stops searching after six rises, then checks only
    // the wall type. Do not consume a tone draw for a lost particle.
    for k in seq.indices(6) {
        if i<count && !free(s.spec,s.material.at_or(i,1)) {i=i+dim.x*dim.z;}
    }
    if i>=count || st.kind(s.spec,s.material.at_or(i,1))==1 {return s;}
    return deposit(s,i,p);
}
record Travel {s:st.Live,p:g.Particle,hit:Bool,}
fn travel(s:st.Live,p:g.Particle)->Travel {
    let v=single(r.point(p.v.x*0.985f64,p.v.y-0.05f64,p.v.z*0.985f64));
    let speed=r.max(math.abs(v.x),r.max(math.abs(v.y),math.abs(v.z)));
    let sub=r.max(1f64,ceil(speed));
    let delta=r.point(f64_div(v.x,sub),f64_div(v.y,sub),f64_div(v.z,sub));
    let dim=s.spec.field.n;
    var at:r.Point=p.p;
    var hit:Bool=false;
    // A fastest component crosses roughly one cell per substep. Limit
    // scratch indices for launches that start far above escape velocity.
    let bound=2f64*f64_from_u32(dim.x+dim.y+dim.z);
    for j in seq.indices(n.uint32(r.min(bound,sub))) {
        if !hit {
            let next=r.add(at,delta);
            let i=ix(dim,next);
            hit=i==0 || !free(s.spec,s.material.at_or(i,1));
            if !hit {at=single(next);}
        }
    }
    return Travel{s:s,p:g.Particle{..p,p:at,v:v},hit:hit};
}
pub fn stepFlying(s:st.Live)->st.Live {
    let source=s.flying;
    let ages=s.ages;
    if length(source)==0 {return s;}
    let none=particle(r.zero(),r.zero(),0,0f64);
    var state:st.Live=s;
    var next:Buffer<g.Particle>=Buffer.empty();
    var ticks:Buffer<u32>=Buffer.empty();
    var cursor:u32=0;
    var end:u32=length(source);
    var kept:u32=0;
    // A landing swaps the last unvisited particle into the current
    // position. Visit it immediately so landing collisions and RNG agree.
    for entry in source {
        let path=travel(state,source.at_or(cursor,none));
        let age=(ages.at_or(cursor,0)+1)&65535;
        if path.hit || age>240 {
            state=land(path.s,path.p);
            end=end-1;
            cursor=end;
        } else {
            state=path.s;
            next=next.push(path.p);
            ticks=ticks.push(age);
            kept=kept+1;
            cursor=kept;
        }
    }
    return st.Live{..state,flying:next.freeze(),ages:ticks.freeze(),flyDirty:true};
}

// Batch the launch queue for the entire blast. Capacity is consumed in
// increasing x, then z, then y. Failed throws leave the old cell intact.
record Wave {s:st.Live,shots:Buffer<g.Particle>,ages:Buffer<u32>,count:u32,}
record Shock {p:r.Point,radius:f64,power:f64,heat:f64,fire:Bool,keep:Bool,}
record Contact {i:u32,at:r.Point,delta:r.Point,d:f64,f:f64,}
fn erase(s:st.Live,i:u32)->st.Live {
    // Unlike a successful launch, vaporisation preserves the life lane
    // and only touches the chunk until the centre is woken.
    return st.touched(st.Live{..s,material:s.material.set(i,0)},i);
}
fn ignite(s:st.Live,i:u32)->st.Live {
    let fire=s.spec.table.fire;
    let roll=st.roll(s);
    if roll.value<0.6f64 && fire>=0 {
        return st.heat(st.become(roll.s,i,st.fromInt(fire)),i,900f64);
    }
    return roll.s;
}
fn crumble(s:st.Live,i:u32)->st.Live {
    let dust=s.spec.table.dust;
    if dust<0 {return erase(s,i);}
    let roll=st.roll(s);
    if roll.value<0.5f64 {return st.become(roll.s,i,st.fromInt(dust));}
    return erase(roll.s,i);
}
fn velocity(a:Contact,power:f64,speed:f64)->r.Point {
    return r.point(f64_div(a.delta.x,a.d)*speed,
        f64_div(a.delta.y,a.d)*speed+power*0.25f64*a.f,
        f64_div(a.delta.z,a.d)*speed);
}
fn launch(w:Wave,b:Shock,a:Contact,m:u32,state:u32)->Wave {
    let roll=st.roll(w.s);
    // Speed consumes a random sample even when heat or capacity prevents flight.
    if a.f>0.8f64 && b.heat>300f64 && state!=4 {
        return Wave{..w,s:erase(roll.s,a.i)};
    }
    if w.count>=6000 {return Wave{..w,s:roll.s};}
    let speed=b.power*(0.35f64+a.f)*(0.7f64+0.6f64*roll.value)*choose(state==2,0.6f64,1f64);
    let temp=roll.s.temp.at_or(a.i,roll.s.spec.field.amb);
    let shot=particle(a.at,velocity(a,b.power,speed),m,temp);
    let live=roll.s;
    let vacant=st.Live{..live,material:live.material.set(a.i,0),life:live.life.set(a.i,0)};
    return Wave{s:st.wakeAt(vacant,a.i),shots:w.shots.push(shot),ages:w.ages.push(0),count:w.count+1};
}
fn fracture(w:Wave,b:Shock,a:Contact,row:mat.Row)->Wave {
    if row.breaks<0 || (b.keep && !row.brittle) {return w;}
    let roll=st.roll(w.s);
    if roll.value>f64_div(a.f*1.6f64,row.hard) {return Wave{..w,s:roll.s};}
    let result=st.fromInt(row.breaks);
    if row.brittle {return launch(Wave{..w,s:roll.s},b,a,result,2);}
    let split=st.roll(roll.s);
    if split.value<0.55f64 {return Wave{..w,s:crumble(split.s,a.i)};}
    return launch(Wave{..w,s:split.s},b,a,result,2);
}
fn affect(w:Wave,b:Shock,a:Contact)->Wave {
    let m=w.s.material.at_or(a.i,1);
    let row=st.row(w.s.spec,m);
    let old=w.s.temp.at_or(a.i,w.s.spec.field.amb);
    let warmed=if b.heat!=0f64 {st.heat(w.s,a.i,old+b.heat*a.f)} else {w.s};
    if row.state==0 && b.fire && a.f>0.35f64 {return Wave{..w,s:ignite(warmed,a.i)};}
    let hot=Wave{..w,s:warmed};
    if row.state==2 {return fracture(hot,b,a,row);}
    if row.state==3 || row.state==4 {return launch(hot,b,a,m,row.state);}
    return hot;
}
fn visit(w:Wave,b:Shock,x:u32,y:u32,z:u32)->Wave {
    let centre=r.point(f64_from_u32(x)+0.5f64,f64_from_u32(y)+0.5f64,f64_from_u32(z)+0.5f64);
    let delta=r.sub(centre,b.p);
    let squared=r.dot(delta,delta);
    if squared>b.radius*b.radius {return w;}
    let d=if squared==0f64 {0.01f64} else {sqrt(squared)};
    let i=g.index(w.s.spec.field.n,x,y,z);
    return affect(w,b,Contact{i:i,at:centre,delta:delta,d:d,f:1f64-f64_div(d,b.radius)});
}
fn rangeCells(p:f64,radius:f64,ncells:u32)->List<u32> {
    let lo=r.max(1f64,floor(p-radius));
    let hi=r.min(f64_from_u32(ncells-2),ceil(p+radius));
    if hi<lo {return [];}
    let start=n.uint32(lo);
    return seq.indices(n.uint32(hi-lo+1f64)).map(fn(i)=>start+i);
}
fn sweep(w:Wave,b:Shock)->Wave {
    let dim=w.s.spec.field.n;
    let xs=rangeCells(b.p.x,b.radius,dim.x);
    let zs=rangeCells(b.p.z,b.radius,dim.z);
    var wave:Wave=w;
    for y in rangeCells(b.p.y,b.radius,dim.y) {
        for z in zs {
            for x in xs {wave=visit(wave,b,x,y,z);}
        }
    }
    return wave;
}
fn centreIndex(dim:g.Size,p:r.Point)->u32 {
    let index=floor(p.x)+f64_from_u32(dim.x)*(floor(p.z)+f64_from_u32(dim.z)*floor(p.y));
    return n.uint32(r.max(0f64,r.min(f64_from_u32(g.volume(dim)-1),index)));
}
pub fn blastAt(s:st.Live,p:r.Point,radius:f64,power:f64,heat:f64,fire:Bool,keepSolids:Bool)->st.Live {
    let field=s.spec.field;
    let centre=r.add(field.at,r.scale(r.sub(p,r.point(1f64,1f64,1f64)),field.cell));
    let event=st.Blast{p:centre,radius:radius*field.cell,power:power,push:keepSolids};
    let b=Shock{p:p,radius:radius,power:power,heat:heat,fire:fire,keep:keepSolids};
    let count=length(s.flying);
    let start=Wave{s:st.Live{..s,events:s.events.push(event)},shots:Buffer.empty(),ages:Buffer.empty(),count:count};
    let wave=sweep(start,b);
    let changed=wave.count!=count;
    let live=wave.s;
    let result=st.Live{..live,flying:live.flying.concat(wave.shots.freeze()),ages:live.ages.concat(wave.ages.freeze()),
        flyDirty:live.flyDirty || changed};
    return st.wakeAt(result,centreIndex(field.n,p));
}
