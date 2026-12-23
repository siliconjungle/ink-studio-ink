module StudioGeometryLIC;

import "rig.ink" as r;
import "noise.ink" as noise;
import "geometry_math.ink" as m;
import "geometry_views.ink" as views;
import "geometry_profile.ink" as poly;
import "geometry_spatial.ink" as spatial;
import "js_math.ink" as math;
import "js_number.ink" as number;

record Grid {
    frame:views.Frame,cols:u32,rows:u32,skew:f64,metric:f64,crossScale:f64,dx:f64,dy:f64,pixel:f64,distance:f64,step:f64,
}
record Plan {steps:u32,ds:f64,sx:f64,sy:f64,minSpeed:f64,weights:List<f64>,}
record Site {u:f64,v:f64,point:r.Point,hit:views.Hit,ink:f64,}
record Input {v:r.Point,ink:f64,}
record Projection {velocity:r.Point,speed:f64,}
record Cell {alive:Bool,v:r.Point,}
record Raster {grid:Grid,cells:List<Cell>,dense:Bool,}
record Hit {valid:Bool,value:f64,}
pub fn grid(frame:views.Frame,cols:u32,rows:u32)->Grid {
    let skew=r.dot(frame.u,frame.v);
    let metric=1f64-skew*skew;
    let dx=frame.width/f64_from_u32(cols);
    let dy=frame.height/f64_from_u32(rows);
    let pixel=math.min(dx,dy);
    return Grid{frame:frame,cols:cols,rows:rows,skew:skew,metric:metric,crossScale:sqrt(metric),
        dx:dx,dy:dy,pixel:pixel,distance:pixel*12f64,step:pixel*0.5f64};
}
fn window(kernel:String,x:f64)->f64 {
    if kernel=="box" {return 1f64;}
    if kernel=="tent" {return 1f64-x;}
    return 0.5f64+0.5f64*math.cos((m.tau()*0.5f64)*x);
}
fn weight(t:f64,kernel:String,motion:Bool,distance:f64,wavelength:f64,phase:f64)->f64 {
    let a=math.abs(t);
    let moving=if motion {0.5f64+0.5f64*math.cos(m.tau()*(t*distance/wavelength+phase))} else {1f64};
    return window(kernel,a)*moving*(if a==1f64 {0.5f64} else {1f64});
}
pub fn plan(g:Grid,distance:f64,step:f64,kernel:String,motion:Bool,wavelength:f64,phase:f64,minSpeed:f64,budget:u32)->Plan {
    let n=ceil(distance/math.min(step,g.step));
    if !(n>=1f64&&n<=1024f64)||f64_from_u32(g.cols*g.rows)*(1f64+4f64*n)>f64_from_u32(budget) {
        return Plan{steps:0,ds:0f64,sx:0f64,sy:0f64,minSpeed:minSpeed,weights:[]};
    }
    let ds=distance/n;
    let steps=m.unsigned(n);
    let shift=number.remainder(phase,1f64);
    let weights=poly.indices(2*steps+1).map(fn(i)=>weight((f64_from_u32(i)-n)/n,kernel,motion,distance,wavelength,shift));
    return Plan{steps:steps,ds:ds,sx:ds/g.dx,sy:ds/g.dy,minSpeed:minSpeed,weights:weights};
}

// Hash the same decimal grain coordinates as the field API, without
// allocating a string per texel. The accepted grain size bounds each axis.
fn hash(h:u32,code:u32)->u32 {return (h^code)*16777619;}
fn decimal(h:u32,n:u32)->u32 {
    if n<10 {return hash(h,48+n);}
    if n<100 {return hash(hash(h,48+quot_or(n,10,0)),48+rem_or(n,10,0));}
    let places:List<u32>=[1000000000,100000000,10000000,1000000,100000,10000,1000,100,10,1];
    var state:u32=h;
    for place in places {
        if n>=place||place==1 {state=hash(state,48+rem_or(quot_or(n,place,0),10,0));}
    }
    return state;
}
fn grainAt(seed:u32,u:f64,v:f64,grain:f64)->f64 {
    let x=m.unsigned(floor(u/grain));
    let y=m.unsigned(floor(v/grain));
    let h=decimal(hash(decimal(seed,x),44),y);
    return noise.fraction(noise.random_word(if h==0 {1} else {h},0));
}
fn site(g:Grid,domain:views.Domain,i:u32,seed:u32,grain:f64,texture:Bool)->Site {
    let u=(f64_from_u32(rem_or(i,g.cols,0))+0.5f64)*g.dx;
    let v=(f64_from_u32(quot_or(i,g.cols,0))+0.5f64)*g.dy;
    let ink=if texture {0f64} else {grainAt(seed,u,v,grain)};
    let q=views.onPlane(g.frame,u,v);
    return Site{u:u,v:v,point:q,hit:views.clip(domain,q),ink:ink};
}
pub fn sites(g:Grid,domain:views.Domain,first:u32,size:u32,seed:u32,grain:f64,texture:Bool)->List<Site> {
    return poly.indices(size).map(fn(i)=>site(g,domain,first+i,seed,grain,texture));
}
// Preserve the scaled binary64 norm while avoiding sign-bit conversions in
// the two evaluations per integration step. Invalid values need JS semantics.
fn norm2(x:f64,y:f64)->f64 {
    if !is_finite(x)||!is_finite(y) {return math.hypot(x,y);}
    let a=if x<0f64 {-x} else {x};
    let b=if y<0f64 {-y} else {y};
    let largest=if a>b {a} else {b};
    if largest==0f64 {return 0f64;}
    let ratio=(if a>b {b} else {a})/largest;
    return largest*sqrt(1f64+ratio*ratio);
}
pub fn project(g:Grid,v:r.Point,ink:f64)->Projection {
    let a=r.dot(v,g.frame.u);
    let b=r.dot(v,g.frame.v);
    let x=(a-g.skew*b)/g.metric;
    let y=(b-g.skew*a)/g.metric;
    return Projection{velocity:r.point(x,y,ink),speed:norm2(a,y*g.crossScale)};
}

record Location {x:u32,y:u32,}
record Pair {lo:u32,hi:u32,f:f64,}
record Sum {p:r.Point,w:f64,}
fn empty()->Cell {return Cell{alive:false,v:r.zero()};}
fn get(d:Raster,x:u32,y:u32)->Cell {return d.cells.at_or(y*d.grid.cols+x,empty());}
fn coordinate(v:f64,n:u32)->u32 {return if v>=f64_from_u32(n) {n-1} else {m.unsigned(floor(v))};}
fn locate(g:Grid,x:f64,y:f64)->Location {return Location{x:coordinate(x,g.cols),y:coordinate(y,g.rows)};}
fn pair(v:f64,n:u32)->Pair {
    let k=floor(v-0.5f64);
    let a=if k<0f64 {0} else {m.unsigned(k)};
    let b=if k+1f64>=f64_from_u32(n) {n-1} else {m.unsigned(k+1f64)};
    return Pair{lo:a,hi:b,f:v-0.5f64-k};
}
// A diagonal may cross a corner only if the intervening side is open.
fn blocked(d:Raster,p:Location,x:f64,y:f64,u:f64,v:f64)->Bool {
    let prior=locate(d.grid,u,v);
    if prior.x==p.x||prior.y==p.y {return false;}
    let tx=(math.max(f64_from_u32(prior.x),f64_from_u32(p.x))-u)/(x-u);
    let ty=(math.max(f64_from_u32(prior.y),f64_from_u32(p.y))-v)/(y-v);
    let a=get(d,p.x,prior.y).alive;
    let b=get(d,prior.x,p.y).alive;
    if math.abs(tx-ty)<=1e-9f64 {return !a&&!b;}
    return if tx<ty {!a} else {!b};
}
fn blend(d:Raster,p:Location,s:Sum,x:u32,y:u32,w:f64)->Sum {
    let cell=get(d,x,y);
    if !cell.alive {return s;}
    if x!=p.x&&y!=p.y&&!get(d,x,p.y).alive&&!get(d,p.x,y).alive {return s;}
    return Sum{p:m.mad(s.p,cell.v,w),w:s.w+w};
}
fn interpolate(d:Raster,p:Location,x:Pair,y:Pair)->Cell {
    let zero=Sum{p:r.zero(),w:0f64};
    let a=blend(d,p,zero,x.lo,y.lo,(1f64-x.f)*(1f64-y.f));
    let b=blend(d,p,a,x.hi,y.lo,x.f*(1f64-y.f));
    let c=blend(d,p,b,x.lo,y.hi,(1f64-x.f)*y.f);
    let e=blend(d,p,c,x.hi,y.hi,x.f*y.f);
    return Cell{alive:true,v:m.divide(e.p,e.w)};
}
// A completely occupied chart has no mask boundaries or sealed corners.
// The accumulate order and division by the computed weight stay identical.
fn unmasked(d:Raster,x:Pair,y:Pair)->Cell {
    let a=(1f64-x.f)*(1f64-y.f);
    let b=x.f*(1f64-y.f);
    let c=(1f64-x.f)*y.f;
    let e=x.f*y.f;
    let u=r.scale(get(d,x.lo,y.lo).v,a);
    let v=m.mad(u,get(d,x.hi,y.lo).v,b);
    let w=m.mad(v,get(d,x.lo,y.hi).v,c);
    let q=m.mad(w,get(d,x.hi,y.hi).v,e);
    return Cell{alive:true,v:m.divide(q,a+b+c+e)};
}
fn sample(d:Raster,x:f64,y:f64,trace:Bool,u:f64,v:f64)->Cell {
    let g=d.grid;
    if !(x>=0f64&&y>=0f64&&x<=f64_from_u32(g.cols)&&y<=f64_from_u32(g.rows)) {return empty();}
    if d.dense {return unmasked(d,pair(x,g.cols),pair(y,g.rows));}
    let p=locate(g,x,y);
    if !get(d,p.x,p.y).alive||(trace&&blocked(d,p,x,y,u,v)) {return empty();}
    return interpolate(d,p,pair(x,g.cols),pair(y,g.rows));
}

record Cursor {x:f64,y:f64,velocity:r.Point,speed:f64,mass:f64,total:f64,}
fn speed(g:Grid,v:r.Point)->f64 {return norm2(v.x+g.skew*v.y,v.y*g.crossScale);}
fn advance(d:Raster,p:Plan,c:Cursor,sign:f64,weight:f64)->Cursor {
    let mx=c.x+sign*0.5f64*p.sx*(c.velocity.x/c.speed);
    let my=c.y+sign*0.5f64*p.sy*(c.velocity.y/c.speed);
    let mid=sample(d,mx,my,true,c.x,c.y);
    let norm=speed(d.grid,mid.v);
    if !mid.alive||norm<=p.minSpeed {return Cursor{..c,speed:0f64};}
    let qx=c.x+sign*p.sx*(mid.v.x/norm);
    let qy=c.y+sign*p.sy*(mid.v.y/norm);
    let tap=sample(d,qx,qy,true,c.x,c.y);
    if !tap.alive {return Cursor{..c,speed:0f64};}
    return Cursor{x:qx,y:qy,velocity:tap.v,speed:speed(d.grid,tap.v),mass:c.mass+weight,total:c.total+weight*tap.v.z};
}
fn sweep(d:Raster,p:Plan,start:Cursor,indices:List<u32>,forward:Bool)->Cursor {
    let sign=if forward {1f64} else {-1f64};
    var c:Cursor=start;
    for i in indices {
        if c.speed>p.minSpeed {
            let k=if forward {p.steps+i+1} else {p.steps-i-1};
            c=advance(d,p,c,sign,p.weights.at_or(k,0f64));
        }
    }
    return c;
}
fn integrate(d:Raster,p:Plan,indices:List<u32>,cell:Cell,size:f64,i:u32)->Cell {
    if !cell.alive {return empty();}
    let x=f64_from_u32(rem_or(i,d.grid.cols,0))+0.5f64;
    let y=f64_from_u32(quot_or(i,d.grid.cols,0))+0.5f64;
    let w=p.weights.at_or(p.steps,0f64);
    let seed=Cursor{x:x,y:y,velocity:cell.v,speed:size,mass:w,total:w*cell.v.z};
    let prior=sweep(d,p,seed,indices,false);
    let next=sweep(d,p,Cursor{..seed,mass:prior.mass,total:prior.total},indices,true);
    let value=if next.mass==0f64 {cell.v.z} else {views.clamp(next.total/next.mass,0f64,1f64)};
    return Cell{alive:true,v:r.point(value,size,0f64)};
}
pub fn convolve(g:Grid,p:Plan,inputs:List<Input>)->Raster {
    var dense:Bool=true;
    var cells:Buffer<Cell>=Buffer.empty();
    var magnitudes:Buffer<f64>=Buffer.empty();
    for input in inputs {
        if input.ink<0f64 {
            dense=false;
            cells=cells.push(empty());
            magnitudes=magnitudes.push(0f64);
        } else {
            let row=project(g,input.v,input.ink);
            cells=cells.push(Cell{alive:true,v:row.velocity});
            magnitudes=magnitudes.push(row.speed);
        }
    }
    let d=Raster{grid:g,cells:cells.freeze(),dense:dense};
    let speeds=magnitudes.freeze();
    let indices=poly.indices(p.steps);
    let output=d.cells.map_indexed(fn(i)=>fn(cell)=>integrate(d,p,indices,cell,speeds.at_or(i,0f64),i));
    return Raster{grid:d.grid,cells:output,dense:dense};
}
pub fn read(d:Raster,u:f64,v:f64,grain:Bool)->Hit {
    let cell=sample(d,u/d.grid.dx,v/d.grid.dy,false,0f64,0f64);
    return Hit{valid:cell.alive,value:if grain {cell.v.x} else {cell.v.y}};
}
pub fn bounds(g:Grid)->spatial.Box {
    let f=g.frame;
    return spatial.boxOf([views.onPlane(f,0f64,0f64),views.onPlane(f,0f64,f.height),
        views.onPlane(f,f.width,0f64),views.onPlane(f,f.width,f.height)]);
}
fn adjust(g:Grid,value:f64,edge:f64)->f64 {
    let slack=1e-9f64*math.max(math.max(g.dx,g.dy),edge);
    if value>=-slack&&value<=edge+slack {return views.clamp(value,0f64,edge);}
    return value;
}
pub fn readWorld(d:Raster,p:r.Point,grain:Bool)->Hit {
    let g=d.grid;
    let f=g.frame;
    let delta=r.sub(p,f.origin);
    if math.abs(r.dot(delta,f.normal))>1e-9f64*math.max(1f64,math.max(f.width,f.height)) {
        return Hit{valid:false,value:0f64};
    }
    let uv=project(g,delta,0f64).velocity;
    return read(d,adjust(g,uv.x,f.width),adjust(g,uv.y,f.height),grain);
}
