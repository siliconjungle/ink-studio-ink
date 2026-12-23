module StudioAnimationFrames;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "js_math.ink" as math;
import "js_number.ink" as number;
import "animation_raised.ink" as raised;

// A snapshot stores the centre, density and symmetric covariance in the
// same two triplets as the public float32 stream. Animation payloads stay
// with the destination slot when the pool is reused.
record Row {center:r.Point,alpha:f64,low:r.Point,color:f64,high:r.Point,flags:f64,}
record Paint {width:f64,packed:f64,density:f64,flags:f64,}
record Position {center:r.Point,alpha:f64,}
record Loan {slot:f64,next:f64,}
record Axis {valid:Bool,up:r.Point,}
record Vortex {
    center:r.Point,up:r.Point,side:r.Point,across:r.Point,inner:f64,outer:f64,
    height:f64,turns:f64,phase:f64,arms:u32,segments:u32,
}
record Section {base:r.Point,tip:r.Point,}
record Ring {a:r.Point,b:r.Point,c:r.Point,d:r.Point,}
record Face {ring:Ring,along:u32,across:u32,size:f64,count:u32,}
record Sweep {faces:List<Face>,count:u32,}

pub fn take(first:f64,index:f64,count:f64)->Loan {
    return Loan{slot:first+index,next:number.remainder(index+1f64,count)};
}
pub fn palette(colors:List<List<f64>>)->List<f64> {
    return colors.map(fn(color)=>raised.frame_color(color));
}
pub fn flags(depth:Bool,emissive:Bool)->f64 {
    return (if depth {0f64} else {16f64})+(if emissive {32f64} else {0f64});
}
pub fn rgb(color:r.Point)->f64 {
    return raised.frame_color([number.round(color.x*255f64),number.round(color.y*255f64),number.round(color.z*255f64)]);
}
pub fn ellipse(p:r.Point,paint:Paint,axis:r.Point,half:f64,directed:Bool)->Row {
    let s=paint.width*paint.width;
    let d=half*half-s;
    let a=if directed {r.point(s+d*axis.x*axis.x,d*axis.x*axis.y,d*axis.x*axis.z)} else {r.point(s,0f64,0f64)};
    let b=if directed {r.point(s+d*axis.y*axis.y,d*axis.y*axis.z,s+d*axis.z*axis.z)} else {r.point(s,0f64,s)};
    return Row{center:p,alpha:paint.density,low:a,color:paint.packed,high:b,flags:paint.flags};
}
pub fn streak(a:r.Point,b:r.Point,paint:Paint)->Row {
    let delta=r.sub(b,a);
    let size=m.len(delta);
    let directed=size>1e-9f64;
    let axis=if directed {r.scale(delta,1f64/size)} else {r.zero()};
    return ellipse(m.lerp(a,b,0.5f64),paint,axis,math.max(paint.width,size/2f64),directed);
}
pub fn capture(rows:List<Row>,origin:r.Point)->List<Row> {
    var out:Buffer<Row>=Buffer.empty();
    for row in rows {
        if row.alpha>0f64 {
            out=out.push(Row{..row,center:r.sub(row.center,origin),flags:number.bit_and(row.flags,304f64)});
        }
    }
    return out.freeze();
}
pub fn position(matrix:r.Matrix,at:r.Point,p:r.Point,alpha:f64,opacity:f64)->Position {
    return Position{center:r.add(r.apply(matrix,p),at),alpha:alpha*opacity};
}
fn project(row:Row,basis:r.Matrix,tint:f64,override:Bool)->Row {
    let a=row.low;
    let b=row.high;
    let cov=r.axes(a,r.point(a.y,b.x,b.y),r.point(a.z,b.y,b.z));
    let out=r.multiply(r.multiply(basis,cov),r.transpose(basis));
    return Row{..row,low:out.x,high:r.point(out.y.y,out.y.z,out.z.z),color:if override {tint} else {row.color}};
}
pub fn deform(row:Row,basis:r.Matrix,jac:r.Matrix,tint:f64,override:Bool)->Row {
    return project(row,r.multiply(basis,jac),tint,override);
}
fn instance(row:Row,matrix:r.Matrix,at:r.Point,opacity:f64,tint:f64,override:Bool)->Row {
    let p=position(matrix,at,row.center,row.alpha,opacity);
    return project(Row{..row,center:p.center,alpha:p.alpha},matrix,tint,override);
}
pub fn model(rows:List<Row>,matrix:r.Matrix,at:r.Point,opacity:f64,tint:f64,override:Bool)->List<Row> {
    return rows.map(fn(row)=>instance(row,matrix,at,opacity,tint,override));
}

pub fn axis(direction:r.Point)->Axis {
    let norm=m.len(direction);
    let valid=is_finite(norm)&&norm>1e-9f64;
    return Axis{valid:valid,up:if valid {r.scale(direction,1f64/norm)} else {r.zero()}};
}
pub fn vortex(center:r.Point,up:r.Point,inner:f64,outer:f64,height:f64,turns:f64,phase:f64,arms:u32,segments:u32)->Vortex {
    let side=m.perp(up);
    return Vortex{center:center,up:up,side:side,across:r.cross(up,side),inner:inner,outer:outer,height:height,
        turns:turns,phase:phase,arms:arms,segments:segments};
}
fn around(v:Vortex,center:r.Point,radius:f64,angle:f64)->r.Point {
    let p=m.mad(center,v.side,radius*math.cos(angle));
    return m.mad(p,v.across,radius*math.sin(angle));
}
fn location(v:Vortex,start:f64,i:u32)->r.Point {
    if i==0 {return around(v,v.center,v.inner,start);}
    let u=f64_from_u32(i)/f64_from_u32(v.segments);
    let angle=start+r.tau()*v.turns*u;
    return around(v,m.mad(v.center,v.up,v.height*u),r.mix(v.inner,v.outer,u),angle);
}
fn chord(v:Vortex,paint:Paint,index:u32)->Row {
    let arm=number.uint32(f64_from_u32(index)/f64_from_u32(v.segments));
    let start=v.phase+r.tau()*(f64_from_u32(arm)/f64_from_u32(v.arms));
    let i=index-arm*v.segments;
    return streak(location(v,start,i),location(v,start,i+1),paint);
}
pub fn spiral(v:Vortex,paint:Paint,first:u32,count:u32)->List<Row> {
    let rows:Buffer<Row>=Buffer.empty();
    let filled=repeat_until(count,rows,fn(out)=>false,fn(i)=>fn(out)=>out.push(chord(v,paint,first+i)));
    return filled.freeze();
}

pub fn sweep_width(spacing:f64)->f64 {return spacing*0.65f64;}
fn centre(s:Section)->r.Point {return m.lerp(s.base,s.tip,0.5f64);}
fn across(s:Section,motion:r.Point,prior:r.Point,first:Bool)->r.Point {
    let axis=m.unit(r.sub(s.tip,s.base));
    let normal=r.cross(axis,motion);
    let fallback=if first {m.perp(axis)} else {prior};
    let raw=if m.len(normal)>1e-7f64 {m.unit(normal)} else {fallback};
    let side=m.norm(m.mad(raw,axis,0f64-r.dot(raw,axis)),m.perp(axis));
    return if !first&&r.dot(side,prior)<0f64 {r.scale(side,-1f64)} else {side};
}
fn ring(s:Section,side:r.Point,width:f64)->Ring {
    return Ring{a:m.mad(s.base,side,0f64-width),b:m.mad(s.tip,side,0f64-width),
        c:m.mad(s.tip,side,width),d:m.mad(s.base,side,width)};
}
fn profile(sections:List<Section>,width:f64)->List<Ring> {
    var side:r.Point=r.zero();
    var rings:Buffer<Ring>=Buffer.empty();
    var i:u32=0;
    for s in sections {
        let before=if i==0 {s} else {sections.at_or(i-1,s)};
        let after=sections.at_or(i+1,s);
        side=across(s,r.sub(centre(after),centre(before)),side,i==0);
        rings=rings.push(ring(s,side,width));
        i=i+1;
    }
    return rings.freeze();
}
fn divisions(span:f64,spacing:f64)->u32 {
    let neg=0f64-span/spacing;
    let down=floor(neg);
    return number.uint32(math.min(48f64,0f64-down));
}
fn face(out:Buffer<Face>,q:Ring,spacing:f64)->Buffer<Face> {
    let u=math.max(m.dist(q.a,q.b),m.dist(q.d,q.c));
    let v=math.max(m.dist(q.a,q.d),m.dist(q.b,q.c));
    if math.min(u,v)<1e-8f64 {return out;}
    let along=divisions(u,spacing);
    let rows=divisions(v,spacing);
    let size=math.max(sweep_width(spacing),0.65f64*math.max(u/f64_from_u32(along),v/f64_from_u32(rows)));
    return out.push(Face{ring:q,along:along,across:rows,size:size,count:along*rows});
}
fn connect(out:Buffer<Face>,s:Ring,t:Ring,spacing:f64)->Buffer<Face> {
    let a=face(out,Ring{a:s.a,b:s.b,c:t.b,d:t.a},spacing);
    let b=face(a,Ring{a:s.b,b:s.c,c:t.c,d:t.b},spacing);
    let c=face(b,Ring{a:s.c,b:s.d,c:t.d,d:t.c},spacing);
    return face(c,Ring{a:s.d,b:s.a,c:t.a,d:t.d},spacing);
}
// Preflight the entire sweep before drawing. Degenerate normals get
// skipped during rasterization but still consume the requested budget.
pub fn sweep(sections:List<Section>,width:f64,spacing:f64)->Sweep {
    let rings=profile(sections,width);
    let first=rings.at_or(0,Ring{a:r.zero(),b:r.zero(),c:r.zero(),d:r.zero()});
    var prior:Ring=first;
    var start:Bool=true;
    var out:Buffer<Face>=Buffer.empty();
    for next in rings {
        if !start {out=connect(out,prior,next,spacing);}
        prior=next;
        start=false;
    }
    let ends=face(face(out,first,spacing),prior,spacing);
    let faces=ends.freeze();
    let start_count:u32=0;
    let count=foldl(faces,start_count,fn(item)=>fn(total)=>total+item.count);
    return Sweep{faces:faces,count:count};
}
fn cell(out:Buffer<Row>,f:Face,paint:Paint,index:u32)->Buffer<Row> {
    let q=f.ring;
    let row=number.uint32(f64_from_u32(index)/f64_from_u32(f.along));
    let v=(f64_from_u32(row)+0.5f64)/f64_from_u32(f.across);
    let u=(f64_from_u32(index-row*f.along)+0.5f64)/f64_from_u32(f.along);
    let left=m.lerp(q.a,q.d,v);
    let right=m.lerp(q.b,q.c,v);
    let normal=r.cross(r.sub(right,left),m.lerp(r.sub(q.d,q.a),r.sub(q.c,q.b),u));
    if m.len(normal)<1e-10f64 {return out;}
    return out.push(ellipse(m.lerp(left,right,u),Paint{..paint,width:f.size},m.unit(normal),f.size*0.16f64,true));
}
pub fn patch(f:Face,paint:Paint,first:u32,count:u32)->List<Row> {
    let rows:Buffer<Row>=Buffer.empty();
    let filled=repeat_until(count,rows,fn(out)=>false,fn(i)=>fn(out)=>cell(out,f,paint,first+i));
    return filled.freeze();
}
