module StudioBakedRibbon;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "js_number.ink" as n;
import "js_math.ink" as math;

record Depth {value:f64,valid:Bool,}
record Pixel {alpha:f64,red:f64,green:f64,blue:f64,coverage:f64,}
record Decode {gray:Bool,lo:f64,hi:f64,origin:f64,cutoff:f64,}
fn decode(p:Pixel,d:Decode)->Depth {
    let encoded=if d.gray {p.red/255f64} else {(p.red*65536f64+p.green*256f64+p.blue)/16777215f64};
    let depth=math.fround(d.lo+(d.hi-d.lo)*encoded-d.origin);
    return Depth{value:depth,valid:p.alpha>0f64&&p.alpha/255f64>=d.cutoff&&p.coverage>0f64};
}
pub fn depths(pixels:List<Pixel>,d:Decode)->List<Depth> {return pixels.map(fn(p)=>decode(p,d));}
record Interval {first:u32,last:u32,}
record Strip {first:u32,last:u32,slope:f64,error:f64,front:f64,back:f64,}
record State {cursor:u32,pending:List<Interval>,strips:Buffer<Strip>,}
fn value(line:List<Depth>,i:u32)->Depth {return line.at_or(i,Depth{valid:false,value:0f64});}
fn evaluate(line:List<Depth>,range:Interval)->Strip {
    let a=value(line,range.first).value;
    let b=value(line,range.last).value;
    let width=range.last-range.first;
    let slope=if width==0 {0f64} else {(b-a)/f64_from_u32(width)};
    let error=repeat_until(width,0f64,fn(e)=>false,fn(i)=>fn(e)=>
        r.max(e,m.abs(value(line,range.first+i).value-a-f64_from_u32(i)*slope)));
    return Strip{first:range.first,last:range.last,slope:slope,error:error,front:a-slope*0.5f64,back:b+slope*0.5f64};
}
fn adjacent(line:List<Depth>,i:u32,limit:f64)->Bool {
    let next=value(line,i+1);
    return next.valid&&m.abs(next.value-value(line,i).value)<=limit;
}
fn step(line:List<Depth>,state:State,threshold:f64,limit:f64)->State {
    let i=state.cursor;
    let start=value(line,i);
    if !start.valid {return State{..state,cursor:i+1};}
    let top=length(state.pending);
    let last=if top==0 {
        repeat_until(length(line)-i,i,fn(j)=>!adjacent(line,j,limit),fn(k)=>fn(j)=>j+1)
    } else {state.pending.at_or(0,Interval{first:i,last:i}).last};
    let tail=state.pending.drop(1);
    let row=evaluate(line,Interval{first:i,last:last});
    if row.error>threshold {
        let mid=quot_or(i+last,2,0);
        let stack=[Interval{first:i,last:mid},Interval{first:mid+1,last:last}].concat(tail);
        return State{..state,pending:stack};
    }
    return State{cursor:last+1,pending:tail,strips:state.strips.push(row)};
}
pub fn split(line:List<Depth>,tolerance:f64,units:f64)->List<Strip> {
    let start=State{cursor:0,pending:[],strips:Buffer.empty()};
    let limit=r.max(2f64*tolerance,units);
    let result=repeat_until(length(line)*2,start,fn(q)=>q.cursor>=length(line),fn(k)=>fn(q)=>step(line,q,tolerance,limit));
    return result.strips.freeze();
}
pub fn basis(yaw:f64,pitch:f64)->r.Matrix {
    let x=m.sin(yaw);
    let z=m.cos(yaw);
    let s=m.sin(pitch);
    let c=m.cos(pitch);
    return r.Matrix{x:r.point(z,0f64,-x),y:r.point(-x*s,c,-z*s),z:r.point(x*c,s,z*c)};
}
record View {basis:r.Matrix,anchor:r.Point,x:f64,y:f64,units:f64,width:f64,height:f64,}
record Vertex {p:r.Point,u:f64,v:f64,}
fn vertex(view:View,x:f64,y:f64,z:f64)->Vertex {
    let p=m.mad(view.anchor,view.basis.x,(x-view.x)*view.units);
    let q=m.mad(p,view.basis.y,(view.y-y)*view.units);
    return Vertex{p:r.sub(q,r.scale(view.basis.z,z)),u:x/view.width,v:y/view.height};
}
pub fn vertices(view:View,strip:Strip,lane:f64,horizontal:Bool)->List<Vertex> {
    let a=f64_from_u32(strip.first);
    let b=f64_from_u32(strip.last+1);
    let c=lane+1f64;
    if horizontal {return [vertex(view,a,lane,strip.front),vertex(view,b,lane,strip.back),vertex(view,a,c,strip.front),vertex(view,b,c,strip.back)];}
    return [vertex(view,lane,a,strip.front),vertex(view,c,a,strip.front),vertex(view,lane,b,strip.back),vertex(view,c,b,strip.back)];
}
fn byte(v:f64)->f64 {return r.max(1f64,r.min(255f64,128f64+n.round(v*127f64)));}
pub fn normal(view:View,slope:f64,horizontal:Bool,asset:Bool,color:r.Point)->r.Point {
    let a=if horizontal {m.unit(r.point(view.units,0f64,-slope))} else {r.point(1f64,0f64,0f64)};
    let b=if horizontal {r.point(0f64,1f64,0f64)} else {m.unit(r.point(0f64,view.units,slope))};
    let sample=r.point(color.x/127.5f64-1f64,color.y/127.5f64-1f64,color.z/127.5f64-1f64);
    let v=if asset {r.apply(view.basis,sample)} else {sample};
    return r.point(byte(r.dot(v,a)),byte(r.dot(v,b)),byte(r.dot(v,r.cross(a,b))));
}
