module StudioPortfieldObjects;
import "geometry_math.ink" as v;
import "geometry_profile.ink" as g;
import "portfield_sample.ink" as s;
import "rig.ink" as r;
import "js_math.ink" as m;
import "js_number.ink" as n;
record View {x:f64,y:f64,scale:f64,}
pub fn project(c:View,p:r.Point)->List<f64> {return [c.x+p.x*c.scale,c.y-p.y*c.scale];}
fn drop(q:f64,run:f64,rise:f64)->f64 {
    let z=m.sinh(q/2f64);
    let w=2f64*(z*z);
    return m.hypot(run*w/(2f64*q),rise*w/(2f64*m.sinh(q)));
}
record Interval {lo:f64,hi:f64,}
fn bisect(q:Interval,run:f64,rise:f64,sag:f64)->Interval {
    let mid=(q.lo+q.hi)/2f64;
    return if drop(mid,run,rise)<sag {Interval{..q,lo:mid}} else {Interval{..q,hi:mid}};
}
record Span {axis:r.Point,up:r.Point,x0:f64,a:f64,s0:f64,arc:f64,}
fn fit(horizontal:r.Point,up:r.Point,run:f64,rise:f64,sag:f64)->Span {
    let hi=repeat_until(5,1f64,fn(h)=>drop(h,run,rise)>=sag,fn(i)=>fn(h)=>h*2f64);
    let end=foldl(g.indices(64),Interval{lo:0f64,hi:hi},fn(i)=>fn(q)=>bisect(q,run,rise,sag));
    let q=(end.lo+end.hi)/2f64;
    let a=run/(2f64*q);
    let mid=m.asinh(rise/(2f64*a*m.sinh(q)));
    let x0=run/2f64-a*mid;
    return Span{axis:r.scale(horizontal,1f64/run),up:up,x0:x0,a:a,s0:m.sinh(-x0/a),arc:2f64*a*m.cosh(mid)*m.sinh(q)};
}
fn point(c:Span,start:r.Point,t:f64)->r.Point {
    let x=c.x0+c.a*m.asinh(c.s0+t*c.arc/c.a);
    let u=(x-c.x0)/c.a;
    let b= -c.x0/c.a;
    let y=2f64*c.a*m.sinh((u+b)/2f64)*m.sinh((u-b)/2f64);
    return r.add(start,r.add(r.scale(c.axis,x),r.scale(c.up,y)));
}
record Cable {length:f64,path:List<r.Point>,points:List<List<f64>>,error:u32,}
fn failed(code:u32)->Cable {return Cable{length:0f64,path:[],points:[],error:code};}
pub fn cable(start:r.Point,end:r.Point,gravity:r.Point,sag:f64,segments:u32,c:View)->Cable {
    let delta=r.sub(end,start);
    let chord=v.len(delta);
    if !is_finite(chord) || chord<1e-7f64 {return failed(1);}
    if !is_finite(v.len(gravity)) || v.len(gravity)<1e-7f64 || !is_finite(sag) || sag<0f64 {return failed(2);}
    if sag>chord*2f64 {return failed(3);}
    let up=r.scale(v.unit(gravity),-1f64);
    let rise=r.dot(delta,up);
    let horizontal=r.sub(delta,r.scale(up,rise));
    let run=v.len(horizontal);
    let straight=sag<1e-7f64 || run<1e-7f64;
    let span=if straight {Span{axis:delta,up:up,x0:0f64,a:0f64,s0:0f64,arc:chord}} else {fit(horizontal,up,run,rise,sag)};
    var path:Buffer<r.Point>=Buffer.empty();
    for i in g.indices(segments+1) {
        let t=f64_from_u32(i)/f64_from_u32(segments);
        let p=if straight {v.mad(start,delta,t)} else {point(span,start,t)};
        path=path.push(if i==0 {start} else {if i==segments {end} else {p}});
    }
    let rows=path.freeze();
    return Cable{length:span.arc,path:rows,points:rows.map(fn(p)=>project(c,p)),error:0};
}
record Tree {split:u32,spread:f64,taper:f64,crown:f64,pine:Bool,leaves:Bool,levels:u32,key:u32,trunk:f64,radius:f64,root:r.Point,view:View,}
record Branch {point:r.Point,forward:r.Point,up:r.Point,depth:u32,stack:u32,len:f64,base:f64,index:u32,}
record Limb {id:u32,a:r.Point,b:r.Point,r0:f64,r1:f64,depth:u32,from:List<f64>,to:List<f64>,width:f64,}
record Growth {stack:Buffer<Branch>,size:u32,cursor:u32,token:u32,limbs:Buffer<Limb>,tips:Buffer<r.Point>,error:Bool,}
fn rotate(p:r.Point,axis:r.Point,angle:f64)->r.Point {
    let c=m.cos(angle);
    return r.add(r.add(r.scale(p,c),r.scale(r.cross(axis,p),m.sin(angle))),r.scale(axis,r.dot(axis,p)*(1f64-c)));
}
fn limb(out:Growth,c:Tree,b:Branch,len:f64,base:f64,tip:f64)->Growth {
    let dest=v.mad(b.point,b.forward,len);
    let row=Limb{id:out.token,a:b.point,b:dest,r0:base,r1:tip,depth:b.stack,from:project(c.view,b.point),to:project(c.view,dest),
        width:m.max(1f64,(base+tip)*c.view.scale)};
    let valid=m.abs(dest.x)<=1e6f64 && m.abs(dest.y)<=1e6f64 && m.abs(dest.z)<=1e6f64;
    return Growth{..out,limbs:out.limbs.push(row),token:out.token+1,error:!valid};
}
fn begin(q:Growth,c:Tree,b:Branch)->Growth {
    let out=limb(Growth{..q,token:q.token+1},c,b,b.len,b.base,b.base*0.7f64);
    let dest=v.mad(b.point,b.forward,b.len);
    if b.depth+1==c.levels {
        return Growth{..out,tips:out.tips.push(dest),size:out.size-1,token:out.token+1+(if b.stack!=0 {1} else {0})};
    }
    return Growth{..out,stack:out.stack.set(out.size-1,Branch{..b,point:dest,index:1})};
}
fn child(q:Growth,c:Tree,b:Branch)->Growth {
    let i=f64_from_u32(b.index-1);
    let angle=(i-f64_from_u32(c.split-1)/2f64)*c.spread*2f64+(s.random(c.key,q.cursor)-0.5f64)*0.65f64;
    let pitch=(s.random(c.key,q.cursor+1)-0.5f64)*0.66f64;
    let forward=rotate(b.forward,b.up,angle);
    let right=v.unit(r.cross(forward,b.up));
    let next=Branch{point:b.point,forward:rotate(forward,right,pitch),up:rotate(b.up,right,pitch),depth:b.depth+1,stack:b.stack+1,
        len:b.len*c.taper*(0.84f64+0.30f64*s.random(c.key,q.cursor+2)),base:b.base*(0.48f64+0.07f64*s.random(c.key,q.cursor+3)),index:0};
    let stack=q.stack.set(q.size-1,Branch{..b,index:b.index+1}).set(q.size,next);
    return Growth{..q,cursor:q.cursor+4,stack:stack,size:q.size+1,token:q.token+3};
}
fn grow(q:Growth,c:Tree)->Growth {
    let b=q.stack.at_or(q.size-1,Branch{point:r.zero(),forward:r.zero(),up:r.zero(),depth:0,stack:0,len:0f64,base:0f64,index:0});
    if b.index==0 {return begin(q,c,b);}
    if b.index<=c.split {return child(q,c,b);}
    if c.pine && b.depth==0 {
        let out=limb(q,c,b,b.len*0.41f64,b.base*0.7f64,b.base*0.49f64);
        let next=Branch{..b,point:v.mad(b.point,b.forward,b.len*0.41f64),depth:1,index:0,len:b.len*c.taper*0.7f64,base:b.base*0.46f64};
        return Growth{..out,stack:out.stack.set(0,next)};
    }
    return Growth{..q,size:q.size-1,token:q.token+(if b.stack!=0 {1} else {0})};
}
fn crown(c:Tree,p:r.Point,cursor:u32)->List<f64> {
    let uv=project(c.view,p);
    let radius=c.crown*c.view.scale*c.trunk*(0.5f64+s.random(c.key,cursor)*0.46f64);
    let height=radius*0.72f64;
    return [uv.at_or(0,0f64)-radius,uv.at_or(1,0f64)-height,2f64*radius,2f64*height];
}
record Grove {branches:List<Limb>,leaves:List<r.Point>,rects:List<List<f64>>,error:Bool,}
pub fn tree(c:Tree)->Grove {
    let root=Branch{point:c.root,forward:r.point(0f64,1f64,0f64),up:r.point(0f64,0f64,1f64),depth:0,stack:0,len:c.trunk,base:c.radius,index:0};
    let init=Growth{stack:buffer_fill(7,root),size:1,cursor:0,token:0,limbs:Buffer.empty(),tips:Buffer.empty(),error:false};
    let q=repeat_until(2048,init,fn(state)=>state.size==0 || state.error,fn(i)=>fn(state)=>grow(state,c));
    let leaves=if c.leaves {q.tips.freeze()} else {[]};
    let cursor=q.cursor;
    let rects=if c.crown>0f64 {leaves.map_indexed(fn(i)=>fn(p)=>crown(c,p,cursor+i))} else {[]};
    return Grove{branches:q.limbs.freeze(),leaves:leaves,rects:rects,error:q.error};
}

pub fn maskPixel(x:f64,y:f64,w:f64,channels:f64,index:f64)->u32 {
    return n.uint32((y*w+x)*channels+index);
}
