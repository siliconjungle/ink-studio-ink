module StudioGeometrySampledTiles;
import "geometry_sampled.ink" as grid;
import "geometry_math.ink" as m;
import "rig.ink" as r;
import "js_math.ink" as math;

// Examine lattice edges perpendicular to one side of a surface brick.
// Each result is rounded outward in units of 1/32 of a cell.
record Scan { width:u32,step:u32,us:u32,nu:u32,vs:u32,nv:u32, }
fn scan(width:u32,step:u32,us:u32,nu:u32,vs:u32,nv:u32)->Scan {
    return Scan{width:width,step:step,us:us,nu:nu,vs:vs,nv:nv};
}
fn offset(s:Scan,i:u32,reverse:Bool)->u32 {return (if reverse {s.width-i} else {i})*s.step;}
fn first(data:List<f64>,s:Scan,i:u32,reverse:Bool,negative:Bool,limit:f64)->f64 {
    let at=offset(s,i,reverse);
    let previous=offset(s,if i==0 {0} else {i-1},reverse);
    var earliest:f64=math.infinity();
    for v in grid.seq(s.nv+1) {
        for u in grid.seq(s.nu+1) {
            let delta=v*s.vs+u*s.us;
            let value=data.at_or(at+delta,0f64);
            if (negative&&value>=limit)||(!negative&&value<=limit) {
                let from=data.at_or(previous+delta,0f64);
                earliest=if i==0 {0f64} else {math.min(earliest,(from-limit)/(from-value))};
            }
        }
    }
    return earliest;
}
fn edge(data:List<f64>,s:Scan,reverse:Bool,guard:f64)->f64 {
    let negative=data.at_or(offset(s,0,reverse),0f64)<0f64;
    let limit=if negative {-guard} else {guard};
    var result:f64=math.infinity();
    for i in grid.seq(s.width+1) {
        if !is_finite(result) {
            let hit=first(data,s,i,reverse,negative,limit);
            if is_finite(hit) {result=math.max(0f64,floor((f64_from_u32(i)-1f64+hit)*32f64-1e-10f64));}
        }
    }
    return if is_finite(result) {result/32f64} else {0f64};
}
record Box { start:r.Point,lo:r.Point,hi:r.Point, }
fn box(b:grid.Brick,guard:f64)->Box {
    let n=b.size;
    let x=scan(n.x,1,b.pitch,n.y,b.plane,n.z);
    let y=scan(n.y,b.pitch,1,n.x,b.plane,n.z);
    let z=scan(n.z,b.plane,1,n.x,b.pitch,n.y);
    let start=grid.point(b.start);
    let low=r.point(edge(b.data,x,false,guard),edge(b.data,y,false,guard),edge(b.data,z,false,guard));
    let high=r.point(edge(b.data,x,true,guard),edge(b.data,y,true,guard),edge(b.data,z,true,guard));
    return Box{start:start,lo:r.add(start,low),hi:r.sub(r.add(start,grid.point(n)),high)};
}
pub fn boxes(bricks:List<grid.Brick>,magnitude:f64)->List<Box> {
    let guard=magnitude*1.8189894035458565e-12f64;
    return bricks.map(fn(b)=>box(b,guard));
}

record Camera { matrix:r.Matrix,eye:r.Point,ortho:Bool,focal:f64,width:f64,height:f64,cols:u32,rows:u32, }
pub fn camera(view:r.Matrix,eye:r.Point,ortho:Bool,focal:f64,width:f64,height:f64)->Camera {
    return Camera{matrix:m.inv(view),eye:eye,ortho:ortho,focal:focal,width:width,height:height,
        cols:m.unsigned(ceil(width/8f64)),rows:m.unsigned(ceil(height/8f64))};
}
fn eyeSpace(g:grid.Grid,c:Camera,q:r.Point)->r.Point {
    return r.sub(r.add(g.lo,grid.multiply(q,g.step)),c.eye);
}
fn toCamera(g:grid.Grid,c:Camera,q:r.Point)->r.Point {return r.apply(c.matrix,eyeSpace(g,c,q));}
fn abs(p:r.Point)->r.Point {return r.point(math.abs(p.x),math.abs(p.y),math.abs(p.z));}
record Screen { left:f64,right:f64,top:f64,bottom:f64, }
fn orthographic(g:grid.Grid,c:Camera,b:Box)->Screen {
    let center=toCamera(g,c,r.scale(r.add(b.lo,b.hi),0.5f64));
    let h=grid.multiply(r.scale(r.sub(b.hi,b.lo),0.5f64),g.step);
    let x=r.dot(abs(c.matrix.x),h);
    let y=r.dot(abs(c.matrix.y),h);
    return Screen{left:c.width/2f64+(center.x-x)*c.focal,right:c.width/2f64+(center.x+x)*c.focal,
        top:c.height/2f64-(center.y+y)*c.focal,bottom:c.height/2f64-(center.y-y)*c.focal};
}
fn vertex(b:Box,i:u32)->r.Point {
    return r.point(if (i&1)!=0 {b.hi.x} else {b.lo.x},if (i&2)!=0 {b.hi.y} else {b.lo.y},
        if (i&4)!=0 {b.hi.z} else {b.lo.z});
}
fn extend(previous:Screen,c:Camera,p:r.Point)->Screen {
    let scale=c.focal/(-p.z);
    let x=c.width/2f64+p.x*scale;
    let y=c.height/2f64-p.y*scale;
    return Screen{left:math.min(previous.left,x),right:math.max(previous.right,x),
        top:math.min(previous.top,y),bottom:math.max(previous.bottom,y)};
}
fn perspective(g:grid.Grid,c:Camera,b:Box)->Screen {
    let inf=math.infinity();
    let start=Screen{left:inf,right: -inf,top:inf,bottom: -inf};
    return repeat(8,start,fn(i)=>fn(s)=>extend(s,c,toCamera(g,c,vertex(b,i))));
}
fn low(start:f64,x:f64)->f64 {return math.max(start,ceil(x)-1f64);}
fn high(n:u32,start:f64,x:f64)->f64 {return math.min(f64_from_u32(n),math.min(start+4f64,floor(x)+1f64));}
fn pick(d:r.Point,a:r.Point,b:r.Point)->f64 {
    return d.x*(if d.x<0f64 {b.x} else {a.x})+d.y*(if d.y<0f64 {b.y} else {a.y})+
        d.z*(if d.z<0f64 {b.z} else {a.z});
}
record Depth { near:f64,far:f64, }
fn depths(g:grid.Grid,c:Camera,b:Box)->Depth {
    let s=b.start;
    let a=eyeSpace(g,c,r.point(low(s.x,b.lo.x),low(s.y,b.lo.y),low(s.z,b.lo.z)));
    let n=g.size;
    let e=eyeSpace(g,c,r.point(high(n.x,s.x,b.hi.x),high(n.y,s.y,b.hi.y),high(n.z,s.z,b.hi.z)));
    let d=r.scale(c.matrix.z,-1f64);
    return Depth{near:pick(d,a,e),far:pick(d,e,a)};
}
record Rect { x:u32,y:u32,width:u32,height:u32,near:f64,far:f64, }
record Projection { valid:Bool,rects:List<Rect>, }
fn rect(c:Camera,screen:Screen,range:Depth)->Rect {
    let x=math.max(0f64,floor((screen.left-1f64)/8f64));
    let y=math.max(0f64,floor((screen.top-1f64)/8f64));
    let endX=math.min(f64_from_u32(c.cols)-1f64,floor((screen.right+1f64)/8f64));
    let endY=math.min(f64_from_u32(c.rows)-1f64,floor((screen.bottom+1f64)/8f64));
    let margin=1e-10f64*math.max(1f64,math.max(math.abs(range.near),math.abs(range.far)));
    return Rect{x:m.unsigned(x),y:m.unsigned(y),width:m.unsigned(math.max(0f64,endX+1f64-x)),
        height:m.unsigned(math.max(0f64,endY+1f64-y)),near:range.near-margin,far:range.far+margin};
}
pub fn project(g:grid.Grid,c:Camera,regions:List<Box>)->Projection {
    var rectangles:Buffer<Rect>=Buffer.empty();
    var valid:Bool=true;
    for region in regions {
        let range=depths(g,c,region);
        if !c.ortho&&range.near<=1e-6f64 {valid=false;}
        if valid {
            let screen=if c.ortho {orthographic(g,c,region)} else {perspective(g,c,region)};
            let bounds=rect(c,screen,range);
            if bounds.height>0&&bounds.width>0 {rectangles=rectangles.push(bounds);}
        }
    }
    return Projection{valid:valid,rects:rectangles.freeze()};
}
record Tiles { near:List<f64>,far:List<f64>, }
pub fn ranges(cols:u32,firstRow:u32,rows:u32,rectangles:List<Rect>)->Tiles {
    var near:Buffer<f64>=buffer_fill(cols*rows,math.infinity());
    var far:Buffer<f64>=buffer_fill(cols*rows,-math.infinity());
    for b in rectangles {
        let lo=if b.y>firstRow {b.y} else {firstRow};
        let hi=grid.minimum(firstRow+rows,b.y+b.height);
        if lo<hi {
            for j in grid.seq(hi-lo) {
                let start=b.x+cols*(j+lo-firstRow);
                for i in grid.seq(b.width) {
                    let k=start+i;
                    let a=math.min(near.at_or(k,math.infinity()),b.near);
                    let z=math.max(far.at_or(k,-math.infinity()),b.far);
                    near=near.set(k,a);
                    far=far.set(k,z);
                }
            }
        }
    }
    return Tiles{near:near.freeze(),far:far.freeze()};
}
