module Studio.SandSources;

import "sand_grid.ink" as g;
import "sand_state.ink" as st;
import "sand_materials.ink" as mat;
import "sand_blast.ink" as blast;
import "geometry_profile.ink" as seq;
import "js_math.ink" as math;
import "rig.ink" as r;

// KIT.sandbox kq-sandbox.js ee23e527. All placement distances arrive
// in world units. Jets use cells per step after the two divisions.
record Region {cells:List<u32>,chunks:List<u32>,}
record Heater {region:Region,temp:f64,rate:f64,}
record Spout {
    at:r.Point,radius:f64,material:u32,temp:f64,every:u32,amount:u32,
    jet:Bool,velocity:r.Point,
}
record Plan {sources:List<Spout>,heaters:List<Heater>,surface:List<u32>,drains:List<Region>,}

record Selection {cells:Buffer<u32>,chunks:Buffer<u32>,seen:Map<u32,u32>,}
fn selectCell(a:Selection,dim:g.Size,i:u32)->Selection {
    let chunk=st.chunkOf(dim,i);
    let cells=a.cells.push(i);
    if a.seen.contains(chunk) {return Selection{..a,cells:cells};}
    return Selection{cells:cells,chunks:a.chunks.push(chunk),seen:a.seen.set(chunk,1)};
}
fn region(field:g.Grid,p:r.Point,radius:f64)->Region {
    let c=g.toCell(field,p);
    let reach=f64_div(radius,field.cell);
    let dim=field.n;
    let xs=blast.rangeCells(c.x,reach,dim.x);
    let zs=blast.rangeCells(c.z,reach,dim.z);
    var selection:Selection=Selection{cells:Buffer.empty(),chunks:Buffer.empty(),seen:Map.empty()};
    // The sphere is open. Boundary centres are excluded. Preserve
    // Set insertion order for chunks as well as x-fastest cell order.
    for y in blast.rangeCells(c.y,reach,dim.y) {
        let dy=f64_from_u32(y)+0.5f64-c.y;
        for z in zs {
            let dz=f64_from_u32(z)+0.5f64-c.z;
            for x in xs {
                let dx=f64_from_u32(x)+0.5f64-c.x;
                if dx*dx+dy*dy+dz*dz<reach*reach {
                    selection=selectCell(selection,dim,g.index(dim,x,y,z));
                }
            }
        }
    }
    return Region{cells:selection.cells.freeze(),chunks:selection.chunks.freeze()};
}
fn speed(field:g.Grid,v:f64)->f64 {return f64_div(f64_div(v,field.cell),field.rate);}
fn spout(spec:g.Spec,source:g.Source)->Spout {
    let field=spec.field;
    let m=st.fromInt(mat.idOf(field.names,source.material));
    let v=source.velocity.fold(fn(p)=>p,fn(unit)=>r.zero());
    let jet=source.velocity.fold(fn(p)=>true,fn(unit)=>false);
    let temp=source.temp.fold(fn(t)=>t,fn(unit)=>st.row(spec,m).temp);
    return Spout{at:g.toCell(field,source.at),material:m,temp:temp,radius:f64_div(source.radius,field.cell),
        every:source.every,amount:source.amount,jet:jet,velocity:r.point(speed(field,v.x),speed(field,v.y),speed(field,v.z))};
}
pub fn prepare(spec:g.Spec)->Plan {
    let field=spec.field;
    let plane=field.n.x*field.n.z;
    let first=(field.n.y-3)*plane;
    let surface=if field.open {seq.indices(2*plane).map(fn(i)=>first+i)} else {[]};
    let drains=field.sinks.map(fn(k)=>region(field,k.at,k.radius));
    let heaters=field.heaters.map(fn(h)=>Heater{region:region(field,h.at,h.radius),temp:h.temp,rate:h.rate});
    return Plan{sources:field.sources.map(fn(s)=>spout(spec,s)),heaters:heaters,surface:surface,drains:drains};
}

fn emit(s:st.Live,spring:Spout)->st.Live {
    // Even a blocked, off-grid or over-capacity attempt consumes both
    // samples. The original uses 6.283, which affects disk boundaries.
    let turn=st.roll(s);
    let angle=turn.value*6.283f64;
    let radial=st.roll(turn.s);
    let u=sqrt(radial.value)*spring.radius;
    let p=r.point(spring.at.x+math.cos(angle)*u,spring.at.y,spring.at.z+math.sin(angle)*u);
    if spring.jet {return blast.fling(radial.s,p,spring.velocity,spring.material,spring.temp);}
    let i=blast.ix(radial.s.spec.field.n,p);
    if i==0 || st.kind(radial.s.spec,radial.s.material.at_or(i,1))!=0 {return radial.s;}
    let filled=st.become(radial.s,i,spring.material);
    return st.wakeAt(st.heat(filled,i,spring.temp),i);
}
fn warm(s:st.Live,h:Heater)->st.Live {
    var heat:Buffer<f64>=s.temp;
    var awake:Buffer<u32>=s.awake;
    for i in h.region.cells {
        let t=heat.at_or(i,s.spec.field.amb);
        heat=heat.set(i,g.single(t+(h.temp-t)*h.rate));
    }
    for c in h.region.chunks {
        if awake.at_or(c,0)<2 {awake=awake.set(c,2);}
    }
    return st.Live{..s,temp:heat,awake:awake};
}
fn clear(s:st.Live,cells:List<u32>,vent:Bool)->st.Live {
    var live:st.Live=s;
    for i in cells {
        let kind=st.kind(live.spec,live.material.at_or(i,1));
        let remove=if vent {kind==5 || kind==6} else {kind==3 || kind==4};
        // A drain only clears material. Retain temperature, stamp, life
        // and tone and let the tick process the touched chunk normally.
        if remove {live=st.touched(st.Live{..live,material:live.material.set(i,0)},i);}
    }
    return live;
}
// The caller opens the step (new sid, empty changed list) before feed.
// Cadence uses the completed step count, including the first step at 0.
pub fn feed(s:st.Live,plan:Plan)->st.Live {
    let step=s.steps;
    var live:st.Live=s;
    for spring in plan.sources {
        if rem_or(step,spring.every,0)==0 {
            for attempt in seq.indices(spring.amount) {live=emit(live,spring);}
        }
    }
    for h in plan.heaters {live=warm(live,h);}
    live=clear(live,plan.surface,true);
    for drain in plan.drains {live=clear(live,drain.cells,false);}
    return live;
}
