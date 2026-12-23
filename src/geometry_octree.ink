module StudioGeometryOctree;

import "rig.ink" as r;
import "geometry_math.ink" as m;
import "geometry_hermite.ink" as h;
import "geometry_recipes.ink" as recipes;

record Grid {lo:r.Point,hi:r.Point,spacing:r.Point,edge:f64,lattice:u32,depth:u32,zero:f64,epsilon:f64,}
record Cell {origin:r.Point,width:f64,depth:u32,}
record Sample {key:u32,point:r.Point,}
record Probes {corners:List<Sample>,center:Sample,}
record Branch {cell:Cell,probes:Probes,}
record Reading {corners:List<f64>,center:f64,}
record State {bits:u32,complete:Bool,uniform:Bool,}
record Review {values:List<f64>,centerValue:f64,state:State,}
record Plan {split:Bool,edges:List<h.Edge>,}
fn flag(i:u32)->u32 {return wrapping_shl(1,i);}
pub fn grid(lo:r.Point,hi:r.Point,depth:u32)->Grid {
    let n=flag(depth);
    let edge=f64_from_u32(n);
    let spacing=m.divide(r.sub(hi,lo),edge);
    let q=r.min(spacing.x,r.min(spacing.y,spacing.z));
    return Grid{lo:lo,hi:hi,edge:edge,spacing:spacing,lattice:2*n+1,depth:depth,zero:q*1e-12f64,epsilon:q*0.08f64};
}
fn axis(v:f64,edge:f64,lo:f64,hi:f64,spacing:f64)->f64 {
    if v==edge {return hi;}
    return lo+v*spacing;
}
pub fn world(g:Grid,p:r.Point)->r.Point {
    return r.point(axis(p.x,g.edge,g.lo.x,g.hi.x,g.spacing.x),axis(p.y,g.edge,g.lo.y,g.hi.y,g.spacing.y),
        axis(p.z,g.edge,g.lo.z,g.hi.z,g.spacing.z));
}
fn corners()->List<r.Point> {
    return recipes.hermiteCorners().map(fn(p)=>r.point(p.at_or(0,0f64),p.at_or(1,0f64),p.at_or(2,0f64)));
}
fn sample(g:Grid,p:r.Point)->Sample {
    let i=m.unsigned(2f64*p.x)+g.lattice*(m.unsigned(2f64*p.y)+g.lattice*m.unsigned(2f64*p.z));
    return Sample{key:i,point:world(g,p)};
}
fn probesAt(g:Grid,cell:Cell,units:List<r.Point>)->Probes {
    let center=m.mad(cell.origin,r.point(1f64,1f64,1f64),cell.width/2f64);
    let values=units.map(fn(p)=>sample(g,m.mad(cell.origin,p,cell.width)));
    return Probes{corners:values,center:sample(g,center)};
}
pub fn probes(g:Grid,cell:Cell)->Probes {return probesAt(g,cell,corners());}
fn child(cell:Cell,p:r.Point)->Cell {
    let w=cell.width*0.5f64;
    return Cell{origin:m.mad(cell.origin,p,w),width:w,depth:cell.depth+1};
}
pub fn branches(g:Grid,cell:Cell)->List<Branch> {
    let units=corners();
    var out:Buffer<Branch>=Buffer.empty();
    for unit in units {
        let sub=child(cell,unit);
        out=out.push(Branch{cell:sub,probes:probesAt(g,sub,units)});
    }
    return out.freeze();
}
pub fn normalize(value:f64,zero:f64)->f64 {return if value>=-zero&&value<=zero {0f64} else {value};}
fn mask(values:List<f64>)->u32 {
    var bits:u32=0;
    var i:u32=0;
    for value in values {
        if value<0f64 {bits=bits|flag(i);}
        i=i+1;
    }
    return bits;
}
// Reachability advances one edge at a time. Eight vertices need at most
// seven passes, irrespective of the ordering of the generated edges.
fn connected(bits:u32,edges:List<h.Edge>)->Bool {
    var visited:u32=bits&((bits^255)+1);
    var changed:Bool=true;
    for i in 0..7 {
        if changed&&visited!=bits {
            let start=visited;
            for edge in edges {
                let pair=flag(edge.from)|flag(edge.to);
                if (pair&bits)==pair&&(pair&start)!=0 {visited=visited|pair;}
            }
            changed=visited!=start;
        }
    }
    return visited==bits;
}
fn review(g:Grid,cell:Cell,row:Reading,lipschitz:f64)->Review {
    let values=row.corners.map(fn(v)=>normalize(v,g.zero));
    let center=normalize(row.center,g.zero);
    let bits=mask(values);
    let uniform=bits==0||bits==255;
    let complete=cell.depth==g.depth||
        (uniform&&lipschitz!=0f64&&m.abs(center)>lipschitz*(m.len(g.spacing)*cell.width/2f64)&&((center<0f64)==(bits==255)));
    return Review{values:values,centerValue:center,state:State{bits:bits,complete:complete,uniform:uniform}};
}
// Only terminal siblings can be read together without reordering authored
// field or depth callbacks. They share the same width and depth.
pub fn inspect(g:Grid,cell:Cell,rows:List<Reading>,lipschitz:f64)->List<Review> {
    return rows.map(fn(row)=>review(g,cell,row,lipschitz));
}
pub fn plan(s:State,depth:u32,minimum:u32,requested:u32)->Plan {
    if s.uniform||depth<minimum||depth<requested {return Plan{split:true,edges:[]};}
    let edges=h.edges();
    let bits=s.bits;
    if !connected(bits,edges)||!connected(bits^255,edges) {return Plan{split:true,edges:[]};}
    let mixed=edges.filter(fn(edge)=>((bits&flag(edge.from))==0)!=((bits&flag(edge.to))==0));
    return Plan{split:false,edges:mixed};
}
pub fn uncertain(normals:List<r.Point>,error:f64,variation:f64,tolerance:f64)->Bool {
    var turn:Bool=false;
    var i:u32=0;
    for a in normals {
        i=i+1;
        for b in normals.drop(i) {
            if 1f64-r.dot(a,b)>variation {turn=true;}
        }
    }
    return turn||error>tolerance;
}
pub fn outside(value:f64,tolerance:f64)->Bool {return m.abs(value)>tolerance;}

fn inside(p:r.Point,edge:f64)->Bool {
    return p.x>=0f64&&p.y>=0f64&&p.z>=0f64&&p.x<edge&&p.y<edge&&p.z<edge;
}
fn octant(p:r.Point,width:f64)->u32 {
    let x:u32=if p.x>=width {1} else {0};
    let y:u32=if p.y>=width {2} else {0};
    let z:u32=if p.z>=width {4} else {0};
    return x+y+z;
}
fn local(v:f64,width:f64)->f64 {return if v>=width {v-width} else {v};}
fn descend(p:r.Point,width:f64)->r.Point {
    return r.point(local(p.x,width),local(p.y,width),local(p.z,width));
}
fn candidate(links:List<u32>,p:r.Point,edge:f64,target:u32)->u32 {
    if !inside(p,edge) {return length(links);}
    var v:r.Point=p;
    var index:u32=0;
    var width:f64=edge;
    var depth:u32=0;
    for i in 0..8 {
        let first=links.at_or(index,0);
        if first>0&&depth<target {
            width=width*0.5f64;
            index=first+octant(v,width);
            v=descend(v,width);
            depth=depth+1;
        }
    }
    if depth<target {return index;}
    return length(links);
}
fn offsets()->List<r.Point> {
    var steps:Buffer<r.Point>=Buffer.empty();
    for i in 0..26 {
        let k=if i<13 {i} else {i+1};
        steps=steps.push(r.point(h.digit(quot_or(k,9,0)),h.digit(quot_or(k,3,0)),h.digit(k)));
    }
    return steps.freeze();
}
fn offset(v:f64,step:f64,width:f64)->f64 {
    if step<0f64 {return v-0.25f64;}
    if step>0f64 {return v+(width+0.25f64);}
    return v+width*0.5f64;
}
fn position(cell:Cell,step:r.Point)->r.Point {
    let p=cell.origin;
    let w=cell.width;
    return r.point(offset(p.x,step.x,w),offset(p.y,step.y,w),offset(p.z,step.z,w));
}
record Balance {used:u32,coarse:List<u32>,}
record Levels {used:u32,minimum:u32,maximum:u32,}
// Breadth-first children form a contiguous block at each depth. A tree
// spanning one or two levels already satisfies the neighbor constraint.
// Count those probes against the public budget even when no lookup runs.
fn levels(links:List<u32>)->Levels {
    var index:u32=0;
    var depth:u32=0;
    var end:u32=1;
    var next:u32=1;
    var used:u32=0;
    var minimum:u32=10;
    var maximum:u32=0;
    for first in links {
        if index==end {depth=depth+1;end=next;}
        if first>0 {next=first+8;} else {
            if depth<minimum {minimum=depth;}
            maximum=depth;
            if depth>=3 {used=used+26;}
        }
        index=index+1;
    }
    return Levels{used:used,minimum:minimum,maximum:maximum};
}
// One breadth-first child index per node is enough to reconstruct its
// bounds and look up every neighbor. Keep the first-seen split order.
fn deepLeaves(links:List<u32>,edge:f64,minimum:u32)->List<Cell> {
    let root=Cell{origin:r.zero(),width:edge,depth:0};
    let units=corners();
    var queue:Buffer<Cell>=Buffer.empty();
    queue=queue.push(root);
    var leaves:Buffer<Cell>=Buffer.empty();
    var index:u32=0;
    for first in links {
        let cell=queue.at_or(index,root);
        if first>0 {
            for unit in units {queue=queue.push(child(cell,unit));}
        } else {
            if cell.depth>minimum+1&&cell.depth>=3 {leaves=leaves.push(cell);}
        }
        index=index+1;
    }
    return leaves.freeze();
}
pub fn balance(links:List<u32>,edge:f64,budget:u32)->Balance {
    let stats=levels(links);
    let used=stats.used;
    if used>budget||stats.maximum<=stats.minimum+1 {return Balance{used:used,coarse:[]};}
    let directions=offsets();
    let size=length(links);
    let leaves=deepLeaves(links,edge,stats.minimum);
    var seen:Buffer<Bool>=buffer_fill(size,false);
    var coarse:Buffer<u32>=Buffer.empty();
    for cell in leaves {
        for step in directions {
            let k=candidate(links,position(cell,step),edge,cell.depth-1);
            if k<size&&!seen.at_or(k,false) {
                seen=seen.set(k,true);
                coarse=coarse.push(k);
            }
        }
    }
    return Balance{used:used,coarse:coarse.freeze()};
}

record Path {valid:Bool,point:r.Point,steps:List<u32>,}
fn fractional(p:r.Point,g:Grid)->r.Point {
    let d=r.sub(p,g.lo);
    return r.point(d.x/g.spacing.x,d.y/g.spacing.y,d.z/g.spacing.z);
}
fn close(v:f64,edge:f64)->f64 {return if v==edge {v-1e-9f64} else {v};}
pub fn path(g:Grid,p:r.Point,worldSpace:Bool,closed:Bool)->Path {
    let q=if worldSpace {fractional(p,g)} else {p};
    let u=if closed {r.point(close(q.x,g.edge),close(q.y,g.edge),close(q.z,g.edge))} else {q};
    if !inside(u,g.edge) {return Path{valid:false,point:u,steps:[]};}
    var ids:Buffer<u32>=Buffer.empty();
    var v:r.Point=u;
    var width:f64=g.edge;
    for i in 0..9 {
        if i<g.depth {
            width=width*0.5f64;
            ids=ids.push(octant(v,width));
            v=descend(v,width);
        }
    }
    return Path{valid:true,point:u,steps:ids.freeze()};
}
fn weight(side:f64,v:f64)->f64 {return if side!=0f64 {v} else {1f64-v};}
pub fn interpolate(values:List<f64>,cell:Cell,p:r.Point,iso:f64)->f64 {
    let u=m.divide(r.sub(p,cell.origin),cell.width);
    var sum:f64=0f64;
    var i:u32=0;
    for corner in corners() {
        let w=weight(corner.x,u.x)*weight(corner.y,u.y)*weight(corner.z,u.z);
        sum=sum+values.at_or(i,0f64)*w;
        i=i+1;
    }
    return sum+iso;
}
