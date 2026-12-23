module StudioLensContour;
import "portlens_signals.ink" as signals;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "rig.ink" as r;

pub fn levels(first:f64,count:u32,step:f64,offset:f64)->List<f64> {
    return buffer_fill(count,0).freeze().map_indexed(fn(i)=>fn(v)=>offset+(first+f64_from_u32(i))*step);
}
record Band {index:f64,fraction:f64,color:f64,}
pub fn band(value:f64,offset:f64,step:f64,count:f64)->Band {
    let station=(value-offset)/step;
    let index=floor(station);
    return Band {index:index,fraction:station-index,color:signals.mod(index,count)};
}
pub fn len(p:r.Point)->f64 {return m.hypot_all([p.x,p.y,p.z]);}
pub fn unit(p:r.Point)->r.Point {
    let d=len(p);
    return if d>1e-9f64 {r.point(p.x/d,p.y/d,p.z/d)} else {r.point(0f64,1f64,0f64)};
}
pub fn dot(a:r.Point,b:r.Point)->f64 {return r.dot(a,b);}
pub fn distance(a:r.Point,b:r.Point)->f64 {return len(r.sub(a,b));}
pub fn cross(a:r.Point,b:r.Point)->r.Point {return r.cross(a,b);}
pub fn diff(a:r.Point,b:r.Point)->r.Point {return r.sub(a,b);}
pub fn derivative(a:f64,b:f64,h:f64)->f64 {return (a-b)/(2f64*h);}
pub fn normal(a:f64,b:f64,c:f64,d:f64,h:f64)->r.Point {return r.point(-derivative(a,b,h),1f64,-derivative(c,d,h));}
pub fn shifted(x:f64,y:f64,h:f64)->List<f64> {return [x+h,x-h,y+h,y-h];}
pub fn clamp(x:f64,a:f64,b:f64)->f64 {return r.max(a,r.min(b,x));}
pub fn slopeStep(cell:f64)->f64 {return cell*0.2f64;}
record Grid {nx:f64,ny:f64,cells:f64,stride:f64,total:f64,slots:f64,}
pub fn grid(lo:List<f64>,hi:List<f64>,cell:f64,count:f64)->Grid {
    let nx=ceil((hi.at_or(0,0f64)-lo.at_or(0,0f64))/cell);
    let ny=ceil((hi.at_or(1,0f64)-lo.at_or(1,0f64))/cell);
    return Grid {nx:nx,ny:ny,cells:nx*ny,stride:nx+1f64,total:nx*ny*count,slots:(nx+1f64)*(ny+1f64)};
}
pub fn address(x:f64,y:f64,lo:List<f64>,hi:List<f64>,g:Grid)->f64 {
    let a=lo.at_or(0,0f64);
    let b=lo.at_or(1,0f64);
    return n.round((x-a)*g.nx/(hi.at_or(0,0f64)-a))+g.stride*n.round((y-b)*g.ny/(hi.at_or(1,0f64)-b));
}
record Dash {on:Bool,span:f64,t:f64,arc:f64,next:f64,}
fn phase(station:f64,offset:f64,a:f64,b:f64)->f64 {
    let v=signals.mod(station+offset,a+b);
    if v<1e-9f64 || a+b-v<1e-9f64 {return 0f64;}
    return if m.abs(v-a)<1e-9f64 {a} else {v};
}
pub fn span(arc:f64,start:f64,size:f64,step:f64,dash:List<f64>,offset:f64)->Dash {
    let station=arc+start;
    let a=dash.at_or(0,0f64);
    let b=dash.at_or(1,0f64);
    let solid=length(dash)==0;
    let v=if solid {0f64} else {phase(station,offset,a,b)};
    let on=solid || v<a;
    let remain=if solid {step} else {(if on {a} else {a+b})-v};
    let d=r.min(r.min(step,size-start),if remain>1e-9f64 {remain} else {step});
    return Dash {on:on,span:d,t:(start+d/2f64)/size,arc:station+d/2f64,next:start+d};
}
pub fn tangent(edge:r.Point,size:f64)->r.Point {return r.scale(edge,1f64/size);}
pub fn blend(a:r.Point,b:r.Point,t:f64)->r.Point {return r.add(r.scale(a,1f64-t),r.scale(b,t));}
pub fn project(t:r.Point,v:r.Point)->r.Point {return r.sub(t,r.scale(v,r.dot(t,v)));}
pub fn position(a:r.Point,edge:r.Point,t:f64,v:r.Point,lift:f64)->r.Point {
    return r.add(r.add(a,r.scale(edge,t)),r.scale(v,lift));
}
pub fn major(band:f64,period:f64)->Bool {return n.remainder(band,period)==0f64;}
pub fn width(value:f64,wide:Bool,scale:f64)->f64 {return if wide {value*scale} else {value};}
record Dab {a:f64,b:f64,depth:f64,axes:List<f64>,}
pub fn dab(size:f64,width:f64,t:r.Point,v:r.Point)->Dab {
    let a=size*0.52f64;
    let b=width*0.5f64;
    return Dab {a:a,b:b,depth:r.min(a,b)*0.08f64,axes:[t.x*a,t.y*a,t.z*a,v.x*b,v.y*b,v.z*b]};
}
