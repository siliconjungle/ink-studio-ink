module StudioPixelRelight;
import "js_number.ink" as n;
import "js_math.ink" as m;
import "portcolor_core.ink" as color;
import "portpixel_raised.ink" as k;
import "portpixel_rows.ink" as rows;
import "rig.ink" as r;

record Grid { w:u32,h:u32, }
record Maps { normals:List<f64>,channels:u32,rgb:Bool,mask:List<f64>,scale:f64, }
record Receiver { heights:List<f64>,normals:List<f64>,invalid:Bool, }
record Style { radius:f64,height:f64,strength:f64,scale:f64,step:u32,channels:u32,linear:Bool, }
fn ticks(count:u32)->List<u32> { let z:u32=0; return buffer_fill(count,z).freeze(); }
pub fn heights(values:List<f64>,scale:f64)->List<f64> {
    let out=values.map(fn(v)=>v*scale);
    var ok:Bool=true;
    for z in out { if !k.range(z,-1e6f64,1e6f64) { ok=false; } }
    return if ok { out } else { [] };
}
fn component(v:f64,rgb:Bool)->f64 { return if rgb { color.sat(v/255f64)*2f64-1f64 } else { v }; }
fn normal(g:Grid,z:List<f64>,a:Maps,p:u32)->r.Point {
    if a.channels>0 {
        let i=p*a.channels;
        if a.channels==4 && a.normals.at_or(i+3,0f64)<=0f64 { return r.point(0f64,0f64,0f64); }
        return r.point(component(a.normals.at_or(i,0f64),a.rgb),component(a.normals.at_or(i+1,0f64),a.rgb),
            component(a.normals.at_or(i+2,0f64),a.rgb));
    }
    if length(z)==0 { return r.point(0f64,0f64,1f64); }
    let x=rem_or(p,g.w,0);
    let y=quot_or(p,g.w,0);
    let l=if x>0 { p-1 } else { p };
    let right=if x+1<g.w { p+1 } else { p };
    let top=if y>0 { p-g.w } else { p };
    let bottom=if y+1<g.h { p+g.w } else { p };
    return r.point((z.at_or(l,0f64)-z.at_or(right,0f64))/m.max(1f64,f64_from_u32(right-l)),
        (z.at_or(bottom,0f64)-z.at_or(top,0f64))/m.max(1f64,f64_from_u32(quot_or(bottom-top,g.w,0))),1f64);
}
pub fn receiver(g:Grid,z:List<f64>,a:Maps)->Receiver {
    if a.channels==0 && length(z)==0 && length(a.mask)==0 { return Receiver{heights:z,normals:[],invalid:false}; }
    var out:Buffer<f64>=Buffer.empty();
    var invalid:Bool=false;
    var p:u32=0;
    for tick in ticks(g.w*g.h) {
        let coverage=color.sat(a.mask.at_or(p,a.scale)/a.scale);
        let q=normal(g,z,a,p);
        let size=m.hypot_all([q.x,q.y,q.z]);
        if coverage==0f64 || size==0f64 { out=out.push(0f64).push(0f64).push(0f64); }
        else {
            if !is_finite(size) { invalid=true; }
            out=out.push(m.fround(q.x/size*coverage)).push(m.fround(q.y/size*coverage)).push(m.fround(q.z/size*coverage));
        }
        p=p+1;
    }
    return Receiver{heights:z,normals:out.freeze(),invalid:invalid};
}
record Source { x:f64,y:f64,rgb:r.Point,energy:f64,invalid:Bool, }
fn decode(v:f64,style:Style)->f64 {
    return if style.linear { v } else { color.linear(color.sat(v)) };
}
fn accumulate(s:Source,data:List<f64>,style:Style,index:u32,x:f64,y:f64)->Source {
    let c=style.channels;
    let i=index*c;
    let a=if c==2 || c==4 { color.sat(data.at_or(i+c-1,0f64)/style.scale) } else { 1f64 };
    if a==0f64 { return s; }
    let red=m.max(0f64,data.at_or(i,0f64)/style.scale);
    let green=if c<3 { red } else { m.max(0f64,data.at_or(i+1,0f64)/style.scale) };
    let blue=if c<3 { red } else { m.max(0f64,data.at_or(i+2,0f64)/style.scale) };
    if style.linear && m.max(red,m.max(green,blue))>4096f64 { return Source{..s,invalid:true}; }
    let rgb=r.point(decode(red,style)*a,decode(green,style)*a,decode(blue,style)*a);
    let weight=k.luma(rgb.x,rgb.y,rgb.z);
    return Source{x:s.x+x*weight,y:s.y+y*weight,rgb:r.add(s.rgb,rgb),energy:s.energy+weight,invalid:s.invalid};
}
fn source(g:Grid,data:List<f64>,style:Style,x:u32,y:u32)->Source {
    let w=if x+style.step>g.w { g.w-x } else { style.step };
    let h=if y+style.step>g.h { g.h-y } else { style.step };
    let initial=Source{x:0f64,y:0f64,rgb:r.point(0f64,0f64,0f64),energy:0f64,invalid:false};
    let s=repeat_until(w*h,initial,fn(a)=>a.invalid,fn(i)=>fn(a)=>accumulate(a,data,style,
        (y+quot_or(i,w,0))*g.w+x+rem_or(i,w,0),f64_from_u32(rem_or(i,w,0)),f64_from_u32(quot_or(i,w,0))));
    if s.energy==0f64 { return s; }
    return Source{..s,x:f64_from_u32(x)+s.x/s.energy,y:f64_from_u32(y)+s.y/s.energy};
}
record Box { x:u32,y:u32,w:u32,h:u32, }
fn footprint(g:Grid,s:Source,reach:f64)->Box {
    let x=n.uint32(m.max(0f64,ceil(s.x-reach)));
    let y=n.uint32(m.max(0f64,ceil(s.y-reach)));
    let right=n.uint32(m.min(f64_from_u32(g.w-1),floor(s.x+reach)));
    let bottom=n.uint32(m.min(f64_from_u32(g.h-1),floor(s.y+reach)));
    return Box{x:x,y:y,w:right+1-x,h:bottom+1-y};
}
fn illuminate(light:Buffer<f64>,g:Grid,a:Receiver,style:Style,s:Source,x:u32,y:u32)->Buffer<f64> {
    let p=y*g.w+x;
    let i=p*3;
    let dx=s.x-f64_from_u32(x);
    let dy=f64_from_u32(y)-s.y;
    let dz=style.height-a.heights.at_or(p,0f64);
    let d=dx*dx+dy*dy+dz*dz;
    if d==0f64 || d>=style.radius*style.radius { return light; }
    let facing=if length(a.normals)==0 { dz } else {
        a.normals.at_or(i,0f64)*dx+a.normals.at_or(i+1,0f64)*dy+a.normals.at_or(i+2,0f64)*dz };
    if facing<=0f64 { return light; }
    let weight=k.lightWeight(style.strength,facing,sqrt(d),style.radius);
    let red=light.at_or(i,0f64)+s.rgb.x*weight;
    let green=light.at_or(i+1,0f64)+s.rgb.y*weight;
    let blue=light.at_or(i+2,0f64)+s.rgb.z*weight;
    return light.set(i,red).set(i+1,green).set(i+2,blue);
}
record Check { visits:u32,error:u32, }
fn inspect(g:Grid,data:List<f64>,style:Style,reach:f64,state:Check,x:u32,y:u32)->Check {
    let s=source(g,data,style,x,y);
    if s.invalid { return Check{..state,error:1}; }
    if s.energy==0f64 { return state; }
    let box=footprint(g,s,reach);
    let visits=state.visits+box.w*box.h;
    return Check{visits:visits,error:if visits>64000000 { 2 } else { 0 }};
}
fn transfer(g:Grid,data:List<f64>,style:Style,a:Receiver,reach:f64,state:Buffer<f64>,x:u32,y:u32)->Buffer<f64> {
    let s=source(g,data,style,x,y);
    if s.energy==0f64 { return state; }
    let box=footprint(g,s,reach);
    return repeat_until(box.w*box.h,state,fn(b)=>false,fn(i)=>fn(b)=>
        illuminate(b,g,a,style,s,box.x+rem_or(i,box.w,0),box.y+quot_or(i,box.w,0)));
}
record Light { data:List<f64>,error:u32, }
pub fn relight(g:Grid,data:List<f64>,style:Style,a:Receiver)->Light {
    let reach=if length(a.heights)>0 { style.radius } else { sqrt(m.max(0f64,style.radius*style.radius-style.height*style.height)) };
    let w=quot_or(g.w+style.step-1,style.step,0);
    let h=quot_or(g.h+style.step-1,style.step,0);
    // Recompute centroids rather than retaining a second full frame of records.
    let check=repeat_until(w*h,Check{visits:0,error:0},fn(p)=>p.error!=0 || reach==0f64 || style.strength==0f64,
        fn(i)=>fn(p)=>inspect(g,data,style,reach,p,rem_or(i,w,0)*style.step,quot_or(i,w,0)*style.step));
    if check.error!=0 { return Light{data:[],error:check.error}; }
    let initial:Buffer<f64>=buffer_fill(g.w*g.h*3,0f64);
    let result=repeat_until(w*h,initial,fn(p)=>check.visits==0,fn(i)=>fn(p)=>
        transfer(g,data,style,a,reach,p,rem_or(i,w,0)*style.step,quot_or(i,w,0)*style.step));
    return Light{data:result.freeze(),error:0};
}
record Display { rgba:List<u32>,intensity:List<f64>, }
pub fn display(data:List<f64>)->Display {
    var out:Buffer<u32>=Buffer.empty();
    var intensity:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for tick in ticks(quot_or(length(data),3,0)) {
        let red=data.at_or(i,0f64);
        let green=data.at_or(i+1,0f64);
        let blue=data.at_or(i+2,0f64);
        intensity=intensity.push(k.luma(red,green,blue));
        let x=color.encoded(color.sat(red));
        let y=color.encoded(color.sat(green));
        let z=color.encoded(color.sat(blue));
        let peak=m.max(x,m.max(y,z));
        let alpha=rows.byte(255f64*peak);
        if alpha==0 { out=out.push(0).push(0).push(0).push(0); }
        else { out=out.push(rows.byte(255f64*x/peak)).push(rows.byte(255f64*y/peak)).push(rows.byte(255f64*z/peak)).push(alpha); }
        i=i+3;
    }
    return Display{rgba:out.freeze(),intensity:intensity.freeze()};
}
