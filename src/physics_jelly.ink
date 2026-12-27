module StudioPhysicsJelly;

import "rig.ink" as r;
import "geometry_math.ink" as g;
import "physics_matter.ink" as matter;
import "physics_xpbd.ink" as xp;
import "js_number.ink" as num;

// Nodes are occupied cells, in order of first encounter. Owners are in
// input order, so callers can bind any subset of the stage's splats.
record Cell { key:r.Point, q:r.Point, mass:f64, }
record Entry { key:r.Point, id:u32, }
record Group { members:List<u32>, rest:matter.Rest, copies:u32, }
record Lattice { cells:List<Cell>, owners:List<u32>, groups:List<Group>, }
record Model { cell:f64, stiff:f64, damp:f64, squash:f64, gravity:f64, vmax:f64, thick:f64, }
record Motion { nodes:List<matter.Body>, rotations:List<r.Matrix>, poses:List<r.Matrix>, carry:f64, }
record Jelly { lattice:Lattice, model:Model, motion:Motion, }
record Goal { sum:r.Point, count:f64, }
record Pin { held:Bool, at:r.Point, }

pub fn defaults()->Model {
    return Model{cell:0.6f64,stiff:0.35f64,damp:2.2f64,squash:0.6f64,gravity:0f64,vmax:9f64,thick:0.1f64};
}
fn emptyCell()->Cell {return Cell{key:r.zero(),q:r.zero(),mass:0f64};}
fn still()->matter.Body {return matter.Body{x:r.zero(),v:r.zero()};}
fn emptyGoal()->Goal {return Goal{sum:r.zero(),count:0f64};}
fn hash(p:r.Point)->u32 {
    let x=word_widen_u32_to_u64(num.uint32(p.x))*73856093;
    let y=word_widen_u32_to_u64(num.uint32(p.y))*19349663;
    let z=word_widen_u32_to_u64(num.uint32(p.z))*83492791;
    return word_narrow_u64_to_u32(x^y^z);
}
fn lookup(bucket:List<Entry>,key:r.Point)->u32 {
    var slot:u32=0;
    for e in bucket {if e.key==key {slot=e.id+1;}}
    return slot;
}
fn centered(c:Cell)->Cell {return Cell{..c,q:r.scale(c.q,1f64/c.mass)};}
fn material(c:Cell,x:r.Point)->matter.Node {return matter.Node{q:c.q,m:c.mass,x:x};}
fn cluster(ids:List<u32>,cells:List<Cell>,copies:u32)->Group {
    let values=ids.map(fn(i)=>material(cells.at_or(i,emptyCell()),r.zero()));
    return Group{members:ids,rest:matter.rest(values),copies:copies};
}
pub fn lattice(positions:List<r.Point>,cell:f64)->Lattice {
    let width=if cell>0f64 {cell} else {0.6f64};
    var index:Map<u32,List<Entry>>=Map.empty();
    var sums:Buffer<Cell>=Buffer.empty();
    var owners:Buffer<u32>=Buffer.empty();
    var size:u32=0;
    for raw in positions {
        let p=xp.stored(raw);
        let key=r.point(floor(p.x/width),floor(p.y/width),floor(p.z/width));
        let h=hash(key);
        let bucket=index.get_or(h,[]);
        let slot=lookup(bucket,key);
        if slot==0 {
            owners=owners.push(size);
            index=index.set(h,bucket.concat([Entry{key:key,id:size}]));
            sums=sums.push(Cell{key:key,q:p,mass:1f64});
            size=size+1;
        } else {
            let old=sums.at_or(slot-1,emptyCell());
            owners=owners.push(slot-1);
            sums=sums.set(slot-1,Cell{..old,q:r.add(old.q,p),mass:old.mass+1f64});
        }
    }
    let collected=sums.freeze();
    let cells=collected.map(fn(c)=>centered(c));
    return Lattice{cells:cells,owners:owners.freeze(),groups:clusters(index,cells)};
}
fn neighbor(key:r.Point,i:u32)->r.Point {
    return r.add(key,r.point(f64_from_u32(quot_or(i,9,0))-1f64,
        f64_from_u32(rem_or(quot_or(i,3,0),3,0))-1f64,f64_from_u32(rem_or(i,3,0))-1f64));
}
fn neighborhoods(index:Map<u32,List<Entry>>,cells:List<Cell>)->List<List<u32>> {
    var all:Buffer<List<u32>>=Buffer.empty();
    for c in cells {
        // The XYZ traversal order is significant in nearly planar clusters.
        var members:Buffer<u32>=Buffer.empty();
        for i in 0..27 {
            let p=neighbor(c.key,i);
            let slot=lookup(index.get_or(hash(p),[]),p);
            if slot>0 {members=members.push(slot-1);}
        }
        all=all.push(members.freeze());
    }
    return all.freeze();
}
fn clusters(index:Map<u32,List<Entry>>,cells:List<Cell>)->List<Group> {
    // A two-cell thickness often gives adjacent nodes exactly the same
    // neighborhood. Fit it once, but keep both additions in source order.
    var groups:Buffer<Group>=Buffer.empty();
    var prior:List<u32>=[];
    var copies:u32=0;
    for ids in neighborhoods(index,cells) {
        if ids!=prior {
            if copies>0 {groups=groups.push(cluster(prior,cells,copies));}
            prior=ids;
            copies=0;
        }
        copies=copies+1;
    }
    if copies>0 {groups=groups.push(cluster(prior,cells,copies));}
    return groups.freeze();
}
pub fn rest(grid:Lattice)->Motion {
    return Motion{nodes:grid.cells.map(fn(c)=>matter.Body{x:c.q,v:r.zero()}),
        rotations:buffer_fill(length(grid.groups),r.identity()).freeze(),
        poses:buffer_fill(length(grid.cells),r.identity()).freeze(),carry:0f64};
}
// KIT.jelly
pub fn jelly(positions:List<r.Point>,model:Model)->Jelly {
    let grid=lattice(positions,model.cell);
    return Jelly{lattice:grid,model:model,motion:rest(grid)};
}
pub fn poke(s:Jelly,at:r.Point,dir:r.Point,strength:f64,radius:f64)->Jelly {
    let reach=if radius==0f64 {1.6f64} else {radius};
    let rows=s.motion.nodes.map(fn(b)=>matter.Body{..b,v:matter.poke(b.x,b.v,at,dir,strength,reach)});
    return Jelly{..s,motion:Motion{..s.motion,nodes:rows}};
}
// Sample a rest-space pin mask once. Moving pins are absolute targets,
// with velocity reconstructed from their actual motion at each tick.
pub fn pin(grid:Lattice,held:List<Bool>)->List<Pin> {
    return grid.cells.map_indexed(fn(i)=>fn(c)=>Pin{held:held.at_or(i,false),at:c.q});
}
pub fn move(pins:List<Pin>,targets:List<r.Point>)->List<Pin> {
    return pins.map_indexed(fn(i)=>fn(p)=>if p.held {Pin{..p,at:targets.at_or(i,p.at)}} else {p});
}
fn addGoal(goal:Goal,value:r.Point,copies:u32)->Goal {
    var sum:r.Point=r.add(goal.sum,value);
    var i:u32=1;
    while i<copies limit 26 {sum=r.add(sum,value);i=i+1;}
    return Goal{sum:sum,count:goal.count+f64_from_u32(copies)};
}
fn resolve(body:matter.Body,goal:Goal,p:Pin,o:Model)->matter.Body {
    if p.held {return matter.Body{x:p.at,v:r.scale(r.sub(p.at,body.x),120f64)};}
    if goal.count==0f64 {return body;}
    let speed=if o.vmax==0f64 {9f64} else {o.vmax};
    return matter.integrate(body,goal.sum,goal.count,o.stiff,o.gravity,o.damp,speed);
}
fn appendPoses(old:Buffer<r.Matrix>,pose:r.Matrix,count:u32)->Buffer<r.Matrix> {
    var out:Buffer<r.Matrix>=old;
    var i:u32=0;
    while i<count limit 27 {out=out.push(pose);i=i+1;}
    return out;
}
fn deposit(old:Buffer<Goal>,group:Group,values:List<r.Point>)->Buffer<Goal> {
    var goals:Buffer<Goal>=old;
    var j:u32=0;
    for i in group.members {
        let prior=goals.at_or(i,emptyGoal());
        goals=goals.set(i,addGoal(prior,values.at_or(j,r.zero()),group.copies));
        j=j+1;
    }
    return goals;
}
// Return the predicted positions before ground contact. A terrain sampler
// can use these XZs, then call land with one height per node before the
// next tick. Flat floors can be supplied directly to update.
pub fn tick(s:Jelly,pins:List<Pin>)->Jelly {
    let grid=s.lattice;
    let old=s.motion;
    var goals:Buffer<Goal>=buffer_fill(length(grid.cells),emptyGoal());
    var turns:Buffer<r.Matrix>=Buffer.empty();
    var poses:Buffer<r.Matrix>=Buffer.empty();
    var slot:u32=0;
    for group in grid.groups {
        let rows=group.members.map(fn(i)=>material(grid.cells.at_or(i,emptyCell()),old.nodes.at_or(i,still()).x));
        let q=matter.match_cluster(rows,group.rest,old.rotations.at_or(slot,r.identity()),s.model.squash);
        turns=turns.push(q.rotation);
        slot=slot+1;
        poses=appendPoses(poses,q.pose,group.copies);
        goals=deposit(goals,group,q.goals);
    }
    let targets=goals.freeze();
    let free=Pin{held:false,at:r.zero()};
    let nodes=old.nodes.map_indexed(fn(i)=>fn(b)=>resolve(b,targets.at_or(i,emptyGoal()),pins.at_or(i,free),s.model));
    return Jelly{..s,motion:Motion{..old,nodes:nodes,rotations:turns.freeze(),poses:poses.freeze()}};
}
pub fn land(s:Jelly,pins:List<Pin>,ground:List<f64>)->Jelly {
    if length(ground)==0 {return s;}
    let free=Pin{held:false,at:r.zero()};
    let thick=if s.model.thick==0f64 {0.1f64} else {s.model.thick};
    let y=ground.at_or(0,0f64);
    let nodes=s.motion.nodes.map_indexed(fn(i)=>fn(b)=>if pins.at_or(i,free).held {b}
        else {matter.land(b,ground.at_or(i,y)+thick)});
    return Jelly{..s,motion:Motion{..s.motion,nodes:nodes}};
}
pub fn update(s:Jelly,dt:f64,pins:List<Pin>,ground:Option<f64>)->Jelly {
    let h=1f64/120f64;
    var carry:f64=r.min(s.motion.carry+dt,0.1f64);
    var q:Jelly=s;
    let floorRows:List<f64>=ground.fold(fn(y)=>[y],fn(unit)=>[]);
    while carry>=h limit 12 {
        q=land(tick(q,pins),pins,floorRows);
        carry=carry-h;
    }
    return Jelly{..q,motion:Motion{..q.motion,carry:carry}};
}
// Reading the same pose for shading, collision and a second viewport
// never advances the body. Stage coordinates and covariance are binary32.
pub fn position(s:Jelly,index:u32,base:r.Point)->r.Point {
    if index>=length(s.lattice.owners) {return base;}
    let id=s.lattice.owners.at_or(index,0);
    let center=s.lattice.cells.at_or(id,emptyCell()).q;
    let p=s.motion.nodes.at_or(id,still()).x;
    let pose=s.motion.poses.at_or(id,r.identity());
    return xp.stored(r.add(r.apply(pose,r.sub(xp.stored(base),center)),p));
}
fn symmetric(a:r.Matrix)->r.Matrix {
    let x=xp.stored(a.x);
    let y=r.point(x.y,xp.single(a.y.y),xp.single(a.y.z));
    return r.axes(x,y,r.point(x.z,y.z,xp.single(a.z.z)));
}
pub fn splat(s:Jelly,index:u32,base:matter.Splat)->matter.Splat {
    if index>=length(s.lattice.owners) {return base;}
    let id=s.lattice.owners.at_or(index,0);
    let center=s.lattice.cells.at_or(id,emptyCell()).q;
    let node=s.motion.nodes.at_or(id,still());
    let pose=s.motion.poses.at_or(id,r.identity());
    let q=matter.transform(pose,center,node.x,matter.Splat{position:xp.stored(base.position),cov:symmetric(base.cov)});
    return matter.Splat{position:xp.stored(q.position),cov:symmetric(q.cov)};
}
