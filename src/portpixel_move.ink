module StudioPixelMotion;
import "portpixel_core.ink" as uv;
import "portpixel_rows.ink" as rows;
import "portgraph_groups.ink" as graph;
import "js_number.ink" as n;
import "js_math.ink" as m;
record Frame { w:u32,h:u32,ids:List<f64>,data:List<u32>,background:f64,keep:Bool,linear:Bool, }
record Transform { id:f64,offset:List<f64>,pivot:List<f64>,scale:List<f64>,angle:f64,depth:f64,opacity:f64, }
record Region { id:f64,head:u32,size:u32,x:f64,y:f64,right:f64,bottom:f64, }
record Groups { regions:List<Region>,next:List<u32>,issue:u32, }
fn key(id:f64)->u64 { return if id<0f64 { 4294967296 } else { word_widen_u32_to_u64(n.uint32(id)) }; }
fn blank(id:f64)->Region { return Region{id:id,head:0,size:0,x:8192f64,y:8192f64,right:0f64,bottom:0f64}; }
fn extend(g:Region,p:u32,w:u32)->Region {
    let x=f64_from_u32(rem_or(p,w,0));
    let y=f64_from_u32(quot_or(p,w,0));
    return Region{id:g.id,head:p+1,size:g.size+1,x:m.min(g.x,x),y:m.min(g.y,y),right:m.max(g.right,x+1f64),bottom:y+1f64};
}
fn collect(f:Frame)->Groups {
    var index:Map<u64,u32>=Map.empty();
    var groups:Buffer<Region>=Buffer.empty();
    var next:Buffer<u32>=buffer_fill(length(f.ids),0);
    var issue:u32=0;
    var p:u32=0;
    for id in f.ids {
        if issue==0 && (id< -1f64 || id>4294967295f64 || floor(id)!=id) { issue=1; }
        if issue==0 && id!=f.background && f.data.at_or(p*4+3,0)>0 {
            let k=key(id);
            let slot=index.get_or(k,groups.len());
            let old=groups.at_or(slot,blank(id));
            let region=extend(old,p,f.w);
            if slot==groups.len() {
                if slot>=65536 { issue=2; }
                index=index.set(k,slot);
                groups=groups.push(region);
            } else { groups=groups.set(slot,region); }
            next=next.set(p,old.head);
        }
        p=p+1;
    }
    return Groups{regions:groups.freeze(),next:next.freeze(),issue:issue};
}
fn identity(id:f64)->Transform {
    return Transform{id:id,offset:[0f64,0f64],pivot:[],scale:[1f64,1f64],angle:0f64,depth:0f64,opacity:1f64};
}
record Mapping { x:f64,y:f64,w:u32,h:u32,px:f64,py:f64,ox:f64,oy:f64,a:f64,b:f64,c:f64,d:f64,shift:Bool, }
fn snap(x:f64)->f64 { return if m.abs(x)<1e-12f64 { 0f64 } else { x }; }
fn bounds(q:Region,pad:f64,px:f64,py:f64,origin:f64,a:f64,b:f64,limit:f64)->List<f64> {
    let left=a*(q.x-pad-px);
    let right=a*(q.right+pad-px);
    let top=b*(q.y-pad-py);
    let bottom=b*(q.bottom+pad-py);
    let lo=m.max(0f64,ceil(origin+m.min(left,right)+m.min(top,bottom)-0.5f64));
    let hi=m.min(limit-1f64,floor(origin+m.max(left,right)+m.max(top,bottom)-0.5f64));
    return [lo,m.max(0f64,hi-lo+1f64)];
}
fn prepare(q:Region,t:Transform,f:Frame)->Mapping {
    let x=t.offset.at_or(0,0f64);
    let y=t.offset.at_or(1,0f64);
    let sx=t.scale.at_or(0,1f64);
    let sy=t.scale.at_or(1,1f64);
    let shift=t.angle==0f64 && sx==1f64 && sy==1f64 && floor(x)==x && floor(y)==y;
    let px=t.pivot.at_or(0,(q.x+q.right)/2f64);
    let py=t.pivot.at_or(1,(q.y+q.bottom)/2f64);
    let cos=snap(m.cos(t.angle));
    let sin=snap(m.sin(t.angle));
    let pad=if f.linear { 0.5f64 } else { 0f64 };
    let u=bounds(q,pad,px,py,px+x,cos*sx,-sin*sy,f64_from_u32(f.w));
    let v=bounds(q,pad,px,py,py+y,sin*sx,cos*sy,f64_from_u32(f.h));
    return Mapping{x:u.at_or(0,0f64),y:v.at_or(0,0f64),w:n.uint32(u.at_or(1,0f64)),h:n.uint32(v.at_or(1,0f64)),
        px:px,py:py,ox:px+x,oy:py+y,a:cos/sx,b:sin/sx,c: -sin/sy,d:cos/sy,shift:shift};
}
record Job { group:Region,t:Transform,mapping:Mapping, }
record Plan { jobs:List<Job>,visits:u32, }
fn plan(f:Frame,groups:List<Region>,entries:List<Transform>)->Plan {
    var transforms:Map<u64,Transform>=Map.empty();
    for t in entries { transforms=transforms.set(key(t.id),t); }
    var jobs:Buffer<Job>=Buffer.empty();
    var visits:u32=length(f.ids);
    for g in groups {
        let t=transforms.get_or(key(g.id),identity(g.id));
        if t.opacity>0f64 && visits<=48000000 {
            let q=prepare(g,t,f);
            if !q.shift { visits=visits+q.w*q.h*(if f.linear { 4 } else { 1 }); }
            jobs=jobs.push(Job{group:g,t:t,mapping:q});
        }
    }
    return Plan{jobs:jobs.freeze(),visits:visits};
}
record Pixel { red:f64,green:f64,blue:f64,alpha:f64,id:f64, }
fn clear(id:f64)->Pixel { return Pixel{red:0f64,green:0f64,blue:0f64,alpha:0f64,id:id}; }
fn tap(f:Frame,s:Pixel,index:f64,weight:f64)->Pixel {
    if index<0f64 || weight==0f64 { return s; }
    let p=n.uint32(index);
    if f.ids.at_or(p,f.background)!=s.id { return s; }
    let i=p*4;
    let alpha=f64_from_u32(f.data.at_or(i+3,0))*weight;
    let k=alpha/255f64;
    return Pixel{id:s.id,alpha:s.alpha+alpha,red:s.red+f64_from_u32(f.data.at_or(i,0))*k,
        green:s.green+f64_from_u32(f.data.at_or(i+1,0))*k,blue:s.blue+f64_from_u32(f.data.at_or(i+2,0))*k};
}
fn over(dst:Buffer<Pixel>,p:u32,s:Pixel,opacity:f64)->Buffer<Pixel> {
    if s.alpha==0f64 { return dst; }
    let old=dst.at_or(p,clear(0f64));
    let alpha=s.alpha*opacity;
    let k=1f64-alpha/255f64;
    return dst.set(p,Pixel{id:s.id,alpha:m.fround(alpha+old.alpha*k),
        red:m.fround(s.red*opacity+old.red*k),green:m.fround(s.green*opacity+old.green*k),
        blue:m.fround(s.blue*opacity+old.blue*k)});
}
fn filtered(f:Frame,id:f64,x:f64,y:f64)->Pixel {
    let a=uv.footprint(x,y,f64_from_u32(f.w),f64_from_u32(f.h),1f64,1f64,f.linear);
    let w=uv.weights(a.u,a.v);
    let first=tap(f,clear(id),a.a,w.a);
    if !f.linear { return first; }
    return tap(f,tap(f,tap(f,first,a.b,w.b),a.c,w.c),a.d,w.d);
}
fn draw(f:Frame,dst:Buffer<Pixel>,job:Job,i:u32)->Buffer<Pixel> {
    let q=job.mapping;
    let x=q.x+f64_from_u32(rem_or(i,q.w,0));
    let y=q.y+f64_from_u32(quot_or(i,q.w,0));
    let dx=x+0.5f64-q.ox;
    let dy=y+0.5f64-q.oy;
    let sample=filtered(f,job.t.id,q.px+q.a*dx+q.b*dy,q.py+q.c*dx+q.d*dy);
    return over(dst,n.uint32(y)*f.w+n.uint32(x),sample,job.t.opacity);
}
record Cursor { dst:Buffer<Pixel>,p:u32, }
fn shift(f:Frame,c:Cursor,next:List<u32>,t:Transform)->Cursor {
    let i=c.p-1;
    let x=f64_from_u32(rem_or(i,f.w,0))+t.offset.at_or(0,0f64);
    let y=f64_from_u32(quot_or(i,f.w,0))+t.offset.at_or(1,0f64);
    let p=next.at_or(i,0);
    if x<0f64 || y<0f64 || x>=f64_from_u32(f.w) || y>=f64_from_u32(f.h) {
        return Cursor{dst:c.dst,p:p};
    }
    let pixel=tap(f,clear(t.id),f64_from_u32(i),t.opacity);
    return Cursor{dst:over(c.dst,n.uint32(y)*f.w+n.uint32(x),pixel,1f64),p:p};
}
fn render(f:Frame,next:List<u32>,jobs:List<Job>)->List<Pixel> {
    let keys=jobs.map(fn(job)=>[-job.t.depth,job.t.id]);
    var dst:Buffer<Pixel>=buffer_fill(length(f.ids),clear(f.background));
    var p:u32=0;
    if f.keep {
        for id in f.ids {
            if id==f.background { dst=over(dst,p,tap(f,clear(id),f64_from_u32(p),1f64),1f64); }
            p=p+1;
        }
    }
    for index in graph.graph_sort(keys,false) {
        let job=jobs.at_or(index,jobs.at_or(0,noop()));
        if job.mapping.shift {
            let cursor=Cursor{dst:dst,p:job.group.head};
            dst=repeat_until(job.group.size,cursor,fn(c)=>c.p==0,fn(i)=>fn(c)=>shift(f,c,next,job.t)).dst;
        } else {
            dst=repeat_until(job.mapping.w*job.mapping.h,dst,fn(b)=>false,fn(i)=>fn(b)=>draw(f,b,job,i));
        }
    }
    return dst.freeze();
}
fn noop()->Job {
    return Job{group:blank(0f64),t:identity(0f64),mapping:Mapping{x:0f64,y:0f64,w:0,h:0,px:0f64,py:0f64,
        ox:0f64,oy:0f64,a:0f64,b:0f64,c:0f64,d:0f64,shift:false}};
}
record Output { data:List<u32>,ids:List<f64>,gaps:List<u32>,issue:u32, }
fn finish(f:Frame,pixels:List<Pixel>)->Output {
    var data:Buffer<u32>=Buffer.empty();
    var ids:Buffer<f64>=Buffer.empty();
    var gaps:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for s in pixels {
        let alpha=rows.byte(s.alpha);
        if alpha==0 {
            data=data.push(0).push(0).push(0).push(0);
            ids=ids.push(f.background);
        } else {
            data=data.push(rows.byte(255f64*s.red/s.alpha)).push(rows.byte(255f64*s.green/s.alpha))
                .push(rows.byte(255f64*s.blue/s.alpha)).push(alpha);
            ids=ids.push(s.id);
        }
        let old=f.data.at_or(i*4+3,0);
        gaps=gaps.push(if old>alpha && f.ids.at_or(i,f.background)!=f.background { old-alpha } else { 0 });
        i=i+1;
    }
    return Output{data:data.freeze(),ids:ids.freeze(),gaps:gaps.freeze(),issue:0};
}
pub fn move(f:Frame,entries:List<Transform>)->Output {
    let groups=collect(f);
    if groups.issue>0 { return Output{data:[],ids:[],gaps:[],issue:groups.issue}; }
    let commands=plan(f,groups.regions,entries);
    if commands.visits>48000000 { return Output{data:[],ids:[],gaps:[],issue:3}; }
    return finish(f,render(f,groups.next,commands.jobs));
}
