module StudioVoxels;
import "portlens_core.ink" as lens;
import "geometry_math.ink" as m;
import "geometry_profile.ink" as p;
import "js_math.ink" as math;
import "rig.ink" as r;

record Grid {origin:r.Point,dims:r.Point,cell:f64,}
fn num(i:u32)->f64 {return f64_from_u32(i);}
fn index(x:f64)->u32 {return u32_from_f64(x).fold(fn(i)=>i,fn(unit)=>0);}
fn cellCount(g:Grid)->u32 {return index(g.dims.x*g.dims.y*g.dims.z);}
pub fn dimensions(a:r.Point,b:r.Point,cell:f64)->r.Point {
    let d=m.divide(r.sub(b,a),cell);
    return r.point(ceil(d.x-1e-10f64),ceil(d.y-1e-10f64),ceil(d.z-1e-10f64));
}
fn coords(i:u32,d:r.Point)->r.Point {
    let row=floor(num(i)/d.x);
    let slice=floor(num(i)/(d.x*d.y));
    return r.point(num(i)-row*d.x,row-slice*d.y,slice);
}
fn center(g:Grid,i:u32)->r.Point {
    let at=r.add(coords(i,g.dims),r.point(0.5f64,0.5f64,0.5f64));
    return r.add(g.origin,r.scale(at,g.cell));
}
pub fn samples(g:Grid,start:u32,n:u32)->List<r.Point> {
    return p.indices(n).map(fn(i)=>center(g,start+i));
}
pub fn encode(mask:List<u32>)->List<u32> {
    var runs:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    var run:u32=0;
    for v in mask {
        if v==1 {run=run+1;}
        else {if run>0 {runs=runs.push(i-run).push(run);run=0;}}
        i=i+1;
    }
    if run>0 {runs=runs.push(i-run).push(run);}
    return runs.freeze();
}
pub fn pack(values:List<f64>)->List<u32> {
    return encode(values.map(fn(v)=>if v<=0f64 {1} else {0}));
}
pub fn decode(n:u32,runs:List<u32>)->List<u32> {
    var mask:Buffer<u32>=buffer_fill(n,0);
    var start:u32=0;
    var first:Bool=true;
    for v in runs {
        if first {start=v;}
        else {for j in p.indices(v) {mask=mask.set(start+j,1);}}
        first= !first;
    }
    return mask.freeze();
}
fn middle(g:Grid)->r.Point {return r.add(g.origin,r.scale(g.dims,g.cell/2f64));}
record Framing {target:r.Point,scale:f64,}
pub fn frame(g:Grid,w:f64,h:f64)->Framing {
    let diameter=math.hypot_all([g.dims.x,g.dims.y,g.dims.z])*g.cell;
    return Framing{target:middle(g),scale:r.min(r.min(w,h)*0.92f64/diameter,0.85f64/g.cell)};
}
pub fn pose(a:r.Matrix,t:r.Point)->r.Transform {
    return r.Transform{axes:a,offset:r.scale(r.apply(r.transpose(a),t),-1f64)};
}
pub fn place(v:r.Transform,position:r.Point,matrix:r.Matrix)->r.Transform {
    let inv=r.transpose(matrix);
    let a=v.axes;
    return r.Transform{offset:r.apply(inv,r.sub(v.offset,position)),
        axes:r.axes(r.apply(inv,a.x),r.apply(inv,a.y),r.apply(inv,a.z))};
}
pub fn viewOffset(v:r.Transform)->r.Point {return r.scale(r.apply(v.axes,v.offset),-1f64);}
pub fn valid(v:r.Transform)->Bool {return lens.valid(v.axes.x,v.axes.y,v.axes.z);}

record Ortho {w:f64,h:f64,target:r.Point,scale:f64,yaw:f64,pitch:f64,}
fn pixel(c:Ortho,a:r.Matrix,pos:r.Point)->u32 {
    let q=r.sub(pos,c.target);
    let u=floor(c.w*0.5f64+c.scale*(a.x.x*q.x+a.x.z*q.z));
    let v=floor(c.h*0.5f64-c.scale*r.dot(a.y,q));
    if u<0f64 || u>=c.w || v<0f64 || v>=c.h {return index(c.w*c.h);}
    return index(u+v*c.w);
}
record Image {mask:List<u32>,occluded:List<u32>,blocked:List<u32>,sampled:List<u32>,}
record Votes {requested:List<u32>,forbidden:List<u32>,}
record Exposure {image:Image,votes:Votes,direction:r.Point,used:u32,}
pub fn project(g:Grid,mask:List<u32>,c:Ortho,target:List<u32>,votes:Votes)->Exposure {
    let a=lens.orbit(c.yaw,c.pitch,1f64,c.target).axes;
    let size=index(c.w*c.h);
    var image:Buffer<u32>=buffer_fill(size,0);
    let ids=p.indices(cellCount(g));
    for i in ids {
        if mask.at_or(i,0)==1 {
            let j=pixel(c,a,center(g,i));
            if j<size {image=image.set(j,1);}
        }
    }
    let seen=image.freeze();
    var no:Buffer<u32>=buffer(votes.forbidden);
    var yes:Buffer<u32>=buffer(votes.requested);
    if length(target)>0 {
        for i in ids {
            let j=pixel(c,a,center(g,i));
            if target.at_or(j,0)==0 {no=no.set(i,1);}
            else {if seen.at_or(j,0)==0 {yes=yes.set(i,1);}}
        }
    }
    return Exposure{image:Image{mask:seen,occluded:[],blocked:[],sampled:[]},used:0,direction:a.z,
        votes:Votes{requested:yes.freeze(),forbidden:no.freeze()}};
}

// Perspective traversal uses axial depths, even for off-axis pixels.
record Lens {pose:r.Transform,w:f64,h:f64,tangent:f64,near:f64,far:f64,bias:f64,depth:List<f64>,}
record Span {lo:f64,hi:f64,}
fn slab(o:f64,d:f64,n:f64,t:Span)->Span {
    if d==0f64 {return if o<0f64 || o>=n {Span{lo:1f64,hi:0f64}} else {t};}
    let a= -o/d;
    let b=(n-o)/d;
    return Span{lo:r.max(t.lo,r.min(a,b)),hi:r.min(t.hi,r.max(a,b))};
}
fn clean(x:f64)->f64 {return if math.abs(x)<1e-12f64 {0f64} else {x};}
record Axis {at:f64,next:f64,step:f64,delta:f64,}
fn axis(o:f64,d:f64,n:f64,start:f64)->Axis {
    let at=lens.bound(floor(o+start*d),0f64,n-1f64);
    if d==0f64 {return Axis{at:at,next:math.infinity(),step:0f64,delta:0f64};}
    let edge=if d>0f64 {at+1f64} else {at};
    return Axis{at:at,next:(edge-o)/d,step:math.sign(d),delta:math.abs(1f64/d)};
}
fn advance(a:Axis,t:f64)->Axis {
    if a.next>t {return a;}
    return Axis{..a,at:a.at+a.step,next:a.next+a.delta};
}
record RayState {x:Axis,y:Axis,z:Axis,t:f64,seen:Bool,hidden:Bool,hits:Buffer<u32>,used:u32,done:Bool,}
record Trace {mask:List<u32>,dims:r.Point,exit:f64,front:f64,edit:Bool,}
fn outside(a:Axis,n:f64)->Bool {return a.at<0f64 || a.at>=n;}
fn walk(a:RayState,q:Trace)->RayState {
    let end=r.min(q.exit,r.min(a.x.next,r.min(a.y.next,a.z.next)));
    let i=index(a.x.at+a.y.at*q.dims.x+a.z.at*(q.dims.x*q.dims.y));
    let solid=end>a.t && q.mask.at_or(i,0)==1;
    let seen=a.seen || (solid && a.t<q.front);
    let hidden=solid && a.t>=q.front;
    var hits:Buffer<u32>=a.hits;
    if q.edit && end>a.t && a.t<q.front {hits=hits.push(i);}
    let tie=end+1e-10f64;
    let x=advance(a.x,tie);
    let y=advance(a.y,tie);
    let z=advance(a.z,tie);
    let done=hidden || (seen && !q.edit) || end>=q.exit ||
        outside(x,q.dims.x) || outside(y,q.dims.y) || outside(z,q.dims.z);
    return RayState{x:x,y:y,z:z,t:end,seen:seen,hidden:hidden,hits:hits,used:a.used+1,done:done};
}
record Hit {seen:u32,hidden:u32,blocked:u32,sampled:u32,hits:List<u32>,used:u32,}
fn bit(v:Bool)->u32 {return if v {1} else {0};}
fn cast(o:r.Point,d:r.Point,t:Span,q:Trace)->Hit {
    if t.hi<=t.lo {return Hit{seen:0,hidden:0,blocked:0,sampled:0,hits:[],used:0};}
    let n=q.dims;
    let start=t.lo+r.min((t.hi-t.lo)*0.5f64,1e-7f64/m.largest(d));
    let a=RayState{x:axis(o.x,d.x,n.x,start),y:axis(o.y,d.y,n.y,start),z:axis(o.z,d.z,n.z,start),
        t:t.lo,seen:false,hidden:false,hits:Buffer.empty(),used:0,done:false};
    let b=repeat_until(index(n.x+n.y+n.z),a,fn(v)=>v.done,fn(i)=>fn(v)=>walk(v,q));
    let blocked:u32=if q.front>=t.hi {0} else {if q.front<=t.lo {2} else {1}};
    return Hit{seen:bit(b.seen),hidden:bit(b.hidden && !b.seen),blocked:blocked,sampled:1,hits:b.hits.freeze(),used:b.used};
}
fn trace(g:Grid,c:Lens,i:u32,o:r.Point,mask:List<u32>,edit:Bool)->Hit {
    let y=floor(num(i)/c.w);
    let x=num(i)-y*c.w;
    let ray=lens.ray(c.pose.axes,c.pose.offset,x+0.5f64,c.h-y-0.5f64,c.w,c.h,c.h/(2f64*c.tangent),false);
    let v=m.divide(ray.direction,ray.axial*g.cell);
    let d=r.point(clean(v.x),clean(v.y),clean(v.z));
    let n=g.dims;
    let t=slab(o.z,d.z,n.z,slab(o.y,d.y,n.y,slab(o.x,d.x,n.x,Span{lo:c.near,hi:c.far})));
    let z=c.depth.at_or(i,0f64);
    let front=if z>=c.near && z<c.far {z-c.bias} else {math.infinity()};
    return cast(o,d,t,Trace{mask:mask,dims:n,exit:t.hi,front:front,edit:edit});
}
record Edit {target:List<u32>,clear:List<u32>,votes:Votes,}
fn mark(buf:Buffer<u32>,ids:List<u32>)->Buffer<u32> {
    var out:Buffer<u32>=buf;
    for i in ids {out=out.set(i,1);}
    return out;
}
record Accum {votes:Buffer<u32>,denied:Buffer<u32>,used:u32,seen:Buffer<u32>,
    hidden:Buffer<u32>,blocked:Buffer<u32>,sampled:Buffer<u32>,}
fn accept(a:Accum,h:Hit,edit:Edit,i:u32)->Accum {
    var votes:Buffer<u32>=a.votes;
    var denied:Buffer<u32>=a.denied;
    if length(edit.target)>0 {
        if edit.clear.at_or(i,0)==1 || edit.target.at_or(i,0)==0 {denied=mark(denied,h.hits);}
        else {if h.seen==0 {votes=mark(votes,h.hits);}}
    }
    return Accum{votes:votes,denied:denied,used:a.used+h.used,seen:a.seen.push(h.seen),hidden:a.hidden.push(h.hidden),
        blocked:a.blocked.push(h.blocked),sampled:a.sampled.push(h.sampled)};
}
pub fn observe(g:Grid,mask:List<u32>,c:Lens,edit:Edit,budget:u32)->Exposure {
    let o=m.divide(r.sub(c.pose.offset,g.origin),g.cell);
    var a:Accum=Accum{votes:buffer(edit.votes.requested),denied:buffer(edit.votes.forbidden),used:0,
        seen:Buffer.empty(),hidden:Buffer.empty(),blocked:Buffer.empty(),sampled:Buffer.empty()};
    for i in p.indices(index(c.w*c.h)) {
        if a.used<=budget {a=accept(a,trace(g,c,i,o,mask,length(edit.target)>0),edit,i);}
    }
    let image=Image{mask:a.seen.freeze(),occluded:a.hidden.freeze(),blocked:a.blocked.freeze(),sampled:a.sampled.freeze()};
    return Exposure{image:image,direction:m.norm(r.sub(c.pose.offset,middle(g)),c.pose.axes.z),used:a.used,
        votes:Votes{requested:a.votes.freeze(),forbidden:a.denied.freeze()}};
}

record Wave {queue:Buffer<u32>,start:u32,end:u32,kept:Buffer<u32>,}
fn addVoxel(a:Wave,i:u32)->Wave {
    return Wave{queue:a.queue.push(i),start:a.start,end:a.end+1,kept:a.kept.set(i,1)};
}
fn spread(a:Wave,j:f64,v:Votes)->Wave {
    let i=index(j);
    if v.forbidden.at_or(i,0)==1 || v.requested.at_or(i,0)==0 || a.kept.at_or(i,0)==1 {return a;}
    return addVoxel(a,i);
}
fn neighbors(a:Wave,d:r.Point,v:Votes)->Wave {
    let i=a.queue.at_or(a.start,0);
    let q=coords(i,d);
    let z=d.x*d.y;
    var b:Wave=Wave{..a,start:a.start+1};
    if q.x>0f64 {b=spread(b,num(i)-1f64,v);}
    if q.x+1f64<d.x {b=spread(b,num(i)+1f64,v);}
    if q.y>0f64 {b=spread(b,num(i)-d.x,v);}
    if q.y+1f64<d.y {b=spread(b,num(i)+d.x,v);}
    if q.z>0f64 {b=spread(b,num(i)-z,v);}
    if q.z+1f64<d.z {b=spread(b,num(i)+z,v);}
    return b;
}
fn layer(a:Wave,d:r.Point,v:Votes)->Wave {
    let n=a.end-a.start;
    return repeat_until(n,a,fn(b)=>false,fn(i)=>fn(b)=>neighbors(b,d,v));
}
fn distinct(ds:List<r.Point>)->Bool {
    let threshold=math.cos(3.141592653589793f64/18f64);
    return foldl(ds,false,fn(a)=>fn(ok)=>ok || foldl(ds,false,fn(b)=>fn(pass)=>pass || math.abs(r.dot(a,b))<threshold));
}
record Growth {mask:List<u32>,runs:List<u32>,retained:u32,removed:u32,added:u32,distinct:Bool,}
pub fn grow(g:Grid,mask:List<u32>,v:Votes,ds:List<r.Point>,limit:u32)->Growth {
    var a:Wave=Wave{queue:Buffer.empty(),start:0,end:0,kept:buffer_fill(length(mask),0)};
    var removed:u32=0;
    for i in p.indices(length(mask)) {
        if v.forbidden.at_or(i,0)==1 {removed=removed+mask.at_or(i,0);}
        else {if mask.at_or(i,0)==1 {a=addVoxel(a,i);}}
    }
    let retained=a.end;
    let b=repeat_until(limit,a,fn(w)=>w.end==w.start,fn(i)=>fn(w)=>layer(w,g.dims,v));
    let kept=b.kept.freeze();
    return Growth{mask:kept,runs:encode(kept),retained:retained,removed:removed,added:b.end-retained,distinct:distinct(ds)};
}
record Rect {x:u32,y:u32,w:u32,h:u32,}
fn pixels(rect:Rect,width:f64)->List<u32> {
    let n=index(num(rect.w)*num(rect.h));
    return p.indices(n).map(fn(i)=>index(num(i)+num(rect.x)+num(rect.y)*width+floor(num(i)/num(rect.w))*(width-num(rect.w))));
}
pub fn clear(rects:List<Rect>,width:f64,height:f64)->List<u32> {
    var out:Buffer<u32>=buffer_fill(index(width*height),0);
    for rect in rects {out=mark(out,pixels(rect,width));}
    return out.freeze();
}
record Check {filled:u32,occluded:u32,unobserved:u32,paintConflicts:u32,clear:u32,ready:Bool,}
fn verify(rect:Rect,width:f64,image:Image,target:List<u32>)->Check {
    var fill:u32=0;
    var hidden:u32=0;
    var missing:u32=0;
    var conflicts:u32=0;
    let ids=pixels(rect,width);
    for i in ids {
        let empty=image.mask.at_or(i,0)==0;
        let blocked=image.blocked.at_or(i,0)>0;
        fill=fill+bit(!empty);
        hidden=hidden+bit(empty && blocked);
        missing=missing+bit(empty && !blocked && image.sampled.at_or(i,0)==0);
        conflicts=conflicts+target.at_or(i,0);
    }
    let bad=fill+hidden+missing;
    return Check{filled:fill,occluded:hidden,unobserved:missing,paintConflicts:conflicts,clear:length(ids)-bad,ready:bad==0};
}
record Stats {addPixels:u32,erasePixels:u32,missing:u32,extra:u32,occludedPixels:u32,occludedRequests:u32,}
record Report {stats:Stats,checks:List<Check>,disagreement:List<u32>,}
pub fn report(before:List<u32>,after:Image,target:List<u32>,holes:List<u32>,width:f64,rects:List<Rect>)->Report {
    var changes:Buffer<u32>=Buffer.empty();
    var s:Stats=Stats{addPixels:0,erasePixels:0,missing:0,extra:0,occludedPixels:0,occludedRequests:0};
    for i in p.indices(length(target)) {
        let want=target.at_or(i,0)==1 && holes.at_or(i,0)==0;
        let old=before.at_or(i,0)==1;
        let filled=after.mask.at_or(i,0)==1;
        let hidden=after.occluded.at_or(i,0)==1;
        let blocked=hidden || after.blocked.at_or(i,0)==2;
        let lost=want && !filled;
        changes=changes.push(if lost {if blocked {3} else {1}} else {if filled && !want {2} else {0}});
        s=Stats{addPixels:s.addPixels+bit(want && !old),erasePixels:s.erasePixels+bit(old && !want),
            missing:s.missing+bit(lost && !blocked),extra:s.extra+bit(filled && !want),
            occludedPixels:s.occludedPixels+bit(hidden),occludedRequests:s.occludedRequests+bit(lost && blocked)};
    }
    return Report{stats:s,checks:rects.map(fn(rect)=>verify(rect,width,after,target)),disagreement:changes.freeze()};
}

record Shot {ortho:Ortho,lens:Lens,native:Bool,target:List<u32>,rects:List<Rect>,keys:List<u32>,}
record Input {before:List<u32>,clear:List<u32>,direction:r.Point,}
record Pass {frames:List<Input>,votes:Votes,remaining:u32,exceeded:Bool,}
fn render(g:Grid,mask:List<u32>,shot:Shot,e:Edit,budget:u32)->Exposure {
    if shot.native {return observe(g,mask,shot.lens,e,budget);}
    return project(g,mask,shot.ortho,e.target,e.votes);
}
fn capture(g:Grid,mask:List<u32>,shots:List<Shot>)->Pass {
    let zeros:Buffer<u32>=buffer_fill(length(mask),0);
    let blank=zeros.freeze();
    var votes:Votes=Votes{requested:blank,forbidden:blank};
    var remaining:u32=64000000;
    var exceeded:Bool=false;
    var frames:Buffer<Input>=Buffer.empty();
    for shot in shots {
        if !exceeded {
            let openings=if shot.native {clear(shot.rects,shot.lens.w,shot.lens.h)} else {[]};
            let e=Edit{votes:votes,target:shot.target,clear:openings};
            let before=render(g,mask,shot,e,remaining);
            exceeded=before.used>remaining;
            if !exceeded {remaining=remaining-before.used;}
            votes=before.votes;
            frames=frames.push(Input{before:before.image.mask,clear:openings,direction:before.direction});
        }
    }
    return Pass{frames:frames.freeze(),votes:votes,remaining:remaining,exceeded:exceeded};
}
record Review {stats:Stats,checks:List<Check>,disagreement:List<u32>,before:List<u32>,after:Image,clear:List<u32>,}
record Witness {view:u32,opening:u32,}
record Shared {ready:Bool,views:List<Witness>,}
record Fit {error:u32,runs:List<u32>,retained:u32,removed:u32,added:u32,views:List<Review>,native:Bool,shared:List<Shared>,}
fn failed(code:u32)->Fit {
    return Fit{error:code,runs:[],retained:0,added:0,removed:0,views:[],native:false,shared:[]};
}
fn emptyImage()->Image {return Image{mask:[],occluded:[],blocked:[],sampled:[]};}
fn imageReport(shot:Shot,a:Input,image:Image,review:Bool)->Review {
    let width=if shot.native {shot.lens.w} else {shot.ortho.w};
    let row=report(a.before,image,shot.target,a.clear,width,shot.rects);
    return Review{stats:row.stats,checks:row.checks,disagreement:if review {row.disagreement} else {[]},
        before:if review {a.before} else {[]},after:if review {image} else {emptyImage()},clear:if review {a.clear} else {[]}};
}
fn register(shared:Buffer<Shared>,keys:List<u32>,checks:List<Check>,i:u32)->Buffer<Shared> {
    var result:Buffer<Shared>=shared;
    var j:u32=0;
    for row in checks {
        let k=keys.at_or(j,0);
        let group=result.at_or(k,Shared{ready:true,views:[]});
        let views=group.views.concat([Witness{view:i,opening:j}]);
        result=result.set(k,Shared{ready:group.ready && row.ready,views:views});
        j=j+1;
    }
    return result;
}
fn finish(g:Grid,shots:List<Shot>,pass:Pass,growth:Growth,n:u32,review:Bool)->Fit {
    var remaining:u32=pass.remaining;
    var exceeded:Bool=false;
    var rows:Buffer<Review>=Buffer.empty();
    var shared:Buffer<Shared>=buffer_fill(n,Shared{ready:true,views:[]});
    var i:u32=0;
    let blank=Edit{votes:Votes{requested:[],forbidden:[]},target:[],clear:[]};
    for shot in shots {
        if !exceeded {
            let after=render(g,growth.mask,shot,blank,remaining);
            exceeded=after.used>remaining;
            if !exceeded {
                remaining=remaining-after.used;
                let a=pass.frames.at_or(i,Input{before:[],clear:[],direction:r.zero()});
                let report=imageReport(shot,a,after.image,review);
                shared=register(shared,shot.keys,report.checks,i);
                rows=rows.push(report);
            }
        }
        i=i+1;
    }
    if exceeded {return failed(1);}
    return Fit{error:0,runs:growth.runs,retained:growth.retained,removed:growth.removed,added:growth.added,views:rows.freeze(),
        shared:shared.freeze(),native:foldl(shots,false,fn(shot)=>fn(v)=>v || shot.native)};
}
pub fn fit(g:Grid,mask:List<u32>,shots:List<Shot>,limit:u32,keys:u32,review:Bool)->Fit {
    let pass=capture(g,mask,shots);
    if pass.exceeded {return failed(1);}
    let growth=grow(g,mask,pass.votes,pass.frames.map(fn(row)=>row.direction),limit);
    if !growth.distinct {return failed(2);}
    if growth.retained==0 {return failed(3);}
    return finish(g,shots,pass,growth,keys,review);
}
