module StudioAnimationBones;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "js_math.ink" as math;
import "js_number.ink" as number;
import "splats_curve.ink" as curve;
import "splats_strands.ink" as strands;
import "animation_raised.ink" as raised;

record Tag {flags:f64,payload:r.Point,marker:f64,first:f64,second:f64,weight:f64,}
record Binding {gpu:Bool,flags:f64,payload:r.Point,}
record Row {
    center:r.Point,low:r.Point,high:r.Point,
    primary:r.Transform,secondary:r.Transform,weight:f64,flags:f64,
}
record Posed {active:Bool,center:r.Point,low:r.Point,high:r.Point,flags:f64,payload:r.Point,}
record Cell {total:r.Point,count:f64,}
record Member {position:r.Point,slot:u32,}
record Bounds {lo:r.Point,hi:r.Point,}
record Page {bounds:Bounds,cells:List<Cell>,}
record Extent {base:r.Point,size:f64,}
record Clock {held:f64,time:f64,dt:f64,}
record Hit {age:f64,sx:f64,sy:f64,kick:f64,done:Bool,}
record Ray {hit:Bool,best:f64,at:r.Point,}

fn classify(row:Tag)->Binding {
    let raw=number.round(row.flags);
    let kind=number.remainder(raw,16f64);
    let p=row.payload;
    let wind=kind==11f64&&p.x==1f64&&math.abs(p.y-1.9f64)<1e-4f64&&math.abs(p.z-0.022f64)<1e-4f64;
    let section=strands.section(row.marker,curve.curveGroup(row.marker));
    let plain=kind==0f64&&!strands.isRow(section,row.flags,p.x,p.y);
    let second=if row.weight>0f64 {row.second} else {0f64};
    let weight=if row.weight>0f64 {row.weight} else {0f64};
    return Binding{gpu:plain||wind,flags:raw+(if wind {2f64} else {12f64}),payload:r.point(row.first,second,weight)};
}
pub fn tags(input:List<Tag>)->List<Binding> {return input.map(fn(row)=>classify(row));}

fn rounded(p:r.Point)->r.Point {return r.point(math.fround(p.x),math.fround(p.y),math.fround(p.z));}
fn pose(row:Row,gpu:Bool,single:Bool)->Posed {
    let kind=number.remainder(number.round(row.flags),16f64);
    let wind=kind==13f64;
    if gpu&&kind!=12f64&&!wind {
        return Posed{active:false,center:row.center,low:row.low,high:row.high,flags:row.flags,payload:r.zero()};
    }
    let first=r.place(row.primary,row.center);
    // Browser Studio writes the first position to a Float32Array before
    // blending the second bone. Preserve that intermediate rounding step.
    let base=if single {rounded(first)} else {first};
    let center=if row.weight>0f64 {m.lerp(base,r.place(row.secondary,row.center),row.weight)} else {base};
    let a=row.low;
    let b=row.high;
    let covariance=r.axes(a,r.point(a.y,b.x,b.y),r.point(a.z,b.y,b.z));
    let linear=row.primary.axes;
    let w=r.multiply(linear,covariance);
    let low=r.point(r.dot(w.x,linear.x),r.dot(w.x,linear.y),r.dot(w.x,linear.z));
    let high=r.point(r.dot(w.y,linear.y),r.dot(w.y,linear.z),r.dot(w.z,linear.z));
    let flags=row.flags-(if wind {2f64} else {12f64});
    let payload=if wind {r.point(1f64,1.9f64,0.022f64)} else {r.zero()};
    return Posed{active:true,center:center,low:low,high:high,flags:flags,payload:payload};
}
pub fn batch(input:List<Row>,gpu:Bool,single:Bool)->List<Posed> {
    return input.map(fn(row)=>pose(row,gpu,single));
}
pub fn empty_bounds()->Bounds {
    return Bounds{lo:r.point(1e9f64,1e9f64,1e9f64),hi:r.point(-1e9f64,-1e9f64,-1e9f64)};
}
fn include(bounds:Bounds,p:r.Point)->Bounds {
    let lo=bounds.lo;
    let hi=bounds.hi;
    return Bounds{lo:r.point(r.min(p.x,lo.x),r.min(p.y,lo.y),r.min(p.z,lo.z)),
        hi:r.point(r.max(p.x,hi.x),r.max(p.y,hi.y),r.max(p.z,hi.z))};
}
pub fn empty_cell()->Cell {return Cell{total:r.zero(),count:0f64};}
pub fn accumulate(previous:Page,members:List<Member>)->Page {
    var cells:Buffer<Cell>=Buffer.empty();
    for c in previous.cells {cells=cells.push(c);}
    var bounds:Bounds=previous.bounds;
    for entry in members {
        let cell=cells.at_or(entry.slot,empty_cell());
        let total=rounded(r.add(cell.total,entry.position));
        cells=cells.set(entry.slot,Cell{total:total,count:math.fround(cell.count+1f64)});
        bounds=include(bounds,entry.position);
    }
    return Page{bounds:bounds,cells:cells.freeze()};
}
pub fn centers(cells:List<Cell>)->List<r.Point> {
    return cells.map(fn(c)=>if c.count>0f64 {rounded(m.divide(c.total,c.count))} else {r.zero()});
}
pub fn extent(bounds:Bounds)->Extent {
    let mid=r.scale(r.add(bounds.lo,bounds.hi),0.5f64);
    let delta=r.sub(bounds.hi,bounds.lo);
    return Extent{base:r.point(mid.x,bounds.lo.y,mid.z),size:math.max(delta.x,math.max(delta.y,delta.z))};
}
pub fn world(transform:r.Transform,center:r.Point)->r.Point {return r.place(transform,center);}
pub fn bend(transform:r.Transform,at:r.Point,j:r.Matrix,mapped:r.Point)->r.Transform {
    let shift=r.add(mapped,r.apply(j,r.sub(transform.offset,at)));
    return r.Transform{axes:r.multiply(j,transform.axes),offset:shift};
}
pub fn clock(held:f64,active:Bool,age:f64,stop:f64,time:f64,dt:f64)->Clock {
    let paused=active&&age<stop;
    let total=if paused {held+dt} else {held};
    return Clock{held:total,time:time-total,dt:if paused {0f64} else {dt}};
}
pub fn hit(age:f64,dt:f64,kind:String,size:f64,amount:f64)->Hit {
    let time=age+dt;
    let h=raised.hit(time,kind,0f64,false);
    return Hit{age:time,sx:1f64+(h.x-1f64)*amount,sy:1f64+(h.y-1f64)*amount,
        kick:size*0.006f64*amount,done:time>0.55f64};
}
pub fn squash(p:r.Point,base:r.Point,x:f64,y:f64)->r.Point {
    let v=r.sub(p,base);
    return r.add(base,r.point(v.x*x,v.y*y,v.z*x));
}
pub fn ray(eye:r.Point,direction:r.Point,size:f64,locations:List<r.Point>,previous:f64)->Ray {
    let radius=math.max(0.12f64,size*0.02f64);
    var best:f64=previous;
    for center in locations {
        let p=r.sub(center,eye);
        let t=r.dot(p,direction);
        if t>0f64&&t<best {
            let distance=r.sub(p,r.scale(direction,t));
            if r.dot(distance,distance)<radius*radius {best=t;}
        }
    }
    return Ray{hit:best<=1e8f64,best:best,at:m.mad(eye,direction,best)};
}
