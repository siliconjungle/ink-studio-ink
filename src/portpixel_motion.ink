module StudioCameraMotion;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "noise.ink" as noise;
import "portpixel_raised.ink" as k;
record Config { w:u32,h:u32,weight:f64,mask:f64,threshold:f64,limit:u32,iterations:u32,
    minimum:u32,ratio:f64,seed:f64,translate:Bool, }
record Input { data:List<f64>,weights:List<f64>,mask:List<f64>, }
record Sample { x:f64,y:f64,u:f64,v:f64, }
record Pick { point:Sample,d:f64, }
fn empty()->Sample { return Sample{x:0f64,y:0f64,u:0f64,v:0f64}; }
fn ticks(count:u32)->List<u32> { let zero:u32=0; return buffer_fill(count,zero).freeze(); }
fn allowed(c:Config,image:Input,p:u32,u:f64,v:f64)->Bool {
    return image.weights.at_or(p,1f64)>=c.weight && image.mask.at_or(p,255f64)>=c.mask &&
        u>=0f64 && v>=0f64 && u<f64_from_u32(c.w) && v<f64_from_u32(c.h);
}
fn pick(c:Config,image:Input,cols:u32,rows:u32,cell:u32)->Pick {
    let col=rem_or(cell,cols,0);
    let row=quot_or(cell,cols,0);
    let left=quot_or(col*c.w,cols,0);
    let right=quot_or((col+1)*c.w,cols,0);
    let top=quot_or(row*c.h,rows,0);
    let bottom=quot_or((row+1)*c.h,rows,0);
    let cx=f64_from_u32(left+right)/2f64;
    let cy=f64_from_u32(top+bottom)/2f64;
    var best:Pick=Pick{point:empty(),d:m.infinity()};
    var index:u32=0;
    for slot in ticks((right-left)*(bottom-top)) {
        let ix=left+rem_or(index,right-left,0);
        let iy=top+quot_or(index,right-left,0);
        let p=iy*c.w+ix;
        let x=f64_from_u32(ix)+0.5f64;
        let y=f64_from_u32(iy)+0.5f64;
        let u=x+image.data.at_or(p*2,0f64);
        let v=y+image.data.at_or(p*2+1,0f64);
        let d=(x-cx)*(x-cx)+(y-cy)*(y-cy);
        if d<best.d && allowed(c,image,p,u,v) { best=Pick{point:Sample{x:x,y:y,u:u,v:v},d:d}; }
        index=index+1;
    }
    return best;
}
fn grid(c:Config,image:Input)->List<Sample> {
    let limit=f64_from_u32(c.limit);
    let w=f64_from_u32(c.w);
    let h=f64_from_u32(c.h);
    let cols=n.uint32(m.min(m.min(w,limit),m.max(1f64,floor(sqrt(limit*w/h)))));
    let rows=n.uint32(m.min(h,m.max(1f64,floor(limit/f64_from_u32(cols)))));
    var points:Buffer<Sample>=Buffer.empty();
    var cell:u32=0;
    for tick in ticks(cols*rows) {
        let best=pick(c,image,cols,rows,cell);
        if best.d<m.infinity() { points=points.push(best.point); }
        cell=cell+1;
    }
    return points.freeze();
}
record Fit { a:f64,b:f64,tx:f64,ty:f64,ok:Bool, }
fn identity(ok:Bool)->Fit { return Fit{a:1f64,b:0f64,tx:0f64,ty:0f64,ok:ok}; }
fn fit(p:Sample,a:f64,b:f64)->Fit {
    return Fit{a:a,b:b,tx:p.u-a*p.x+b*p.y,ty:p.v-b*p.x-a*p.y,ok:k.range(a*a+b*b,0.0625f64,16f64)};
}
fn pair(p:Sample,q:Sample,baseline:f64,translate:Bool)->Fit {
    if translate { return fit(p,1f64,0f64); }
    let x=q.x-p.x;
    let y=q.y-p.y;
    let u=q.u-p.u;
    let v=q.v-p.v;
    let span=x*x+y*y;
    if span<baseline*baseline { return identity(false); }
    return fit(p,(x*u+y*v)/span,(x*v-y*u)/span);
}
record Score { fit:Fit,points:List<Sample>,error:f64, }
fn consider(old:Score,candidate:Fit,points:List<Sample>,threshold:f64)->Score {
    if !candidate.ok { return old; }
    var accepted:Buffer<Sample>=Buffer.empty();
    var error:f64=0f64;
    for p in points {
        let d=k.motionError(candidate.a,candidate.b,candidate.tx,candidate.ty,p.x,p.y,p.u,p.v);
        if d<=threshold*threshold { accepted=accepted.push(p); error=error+d; }
    }
    if accepted.len()>length(old.points) || (accepted.len()==length(old.points) && error<old.error) {
        return Score{fit:candidate,points:accepted.freeze(),error:error};
    }
    return old;
}
fn refine(points:List<Sample>,translate:Bool,baseline:f64)->Fit {
    var s:Sample=empty();
    for p in points { s=Sample{x:s.x+p.x,y:s.y+p.y,u:s.u+p.u,v:s.v+p.v}; }
    let count=f64_from_u32(length(points));
    let mean=Sample{x:s.x/count,y:s.y/count,u:s.u/count,v:s.v/count};
    if translate { return fit(mean,1f64,0f64); }
    var spread:f64=0f64;
    var along:f64=0f64;
    var across:f64=0f64;
    for p in points {
        let x=p.x-mean.x;
        let y=p.y-mean.y;
        let u=p.u-mean.u;
        let v=p.v-mean.v;
        spread=spread+(x*x+y*y);
        along=along+(x*u+y*v);
        across=across+(x*v-y*u);
    }
    if spread<count*baseline*baseline/4f64 { return identity(false); }
    return fit(mean,along/spread,across/spread);
}
fn draw(seed:u32,i:u32,count:u32)->u32 {
    return n.uint32(noise.fraction(noise.random_word(seed,i))*f64_from_u32(count));
}
fn solve(c:Config,points:List<Sample>)->Score {
    let none=Score{fit:identity(false),points:[],error:0f64};
    let count=length(points);
    if count<c.minimum { return none; }
    let baseline=m.min(12f64,m.max(1f64,m.min(f64_from_u32(c.w),f64_from_u32(c.h))*0.12f64));
    let origin=n.uint32(c.seed);
    let seed=if origin==0 { 1 } else { origin };
    var best:Score=consider(none,identity(true),points,c.threshold);
    var i:u32=0;
    for tick in ticks(c.iterations) {
        let indexed=count<=c.iterations;
        let index=if indexed { rem_or(i,count,0) } else { draw(seed,i*2,count) };
        let other=rem_or(index+1+draw(seed,if indexed { i } else { i*2+1 },count-1),count,0);
        let candidate=pair(points.at_or(index,empty()),points.at_or(other,empty()),baseline,c.translate);
        best=consider(best,candidate,points,c.threshold);
        i=i+1;
    }
    if length(best.points)<c.minimum { return none; }
    let fitted=refine(best.points,c.translate,baseline);
    if !fitted.ok { return none; }
    return consider(best,fitted,points,c.threshold);
}
record Transform { valid:Bool,samples:u32,inliers:u32,inlierRatio:f64,rms:f64,scale:f64,rotation:f64,
    pan:List<f64>,matrix:List<List<f64>>,inverse:List<List<f64>>,params:Fit, }
pub fn estimate(c:Config,image:Input)->Transform {
    let points=grid(c,image);
    let best=solve(c,points);
    let count=length(best.points);
    let ratio=if length(points)==0 { 0f64 } else { f64_from_u32(count)/f64_from_u32(length(points)) };
    let valid=count>=c.minimum && ratio>=c.ratio;
    let q=if valid { best.fit } else { identity(false) };
    let a=q.a;
    let b=q.b;
    let d=a*a+b*b;
    let cx=f64_from_u32(c.w)/2f64;
    let cy=f64_from_u32(c.h)/2f64;
    return Transform{valid:valid,samples:length(points),inliers:count,inlierRatio:ratio,
        rms:if count>0 { sqrt(best.error/f64_from_u32(count)) } else { 0f64 },scale:sqrt(d),rotation:m.atan2(b,a),
        pan:[a*cx-b*cy+q.tx-cx,b*cx+a*cy+q.ty-cy],matrix:[[a,-b,q.tx],[b,a,q.ty]],
        inverse:[[a/d,b/d,(-a*q.tx-b*q.ty)/d],[-b/d,a/d,(b*q.tx-a*q.ty)/d]],params:q};
}
record Fields { camera:List<f64>,local:List<f64>,uv:List<f64>,inliers:List<u32>, }
pub fn fields(c:Config,image:Input,q:Fit,start:u32)->Fields {
    let d=q.a*q.a+q.b*q.b;
    var camera:Buffer<f64>=Buffer.empty();
    var local:Buffer<f64>=Buffer.empty();
    var uv:Buffer<f64>=Buffer.empty();
    var inliers:Buffer<u32>=Buffer.empty();
    var p:u32=0;
    for tick in ticks(quot_or(length(image.data),2,0)) {
        let x=f64_from_u32(rem_or(start+p,c.w,0))+0.5f64;
        let y=f64_from_u32(quot_or(start+p,c.w,0))+0.5f64;
        let u=q.a*x-q.b*y+q.tx;
        let v=q.b*x+q.a*y+q.ty;
        let mx=image.data.at_or(p*2,0f64);
        let my=image.data.at_or(p*2+1,0f64);
        let dx=mx-(u-x);
        let dy=my-(v-y);
        camera=camera.push(u-x).push(v-y);
        local=local.push((q.a*dx+q.b*dy)/d).push((-q.b*dx+q.a*dy)/d);
        uv=uv.push(u/f64_from_u32(c.w)).push(v/f64_from_u32(c.h));
        let good=q.ok && allowed(c,image,p,x+mx,y+my) && dx*dx+dy*dy<=c.threshold*c.threshold;
        inliers=inliers.push(if good { 255 } else { 0 });
        p=p+1;
    }
    return Fields{camera:camera.freeze(),local:local.freeze(),uv:uv.freeze(),inliers:inliers.freeze()};
}
