module StudioCells;
import "js_math.ink" as m;
import "js_number.ink" as js;

fn ids(n:u32)->List<u32> {return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(v)=>i);}
pub fn elementary(n:u32,state:f64,left:f64,right:f64)->u32 {
    return wrapping_shr(n,js.uint32(4f64*left+2f64*state+right) & 31) & 1;
}

pub fn matches(previous:u32,neighbor:f64,successor:f64)->u32 {
    return if neighbor==successor {previous+1} else {previous};
}
pub fn edgeLength(delta:List<f64>,spacing:List<f64>)->f64 {
    return m.hypot_all(delta.map_indexed(fn(i)=>fn(x)=>x*spacing.at_or(i,0f64)));
}
pub fn graphTime(tick:f64,dt:f64)->f64 {return tick*dt;}
pub fn chargeWeight(state:f64,firing:f64,weight:f64)->f64 {return if state==firing {weight} else {0f64};}
pub fn pulseStates(refractory:f64)->f64 {return refractory+2f64;}
pub fn life(alive:Bool,neighbors:List<f64>,birth:List<u32>,survive:List<u32>)->u32 {
    var total:u32=0;
    for x in neighbors {if x!=0f64 {total=total+1;}}
    let values=if alive {survive} else {birth};
    var result:u32=0;
    for x in values {if x==total {result=1;}}
    return result;
}
pub fn successor(state:f64,states:f64)->f64 {return js.remainder(state+1f64,states);}
pub fn brain(state:f64,neighbors:List<f64>,birth:u32)->u32 {
    if state==1f64 {return 2;}
    if state==2f64 {return 0;}
    var total:u32=0;
    for x in neighbors {if x==1f64 {total=total+1;}}
    return if total==birth {1} else {0};
}
record Pulse {total:f64,done:Bool,}
pub fn pulse(weight:f64,extra:f64,threshold:f64)->Pulse {
    let total=weight+extra;
    return Pulse{total:total,done:total>=threshold};
}
record Charge {firing:f64,states:f64,recovered:f64,gain:f64,leak:f64,recovery:f64,}
pub fn charge(threshold:f64,gain:f64,leak:f64,refractory:f64,recovery:f64)->Charge {
    return Charge{firing:threshold,states:threshold+refractory+recovery+1f64,recovered:threshold+refractory+1f64,gain:gain,leak:leak,recovery:recovery};
}
fn required(c:Charge,state:f64)->f64 {return c.firing+ceil(c.firing*(c.states-state)/(c.recovery+1f64));}
pub fn cooldown(c:Charge,state:f64)->Bool {return state>=c.firing && state<c.recovered;}
pub fn excite(c:Charge,state:f64,weights:List<f64>)->f64 {
    let next=successor(state,c.states);
    if cooldown(c,state) {return next;}
    var total:f64=0f64;
    for w in weights {total=total+w;}
    let drive=floor(c.gain*total);
    if state<c.firing {return if drive!=0f64 && !is_nan(drive) {m.min(c.firing,state+drive)} else {m.max(0f64,state-c.leak)};}
    return if drive>=required(c,state) {c.firing} else {next};
}
record Description {phase:u32,charge:f64,required:f64,remaining:f64,}
pub fn describe(c:Charge,state:f64)->Description {
    if state<c.firing {return Description{phase:if state==0f64 {0} else {1},charge:state,required:c.firing,remaining:0f64};}
    if state==c.firing {return Description{phase:2,charge:0f64,required:0f64,remaining:1f64};}
    if state<c.recovered {return Description{phase:3,charge:0f64,required:0f64,remaining:c.recovered-state};}
    return Description{phase:4,charge:0f64,required:required(c,state),remaining:c.states-state};
}
pub fn inverse(table:List<u32>)->List<u32> {
    var backward:Buffer<u32>=buffer_fill(16,0);
    var i:u32=0;
    for x in table {backward=backward.set(x,i);i=i+1;}
    return backward.freeze();
}
record Grid {w:u32,h:u32,d:u32,}
record Delta {x:f64,y:f64,z:f64,}
fn wrap(x:f64,w:u32)->u32 {
    let n=f64_from_u32(w);
    return js.uint32(js.remainder(js.remainder(x,n)+n,n));
}
fn coords(i:u32,g:Grid)->Delta {
    return Delta{x:f64_from_u32(rem_or(i,g.w,0)),y:f64_from_u32(rem_or(quot_or(i,g.w,0),g.h,0)),z:f64_from_u32(quot_or(i,g.w*g.h,0))};
}
fn outside(x:f64,n:u32)->Bool {return x<0f64 || x>=f64_from_u32(n);}
fn target(g:Grid,x:f64,y:f64,z:f64,periodic:Bool)->f64 {
    if !periodic && (outside(x,g.w)||outside(y,g.h)||outside(z,g.d)) {return -1f64;}
    return f64_from_u32(wrap(x,g.w)+g.w*(wrap(y,g.h)+g.h*wrap(z,g.d)));
}
pub fn links(g:Grid,periodic:Bool,offsets:List<Delta>,start:u32,n:u32)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    for i in ids(n) {
        let p=coords(start+i,g);
        for d in offsets {out=out.push(target(g,p.x+d.x,p.y+d.y,p.z+d.z,periodic));}
    }
    return out.freeze();
}
record Block {a:u32,b:u32,c:u32,d:u32,}
record Partition {g:Grid,wrap:Bool,table:List<u32>,locked:List<u32>,blocked:List<u32>,}
fn free(p:Partition,i:u32)->Bool {return p.locked.at_or(i,1)==0 && p.blocked.at_or(i,1)==0;}
fn applyBlock(p:Partition,q:Block,cells:List<u32>,output:Buffer<u32>)->Buffer<u32> {
    if !free(p,q.a) || !free(p,q.b) || !free(p,q.c) || !free(p,q.d) {return output;}
    let code=cells.at_or(q.a,0)+2*cells.at_or(q.b,0)+4*cells.at_or(q.c,0)+8*cells.at_or(q.d,0);
    let value=p.table.at_or(code,0);
    var out:Buffer<u32>=output;
    out=out.set(q.a,value & 1);
    out=out.set(q.b,wrapping_shr(value,1) & 1);
    out=out.set(q.c,wrapping_shr(value,2) & 1);
    return out.set(q.d,wrapping_shr(value,3) & 1);
}
fn corners(g:Grid,x:u32,y:u32,phase:u32)->Block {
    let left=if x<phase {g.w-1} else {x-phase};
    let top=if y<phase {g.h-1} else {y-phase};
    let right=x+1-phase;
    let bottom=y+1-phase;
    return Block{a:top*g.w+left,b:top*g.w+right,c:bottom*g.w+right,d:bottom*g.w+left};
}
fn partition(p:Partition,phase:u32,cells:List<u32>)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    for v in cells {out=out.push(v);}
    let columns=ids(quot_or(p.g.w,2,0));
    for y in ids(quot_or(p.g.h,2,0)) {
        for x in columns {
            if p.wrap || phase==0 || (x>0 && y>0) {
                out=applyBlock(p,corners(p.g,x*2,y*2,phase),cells,out);
            }
        }
    }
    return out.freeze();
}
pub fn blockRun(g:Grid,periodic:Bool,phase:u32,steps:u32,table:List<u32>,cells:List<u32>,locked:List<u32>,blocked:List<u32>)->List<u32> {
    let p=Partition{g:g,wrap:periodic,table:table,locked:locked,blocked:blocked};
    return repeat_until(steps,cells,fn(s)=>false,fn(i)=>fn(s)=>partition(p,(phase+i) & 1,s));
}
pub fn blocks(g:Grid,periodic:Bool,phase:f64,table:List<u32>,cells:List<u32>,locked:List<u32>,blocked:List<u32>)->List<u32> {
    return blockRun(g,periodic,js.uint32(phase),1,table,cells,locked,blocked);
}
pub fn times(tick:f64,delays:List<f64>)->List<f64> {return delays.map(fn(d)=>tick-d);}
pub fn uv(x:f64,y:f64,w:f64,h:f64)->List<f64> {return [(x+0.5f64)/w,(y+0.5f64)/h];}
pub fn centers(g:Grid,origin:Delta,spacing:Delta,start:u32,n:u32)->List<List<f64>> {
    return ids(n).map(fn(i)=>center(coords(i+start,g),origin,spacing));
}
fn center(p:Delta,o:Delta,s:Delta)->List<f64> {
    return [p.x,p.y,p.z,o.x+s.x*(p.x+0.5f64),o.y+s.y*(p.y+0.5f64),o.z+s.z*(p.z+0.5f64)];
}
pub fn distance(a:List<f64>,b:List<f64>)->f64 {
    let x=a.at_or(0,0f64)-b.at_or(0,0f64);
    let y=a.at_or(1,0f64)-b.at_or(1,0f64);
    let z=a.at_or(2,0f64)-b.at_or(2,0f64);
    return m.hypot_all([x,y,z]);
}

record Rule {kind:u32,number:u32,states:f64,threshold:u32,birth:List<u32>,survive:List<u32>,params:Charge,}
fn update(rule:Rule,state:f64,neighbors:List<f64>)->u32 {
    if rule.kind==0 {return life(state!=0f64,neighbors,rule.birth,rule.survive);}
    if rule.kind==1 {return elementary(rule.number,state,neighbors.at_or(0,0f64),neighbors.at_or(1,0f64));}
    if rule.kind==2 {return brain(state,neighbors,rule.threshold);}
    if rule.kind==3 {
        let next=successor(state,rule.states);
        var hits:u32=0;
        for x in neighbors {hits=matches(hits,x,next);}
        return js.uint32(if hits>=rule.threshold {next} else {state});
    }
    return js.uint32(exciteNeighbors(rule.params,state,neighbors));
}
pub fn isFiring(c:Charge,state:f64)->Bool {return state==c.firing;}
pub fn exciteNeighbors(c:Charge,state:f64,neighbors:List<f64>)->f64 {
    let weights=neighbors.map(fn(x)=>chargeWeight(x,c.firing,1f64));
    return excite(c,state,weights);
}
fn neighbor(g:Grid,periodic:Bool,p:Delta,d:Delta,cells:List<u32>)->f64 {
    let k=target(g,p.x+d.x,p.y+d.y,p.z+d.z,periodic);
    return if k<0f64 {0f64} else {f64_from_u32(cells.at_or(js.uint32(k),0))};
}
record Lattice {shape:Grid,periodic:Bool,deltas:List<Delta>,}
fn evolveAt(i:u32,grid:Lattice,rule:Rule,cells:List<u32>,locked:List<u32>,blocked:List<u32>)->u32 {
    let current=cells.at_or(i,0);
    if locked.at_or(i,0)==1 || blocked.at_or(i,0)==1 {return current;}
    let p=coords(i,grid.shape);
    let neighbors=grid.deltas.map(fn(d)=>neighbor(grid.shape,grid.periodic,p,d,cells));
    return update(rule,f64_from_u32(current),neighbors);
}
pub fn evolve(grid:Lattice,rule:Rule,cells:List<u32>,locked:List<u32>,blocked:List<u32>)->List<u32> {
    return cells.map_indexed(fn(i)=>fn(v)=>evolveAt(i,grid,rule,cells,locked,blocked));
}
