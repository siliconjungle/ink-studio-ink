module StudioGeometrySampled;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "js_math.ink" as math;

record Index { x:u32,y:u32,z:u32, }
record Grid {
    lo:r.Point,hi:r.Point,step:r.Point,size:Index,bricks:Index,
    pitch:u32,plane:u32,count:u32,brickCount:u32,valid:Bool,
}
record Probe { start:u32,t:r.Point, }
record Cell { a:f64,x:f64,y:f64,z:f64,xy:f64,xz:f64,yz:f64,xyz:f64, }
fn minimum(a:u32,b:u32)->u32 {return if a<b {a} else {b};}
fn seq(n:u32)->List<u32> {return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(unused)=>i);}
fn index(x:u32,y:u32,z:u32)->Index {return Index{x:x,y:y,z:z};}
fn point(i:Index)->r.Point {return r.point(f64_from_u32(i.x),f64_from_u32(i.y),f64_from_u32(i.z));}
fn integer(p:r.Point)->Index {return index(m.unsigned(p.x),m.unsigned(p.y),m.unsigned(p.z));}
fn volume(size:Index)->u32 {return size.x*size.y*size.z;}
fn address(size:Index,i:Index)->u32 {return i.x+size.x*(i.y+size.y*i.z);}
fn coordinate(size:Index,k:u32)->Index {
    return index(rem_or(k,size.x,0),rem_or(quot_or(k,size.x,0),size.y,0),quot_or(k,size.x*size.y,0));
}
fn group(i:Index,n:u32)->Index {return index(quot_or(i.x,n,0),quot_or(i.y,n,0),quot_or(i.z,n,0));}
fn scale(i:Index,n:u32)->Index {return index(i.x*n,i.y*n,i.z*n);}
fn area(size:Index)->Index {return index(size.x+1,size.y+1,size.z+1);}
fn multiply(a:r.Point,b:r.Point)->r.Point {return r.point(a.x*b.x,a.y*b.y,a.z*b.z);}
fn divide(a:r.Point,b:r.Point)->r.Point {return r.point(a.x/b.x,a.y/b.y,a.z/b.z);}
fn extent(lo:f64,hi:f64)->Bool {return is_finite(hi)&&hi>lo;}
pub fn grid(lo:r.Point,step:r.Point,shape:Index)->Grid {
    let size=index(shape.x-1,shape.y-1,shape.z-1);
    let hi=r.add(lo,multiply(point(size),step));
    let bricks=group(index(size.x+3,size.y+3,size.z+3),4);
    let valid=extent(lo.x,hi.x)&&extent(lo.y,hi.y)&&extent(lo.z,hi.z);
    return Grid{lo:lo,hi:hi,step:step,size:size,bricks:bricks,pitch:shape.x,plane:shape.x*shape.y,
        count:volume(size),brickCount:volume(bricks),valid:valid};
}
fn restrict(v:f64,n:u32)->f64 {return math.max(0f64,math.min(f64_from_u32(n),v));}
fn locate(v:f64,n:u32)->u32 {return minimum(m.unsigned(floor(v)),n-1);}
pub fn probe(g:Grid,p:r.Point)->Probe {
    let q=divide(r.sub(p,g.lo),g.step);
    let n=g.size;
    let bounded=r.point(restrict(q.x,n.x),restrict(q.y,n.y),restrict(q.z,n.z));
    let at=index(locate(bounded.x,n.x),locate(bounded.y,n.y),locate(bounded.z,n.z));
    return Probe{start:address(area(n),at),t:r.sub(bounded,point(at))};
}
fn corners(data:List<f64>,i:u32,pitch:u32,plane:u32)->Cell {
    return Cell{a:data.at_or(i,0f64),x:data.at_or(i+1,0f64),y:data.at_or(i+pitch,0f64),
        z:data.at_or(i+plane,0f64),xy:data.at_or(i+pitch+1,0f64),xz:data.at_or(i+plane+1,0f64),
        yz:data.at_or(i+plane+pitch,0f64),xyz:data.at_or(i+plane+pitch+1,0f64)};
}
fn mix(a:f64,b:f64,c:f64,d:f64,x:f64,y:f64)->f64 {return r.mix(r.mix(a,b,x),r.mix(c,d,x),y);}
pub fn value(c:Cell,t:r.Point)->f64 {
    return r.mix(mix(c.a,c.x,c.y,c.xy,t.x,t.y),mix(c.z,c.xz,c.yz,c.xyz,t.x,t.y),t.z);
}
fn inner(x:f64,n:u32,h:f64,eps:f64)->Bool {
    let i=floor(x);
    let t=x-i;
    return i>=0f64 && i<f64_from_u32(n) && math.min(t,1f64-t)*h>eps;
}
pub fn stencil(g:Grid,p:r.Point,e:f64)->List<Probe> {
    let q=divide(r.sub(p,g.lo),g.step);
    if inner(q.x,g.size.x,g.step.x,e)&&inner(q.y,g.size.y,g.step.y,e)&&inner(q.z,g.size.z,g.step.z,e) {
        return [probe(g,p)];
    }
    return [probe(g,r.point(p.x+e,p.y,p.z)),probe(g,r.point(p.x-e,p.y,p.z)),
        probe(g,r.point(p.x,p.y+e,p.z)),probe(g,r.point(p.x,p.y-e,p.z)),
        probe(g,r.point(p.x,p.y,p.z+e)),probe(g,r.point(p.x,p.y,p.z-e))];
}
pub fn gradient(c:Cell,t:r.Point,h:r.Point,e:f64)->r.Point {
    return r.point(mix(c.x-c.a,c.xy-c.y,c.xz-c.z,c.xyz-c.yz,t.y,t.z)*(2f64*e/h.x),
        mix(c.y-c.a,c.xy-c.x,c.yz-c.z,c.xyz-c.xz,t.x,t.z)*(2f64*e/h.y),
        mix(c.z-c.a,c.xz-c.x,c.yz-c.y,c.xyz-c.xy,t.x,t.y)*(2f64*e/h.z));
}
pub fn differences(v:List<f64>)->r.Point {
    return r.point(v.at_or(0,0f64)-v.at_or(1,0f64),v.at_or(2,0f64)-v.at_or(3,0f64),v.at_or(4,0f64)-v.at_or(5,0f64));
}

// Each brick owns at most four cells per axis plus one shared sample
// boundary. No ray needs a transfer proportional to the complete volume.
record Layout { start:Index,size:Index,pitch:u32,plane:u32,rows:List<u32>, }
record Brick { start:Index,size:Index,pitch:u32,plane:u32,data:List<f64>, }
fn rowStart(g:Grid,start:Index,n:u32,i:u32)->u32 {
    return start.x+(start.y+rem_or(i,n,0))*g.pitch+(start.z+quot_or(i,n,0))*g.plane;
}
pub fn layout(g:Grid,id:u32)->Layout {
    let start=scale(coordinate(g.bricks,id),4);
    let n=g.size;
    let size=index(minimum(4,n.x-start.x),minimum(4,n.y-start.y),minimum(4,n.z-start.z));
    let rows=seq((size.y+1)*(size.z+1)).map(fn(i)=>rowStart(g,start,size.y+1,i));
    return Layout{start:start,size:size,pitch:size.x+1,plane:(size.x+1)*(size.y+1),rows:rows};
}
pub fn layouts(g:Grid,first:u32,n:u32)->List<Layout> {return seq(n).map(fn(i)=>layout(g,first+i));}
fn cell(b:Brick,i:Index)->Cell {
    return corners(b.data,i.x+i.y*b.pitch+i.z*b.plane,b.pitch,b.plane);
}
fn maximum(a:f64,b:f64,c:f64,d:f64)->f64 {return math.max(math.max(a,b),math.max(c,d));}
fn magnitude(c:Cell)->f64 {
    let low=maximum(-c.a,-c.x,-c.y,-c.z);
    let negative=math.max(low,maximum(-c.xy,-c.xz,-c.yz,-c.xyz));
    if negative<0f64 {return -1f64;}
    let high=maximum(c.a,c.x,c.y,c.z);
    let positive=math.max(high,maximum(c.xy,c.xz,c.yz,c.xyz));
    return if positive<0f64 {-1f64} else {math.max(negative,positive)};
}
fn classify(b:Brick)->f64 {
    var result:f64= -1f64;
    for i in seq(volume(b.size)) {
        let c=cell(b,coordinate(b.size,i));
        result=math.max(result,magnitude(c));
    }
    return result;
}
pub fn classifyBricks(bricks:List<Brick>)->List<f64> {return bricks.map(fn(b)=>classify(b));}

record Level { size:Index,occupancy:List<u32>, }
fn parent(level:Level)->Level {
    let size=group(area(level.size),2);
    var out:Buffer<u32>=buffer_fill(volume(size),0);
    var i:u32=0;
    for v in level.occupancy {
        if v!=0 {out=out.set(address(size,group(coordinate(level.size,i),2)),1);}
        i=i+1;
    }
    return Level{size:size,occupancy:out.freeze()};
}
fn descend(level:Level,above:Level,span:u32)->Level {
    var cells:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for v in level.occupancy {
        let k=address(above.size,group(coordinate(level.size,i),2));
        let ancestor=above.occupancy.at_or(k,0);
        let empty=if ancestor>1 {ancestor} else {span};
        cells=cells.push(if v!=0 {1} else {empty});
        i=i+1;
    }
    return Level{size:level.size,occupancy:cells.freeze()};
}
record Tree { spans:List<u32>,magnitude:f64, }
pub fn tree(g:Grid,values:List<f64>)->Tree {
    let root=Level{size:g.bricks,occupancy:values.map(fn(v)=>if v>=0f64 {1} else {0})};
    var levels:List<Level>=[root];
    var top:Level=root;
    for i in 0..5 {
        if volume(top.size)>1 {
            top=parent(top);
            levels=levels.concat([top]);
        }
    }
    var result:Level=Level{size:index(0,0,0),occupancy:[]};
    for i in seq(length(levels)) {
        let depth=length(levels)-i-1;
        result=descend(levels.at_or(depth,root),result,wrapping_shl(4,depth));
    }
    let largest=foldl(values,0f64,fn(v)=>fn(best)=>math.max(v,best));
    return Tree{spans:result.occupancy,magnitude:largest};
}
