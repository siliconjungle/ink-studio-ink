module StudioPortfieldLayout;
import "geometry_profile.ink" as g;
import "portfield_scheduler.ink" as s;
import "geometry_math.ink" as m;
import "geometry_spatial.ink" as spatial;
import "rig.ink" as r;
import "js_number.ink" as js;
record Box {min:List<f64>,max:List<f64>,}
record Piece {center:List<f64>,half:List<f64>,}
record Socket {point:List<f64>,normal:List<f64>,}
fn at(xs:List<f64>,i:u32)->f64 {return xs.at_or(i,0f64);}
fn pt(xs:List<f64>)->r.Point {return r.point(at(xs,0),at(xs,1),at(xs,2));}
fn vec(v:r.Point)->List<f64> {return [v.x,v.y,v.z];}
fn dir(axis:u32,value:f64)->List<f64> {return g.indices(3).map(fn(i)=>if axis==i {value} else {0f64});}
pub fn piece(box:Box)->Piece {
    return Piece{center:vec(r.scale(r.add(pt(box.min),pt(box.max)),0.5f64)),half:vec(r.scale(r.sub(pt(box.max),pt(box.min)),0.5f64))};
}
pub fn socket(box:Box,axis:u32,high:Bool,v:List<f64>)->Socket {
    let side=if high {box.max} else {box.min};
    let point=box.min.map_indexed(fn(i)=>fn(x)=>if i==axis {at(side,i)} else {x+at(v,i)*(at(box.max,i)-x)});
    return Socket{point:point,normal:dir(axis,if high {1f64} else {-1f64})};
}
pub fn inset(box:Box,low:List<f64>,high:List<f64>)->Box {
    return Box{min:vec(r.add(pt(box.min),pt(low))),max:vec(r.sub(pt(box.max),pt(high)))};
}
pub fn option(weights:List<f64>,chars:List<u32>,seed:u32)->u32 {
    let sum=foldl(weights,0f64,fn(w)=>fn(a)=>a+w);
    let h=foldl(chars,seed,fn(c)=>fn(a)=>(a^c)*16777619);
    var pick:f64=f64_from_u32(h)/4294967296f64*sum;
    var index:u32=length(weights)-1;
    for i in g.indices(length(weights)) {
        pick=pick-at(weights,i);
        if pick<0f64 && i<index {index=i;}
    }
    return index;
}
record Slot {id:u32,low:f64,high:f64,}
record Plan {error:u32,slots:List<Slot>,}
record Part {size:f64,weight:f64,}
pub fn partition(lo:f64,hi:f64,items:List<Part>)->Plan {
    let fixed=foldl(items,0f64,fn(p)=>fn(a)=>a+p.size);
    let weight=foldl(items,0f64,fn(p)=>fn(a)=>a+p.weight);
    let rest=hi-lo-fixed;
    if rest< -1e-8f64 || weight==0f64 && rest>1e-8f64 {return Plan{error:1,slots:[]};}
    var low:f64=lo;
    var slots:Buffer<Slot>=Buffer.empty();
    for i in g.indices(length(items)) {
        let p=items.at_or(i,Part{size:0f64,weight:0f64});
        let extra=if weight>0f64 {r.max(0f64,rest)*p.weight/weight} else {0f64};
        let high=if i+1==length(items) {hi} else {low+p.size+extra};
        if high-low>1e-8f64 {slots=slots.push(Slot{id:i,low:low,high:high});}
        low=high;
    }
    return Plan{error:0,slots:slots.freeze()};
}
record Pin {at:f64,span:f64,}
pub fn pins(lo:f64,hi:f64,items:List<Pin>)->Plan {
    let order=s.order(items.map_indexed(fn(i)=>fn(v)=>s.Request{id:i,priority: -(v.at-v.span/2f64)}));
    var previous:f64=lo;
    var slots:Buffer<Slot>=Buffer.empty();
    var error:u32=0;
    for q in order {
        let p=items.at_or(q.id,Pin{at:0f64,span:0f64});
        let high=p.at+p.span/2f64;
        let low= -q.priority;
        if low<previous-1e-8f64 || high>hi+1e-8f64 {error=1;}
        slots=slots.push(Slot{id:q.id,low:r.max(lo,low),high:r.min(hi,high)});
        previous=high;
    }
    return Plan{error:error,slots:slots.freeze()};
}
pub fn bays(a:f64,b:f64,pitch:f64,gap:f64,limit:u32,reverse:Bool)->Plan {
    let width=b-a;
    if width<=1e-8f64 {return Plan{error:0,slots:[]};}
    let n=r.max(1f64,js.round(width/pitch));
    if n>65536f64 || n>f64_from_u32(limit) {return Plan{error:1,slots:[]};}
    if width>1e6f64 {return Plan{error:2,slots:[]};}
    let dx=width/n;
    let count=js.uint32(n);
    var slots:Buffer<Slot>=Buffer.empty();
    for i in g.indices(count) {
        let low=a+f64_from_u32(i)*dx+if i>0 {gap*0.5f64} else {0f64};
        let high=a+r.min(width,f64_from_u32(i+1)*dx)-if i+1<count {gap*0.5f64} else {0f64};
        slots=slots.push(Slot{id:if reverse {count-i-1} else {i},low:low,high:high});
    }
    return Plan{error:0,slots:slots.freeze()};
}
record Copy {parts:List<Box>,centers:List<List<f64>>,halves:List<List<f64>>,axes:List<List<f64>>,sockets:List<Socket>,mirror:Bool,}
fn bounds(t:r.Transform,box:Box)->Box {
    let out=spatial.bounds(t,spatial.box(pt(box.min),pt(box.max)));
    return Box{min:vec(out.min),max:vec(out.max)};
}
fn normal(matrix:r.Matrix,v:List<f64>)->List<f64> {return vec(m.unit(r.apply(matrix,pt(v))));}
pub fn transform(axis:u32,radial:Bool,i:u32,count:u32,origin:List<f64>,offset:List<f64>,scale:f64,turn:f64,boxes:List<Box>,sockets:List<Socket>)->Copy {
    let mirror= !radial && i==1;
    let angle=turn+if radial {m.tau()*f64_from_u32(i)/f64_from_u32(count)} else {0f64};
    let rot=m.rot(pt(dir(axis,1f64)),angle);
    let d=g.indices(3).map(fn(k)=>pt(dir(k,if mirror && axis==k {-scale} else {scale})));
    let zero=r.point(0f64,0f64,0f64);
    let matrix=r.multiply(rot,r.Matrix{x:d.at_or(0,zero),y:d.at_or(1,zero),z:d.at_or(2,zero)});
    let t=r.Transform{axes:matrix,offset:r.add(r.sub(pt(origin),r.apply(matrix,pt(origin))),pt(offset))};
    let axes=g.indices(3).map(fn(k)=>normal(matrix,dir(k,1f64)));
    let moved=sockets.map(fn(v)=>Socket{point:vec(r.place(t,pt(v.point))),normal:normal(matrix,v.normal)});
    return Copy{parts:boxes.map(fn(v)=>bounds(t,v)),centers:boxes.map(fn(v)=>vec(r.place(t,pt(piece(v).center)))),
        halves:boxes.map(fn(v)=>vec(r.scale(pt(piece(v).half),scale))),axes:axes,sockets:moved,mirror:mirror};
}
