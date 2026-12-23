module StudioGeometryConstraints;
import "geometry_domain.ink" as d;
import "geometry_laplace.ink" as lap;
import "geometry_profile.ink" as p;
import "geometry_math.ink" as m;
import "js_math.ink" as math;

record Domain {grid:d.Grid,open:List<u32>,}
record Face {side:u32,point:p.UV,}
record Marker {index:u32,center:p.UV,faces:List<Face>,}
record Fixed {index:u32,value:f64,}
record Boundary {index:u32,side:u32,value:f64,}
record Pin {point:p.UV,radius:f64,value:f64,}
record Conditions {fixed:List<Fixed>,faces:List<Boundary>,pins:List<Pin>,previous:List<f64>,floating:f64,}
record Layout {domain:Domain,links:List<lap.Stencil>,}
record Pins {cells:Buffer<f64>,error:String,}
record Constraints {values:List<f64>,faces:List<f64>,free:List<u32>,slots:List<u32>,
    components:u32,unanchored:u32,error:String,}
fn nan()->f64 {return f64_from_bits(9221120237041090560);}
fn infinity()->f64 {return f64_from_bits(9218868437227405312);}
fn active(open:List<u32>,i:u32)->Bool {return open.at_or(i,0)>0;}
fn marker(g:d.Grid,i:u32,faces:Bool)->Marker {
    let q=d.center(g,f64_from_u32(i));
    var out:Buffer<Face>=Buffer.empty();
    if faces {
        let hi=d.maximum(g);
        let x=rem_or(i,g.width,0);
        let z=quot_or(i,g.width,0);
        if x==0 {out=out.push(Face{side:0,point:p.uv(g.ox,q.y)});}
        if x+1==g.width {out=out.push(Face{side:1,point:p.uv(hi.x,q.y)});}
        if z==0 {out=out.push(Face{side:2,point:p.uv(q.x,g.oz)});}
        if z+1==g.height {out=out.push(Face{side:3,point:p.uv(q.x,hi.y)});}
    }
    return Marker{index:i,center:q,faces:out.freeze()};
}
pub fn markers(g:d.Grid,first:u32,open:List<u32>,pin:Bool,faces:Bool)->List<Marker> {
    let ids=p.indices(length(open)).filter(fn(i)=>active(open,i));
    let rows=ids.map(fn(i)=>marker(g,first+i,faces));
    return rows.filter(fn(row)=>pin||length(row.faces)>0);
}
fn neighbors(domain:Domain,i:u32)->lap.Stencil {
    let g=domain.grid;
    if !active(domain.open,i) {return lap.empty();}
    let x=rem_or(i,g.width,0);
    let z=quot_or(i,g.width,0);
    return lap.Stencil{
        left:if x>0&&active(domain.open,i-1) {i} else {0},
        right:if x+1<g.width&&active(domain.open,i+1) {i+2} else {0},
        down:if z>0&&active(domain.open,i-g.width) {i+1-g.width} else {0},
        up:if z+1<g.height&&active(domain.open,i+g.width) {i+1+g.width} else {0}
    };
}
fn layout(domain:Domain)->Layout {
    return Layout{domain:domain,links:p.indices(length(domain.open)).map(fn(i)=>neighbors(domain,i))};
}
fn sides(s:lap.Stencil)->List<u32> {return [s.left,s.right,s.down,s.up];}
fn face(values:List<f64>,i:u32,k:u32)->f64 {return values.at_or(4*i+k,nan());}
fn fixed(i:u32,value:f64,s:Pins)->Pins {
    if s.error!="" {return s;}
    let prior=s.cells.at_or(i,nan());
    if !is_nan(prior)&&prior!=value {return Pins{..s,error:"conflicting pins cover the same cell"};}
    return Pins{..s,cells:s.cells.set(i,value)};
}
fn pointPin(domain:Domain,pin:Pin,s:Pins)->Pins {
    let i=d.address(domain.grid,pin.point.x,pin.point.y);
    if !active(domain.open,i) {return Pins{..s,error:"point pin must lie in an open cell"};}
    return fixed(i,pin.value,s);
}
fn range(v:f64,radius:f64,origin:f64,spacing:f64,n:f64)->List<u32> {
    let low=math.max(0f64,ceil((v-radius-origin)/spacing-0.5f64));
    let high=math.min(n-1f64,floor((v+radius-origin)/spacing-0.5f64));
    if low>high {return [];}
    return p.indices(m.unsigned(high-low+1f64)).map(fn(i)=>i+m.unsigned(low));
}
fn cover(domain:Domain,pin:Pin,s:Pins)->Pins {
    if pin.radius<0f64 {return Pins{..s,error:"pins need a finite point, value and optional radius"};}
    if pin.radius==0f64 {return pointPin(domain,pin,s);}
    let g=domain.grid;
    let cols=range(pin.point.x,pin.radius,g.ox,g.dx,d.width(g));
    let rows=range(pin.point.y,pin.radius,g.oz,g.dz,d.height(g));
    var result:Pins=s;
    var hit:Bool=false;
    for z in rows {
        for x in cols {
            let i=z*g.width+x;
            if active(domain.open,i) {
                let q=d.center(g,f64_from_u32(i));
                if math.hypot(q.x-pin.point.x,q.y-pin.point.y)<=pin.radius {
                    result=fixed(i,pin.value,result);
                    hit=true;
                }
            }
        }
    }
    if !hit {return Pins{..result,error:"pin radius did not reach an open cell center"};}
    return result;
}
fn pins(domain:Domain,rules:Conditions)->Pins {
    let initial=Pins{cells:buffer_fill(length(domain.open),nan()),error:""};
    let marked=foldl(rules.fixed,initial,fn(v)=>fn(s)=>fixed(v.index,v.value,s));
    let blank=Pin{point:p.uv(0f64,0f64),radius:0f64,value:0f64};
    return repeat_until(length(rules.pins),marked,fn(s)=>s.error!="",
        fn(i)=>fn(s)=>cover(domain,rules.pins.at_or(i,blank),s));
}

record Flood {seen:Buffer<Bool>,queue:Buffer<u32>,size:u32,read:u32,}
fn visit(layout:Layout,s:Flood)->Flood {
    let id=s.queue.at_or(s.read,0);
    let adjacent=sides(layout.links.at_or(id,lap.empty()));
    var q:Flood=Flood{..s,read:s.read+1};
    for slot in adjacent {
        if slot>0&&!q.seen.at_or(slot-1,true) {
            q=Flood{seen:q.seen.set(slot-1,true),queue:q.queue.push(slot-1),size:q.size+1,read:q.read};
        }
    }
    return q;
}
fn components(layout:Layout)->List<List<u32>> {
    let n=length(layout.links);
    var seen:Buffer<Bool>=buffer_fill(n,false);
    var groups:Buffer<List<u32>>=Buffer.empty();
    for i in p.indices(n) {
        if active(layout.domain.open,i)&&!seen.at_or(i,true) {
            let queue:Buffer<u32>=Buffer.empty();
            let first=Flood{seen:seen.set(i,true),queue:queue.push(i),size:1,read:0};
            let end=repeat_until(n,first,fn(s)=>s.read>=s.size,fn(j)=>fn(s)=>visit(layout,s));
            seen=end.seen;
            groups=groups.push(end.queue.freeze());
        }
    }
    return groups.freeze();
}
record Limits {lo:f64,hi:f64,}
fn anchor(l:Limits,v:f64)->Limits {
    if is_nan(v) {return l;}
    return Limits{lo:math.min(l.lo,v),hi:math.max(l.hi,v)};
}
fn limits(group:List<u32>,fixed:List<f64>,faces:List<f64>)->Limits {
    var band:Limits=Limits{lo:infinity(),hi: -infinity()};
    for i in group {
        band=anchor(band,fixed.at_or(i,nan()));
        for k in 0..4 {band=anchor(band,face(faces,i,k));}
    }
    return band;
}
fn initial(rules:Conditions,l:Limits,i:u32)->f64 {
    if l.lo>l.hi {return rules.floating;}
    if l.lo==l.hi {return l.lo;}
    if length(rules.previous)==0 {return (l.lo+l.hi)/2f64;}
    return math.max(l.lo,math.min(l.hi,rules.previous.at_or(i,0f64)));
}
fn slots(n:u32,ids:List<u32>)->List<u32> {
    var indices:Buffer<u32>=buffer_fill(n,0);
    var slot:u32=0;
    for i in ids {slot=slot+1;indices=indices.set(i,slot);}
    return indices.freeze();
}
fn classify(rules:Conditions,fixed:List<f64>,faces:List<f64>,groups:List<List<u32>>)->Constraints {
    let n=length(fixed);
    var floating:u32=0;
    var free:Buffer<Bool>=buffer_fill(n,false);
    var values:Buffer<f64>=buffer_fill(n,0f64);
    for group in groups {
        let band=limits(group,fixed,faces);
        if band.lo>band.hi {floating=floating+1;}
        for i in group {
            let pin=fixed.at_or(i,nan());
            if is_nan(pin)&&band.lo<band.hi {free=free.set(i,true);}
            let value=if is_nan(pin) {initial(rules,band,i)} else {pin};
            values=values.set(i,value);
        }
    }
    let open=free.freeze();
    let ids=p.indices(n).filter(fn(i)=>open.at_or(i,false));
    return Constraints{values:values.freeze(),faces:faces,free:ids,slots:slots(n,ids),
        components:length(groups),unanchored:floating,error:""};
}
fn prepare(layout:Layout,rules:Conditions)->Constraints {
    let cells=pins(layout.domain,rules);
    if cells.error!="" {return Constraints{values:[],faces:[],free:[],slots:[],components:0,unanchored:0,error:cells.error};}
    var values:Buffer<f64>=buffer_fill(4*length(layout.links),nan());
    for side in rules.faces {values=values.set(4*side.index+side.side,side.value);}
    return classify(rules,cells.cells.freeze(),values.freeze(),components(layout));
}
