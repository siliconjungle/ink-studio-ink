module Studio.GeometryRoutesParcels;
import "geometry_routes_hull.ink" as hull;
import "geometry_routes_convex.ink" as cv;
import "geometry_routes_strips.ink" as strip;
import "geometry_profile.ink" as p;
import "geometry_plans.ink" as plan;
import "geometry_math.ink" as m;
import "geometry_sites.ink" as sites;
import "scene_mesh.ink" as mesh;
import "js_math.ink" as js;
import "js_number.ink" as number;
import "std:binary64_decimal" as digits;

record Options {edge:u32,pitch:f64,depth:f64,gap:f64,minArea:f64,maxChecks:u32,}
record Lot {id:String,frontage:List<p.UV>,area:f64,fragments:List<List<p.UV>>,}
record Outcome {lots:List<Lot>,checks:u32,}
pub fn defaults()->Options {return Options{edge:0,pitch:2f64,depth:4f64,gap:0f64,minArea:0.25f64,maxChecks:2000000};}
fn positive(x:f64)->Bool {return is_finite(x) && x>1e-8f64;}
fn valid(poly:List<p.UV>,o:Options)->Bool {
    return hull.ring(poly,3,4096) && o.edge<length(poly) && positive(o.pitch) && positive(o.depth) &&
        is_finite(o.gap) && o.gap>=0f64 && is_finite(o.minArea) && o.minArea>=0f64 && o.maxChecks>=1 && o.maxChecks<=30000000;
}
record Frame {origin:p.UV,forward:p.UV,inward:p.UV,distance:f64,}
fn frame(poly:List<p.UV>,o:Options)->Result<Frame,String> {
    if !valid(poly,o) {return Err("Parcels need a block outline, frontage edge, and bounded lot dimensions");}
    let origin=p.get(poly,o.edge);
    let delta=plan.sub(plan.next(poly,o.edge),origin);
    let run=plan.size(delta);
    let sign=js.sign(plan.area(poly));
    if !positive(run) || sign==0f64 {return Err("Parcel frontage needs an edge and finite block area");}
    let f=p.uv(delta.x/run,delta.y/run);
    return Ok(Frame{origin:origin,forward:f,inward:p.uv(-sign*f.y,sign*f.x),distance:run});
}
fn local(f:Frame,q:p.UV)->p.UV {
    let d=plan.sub(q,f.origin);
    return p.uv(plan.dot(d,f.forward),plan.dot(d,f.inward));
}
fn world(f:Frame,q:p.UV)->p.UV {
    return p.uv(f.origin.x+q.x*f.forward.x+q.y*f.inward.x,f.origin.y+q.x*f.forward.y+q.y*f.inward.y);
}
fn triangle(points:List<p.UV>,tri:sites.Triangle)->List<p.UV> {
    return [p.get(points,tri.a),p.get(points,tri.b),p.get(points,tri.c)];
}
fn axis(q:p.UV,along:Bool)->f64 {return if along {q.x} else {q.y};}
fn clip(points:List<p.UV>,along:Bool,border:f64,direction:f64)->List<p.UV> {
    var out:Buffer<p.UV>=Buffer.empty();
    var i:u32=0;
    for a in points {
        let b=plan.next(points,i);
        let va=direction*(axis(a,along)-border);
        let vb=direction*(axis(b,along)-border);
        if va>= -1e-8f64 {out=out.push(a);}
        if (va>1e-8f64 && vb< -1e-8f64) || (va< -1e-8f64 && vb>1e-8f64) {
            out=out.push(cv.mix(a,b,va/(va-vb)));
        }
        i=i+1;
    }
    return out.freeze();
}
record Fragment {points:List<p.UV>,size:f64,}
fn trim(tri:List<p.UV>,first:f64,last:f64,depth:f64)->Fragment {
    let strip0=clip(clip(tri,true,first,1f64),true,last,-1f64);
    let points=clip(clip(strip0,false,0f64,1f64),false,depth,-1f64);
    return Fragment{points:points,size:if length(points)<3 {0f64} else {m.abs(plan.area(points))*0.5f64}};
}

// Start from road-facing fragments and traverse whole quantized edges.
// A shared corner alone leaves a fragment disconnected.
record Key {a:p.UV,b:p.UV,}
record Slot {index:u32,key:Key,}
fn snapped(x:f64)->f64 {let v=number.round(x/1e-8f64);return if v==0f64 {0f64} else {v};}
fn quantized(q:p.UV)->p.UV {return p.uv(snapped(q.x),snapped(q.y));}
fn hash(q:p.UV)->u64 {return f64_bits(q.x)*1099511628211^f64_bits(q.y);}
fn keyOf(a:p.UV,b:p.UV)->Key {
    if a.x<b.x || (a.x==b.x && a.y<b.y) {return Key{a:a,b:b};}
    return Key{a:b,b:a};
}
fn tag(key:Key)->u64 {return hash(key.a)*1099511628211^hash(key.b);}
record Adjacent {slots:Map<u64,List<Slot>>,keys:Buffer<List<Key>>,seeds:Buffer<u32>,}
fn link(state:Adjacent,points:List<p.UV>,id:u32)->Adjacent {
    var slots:Map<u64,List<Slot>>=state.slots;
    var keys:Buffer<Key>=Buffer.empty();
    var front:Bool=false;
    var i:u32=0;
    for a in points {
        let b=plan.next(points,i);
        let key=keyOf(quantized(a),quantized(b));
        if key.a!=key.b {
            let hash0=tag(key);
            let bucket=slots.get_or(hash0,[]);
            slots=slots.set(hash0,bucket.concat([Slot{key:key,index:id}]));
            keys=keys.push(key);
            front=front || (m.abs(a.y)<=1e-8f64 && m.abs(b.y)<=1e-8f64);
        }
        i=i+1;
    }
    let seeds=if front {state.seeds.push(id)} else {state.seeds};
    return Adjacent{slots:slots,keys:state.keys.push(keys.freeze()),seeds:seeds};
}
record Frontier {order:Buffer<u32>,used:Buffer<Bool>,}
fn include(q:Frontier,id:u32)->Frontier {
    if q.used.at_or(id,true) {return q;}
    return Frontier{order:q.order.push(id),used:q.used.set(id,true)};
}
fn visit(q:Frontier,key:Key,slots:List<Slot>)->Frontier {
    var next:Frontier=q;
    for slot in slots {if key==slot.key {next=include(next,slot.index);}}
    return next;
}
fn connected(fragments:List<Fragment>)->List<u32> {
    let n=length(fragments);
    var graph:Adjacent=Adjacent{slots:Map.empty(),keys:Buffer.empty(),seeds:Buffer.empty()};
    for i in p.indices(n) {
        let f=fragments.at_or(i,Fragment{points:[],size:0f64});
        graph=link(graph,f.points,i);
    }
    let slots=graph.slots;
    let keys=graph.keys;
    let initial=Frontier{order:Buffer.empty(),used:buffer_fill(n,false)};
    var q:Frontier=foldl(graph.seeds.freeze(),initial,fn(id)=>fn(w)=>include(w,id));
    for i in p.indices(n) {
        if i<q.order.len() {
            let id=q.order.at_or(i,0);
            for key in keys.at_or(id,[]) {q=visit(q,key,slots.get_or(tag(key),[]));}
        }
    }
    return q.order.freeze();
}
fn decimal(i:u32)->String {return digits.finite(f64_from_u32(i)).fold(fn(s)=>s,fn(u)=>"");}
fn lotId(edge:u32,i:u32)->String {
    return string_concat("frontage:",string_concat(decimal(edge),string_concat(":",decimal(i))));
}
fn lot(f:Frame,triangles:List<List<p.UV>>,o:Options,i:u32,first:f64,last:f64)->Option<Lot> {
    let rows=triangles.map(fn(tri)=>trim(tri,first,last,o.depth)).filter(fn(frag)=>frag.size>1e-8f64);
    let pieces=connected(rows).map(fn(id)=>rows.at_or(id,Fragment{points:[],size:0f64}));
    let area=foldl(pieces,0f64,fn(piece)=>fn(a)=>a+piece.size);
    if length(pieces)==0 || area<o.minArea {return None;}
    let frontage=[world(f,p.uv(first,0f64)),world(f,p.uv(last,0f64))];
    let fragments=pieces.map(fn(piece)=>piece.points.map(fn(q)=>world(f,q)));
    return Some(Lot{id:lotId(o.edge,i),frontage:frontage,area:area,fragments:fragments});
}
fn partition(f:Frame,triangles:List<List<p.UV>>,o:Options,n:u32)->Result<Outcome,String> {
    if n*length(triangles)>o.maxChecks {return Err("Parcel subdivision exceeds its comparison budget");}
    let dx=f.distance/f64_from_u32(n);
    var lots:Buffer<Lot>=Buffer.empty();
    var ok:Bool=true;
    for i in p.indices(n) {
        let first=f64_from_u32(i)*dx+(if i>0 {o.gap*0.5f64} else {0f64});
        let last=js.min(f.distance,f64_from_u32(i+1)*dx)-(if i+1<n {o.gap*0.5f64} else {0f64});
        if last-first<=1e-8f64 {ok=false;}
        if ok {
            let one=lot(f,triangles,o,i,first,last);
            let empty=Lot{id:"",frontage:[],area:0f64,fragments:[]};
            if one!=None {lots=lots.push(one.fold(fn(l)=>l,fn(u)=>empty));}
        }
    }
    if !ok {return Err("Parcel joint consumes its frontage");}
    return Ok(Outcome{lots:lots.freeze(),checks:n*length(triangles)});
}
pub fn parcels(outline:List<p.UV>,o:Options)->Result<Outcome,String> {
    let f=frame(outline,o)?;
    let surface=mesh.triangulatePolygon([outline.map(fn(pt)=>strip.coords(pt))],16000000,30000)?;
    if f.distance>1e6f64 {return Err("Fitted courses need finite positive spans, units and a bounded budget");}
    let n=js.max(1f64,number.round(f.distance/o.pitch));
    if n>8192f64 {return Err("Fitted courses exceed their cell budget or joint width");}
    let points=surface.points.map(fn(row)=>local(f,strip.uv(row)));
    let triangles=surface.triangles.map(fn(tri)=>triangle(points,tri));
    return partition(f,triangles,o,m.unsigned(n));
}
