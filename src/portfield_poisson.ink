module StudioPortfieldPoisson;
import "rig.ink" as r;
import "js_number.ink" as n;
import "portfield_surface.ink" as s;
import "portfield_sample.ink" as v;
import "portfield_eliminate.ink" as grid;
import "geometry_mesh.ink" as mesh;

record Config {low:r.Point,high:r.Point,scale:r.Point,width:r.Point,dim:u32,key:u32,min:f64,max:f64,fixed:Bool,
    attempts:u32,maxTrials:u32,maxChecks:u32,maxPoints:u32,seeds:u32,reseed:u32,}
record State {cursor:u32,index:u32,active:u32,count:u32,trials:u32,checks:u32,restarts:u32,attempt:u32,status:u32,}
record Sample {position:r.Point,radius:f64,}
record Trial {state:State,inside:Bool,point:r.Point,position:r.Point,}
record Decision {state:State,store:Bool,retire:Bool,}
record Neighborhood {cell:r.Point,keys:List<r.Point>,}
fn scale(p:r.Point,a:r.Point,b:r.Point)->r.Point {
    return r.point(s.scale(p.x,a.x,b.x),s.scale(p.y,a.y,b.y),s.scale(p.z,a.z,b.z));
}
pub fn config(c:Config)->Config {
    return Config{..c,width:scale(c.high,c.low,c.scale)};
}
fn world(p:r.Point,c:Config)->r.Point {
    return r.point(s.unscale(p.x,c.low.x,c.scale.x,c.high.x),s.unscale(p.y,c.low.y,c.scale.y,c.high.y),
        s.unscale(p.z,c.low.z,c.scale.z,c.high.z));
}
pub fn start()->State {
    return State{cursor:0,index:0,active:0,count:0,trials:0,checks:0,restarts:0,attempt:0,status:0};
}
// A failed active trial retries the same source until attempts is reached.
pub fn select(q:State,c:Config)->State {
    if q.count==c.maxPoints {return State{..q,status:2};}
    if q.count<c.seeds {return State{..q,index:q.count};}
    if q.active==0 {
        if q.count==0 && q.attempt<c.attempts {return q;}
        if q.restarts>=c.reseed {return State{..q,status:1};}
        return State{..q,restarts:q.restarts+1};
    }
    if q.attempt!=0 {return q;}
    let choice=n.uint32(floor(v.random(c.key,q.cursor)*f64_from_u32(q.active)));
    return State{..q,index:choice,cursor:q.cursor+1};
}
fn random(c:Config,i:u32)->r.Point {
    return r.point(c.width.x*v.random(c.key,i),c.width.y*v.random(c.key,i+1),
        if c.dim==3 {c.width.z*v.random(c.key,i+2)} else {0f64});
}
pub fn propose(q:State,c:Config,seed:r.Point,base:Sample)->Trial {
    if q.trials>=c.maxTrials {return Trial{state:State{..q,status:3},inside:false,point:r.zero(),position:r.zero()};}
    let exact=q.count<c.seeds;
    let pos=if exact {scale(seed,c.low,c.scale)} else {if q.active==0 {random(c,q.cursor)} else {
        s.around(base.position,c.min,c.max,base.radius,f64_from_u32(c.dim),c.fixed,c.key,q.cursor)}};
    let cursor=if exact {q.cursor} else {q.cursor+c.dim+(if q.active>0 && !c.fixed {1} else {0})};
    let next=State{..q,cursor:cursor,trials:q.trials+1};
    let inside=pos.x>=0f64 && pos.y>=0f64 && pos.z>=0f64 && pos.x<=c.width.x && pos.y<=c.width.y && pos.z<=c.width.z;
    return Trial{state:next,inside:inside,point:if exact {seed} else {world(pos,c)},position:pos};
}
pub fn neighborhood(p:r.Point,c:Config)->Neighborhood {
    let cell=grid.cell(p,c.max);
    let shift=grid.offsets(false);
    let xy=shift.map(fn(d)=>r.point(cell.x+d.y,cell.y+d.x,cell.z));
    let keys=if c.dim==2 {xy} else {
        xy.map(fn(k)=>r.point(k.x,k.y,k.z-1f64)).concat(xy).concat(xy.map(fn(k)=>r.point(k.x,k.y,k.z+1f64)))};
    return Neighborhood{cell:cell,keys:keys};
}
pub fn reject(q:State,c:Config)->Decision {
    if q.count<c.seeds {return Decision{state:State{..q,status:4},store:false,retire:false};}
    let retire=q.active>0 && q.attempt+1>=c.attempts;
    let active=if retire {q.active-1} else {q.active};
    return Decision{state:State{..q,active:active,attempt:if retire {0} else {q.attempt+1}},store:false,retire:retire};
}
pub fn check(q:State,c:Config,sample:Sample,others:List<Sample>)->Decision {
    var checks:u32=q.checks;
    var valid:Bool=true;
    var exhausted:Bool=false;
    for other in others {
        if valid {
            if checks>=c.maxChecks {exhausted=true;valid=false;}
            else {
                checks=checks+1;
                valid=!s.gap(sample.position,other.position,sample.radius,other.radius);
            }
        }
    }
    if exhausted {return Decision{state:State{..q,status:3},store:false,retire:false};}
    if !valid {return reject(State{..q,checks:checks},c);}
    return Decision{state:State{..q,checks:checks,count:q.count+1,active:q.active+1,attempt:0},store:true,retire:false};
}

record Accepted {point:r.Point,radius:f64,}
record Batch {state:State,samples:List<Accepted>,}
record Pool {state:State,active:Buffer<Sample>,samples:Buffer<Accepted>,cells:Map<u64,List<Sample>>,}
fn blank()->Sample {return Sample{position:r.zero(),radius:0f64};}
fn keep(pool:Pool,c:Config,t:Trial)->Pool {
    let sample=Sample{position:t.position,radius:c.min};
    let near=neighborhood(t.position,c);
    var others:Buffer<Sample>=Buffer.empty();
    for k in near.keys {
        for candidate in pool.cells.get_or(mesh.key(k),[]) {
            if grid.same(grid.cell(candidate.position,c.max),k) {others=others.push(candidate);}
        }
    }
    let decision=check(t.state,c,sample,others.freeze());
    if decision.retire {
        let last=pool.active.at_or(decision.state.active,blank());
        return Pool{..pool,state:decision.state,active:pool.active.set(t.state.index,last)};
    }
    if !decision.store {return Pool{..pool,state:decision.state};}
    let key=mesh.key(near.cell);
    let bucket=pool.cells.get_or(key,[]).concat([sample]);
    return Pool{state:decision.state,cells:pool.cells.set(key,bucket),active:pool.active.set(t.state.active,sample),
        samples:pool.samples.push(Accepted{point:t.point,radius:c.min})};
}
fn step(pool:Pool,c:Config,seeds:List<r.Point>)->Pool {
    let state=select(pool.state,c);
    if state.status!=0 {return Pool{..pool,state:state};}
    let t=propose(state,c,seeds.at_or(state.count,r.zero()),pool.active.at_or(state.index,blank()));
    if t.state.status!=0 {return Pool{..pool,state:t.state};}
    if t.inside {return keep(pool,c,t);}
    let decision=reject(t.state,c);
    if decision.retire {
        let last=pool.active.at_or(decision.state.active,blank());
        return Pool{..pool,state:decision.state,active:pool.active.set(state.index,last)};
    }
    return Pool{..pool,state:decision.state};
}
pub fn fixed(c:Config,seeds:List<r.Point>)->Batch {
    let init=Pool{state:start(),active:buffer_fill(c.maxPoints,blank()),cells:Map.empty(),samples:Buffer.empty()};
    let q=repeat_until(c.maxTrials+1,init,fn(p)=>p.state.status!=0,fn(i)=>fn(p)=>step(p,c,seeds));
    return Batch{state:q.state,samples:q.samples.freeze()};
}
