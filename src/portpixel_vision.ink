module StudioPortPixelVision;
import "portcolor_core.ink" as space;
import "js_number.ink" as n;
import "js_math.ink" as m;
fn key(data:List<u32>,i:u32,kind:String)->f64 {
    let r=f64_from_u32(data.at_or(i,0))/255f64;
    let g=f64_from_u32(data.at_or(i+1,0))/255f64;
    let b=f64_from_u32(data.at_or(i+2,0))/255f64;
    if kind=="lightness" { return space.lab(space.linear(r),space.linear(g),space.linear(b)).at_or(0,0f64); }
    let high=m.max(r,m.max(g,b));
    let low=m.min(r,m.min(g,b));
    let delta=high-low;
    if kind=="saturation" { return if high==0f64 { 0f64 } else { delta/high }; }
    if delta==0f64 { return 0f64; }
    let hue=if high==r { (g-b)/delta } else { if high==g { 2f64+(b-r)/delta } else { 4f64+(r-g)/delta } };
    return n.remainder(hue+6f64,6f64)/6f64;
}
pub fn scores(data:List<u32>,kind:String)->List<f64> {
    let ticks:Buffer<u32>=buffer_fill(quot_or(length(data),4,0),0);
    return ticks.freeze().map_indexed(fn(i)=>fn(v)=>key(data,i*4,kind));
}
pub fn lines(width:u32,height:u32,axis:String)->u32 {
    if axis=="horizontal" { return height; }
    if axis=="vertical" { return width; }
    return width+height-1;
}
pub fn line(width:u32,height:u32,axis:String,i:u32)->List<u32> {
    let anti=axis=="antidiagonal";
    let horiz=axis=="horizontal";
    let vert=axis=="vertical";
    let x=if horiz { 0 } else { if i<width { i } else { if anti { width-1 } else { 0 } }};
    let y=if horiz { i } else { if i<width { 0 } else { i-width+1 }};
    let w=if anti { x+1 } else { width-x };
    let count=if horiz { w } else { if vert { height-y } else { if w<height-y { w } else { height-y } }};
    let ticks:Buffer<u32>=buffer_fill(count,0);
    let step=if horiz { 1 } else { if vert { width } else { if anti { width-1 } else { width+1 } }};
    return ticks.freeze().map_indexed(fn(j)=>fn(v)=>y*width+x+j*step);
}
pub fn runs(line0:List<u32>,alpha:List<u32>,keys:List<f64>,gate:List<f64>,threshold:f64,limits:List<f64>,minimum:u32)->List<List<u32>> {
    var result:Buffer<List<u32>>=Buffer.empty();
    var group:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for p in line0 {
        let score=keys.at_or(i,0f64);
        let allowed=length(limits)==0 || (score>=limits.at_or(0,0f64) && score<=limits.at_or(1,0f64));
        if alpha.at_or(i,0)>0 && gate.at_or(i,threshold)>=threshold && allowed { group=group.push(p); }
        else {
            if group.len()>=minimum { result=result.push(group.freeze()); }
            group=Buffer.empty();
        }
        i=i+1;
    }
    if group.len()>=minimum { result=result.push(group.freeze()); }
    return result.freeze();
}
fn keep(a:List<f64>,b:List<f64>,c:List<f64>)->Bool {
    let x=b.at_or(0,0f64)-a.at_or(0,0f64);
    let y=b.at_or(1,0f64)-a.at_or(1,0f64);
    let u=c.at_or(0,0f64)-b.at_or(0,0f64);
    let v=c.at_or(1,0f64)-b.at_or(1,0f64);
    return m.abs(x*v-y*u)>1e-9f64 || x*u+y*v<=0f64;
}
pub fn compact(points:List<List<f64>>,closed:Bool)->List<List<f64>> {
    let count=if closed && length(points)>0 { length(points)-1 } else { length(points) };
    var out:Buffer<List<f64>>=Buffer.empty();
    var i:u32=0;
    for p in points {
        if i<count {
            let a=points.at_or(if i==0 { count-1 } else { i-1 },[]);
            let c=points.at_or(rem_or(i+1,count,0),[]);
            if (!closed && (i==0 || i+1==count)) || keep(a,p,c) { out=out.push(p); }
        }
        i=i+1;
    }
    if out.len()>=(if closed { 3 } else { 2 }) { return out.freeze(); }
    return points.map_indexed(fn(j)=>fn(pt)=>if j<count { pt } else { [] }).filter(fn(pt)=>length(pt)>0);
}
pub fn sample(x:f64,y:f64,w:f64,h:f64)->f64 {
    let u=floor(x);
    let v=floor(y);
    return if u>=0f64 && v>=0f64 && u<w && v<h { v*w+u } else { -1f64 };
}
record Stats { mask:List<u32>,centroids:List<List<f64>>,points:List<List<f64>>,overflow:Bool, }
pub fn analyze(labels:List<u32>,areas:List<f64>,width:u32,pixels:Bool,stride:u32,limit:u32)->Stats {
    var sums:Buffer<f64>=buffer_fill(length(areas)*2,0f64);
    var mask:Buffer<u32>=Buffer.empty();
    var points:Buffer<List<f64>>=Buffer.empty();
    var i:u32=0;
    for id in labels {
        mask=mask.push(if id>0 { 255 } else { 0 });
        if id!=0 {
            let p=(id-1)*2;
            let x=rem_or(i,width,0);
            let y=quot_or(i,width,0);
            let u=f64_from_u32(x)+0.5f64;
            let v=f64_from_u32(y)+0.5f64;
            let sx=sums.at_or(p,0f64)+u;
            let sy=sums.at_or(p+1,0f64)+v;
            sums=sums.set(p,sx).set(p+1,sy);
            if pixels && points.len()<=limit && rem_or(x,stride,0)==0 && rem_or(y,stride,0)==0 { points=points.push([u,v]); }
        }
        i=i+1;
    }
    let totals=sums.freeze();
    let centers=areas.map_indexed(fn(j)=>fn(area)=>[totals.at_or(2*j,0f64)/area,totals.at_or(2*j+1,0f64)/area]);
    let overflow=points.len()>limit;
    return Stats{mask:mask.freeze(),centroids:centers,points:points.freeze(),overflow:overflow};
}
pub fn boundary(points:List<List<f64>>,stride:u32)->List<List<f64>> {
    return points.map_indexed(fn(i)=>fn(pt)=>if rem_or(i,stride,0)==0 { pt } else { [] }).filter(fn(pt)=>length(pt)>0);
}
