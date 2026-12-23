module StudioLiveLighting;
import "geometry_math.ink" as m;
import "rig.ink" as r;
import "js_math.ink" as math;
import "js_number.ink" as n;

record Lamp {p:r.Point,radius:f64,strength:f64,visibility:f64,ramp:f64,}
record Sun {amb:f64,sky:f64,k:f64,dir:r.Point,}
record Sum {total:f64,best:f64,index:f64,length:f64,}
fn share(l:Lamp,p:r.Point,normal:r.Point)->f64 {
    let delta=m.sub(l.p,p);
    let d2=m.dot(delta,delta);
    if d2>l.radius*l.radius {return 0f64;}
    let dist=if d2==0f64 {0.001f64} else {sqrt(d2)};
    let nd=m.dot(normal,delta)/dist;
    let fade=1f64-dist/l.radius;
    return fade*fade*l.strength*(0.2f64+0.8f64*r.max(nd,0f64))*(l.visibility/255f64);
}
fn lamps(lights:List<Lamp>,p:r.Point,normal:r.Point,flash:f64)->Sum {
    var total:f64=flash;
    var best:f64=0f64;
    var winner:f64= -1f64;
    var len:f64=0f64;
    var i:f64=0f64;
    for light in lights {
        let v=share(light,p,normal);
        total=total+v;
        if light.ramp>=0f64&&v>best {
            winner=i;
            best=v;
            len=light.ramp;
        }
        i=i+1f64;
    }
    return Sum{total:total,best:best,index:winner,length:len};
}
pub fn level(s:Sun,p:r.Point,normal:r.Point,visibility:f64,lights:List<Lamp>)->f64 {
    let sun=s.amb+s.sky*(0.5f64+0.5f64*normal.y)+s.k*r.max(0f64,m.dot(normal,s.dir))*visibility;
    return lamps(lights,p,normal,sun).total;
}
pub fn reference(t:f64,ambient:f64,keep:f64,delta:Bool,shade:f64)->f64 {
    return math.fround(if delta {ambient*shade} else {m.clamp(t-ambient,-keep,keep)});
}
pub fn base(level:f64,shade:f64,baked:f64,reference:f64,delta:Bool)->f64 {
    return if delta {baked+(level*shade-reference)} else {(level+reference)*shade};
}
pub fn step(t:f64,count:f64)->f64 {return m.clamp(floor(t*count),0f64,count-1f64);}
record Choice {index:f64,override:f64,slot:f64,lit:Bool,}
pub fn chooseLamp(lights:List<Lamp>,p:r.Point,normal:r.Point,flash:f64,base:f64,t:f64,count:f64,baked:f64)->Choice {
    let sum=lamps(lights,p,normal,flash);
    let index=step(base+sum.total,count);
    let lit=sum.total>0f64;
    if sum.index>=0f64&&sum.best>base*0.8f64 {
        return Choice{index:index,override:sum.index,slot:step(base+sum.total,sum.length),lit:lit};
    }
    let slot=if baked>=0f64&&m.abs(base-t+sum.total)<=0.000002f64 {baked} else {-1f64};
    return Choice{index:index,override:-1f64,slot:slot,lit:lit};
}
pub fn turn(a:r.Matrix,norm:r.Point)->r.Point {
    let q=r.apply(a,norm);
    let len=m.len(q);
    if len==0f64 {return q;}
    return r.point(q.x/len,q.y/len,q.z/len);
}
pub fn swap(v:u32)->u32 {return (v&255)*65536+(v&65280)+(wrapping_shr(v,16)&255);}
pub fn color(v:u32)->List<f64> {
    return [f64_from_u32(wrapping_shr(v,16)&255)/255f64,f64_from_u32(wrapping_shr(v,8)&255)/255f64,f64_from_u32(v&255)/255f64];
}
pub fn phase(p:r.Point)->f64 {return n.remainder(p.x*12.9898f64+p.z*78.233f64,6.28f64);}
record Strength {value:f64,code:f64,}
pub fn flicker(t:f64,rate:f64,ph:f64,strength:f64,depth:f64)->Strength {
    let x=t*rate;
    let w=0.5f64*m.sin(x+ph)+0.3f64*m.sin(x*2.31f64+ph*1.7f64)+0.2f64*m.sin(x*0.43f64+ph*0.6f64);
    let s=strength*(1f64-depth*(0.5f64+0.5f64*w));
    return Strength{value:s,code:n.round(s*24f64)};
}
pub fn dark(value:f64,steps:List<f64>)->f64 {
    if length(steps)==0 {return n.round(255f64*value);}
    let i=n.uint32(n.round(m.clamp(value,0f64,1f64)*f64_from_u32(length(steps)-1)));
    return n.round(255f64*steps.at_or(i,0f64));
}
record Ray {start:r.Point,direction:r.Point,end:f64,}
pub fn ray(p:r.Point,normal:r.Point,light:r.Point,radius:f64)->Ray {
    let start=m.mad(p,normal,0.05f64);
    let d=m.sub(light,start);
    let dist=m.len(d);
    let end=if dist>radius||dist<0.2f64 {0f64} else {dist-0.12f64};
    return Ray{start:start,direction:m.norm(d,r.zero()),end:end};
}
pub fn probe(ray:Ray,t:f64)->r.Point {return m.mad(ray.start,ray.direction,t);}
pub fn advance(t:f64,h:f64)->f64 {return if h<0.004f64 {-1f64} else {t+r.max(0.06f64,h)};}
record Capture {slot:f64,march:Bool,extend:Bool,end:f64,}
pub fn capture(i:f64,steps:f64,last:f64,id:f64)->Capture {
    return Capture{slot:id+1f64,march:steps>0f64,extend:last==i,end:i+1f64};
}
record Clock {flash:f64,remaining:f64,update:Bool,all:Bool,}
pub fn tick(dt:f64,t:f64,flash:f64,previous:Bool,dirty:Bool)->Clock {
    let remaining=if t>0f64 {t-dt} else {t};
    let value=if t>0f64&&remaining<=0f64 {0f64} else {flash};
    return Clock{flash:value,remaining:remaining,update:dirty||t>0f64,all:value>0f64||previous};
}
// A sparse set of occupied cells preserves KIT.grid's XYZ iteration order.
// Store each cell as a reverse insertion list, as in the stage index.
record Rest {p:r.Point,alpha:f64,has:Bool,moving:Bool,}
record Grid {lo:r.Point,dim:r.Point,cells:List<u64>,heads:List<u32>,links:List<u32>,live:List<u32>,movers:List<u32>,}
fn dimension(a:f64,b:f64)->f64 {return r.max(1f64,ceil((b-a+0.001f64)/1.2f64));}
fn cell(p:r.Point,lo:r.Point,dim:r.Point)->u64 {
    let d=m.sub(p,lo);
    let x=floor(d.x/1.2f64);
    let y=floor(d.y/1.2f64);
    let z=floor(d.z/1.2f64);
    return word_widen_u32_to_u64(n.uint32((x*dim.y+y)*dim.z+z));
}
fn valid(row:Rest)->Bool {return row.alpha>0f64&&row.p.y>= -50f64;}
pub fn grid(rows:List<Rest>)->Grid {
    var lo:r.Point=r.point(1e9f64,1e9f64,1e9f64);
    var hi:r.Point=r.point(-1e9f64,-1e9f64,-1e9f64);
    for row in rows {
        if valid(row) {
            let p=row.p;
            lo=r.point(r.min(lo.x,p.x),r.min(lo.y,p.y),r.min(lo.z,p.z));
            hi=r.point(r.max(hi.x,p.x),r.max(hi.y,p.y),r.max(hi.z,p.z));
        }
    }
    return indexGrid(rows,lo,r.point(dimension(lo.x,hi.x),dimension(lo.y,hi.y),dimension(lo.z,hi.z)));
}
fn indexGrid(rows:List<Rest>,lo:r.Point,dim:r.Point)->Grid {
    var heads:Map<u64,u32>=Map.empty();
    var keys:Buffer<u64>=Buffer.empty();
    var links:Buffer<u32>=Buffer.empty();
    var live:Buffer<u32>=Buffer.empty();
    var movers:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for row in rows {
        var link:u32=0;
        if row.has {
            live=live.push(i);
            if row.moving {movers=movers.push(i);}
            if valid(row) {
                let key=cell(row.p,lo,dim);
                link=heads.get_or(key,0);
                if link==0 {keys=keys.push(key);}
                heads=heads.set(key,i+1);
            }
        }
        links=links.push(link);
        i=i+1;
    }
    let sorted=keys.freeze().sort();
    return Grid{lo:lo,dim:dim,cells:sorted,heads:sorted.map(fn(key)=>heads.get_or(key,0)),links:links.freeze(),live:live.freeze(),movers:movers.freeze()};
}
record LightRange {p:r.Point,radius:f64,}
record Work {rows:Buffer<u32>,seen:Buffer<u32>,}
fn include(work:Work,i:u32)->Work {
    if work.seen.at_or(i,0)!=0 {return work;}
    return Work{rows:work.rows.push(i),seen:work.seen.set(i,1)};
}
record Visit {next:u32,work:Work,}
fn hit(v:Visit,g:Grid,positions:List<r.Point>,l:LightRange)->Visit {
    let i=v.next-1;
    let p=positions.at_or(i,r.zero());
    let work=if m.dist(p,l.p)<=l.radius {include(v.work,i)} else {v.work};
    return Visit{next:g.links.at_or(i,0),work:work};
}
fn inside(key:u64,g:Grid,l:LightRange)->Bool {
    let k=f64_from_u32(word_narrow_u64_to_u32(key));
    let z=n.remainder(k,g.dim.z);
    let y=n.remainder(floor(k/g.dim.z),g.dim.y);
    let x=floor(k/(g.dim.y*g.dim.z));
    return axisIn(x,l.p.x,g.lo.x,l.radius)&&axisIn(y,l.p.y,g.lo.y,l.radius)&&axisIn(z,l.p.z,g.lo.z,l.radius);
}
fn axisIn(x:f64,p:f64,lo:f64,radius:f64)->Bool {
    return x>=floor((p-radius-lo)/1.2f64)&&x<=floor((p+radius-lo)/1.2f64);
}
pub fn schedule(g:Grid,positions:List<r.Point>,lights:List<LightRange>,previous:List<u32>)->List<u32> {
    var work:Work=Work{rows:Buffer.empty(),seen:buffer_fill(length(positions),0)};
    for l in lights {
        var i:u32=0;
        for key in g.cells {
            if inside(key,g,l) {
                let start=Visit{next:g.heads.at_or(i,0),work:work};
                let result=repeat_until(length(positions),start,fn(v)=>v.next==0,fn(k)=>fn(v)=>hit(v,g,positions,l));
                work=result.work;
            }
            i=i+1;
        }
    }
    for i in g.movers {work=include(work,i);}
    for i in previous {work=include(work,i);}
    return work.rows.freeze();
}
