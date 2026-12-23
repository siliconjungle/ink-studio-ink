module StudioPortfieldEffects;
import "portfield_generator_math.ink" as base;
import "portfield_sample.ink" as s;
import "geometry_profile.ink" as g;
import "rig.ink" as r;
import "js_math.ink" as m;
import "js_number.ink" as n;

fn tau()->f64 {return 6.283185307179586f64;}
fn zero()->g.UV {return g.uv(0f64,0f64);}
record Storm {key:u32,period:f64,time:f64,detail:u32,roughness:f64,amplitude:f64,branches:u32,reach:f64,core:f64,edge:f64,}
record Trace {points:List<g.UV>,cursor:u32,}
record Arc {points:List<g.UV>,width:f64,outer:f64,}
record Ripple {phase:f64,x:f64,y:f64,strength:f64,}
fn divide(t:Trace,c:Storm,axis:Ripple,level:u32)->Trace {
    let step=axis.strength*m.pow(c.roughness,f64_from_u32(level));
    let count=length(t.points)-1;
    let wave=axis.phase*f64_from_u32(1+rem_or(level,3,0));
    var rows:Buffer<g.UV>=Buffer.empty();
    for i in g.indices(count) {
        let a=t.points.at_or(i,zero());
        let b=t.points.at_or(i+1,zero());
        let angle=s.random(c.key,t.cursor+count-i-1)*tau();
        let wobble=step*(0.7f64*m.sin(wave+angle)+0.3f64*m.sin(axis.phase*7f64-angle*2f64));
        rows=rows.push(a).push(g.uv((a.x+b.x)/2f64+axis.x*wobble,(a.y+b.y)/2f64+axis.y*wobble));
    }
    return Trace{points:rows.push(t.points.at_or(count,zero())).freeze(),cursor:t.cursor+count};
}
fn segment(c:Storm,a:g.UV,b:g.UV,depth:u32,strength:f64,cursor:u32)->Trace {
    let dx=b.x-a.x;
    let dy=b.y-a.y;
    let len=m.hypot(dx,dy);
    let axis=Ripple{phase:base.wrap(c.time,c.period)/c.period*tau(),strength:strength,
        x:if len==0f64 {0f64} else {-dy/len},y:if len==0f64 {0f64} else {dx/len}};
    let init=Trace{points:[a,b],cursor:cursor};
    return foldl(g.indices(depth),init,fn(i)=>fn(t)=>divide(t,c,axis,i));
}
fn path(points:List<g.UV>,c:Storm)->Trace {
    var out:Buffer<g.UV>=Buffer.empty();
    var cursor:u32=0;
    for i in g.indices(length(points)-1) {
        let trace=segment(c,points.at_or(i,zero()),points.at_or(i+1,zero()),c.detail,c.amplitude,cursor);
        cursor=trace.cursor;
        for j in g.indices(length(trace.points)-1) {out=out.push(trace.points.at_or(j,zero()));}
    }
    return Trace{points:out.push(points.at_or(length(points)-1,zero())).freeze(),cursor:cursor};
}
fn fork(trunk:List<g.UV>,c:Storm,i:u32,cursor:u32)->Trace {
    let rank=1+n.uint32(floor((0.12f64+0.76f64*s.random(c.key,cursor))*f64_from_u32(length(trunk)-2)));
    let a=trunk.at_or(rank,zero());
    let b=trunk.at_or(rank+1,a);
    let sign=if rem_or(i,2,0)==0 {1f64} else {-1f64};
    let angle=m.atan2(b.y-a.y,b.x-a.x)+sign*(0.49f64+s.random(c.key,cursor+1)*1.12f64);
    let reach=c.reach*(0.38f64+s.random(c.key,cursor+2)*0.62f64);
    let end=g.uv(a.x+reach*m.cos(angle),a.y+reach*m.sin(angle));
    return segment(c,a,end,if c.detail<5 {c.detail} else {5},m.min(reach*0.3f64,c.amplitude),cursor+3);
}
pub fn discharge(points:List<g.UV>,c:Storm)->List<Arc> {
    let trunk=path(points,c);
    let border=c.edge-c.core;
    var rows:Buffer<Arc>=Buffer.empty();
    rows=rows.push(Arc{points:trunk.points,width:c.core,outer:c.core+border});
    var cursor:u32=trunk.cursor;
    if c.reach>0f64 {
        for i in g.indices(c.branches) {
            let child=fork(trunk.points,c,i,cursor);
            cursor=child.cursor;
            rows=rows.push(Arc{points:child.points,width:c.core*0.68f64,outer:c.core*0.68f64+border});
        }
    }
    return rows.freeze();
}

record Vortex {base:g.UV,tip:g.UV,radii:List<f64>,layers:u32,segments:u32,tilt:f64,twist:f64,lean:f64,breakup:f64,
    thickness:f64,turns:f64,period:f64,time:f64,key:u32,colors:u32,}
record Layer {a:g.UV,b:g.UV,o:g.UV,h:f64,radius:f64,phase:f64,}
record Ribbon {row:u32,col:u32,points:List<g.UV>,width:List<f64>,depth:f64,heat:f64,ink:u32,alpha:u32,}
record Contours {paths:List<Ribbon>,back:List<u32>,front:List<u32>,}
fn layer(c:Vortex,i:u32)->Layer {
    let dx=c.tip.x-c.base.x;
    let dy=c.tip.y-c.base.y;
    let len=m.hypot(dx,dy);
    let h=f64_from_u32(i)/f64_from_u32(c.layers-1);
    let f=h*f64_from_u32(length(c.radii)-1);
    let j=n.uint32(m.min(f64_from_u32(length(c.radii)-2),floor(f)));
    let radius=r.mix(c.radii.at_or(j,0f64),c.radii.at_or(j+1,0f64),f-f64_from_u32(j));
    let phase=base.wrap(c.time,c.period)/c.period*tau();
    let bent=c.lean*m.sin(phase-h*3.7f64)*h*h;
    let side=g.uv(-dy/len,dx/len);
    let origin=g.uv(r.mix(c.base.x,c.tip.x,h)+side.x*bent,r.mix(c.base.y,c.tip.y,h)+side.y*bent);
    return Layer{a:side,b:g.uv(dx/len,dy/len),o:origin,h:h,radius:radius,phase:phase};
}
fn vertex(c:Vortex,l:Layer,angle:f64)->g.UV {
    let q=m.cos(angle)*l.radius;
    let depth=m.sin(angle)*l.radius*c.tilt;
    let wobble=m.sin(angle*3f64+l.h*15f64-l.phase)*c.thickness*0.43f64;
    return g.uv(l.o.x+l.a.x*q+l.b.x*(depth+wobble),l.o.y+l.a.y*q+l.b.y*(depth+wobble));
}
fn ribbon(c:Vortex,l:Layer,row:u32,col:u32,id:u32)->Ribbon {
    let segments=f64_from_u32(c.segments);
    let variation=s.random(c.key,id+1);
    let dangle=0.76f64+0.32f64*s.random(c.key,id+2);
    let a=l.phase*c.turns+f64_from_u32(row)*c.twist+f64_from_u32(col)/segments*tau();
    let z=m.sin(a);
    let ids=g.indices(7);
    let points=ids.map(fn(i)=>vertex(c,l,a+dangle*f64_from_u32(i)/6f64*tau()/segments));
    let shine=base.unit(0.21f64+0.58f64*variation+0.21f64*z);
    let ink=n.uint32(m.min(f64_from_u32(c.colors-1),floor(shine*f64_from_u32(c.colors))));
    let weight=c.thickness*(0.58f64+0.65f64*base.unit(z)+0.18f64*variation);
    let widths=ids.map(fn(i)=>weight*(0.35f64+0.65f64*m.sin(3.141592653589793f64*f64_from_u32(i+1)/8f64)));
    return Ribbon{row:row,col:col,points:points,width:widths,depth:z,heat:shine,ink:ink,alpha:if z<0f64 {199} else {255}};
}
pub fn vortex(c:Vortex)->Contours {
    var paths:Buffer<Ribbon>=Buffer.empty();
    var front:Buffer<u32>=Buffer.empty();
    var back:Buffer<u32>=Buffer.empty();
    var index:u32=0;
    for row in g.indices(c.layers) {
        let l=layer(c,row);
        for col in g.indices(c.segments) {
            let id=(row*c.segments+col)*3;
            if s.random(c.key,id)>=c.breakup {
                let part=ribbon(c,l,row,col,id);
                paths=paths.push(part);
                if part.depth<0f64 {back=back.push(index);} else {front=front.push(index);}
                index=index+1;
            }
        }
    }
    return Contours{paths:paths.freeze(),front:front.freeze(),back:back.freeze()};
}
