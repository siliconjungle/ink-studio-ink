module StudioPortfieldBake;
import "geometry_profile.ink" as g;
import "geometry_math.ink" as m;
import "js_math.ink" as js;
import "js_number.ink" as n;
import "rig.ink" as r;
record Tile {slots:List<u32>,heights:List<f64>,}
record Stitch {heights:List<f64>,sharedVertices:u32,mismatchedVertices:u32,maxDelta:f64,}
fn at(xs:List<f64>,i:u32)->f64 {return xs.at_or(i,0f64);}
fn f(i:u32)->f64 {return f64_from_u32(i);}
pub fn slots(x:u32,z:u32,size:u32,width:u32)->List<u32> {
    let side=size+1;
    return g.indices(side*side).map(fn(i)=>x*size+rem_or(i,side,0)+width*(z*size+n.uint32(floor(f(i)/f(side)))));
}
record Stat {n:u32,sum:f64,low:f64,high:f64,}
fn add(q:Stat,h:f64)->Stat {
    if q.n==0 {return Stat{n:1,sum:h,low:h,high:h};}
    return Stat{n:q.n+1,sum:q.sum+h,low:r.min(q.low,h),high:r.max(q.high,h)};
}
pub fn stitch(tiles:List<Tile>,count:u32,tolerance:f64)->Stitch {
    let blank=Stat{n:0,sum:0f64,low:0f64,high:0f64};
    var samples:Buffer<Stat>=buffer_fill(count,blank);
    for tile in tiles {
        for i in g.indices(length(tile.slots)) {
            let k=tile.slots.at_or(i,0);
            let v=add(samples.at_or(k,blank),at(tile.heights,i));
            samples=samples.set(k,v);
        }
    }
    let rows=samples.freeze();
    var shared:u32=0;
    var bad:u32=0;
    var delta:f64=0f64;
    for row in rows {
        if row.n>1 {
            let d=row.high-row.low;
            shared=shared+1;
            delta=r.max(delta,d);
            if d>tolerance {bad=bad+1;}
        }
    }
    return Stitch{heights:rows.map(fn(q)=>q.sum/f(q.n)),sharedVertices:shared,mismatchedVertices:bad,maxDelta:delta};
}
fn smooth(v:f64)->f64 {
    let t=m.clamp(v,0f64,1f64);
    return t*t*(3f64-2f64*t);
}
pub fn mask(v:f64,lo:f64,hi:f64,feather:f64)->f64 {
    if v>=lo && v<=hi {return 1f64;}
    if feather==0f64 {return 0f64;}
    return smooth(1f64-r.max(lo-v,v-hi)/feather);
}
pub fn moisture(w:f64,d:f64,width:f64)->f64 {
    let extra=if width==0f64 {0f64} else {0.78f64*js.exp(-d/r.max(0.2f64,width*1.8f64))};
    return m.clamp(0.65f64*w+extra,0f64,1f64);
}
record Erosion {soil:List<f64>,erodedVertices:u32,totalDepth:f64,maxDepth:f64,}
pub fn erode(heights:List<f64>,depth:List<f64>)->Erosion {
    var count:u32=0;
    var total:f64=0f64;
    var largest:f64=0f64;
    for d in depth {
        if d>0f64 {count=count+1;}
        total=total+d;
        largest=r.max(largest,d);
    }
    let soil=heights.map_indexed(fn(i)=>fn(y)=>y-at(depth,i));
    return Erosion{soil:soil,erodedVertices:count,totalDepth:total,maxDepth:largest};
}
record Path {distance:f64,y:f64,width:f64,depth:f64,}
record Sample {height:f64,road:f64,river:f64,}
pub fn carve(soil:f64,stream:Path,path:Path)->Sample {
    var height:f64=soil;
    var river:f64=0f64;
    var road:f64=0f64;
    if stream.width>0f64 {
        let t=smooth(2f64-2f64*stream.distance/stream.width);
        height=soil+(r.min(soil,stream.y-stream.depth)-soil)*t;
        river=smooth(1f64-r.max(0f64,stream.distance-stream.width*0.45f64)/(stream.width*0.18f64));
    }
    if path.width>0f64 {
        road=smooth(1f64-r.max(0f64,path.distance-path.width*0.42f64)/(path.width*0.16f64))*(1f64-river);
    }
    return Sample{height:height,road:road,river:river};
}
fn normal(i:u32,h:List<f64>,w:u32,rows:u32,cell:f64)->List<f64> {
    let x=rem_or(i,w,0);
    let z=n.uint32(floor(f(i)/f(w)));
    let x0=if x==0 {x} else {x-1};
    let x1=if x+1==w {x} else {x+1};
    let z0=if z==0 {z} else {z-1};
    let z1=if z+1==rows {z} else {z+1};
    let dx=(at(h,x0+w*z)-at(h,x1+w*z))/(f(x1-x0)*cell);
    let dz=(at(h,x+w*z0)-at(h,x+w*z1))/(f(z1-z0)*cell);
    let v=m.unit(r.point(dx,1f64,dz));
    return [v.x,v.y,v.z];
}
pub fn normals(h:List<f64>,w:u32,rows:u32,cell:f64)->List<List<f64>> {
    return g.indices(length(h)).map(fn(i)=>normal(i,h,w,rows,cell));
}
pub fn clip(a:List<f64>,v:List<f64>,min:List<f64>,max:List<f64>)->List<f64> {
    var lo:f64=0f64;
    var hi:f64=1f64;
    var ok:Bool=true;
    for k in 0..2 {
        let x=at(a,k*2);
        let d=at(v,k*2)-x;
        if d==0f64 {
            if x<at(min,k) || x>at(max,k) {ok=false;}
        } else {
            let near=(at(min,k)-x)/d;
            let far=(at(max,k)-x)/d;
            lo=r.max(lo,r.min(near,far));
            hi=r.min(hi,r.max(near,far));
            if hi-lo<=1e-10f64 {ok=false;}
        }
    }
    return if ok {[lo,hi]} else {[]};
}
