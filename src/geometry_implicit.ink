module StudioGeometryImplicit;

import "rig.ink" as r;
import "geometry_math.ink" as m;
import "geometry_profile.ink" as poly;
import "geometry_recipes.ink" as recipes;
import "js_math.ink" as math;

record Axis {lo:f64,span:f64,n:u32,}
record Grid {x:Axis,y:Axis,z:Axis,step:f64,cells:u32,width:u32,plane:u32,samples:u32,}
fn divisions(span:r.Point,step:f64)->r.Point {
    return r.point(math.max(1f64,ceil(span.x/step)),math.max(1f64,ceil(span.y/step)),math.max(1f64,ceil(span.z/step)));
}
fn volume(n:r.Point)->f64 {return n.x*n.y*n.z;}
fn axis(lo:f64,size:f64,n:f64)->Axis {return Axis{lo:lo,span:size,n:m.unsigned(n)};}
pub fn grid(lo:r.Point,hi:r.Point,resolution:f64,budget:u32)->Grid {
    let size=r.sub(hi,lo);
    let limit=f64_from_u32(budget);
    let extent=math.max(size.x,math.max(size.y,size.z));
    var step:f64=math.max(resolution,extent/limit);
    var n:r.Point=divisions(size,step);
    // The initial step spans at most two million cells per axis. Even a
    // cube reaches its budget within 80 applications of the 1.15 factor.
    for i in 0..80 {
        if volume(n)>limit {
            step=step*1.15f64;
            n=divisions(size,step);
        }
    }
    let width=m.unsigned(n.x)+1;
    let plane=width*(m.unsigned(n.y)+1);
    return Grid{x:axis(lo.x,size.x,n.x),y:axis(lo.y,size.y,n.y),z:axis(lo.z,size.z,n.z),
        step:step,cells:m.unsigned(volume(n)),width:width,plane:plane,samples:plane*(m.unsigned(n.z)+1)};
}
fn coordinate(a:Axis,i:f64)->f64 {return a.lo+(a.span*i)/f64_from_u32(a.n);}
pub fn coordinates(a:Axis,start:u32,n:u32)->List<f64> {
    return poly.indices(n).map(fn(i)=>coordinate(a,f64_from_u32(start+i)));
}
fn at(g:Grid,p:r.Point)->r.Point {
    return r.point(coordinate(g.x,p.x),coordinate(g.y,p.y),coordinate(g.z,p.z));
}
fn site(g:Grid,k:u32)->r.Point {
    let x=rem_or(k,g.width,0);
    let y=quot_or(rem_or(k,g.plane,0),g.width,0);
    let z=quot_or(k,g.plane,0);
    return r.point(f64_from_u32(x),f64_from_u32(y),f64_from_u32(z));
}

record Cell {positions:List<r.Point>,values:List<f64>,}
record Edge {origin:r.Point,delta:r.Point,linear:f64,lo:f64,hi:f64,p:r.Point,}
record Patch {inside:r.Point,edges:List<Edge>,}
record Face {a:r.Point,b:r.Point,c:r.Point,normal:r.Point,emit:Bool,}
fn mixed(values:List<f64>)->Bool {
    var valid:Bool=true;
    var low:Bool=false;
    var high:Bool=false;
    for v in values {
        if is_nan(v) {valid=false;}
        if v<0f64 {low=true;} else {high=true;}
    }
    return valid&&low&&high;
}
fn corners()->List<r.Point> {
    return recipes.implicitCorners().map(fn(p)=>r.point(p.at_or(0,0f64),p.at_or(1,0f64),p.at_or(2,0f64)));
}
fn partitions()->List<List<u32>> {
    return recipes.implicitTets().map(fn(t)=>t.map(fn(i)=>m.unsigned(i)));
}
fn distances(a:List<f64>,b:List<f64>,c:List<f64>,d:List<f64>,i:u32)->List<f64> {
    return [a.at_or(i,0f64),a.at_or(i+1,0f64),b.at_or(i+1,0f64),b.at_or(i,0f64),
        c.at_or(i,0f64),c.at_or(i+1,0f64),d.at_or(i+1,0f64),d.at_or(i,0f64)];
}
fn strip(g:Grid,first:u32,a:List<f64>,b:List<f64>,c:List<f64>,d:List<f64>)->List<Cell> {
    if length(a)<2 {return [];}
    let units=corners();
    var cells:Buffer<Cell>=Buffer.empty();
    for i in poly.indices(length(a)-1) {
        let p=site(g,first+i);
        if p.x<f64_from_u32(g.x.n)&&p.y<f64_from_u32(g.y.n)&&p.z<f64_from_u32(g.z.n) {
            let values=distances(a,b,c,d,i);
            if mixed(values) {
                let ps=units.map(fn(delta)=>at(g,r.add(p,delta)));
                cells=cells.push(Cell{positions:ps,values:values});
            }
        }
    }
    return cells.freeze();
}
fn vertex(cell:Cell,i:u32)->r.Point {return cell.positions.at_or(i,r.zero());}
fn distance(cell:Cell,i:u32)->f64 {return cell.values.at_or(i,0f64);}
fn edge(cell:Cell,i:u32,j:u32,refine:Bool)->Edge {
    let swap=refine&&distance(cell,i)>=0f64;
    let a=if swap {j} else {i};
    let b=if swap {i} else {j};
    let origin=vertex(cell,a);
    let delta=r.sub(vertex(cell,b),origin);
    let linear=distance(cell,a)/(distance(cell,a)-distance(cell,b));
    let t=if refine {0.5f64} else {linear};
    return Edge{origin:origin,delta:delta,linear:linear,lo:0f64,hi:1f64,p:m.mad(origin,delta,t)};
}
pub fn bisect(e:Edge,value:f64,missing:Bool)->Edge {
    if missing {return Edge{..e,p:m.mad(e.origin,e.delta,e.linear)};}
    let mid=(e.lo+e.hi)*0.5f64;
    let lo=if value<0f64 {mid} else {e.lo};
    let hi=if value<0f64 {e.hi} else {mid};
    return Edge{..e,lo:lo,hi:hi,p:m.mad(e.origin,e.delta,(lo+hi)*0.5f64)};
}
fn crossings(cell:Cell,low:List<u32>,high:List<u32>,refine:Bool)->List<Edge> {
    let a=low.at_or(0,0);
    let c=high.at_or(0,0);
    if length(low)==1 {return high.map(fn(i)=>edge(cell,a,i,refine));}
    if length(high)==1 {return low.map(fn(i)=>edge(cell,c,i,refine));}
    let b=low.at_or(1,0);
    let e=high.at_or(1,0);
    return [edge(cell,a,c,refine),edge(cell,a,e,refine),edge(cell,b,e,refine),edge(cell,b,c,refine)];
}
fn partition(cell:Cell,tets:List<List<u32>>,refine:Bool)->List<Patch> {
    var patches:Buffer<Patch>=Buffer.empty();
    for tet in tets {
        let low=tet.filter(fn(i)=>distance(cell,i)<0f64);
        let high=tet.filter(fn(i)=>distance(cell,i)>=0f64);
        if length(low)>0&&length(high)>0 {
            let sum=foldl(low,r.zero(),fn(i)=>fn(v)=>r.add(v,vertex(cell,i)));
            let inside=r.scale(sum,1f64/f64_from_u32(length(low)));
            patches=patches.push(Patch{inside:inside,edges:crossings(cell,low,high,refine)});
        }
    }
    return patches.freeze();
}
pub fn patches(g:Grid,first:u32,a:List<f64>,b:List<f64>,c:List<f64>,d:List<f64>)->List<Patch> {
    let tets=partitions();
    var out:Buffer<Patch>=Buffer.empty();
    for cell in strip(g,first,a,b,c,d) {
        for patch in partition(cell,tets,true) {out=out.push(patch);}
    }
    return out.freeze();
}
fn rounded(p:r.Point)->r.Point {return r.point(math.fround(p.x),math.fround(p.y),math.fround(p.z));}
fn oriented(a:r.Point,b:r.Point,c:r.Point,n:r.Point,reverse:Bool,stream:Bool)->Face {
    if !stream {return Face{a:a,b:b,c:c,normal:n,emit:true};}
    let size=m.len(n);
    let recompute=reverse&&(n.x==0f64||n.y==0f64||n.z==0f64);
    let raw=if recompute {r.cross(r.sub(b,a),r.sub(c,a))} else {if reverse {r.scale(n,-1f64)} else {n}};
    let normal=if size>1e-9f64 {rounded(m.divide(raw,size))} else {r.point(0f64,1f64,0f64)};
    return Face{a:rounded(a),b:rounded(b),c:rounded(c),normal:normal,emit:size>=1e-8f64*1e-8f64};
}
fn triangle(a:r.Point,b:r.Point,c:r.Point,inside:r.Point,stream:Bool)->Face {
    let n=r.cross(r.sub(b,a),r.sub(c,a));
    let mid=r.scale(r.add(r.add(a,b),c),1f64/3f64);
    if r.dot(n,r.sub(mid,inside))<0f64 {return oriented(a,c,b,n,true,stream);}
    return oriented(a,b,c,n,false,stream);
}
pub fn faces(q:List<r.Point>,inside:r.Point,stream:Bool)->List<Face> {
    let a=q.at_or(0,r.zero());
    let c=q.at_or(2,r.zero());
    let first=triangle(a,q.at_or(1,r.zero()),c,inside,stream);
    if length(q)==3 {return [first];}
    return [first,triangle(a,c,q.at_or(3,r.zero()),inside,stream)];
}
// The common linear path emits a whole strip in one call. Refined edges
// above preserve the external field callback order one tetrahedron at a time.
fn linear(cell:Cell,tets:List<List<u32>>,stream:Bool)->List<Face> {
    var out:Buffer<Face>=Buffer.empty();
    for patch in partition(cell,tets,false) {
        let q=patch.edges.map(fn(e)=>e.p);
        for face in faces(q,patch.inside,stream) {out=out.push(face);}
    }
    return out.freeze();
}
pub fn triangles(g:Grid,first:u32,a:List<f64>,b:List<f64>,c:List<f64>,d:List<f64>,stream:Bool)->List<Face> {
    let tets=partitions();
    var out:Buffer<Face>=Buffer.empty();
    for cell in strip(g,first,a,b,c,d) {
        for face in linear(cell,tets,stream) {out=out.push(face);}
    }
    return out.freeze();
}
