module StudioNavigation;
import "portagents_tilemath.ink" as f;
import "js_number.ink" as n;
import "js_math.ink" as m;
import "geometry_math.ink" as v;
import "rig.ink" as r;
import "portagents_contract.ink" as c;

record Grid {x0:f64,z0:f64,x1:f64,z1:f64,nx:f64,nz:f64,dx:f64,dz:f64,size:f64,nearLimit:f64,sampleStep:f64,valid:Bool,}
record Pair {a:f64,b:f64,}
record Tile {col:f64,row:f64,u:f64,w:f64,px:f64,pz:f64,}
record Area {min:List<f64>,max:List<f64>,}
pub fn grid(x0:f64,z0:f64,x1:f64,z1:f64,cell:f64,size:f64)->Grid {
    let nx=ceil((x1-x0)/cell)+1f64;
    let nz=ceil((z1-z0)/cell)+1f64;
    let dx=(x1-x0)/(nx-1f64);
    let dz=(z1-z0)/(nz-1f64);
    return Grid{x0:x0,z0:z0,x1:x1,z1:z1,nx:nx,nz:nz,dx:dx,dz:dz,size:size,nearLimit:2f64*m.hypot_all([dx,dz]),
        sampleStep:m.min(dx,dz)/3f64,valid:c.integer(nx*nz,1f64,9007199254740991f64)&&nx>1f64&&nz>1f64&&dx>1e-8f64&&dz>1e-8f64};
}
fn xAt(g:Grid,i:f64)->f64 {return f.xAt(i,g.nx,g.x1,g.x0,g.dx);}
fn zAt(g:Grid,i:f64)->f64 {return f.zAt(i,g.nz,g.z1,g.z0,g.dz);}
fn nearest(g:Grid,x:f64,z:f64)->Pair {return Pair{a:n.round((x-g.x0)/g.dx),b:n.round((z-g.z0)/g.dz)};}
pub fn tile(g:Grid,index:f64)->Tile {
    let i=n.remainder(index,g.nx);
    let j=floor(index/g.nx);
    return Tile{col:i,row:j,u:floor(i/g.size),w:floor(j/g.size),px:xAt(g,i),pz:zAt(g,j)};
}
pub fn pad(g:Grid,radius:f64)->f64 {return radius+m.max(g.dx,g.dz);}
pub fn bounds(g:Grid,u:f64,w:f64,p:f64)->Area {
    let highX=m.min(g.nx-1f64,(u+1f64)*g.size-1f64);
    let highZ=m.min(g.nz-1f64,(w+1f64)*g.size-1f64);
    return Area{min:[xAt(g,u*g.size)-p,zAt(g,w*g.size)-p],max:[xAt(g,highX)+p,zAt(g,highZ)+p]};
}
pub fn include(area:Area,x:f64,z:f64,p:f64)->Area {
    return Area{min:[m.min(area.min.at_or(0,0f64),x-p),m.min(area.min.at_or(1,0f64),z-p)],
        max:[m.max(area.max.at_or(0,0f64),x+p),m.max(area.max.at_or(1,0f64),z+p)]};
}
fn inside(g:Grid,i:f64,j:f64)->Bool {return i>=0f64&&i<g.nx&&j>=0f64&&j<g.nz;}
pub fn near(g:Grid,x:f64,z:f64)->List<f64> {
    let q=nearest(g,x,z);
    var values:Buffer<f64>=Buffer.empty();
    for v0 in [-1f64,0f64,1f64] {
        for u in [-1f64,0f64,1f64] {
            let i=q.a+u;
            let j=q.b+v0;
            if inside(g,i,j) {values=values.push(f.keyOf(i,j,g.nx));}
        }
    }
    return values.freeze();
}
pub fn lattice(g:Grid,x:f64,z:f64)->f64 {
    let q=nearest(g,x,z);
    if !inside(g,q.a,q.b)||m.abs(xAt(g,q.a)-x)>1e-8f64||m.abs(zAt(g,q.b)-z)>1e-8f64 {return -1f64;}
    return f.keyOf(q.a,q.b,g.nx);
}
pub fn neighbors(g:Grid,i:f64,j:f64)->List<f64> {
    let a=[1f64,0f64,-1f64,0f64,1f64,-1f64,-1f64,1f64];
    let b=[0f64,1f64,0f64,-1f64,1f64,1f64,-1f64,-1f64];
    var values:Buffer<f64>=Buffer.empty();
    var k:u32=0;
    for di in a {
        let x=i+di;
        let z=j+b.at_or(k,0f64);
        if inside(g,x,z) {values=values.push(f.keyOf(x,z,g.nx));}
        k=k+1;
    }
    return values.freeze();
}
pub fn horizontal(a:r.Point,b:r.Point)->f64 {return m.hypot_all([a.x-b.x,a.z-b.z]);}
pub fn direction(a:r.Point,b:r.Point)->r.Point {return v.norm(r.sub(b,a),r.zero());}
pub fn owner(g:Grid,p:r.Point)->Pair {
    let q=nearest(g,p.x,p.z);
    return Pair{a:floor(q.a/g.size),b:floor(q.b/g.size)};
}
pub fn direct(g:Grid,start:r.Point,end:r.Point)->Bool {
    let a=owner(g,start);
    let b=owner(g,end);
    return a.a==b.a&&a.b==b.b&&horizontal(start,end)<=g.nearLimit;
}
pub fn adjacent(i:f64,j:f64,x:f64,z:f64)->Bool {return m.abs(i-x)<=1f64&&m.abs(j-z)<=1f64;}
pub fn off(height:f64,actual:f64)->Bool {return m.abs(height-actual)>1e-8f64;}
pub fn total(a:f64,b:f64)->f64 {return a+b;}
pub fn candidate(distance:f64,origin:f64,cost:f64,index:f64,first:f64,hasFirst:Bool)->Pair {
    let value=distance+origin;
    let take=value<cost||(value==cost&&hasFirst&&index<first);
    return Pair{a:if take {1f64} else {0f64},b:value};
}

record Path {points:List<u32>,tiles:List<u32>,length:f64,}
pub fn path(g:Grid,rows:List<r.Point>)->Path {
    var points:Buffer<u32>=Buffer.empty();
    var tiles:Buffer<u32>=Buffer.empty();
    var distance:f64=0f64;
    var previous:Pair=Pair{a:0f64,b:0f64};
    var last:r.Point=r.zero();
    var i:u32=0;
    for p in rows {
        if i==0||horizontal(last,p)>1e-8f64 {
            if i>0 {distance=distance+v.dist(last,p);}
            points=points.push(i);
            last=p;
        }
        let tile=owner(g,p);
        if i==0||tile.a!=previous.a||tile.b!=previous.b {tiles=tiles.push(i);}
        previous=tile;
        i=i+1;
    }
    return Path{points:points.freeze(),tiles:tiles.freeze(),length:distance};
}
record Entry {index:f64,priority:f64,cost:f64,}
pub fn offer(index:f64,cost:f64,best:f64,p:r.Point,end:r.Point)->Entry {
    if !is_finite(cost)||cost>=best {return Entry{index:index,priority:-1f64,cost:cost};}
    return Entry{index:index,priority:cost+horizontal(p,end),cost:cost};
}
fn before(a:Entry,b:Entry)->Bool {return a.priority<b.priority||(a.priority==b.priority&&a.index<b.index);}
pub fn parent(i:u32)->u32 {return quot_or(i-1,2,0);}
pub fn rise(value:Entry,above:Entry)->Bool {return before(value,above);}
pub fn left(i:u32)->u32 {return i*2+1;}
pub fn sink(last:Entry,a:Entry,b:Entry)->u32 {
    if before(b,a) {return if before(b,last) {2} else {0};}
    return if before(a,last) {1} else {0};
}
pub fn appended(matches:List<Bool>,before:u32,after:u32)->List<u32> {
    let zero:u32=0;
    let first=repeat_until(length(matches),zero,fn(i)=> !matches.at_or(i,false),fn(j)=>fn(i)=>i+1);
    let count=before+after-first-first;
    return buffer_fill(count,0).freeze().map_indexed(fn(i)=>fn(x)=>if i<before-first {i+first} else {i+first+first});
}
