module StudioGeometryPatch;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "physics_terrain.ink" as terrain;
import "noise.ink" as noise;
import "js_math.ink" as math;

// A patch draw depends only on its serialized rectangle and the user seed.
// Passing the running hash between chunks keeps long UTF-16 keys bounded.
pub fn hash(units:List<u32>,seed:u32)->u32 {
    return foldl(units,seed,fn(unit)=>fn(h)=>(h^unit)*16777619);
}
pub fn hash01(value:u32)->f64 {return noise.fraction(terrain.finish(value));}

record UV { u:f64,v:f64, }
record Window { x0:f64,x1:f64,y0:f64,y1:f64, }
record Region { window:Window,ids:List<u32>, }
record Decision { children:List<Region>,blocked:Bool, }
record ErrorMeasure { extent:f64,offset:f64,bend:f64, }
fn uv(x:f64,y:f64)->UV {return UV{u:x,v:y};}
fn window(x0:f64,x1:f64,y0:f64,y1:f64)->Window {return Window{x0:x0,x1:x1,y0:y0,y1:y1};}
fn partition(a:f64,b:f64,i:u32,n:u32)->f64 {return a+(b-a)*f64_from_u32(i)/f64_from_u32(n);}
pub fn cell(w:Window,i:u32,j:u32,nx:u32,ny:u32)->Window {
    return window(partition(w.x0,w.x1,i,nx),partition(w.x0,w.x1,i+1,nx),
        partition(w.y0,w.y1,j,ny),partition(w.y0,w.y1,j+1,ny));
}
pub fn probes(w:Window)->List<UV> {
    let x=(w.x0+w.x1)/2f64;
    let y=(w.y0+w.y1)/2f64;
    return [uv(w.x0,y),uv(w.x1,y),uv(x,w.y0),uv(x,w.y1),uv(x,y)];
}
fn sagitta(a:r.Point,b:r.Point,mid:r.Point)->f64 {
    let line=r.sub(b,a);
    let length2=r.dot(line,line);
    if length2<1e-20f64 {return 0f64;}
    let offset=r.sub(mid,a);
    let bend=m.mad(offset,line,-r.dot(line,offset)/length2);
    return 8f64*m.len(bend)/length2;
}
fn at(points:List<r.Point>,i:u32)->r.Point {return points.at_or(i,r.zero());}
fn error(points:List<r.Point>,i:u32,j:u32,k:u32,curved:Bool)->ErrorMeasure {
    let a=at(points,k);
    let b=at(points,k+1);
    let mid=at(points,8);
    let chord=math.max(m.dist(at(points,0),at(points,i)),m.dist(at(points,j),at(points,2)));
    let span=math.max(2f64*m.dist(a,mid),2f64*m.dist(mid,b));
    return ErrorMeasure{extent:math.max(chord,span),offset:m.dist(mid,r.scale(r.add(a,b),0.5f64)),
        bend:if curved {sagitta(a,b,mid)} else {0f64}};
}
fn region(w:Window,ids:List<u32>)->Region {return Region{window:w,ids:ids};}
fn children(w:Window,x:f64,y:f64,horizontal:Bool)->List<Region> {
    if horizontal {
        return [region(window(w.x0,x,w.y0,w.y1),[0,6,7,3]),region(window(x,w.x1,w.y0,w.y1),[6,1,2,7])];
    }
    return [region(window(w.x0,w.x1,w.y0,y),[0,1,5,4]),region(window(w.x0,w.x1,y,w.y1),[4,5,2,3])];
}
pub fn decide(w:Window,points:List<r.Point>,spacing:f64,curvature:f64,depth:u32,maxDepth:u32)->Decision {
    let u=error(points,1,3,4,curvature!=0f64);
    let v=error(points,3,1,6,curvature!=0f64);
    let target=spacing/math.min(8f64,1f64+curvature*spacing*math.max(u.bend,v.bend));
    let splitU=u.extent>target||u.offset>spacing*0.12f64;
    let splitV=v.extent>target||v.offset>spacing*0.12f64;
    if !splitU && !splitV {return Decision{children:[],blocked:false};}
    let x=(w.x0+w.x1)/2f64;
    let y=(w.y0+w.y1)/2f64;
    let blocked=depth>=maxDepth || x==w.x0 || x==w.x1 || y==w.y0 || y==w.y1;
    let horizontal=splitU&&(!splitV||u.extent+u.offset>=v.extent+v.offset);
    return Decision{children:children(w,x,y,horizontal),blocked:blocked};
}
fn draw(seed:u32,i:u32)->f64 {return noise.fraction(noise.random_word(seed,i));}
pub fn jitter(w:Window,amount:f64,hash:u32)->UV {
    let seed=if hash==0 {1} else {hash};
    let x=(w.x0+w.x1)/2f64+(draw(seed,0)-0.5f64)*amount*(w.x1-w.x0);
    let y=(w.y0+w.y1)/2f64+(draw(seed,1)-0.5f64)*amount*(w.y1-w.y0);
    return uv(x,y);
}
