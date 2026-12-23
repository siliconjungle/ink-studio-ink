module StudioGeometryVisuals;

import "rig.ink" as r;
import "geometry_math.ink" as m;
import "geometry_views.ink" as views;
import "js_math.ink" as math;
import "js_number.ink" as number;

record Style {colors:List<r.Point>,lo:f64,hi:f64,width:f64,head:f64,light:r.Point,ambient:f64,}
record Value {value:f64,valid:Bool,}
record Line {a:r.Point,b:r.Point,level:Value,}
record Stick {center:r.Point,axis:r.Point,extent:f64,width:f64,emit:Bool,}
record Stroke {color:r.Point,sticks:List<Stick>,}
record Triangle {a:r.Point,b:r.Point,c:r.Point,normal:r.Point,}
record Dab {center:r.Point,normal:r.Point,u:r.Point,width:f64,height:f64,depth:f64,color:r.Point,}
record Light {valid:Bool,direction:r.Point,}
pub fn light(p:r.Point)->Light {
    let size=m.len(p);
    return Light{valid:is_finite(size)&&size>1e-9f64,direction:m.unit(p)};
}
pub fn rgb(color:u32)->r.Point {
    return r.point(f64_from_u32(wrapping_shr(color,16)),f64_from_u32(wrapping_shr(color,8)&255),f64_from_u32(color&255));
}
pub fn density(opacity:f64)->f64 {return 1.5f64*opacity;}
fn rounded(p:r.Point)->r.Point {return r.point(number.round(p.x),number.round(p.y),number.round(p.z));}
fn fraction(style:Style,v:Value)->f64 {
    if !v.valid||style.lo==style.hi {return 0.5f64;}
    return views.clamp((v.value-style.lo)/(style.hi-style.lo),0f64,1f64);
}
fn tint(style:Style,v:Value)->r.Point {
    let n=length(style.colors);
    let first=style.colors.at_or(0,r.zero());
    if n<2 {return first;}
    let at=fraction(style,v)*f64_from_u32(n-1);
    let i=m.unsigned(floor(at));
    let a=style.colors.at_or(i,first);
    let b=style.colors.at_or(i+1,a);
    return rounded(m.lerp(a,b,at-f64_from_u32(i)));
}
pub fn estimate(lines:List<u32>)->u32 {
    var n:u32=0;
    for size in lines {if size>0 {n=n+size-1;}}
    return n;
}
pub fn glyphCost(n:u32,planar:Bool)->u32 {return if planar {3*n} else {4*n};}

fn stick(a:r.Point,b:r.Point,width:f64)->Stick {
    let d=r.sub(b,a);
    let size=m.len(d);
    let axis=if size<1e-8f64 {r.zero()} else {r.scale(d,1f64/size)};
    return Stick{center:m.mad(a,d,0.5f64),axis:axis,extent:size*0.41f64,width:width,emit:size>=1e-8f64};
}
fn arrow(style:Style,row:Line,normal:r.Point,planar:Bool)->Stroke {
    let color=tint(style,row.level);
    let d=r.sub(row.b,row.a);
    let size=m.len(d);
    if size<1e-8f64 {return Stroke{color:color,sticks:[]};}
    let aim=r.scale(d,1f64/size);
    let lateral=r.cross(normal,aim);
    let side=m.unit(if m.len(lateral)>1e-6f64 {lateral} else {r.cross(r.point(1f64,0f64,0f64),aim)});
    let head=size*style.head;
    let base=m.mad(row.b,aim,-head);
    let width=math.min(style.width,head*0.27f64);
    let shaft=stick(row.a,base,width);
    let left=stick(row.b,m.mad(base,side,head*0.6f64),width);
    let right=stick(row.b,m.mad(base,side,-head*0.6f64),width);
    if planar {return Stroke{color:color,sticks:[shaft,left,right]};}
    let third=stick(row.b,m.mad(base,r.cross(aim,side),head*0.6f64),width);
    return Stroke{color:color,sticks:[shaft,left,right,third]};
}
pub fn arrows(style:Style,lines:List<Line>,normal:r.Point,planar:Bool)->List<Stroke> {
    return lines.map(fn(row)=>arrow(style,row,normal,planar));
}
pub fn segments(style:Style,lines:List<Line>)->List<Stroke> {
    return lines.map(fn(row)=>Stroke{color:tint(style,row.level),sticks:[stick(row.a,row.b,style.width)]});
}

pub fn slice(style:Style,frame:views.Frame,cols:u32,rows:u32,first:u32,values:List<Value>)->List<Dab> {
    let dx=frame.width/f64_from_u32(cols);
    let dy=frame.height/f64_from_u32(rows);
    var out:Buffer<Dab>=Buffer.empty();
    var index:u32=first;
    for sample in values {
        if sample.valid {
            let x=(f64_from_u32(rem_or(index,cols,0))+0.5f64)*dx;
            let y=(f64_from_u32(quot_or(index,cols,0))+0.5f64)*dy;
            out=out.push(Dab{center:views.onPlane(frame,x,y),normal:frame.normal,u:frame.u,
                width:dx*0.49f64,height:dy*0.49f64,depth:math.min(dx,dy)*0.05f64,color:tint(style,sample)});
        }
        index=index+1;
    }
    return out.freeze();
}
fn orient(t:Triangle,ab:f64,bc:f64,ca:f64)->Triangle {
    if bc>ab&&bc>ca {return Triangle{..t,a:t.b,b:t.c,c:t.a};}
    if ca>ab {return Triangle{..t,a:t.c,b:t.a,c:t.b};}
    return t;
}
fn shade(style:Style,normal:r.Point,base:r.Point)->r.Point {
    let directional=views.clamp(r.dot(normal,style.light),0f64,1f64);
    let amount=style.ambient+(1f64-style.ambient)*directional;
    return rounded(r.scale(base,amount));
}
fn facet(t:Triangle,style:Style,base:r.Point)->List<Dab> {
    let ab=m.dist(t.a,t.b);
    let bc=m.dist(t.b,t.c);
    let ca=m.dist(t.c,t.a);
    let edge=math.max(ab,math.max(bc,ca));
    if edge<1e-8f64 {return [];}
    let q=orient(t,ab,bc,ca);
    let u=r.scale(r.sub(q.b,q.a),1f64/edge);
    let h=m.len(r.cross(u,r.sub(q.c,q.a)));
    if h<1e-8f64 {return [];}
    let center=r.scale(r.add(r.add(q.a,q.b),q.c),1f64/3f64);
    return [Dab{center:center,normal:q.normal,u:u,width:edge*0.44f64,height:h*0.43f64,
        depth:math.min(0.016f64,h*0.21f64),color:shade(style,q.normal,base)}];
}
pub fn surface(style:Style,level:f64,triangles:List<Triangle>)->List<Dab> {
    let base=tint(style,Value{value:level,valid:true});
    var rows:Buffer<Dab>=Buffer.empty();
    for t in triangles {
        for dab in facet(t,style,base) {rows=rows.push(dab);}
    }
    return rows.freeze();
}
