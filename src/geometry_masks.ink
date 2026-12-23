module StudioGeometryMasks;
import "rig.ink" as r;
import "geometry_profile.ink" as p;
import "geometry_spatial.ink" as spatial;
import "js_math.ink" as math;

// A swept disc interpolates radius along a segment. Its distance minimum
// shifts away from the perpendicular projection for a tapered stroke.
record Disc { x:f64,y:f64,radius:f64, }
record Segment { a:Disc,dx:f64,dy:f64,len:f64,delta:f64,slope:f64,root:f64,end:f64, }
fn origin()->Disc { return Disc{x:0f64,y:0f64,radius:0f64}; }
fn segment(a:Disc,b:Disc)->Segment {
    let dx=b.x-a.x;
    let dy=b.y-a.y;
    let len=math.hypot(dx,dy);
    let delta=b.radius-a.radius;
    let dominated=len<1e-9f64 || math.abs(delta)>=len;
    let end=if dominated { if delta>=0f64 { 1f64 } else { 0f64 } } else { -1f64 };
    let k=if dominated { 0f64 } else { delta/len };
    return Segment{a:a,dx:dx,dy:dy,len:len,delta:delta,slope:k,root:sqrt(1f64-k*k),end:end};
}
record Limits { x0:f64,x1:f64,y0:f64,y1:f64,radius:f64, }
fn limits(d:Disc,w:f64)->Limits { return Limits{x0:d.x-w,x1:d.x+w,y0:d.y-w,y1:d.y+w,radius:d.radius}; }
fn union(a:Limits,b:Limits)->Limits {
    return Limits{x0:math.min(a.x0,b.x0),x1:math.max(a.x1,b.x1),y0:math.min(a.y0,b.y0),
        y1:math.max(a.y1,b.y1),radius:math.max(a.radius,b.radius)};
}
fn reach(l:Limits)->f64 {
    return math.max(math.max(math.abs(l.x0),math.abs(l.x1)),math.max(math.abs(l.y0),math.abs(l.y1)));
}
fn lower(l:Limits,x:f64,y:f64)->f64 {
    return math.max(math.max(l.x0-x,x-l.x1),math.max(l.y0-y,y-l.y1));
}

// Nodes are a complete binary heap. Each threaded skip targets the next
// disjoint span, so queries never recurse or allocate a traversal stack.
record Node { bounds:Limits,first:u32,skip:u32,leaf:Bool, }
fn blank()->Node { return Node{bounds:limits(origin(),0f64),first:0,skip:0,leaf:true}; }
fn tree(points:List<Disc>)->List<Node> {
    let n=length(points)-1;
    if n<32 { return []; }
    var count:u32=1;
    for i in 0..16 { if 8*count<n { count=count*2; } }
    let ids=p.indices(count);
    var nodes:Buffer<Node>=buffer_fill(2*count,blank());
    for i in ids {
        let start=8*i;
        let first=points.at_or(start,origin());
        var box:Limits=limits(first,0f64);
        for j in 0..8 { box=union(box,limits(points.at_or(start+j+1,first),0f64)); }
        nodes=nodes.set(i+count,Node{bounds:box,first:start,skip:0,leaf:true});
    }
    for k in ids.drop(1) {
        let i=count-k;
        let a=nodes.at_or(i*2,blank());
        let b=nodes.at_or(i*2+1,blank());
        nodes=nodes.set(i,Node{bounds:union(a.bounds,b.bounds),first:a.first,skip:0,leaf:false});
    }
    for i in ids.drop(1) {
        let node=nodes.at_or(i,blank());
        let a=nodes.at_or(2*i,blank());
        let b=nodes.at_or(2*i+1,blank());
        nodes=nodes.set(2*i,Node{..a,skip:2*i+1});
        nodes=nodes.set(2*i+1,Node{..b,skip:node.skip});
    }
    return nodes.freeze();
}
record Brush {
    first:Disc,segments:List<Segment>,nodes:List<Node>,uniform:Bool,softness:f64,add:Bool,
    bounds:spatial.Box,extent:Limits,margin:f64,
}
pub fn brush(points:List<Disc>,softness:f64,elevation:f64,add:Bool)->Brush {
    let first=points.at_or(0,origin());
    var uniform:Bool=true;
    var extent:Limits=limits(first,first.radius+softness);
    var prev:Disc=first;
    var steps:Buffer<Segment>=Buffer.empty();
    for v in points.drop(1) {
        steps=steps.push(segment(prev,v));
        extent=union(extent,limits(v,v.radius+softness));
        uniform=uniform && v.radius==first.radius;
        prev=v;
    }
    let box=spatial.box(r.point(extent.x0,elevation-0.01f64,extent.y0),r.point(extent.x1,elevation+0.01f64,extent.y1));
    return Brush{first:first,segments:steps.freeze(),nodes:tree(points),uniform:uniform,softness:softness,
        add:add,bounds:box,extent:extent,margin:1.7763568394002505e-15f64*math.max(1f64,reach(extent))};
}

record Best { value:f64,radius:f64,x:f64,y:f64,overflow:f64, }
fn closest(s:Segment,x:f64,y:f64,uniform:Bool,best:Best)->Best {
    let u=x-s.a.x;
    let v=y-s.a.y;
    let along=(u*s.dx+v*s.dy)/s.len;
    let t=if s.end>=0f64 { s.end } else {
        if uniform { r.sat(along/s.len) } else {
            r.sat((along+s.slope*(math.abs(u*s.dy-v*s.dx)/s.len)/s.root)/s.len)
        }
    };
    let dx=u-t*s.dx;
    let dy=v-t*s.dy;
    if uniform {
        let square=dx*dx+dy*dy;
        if square==math.infinity() { return Best{..best,overflow:math.min(best.overflow,math.hypot(dx,dy))}; }
        if square<best.value { return Best{..best,value:square,x:dx,y:dy}; }
        return best;
    }
    let radius=s.a.radius+t*s.delta;
    let distance=math.hypot(dx,dy)-radius;
    return if distance<best.value { Best{..best,value:distance,radius:radius} } else { best };
}
record Cursor { i:u32,best:Best, }
fn visit(b:Brush,x:f64,y:f64,margin:f64,state:Cursor)->Cursor {
    let node=b.nodes.at_or(state.i,blank());
    let box=lower(node.bounds,x,y)-margin;
    let h=math.max(0f64,box);
    let bound=if b.uniform { h*h } else { box-node.bounds.radius };
    if node.first>=length(b.segments) || bound>state.best.value { return Cursor{..state,i:node.skip}; }
    if !node.leaf { return Cursor{..state,i:state.i*2}; }
    var best:Best=state.best;
    for j in 0..8 {
        if node.first+j<length(b.segments) {
            let v=b.segments.at_or(node.first+j,segment(origin(),origin()));
            best=closest(v,x,y,b.uniform,best);
        }
    }
    return Cursor{i:node.skip,best:best};
}
fn minimum(b:Brush,x:f64,y:f64)->Best {
    let start=Best{value:math.infinity(),radius:b.first.radius,x:0f64,y:0f64,overflow:math.infinity()};
    let scale=math.max(math.abs(x),math.abs(y));
    if length(b.nodes)==0 || scale>1e8f64 {
        return foldl(b.segments,start,fn(v)=>fn(best)=>closest(v,x,y,b.uniform,best));
    }
    let margin=(1f64+math.max(scale,reach(b.nodes.at_or(1,blank()).bounds)))*1e-12f64;
    return repeat_until(length(b.nodes),Cursor{i:1,best:start},fn(c)=>c.i==0,
        fn(i)=>fn(c)=>visit(b,x,y,margin,c)).best;
}
pub fn weight(distance:f64,softness:f64)->f64 {
    if softness==0f64 { return if distance<=0f64 { 1f64 } else { 0f64 }; }
    let t=r.sat(0.5f64-distance/(2f64*softness));
    return t*t*(3f64-2f64*t);
}
record Hit { distance:f64,radius:f64, }
fn hit(b:Brush,x:f64,y:f64)->Hit {
    if length(b.segments)==0 {
        return Hit{distance:math.hypot(x-b.first.x,y-b.first.y)-b.first.radius,radius:b.first.radius};
    }
    let best=minimum(b,x,y);
    if !b.uniform { return Hit{distance:best.value,radius:best.radius}; }
    let distance=if best.value==math.infinity() { best.overflow } else { math.hypot(best.x,best.y) };
    return Hit{distance:distance-best.radius,radius:best.radius};
}
record Sweep { distance:f64,radius:f64,weight:f64, }
pub fn sweep(b:Brush,x:f64,y:f64)->Sweep {
    let v=hit(b,x,y);
    return Sweep{distance:v.distance,radius:v.radius,weight:weight(v.distance,b.softness)};
}

// Host stroke IDs remain opaque. Zero indicates no owner and the remaining
// slots refer to the stable, ordered set supplied by the bridge.
record Sample { distance:f64,weight:f64,owner:u32, }
pub fn sample(brushes:List<Brush>,x:f64,y:f64)->Sample {
    var distance:f64=math.infinity();
    var coverage:f64=0f64;
    var owner:u32=0;
    var slot:u32=1;
    for b in brushes {
        let q=sweep(b,x,y);
        if b.add {
            distance=math.min(distance,q.distance);
            coverage=1f64-(1f64-coverage)*(1f64-q.weight);
            if q.distance<=b.softness { owner=slot; }
        } else {
            distance=math.max(distance,-q.distance);
            coverage=coverage*(1f64-q.weight);
        }
        slot=slot+1;
    }
    return Sample{distance:distance,weight:coverage,owner:if coverage<1e-9f64 { 0 } else { owner }};
}
fn relevant(b:Brush,x:f64,y:f64,d:f64)->Bool {
    if d==math.infinity() { return true; }
    return d!= -math.infinity() && lower(b.extent,x,y)-b.margin<=d+1e-12f64*(1f64+math.abs(d));
}
pub fn distanceAt(brushes:List<Brush>,x:f64,y:f64,ceiling:f64)->f64 {
    var d:f64=ceiling;
    for b in brushes {
        if b.add {
            if relevant(b,x,y,d) { d=math.min(d,hit(b,x,y).distance); }
        } else {
            if d<ceiling && relevant(b,x,y,-d) { d=math.min(ceiling,math.max(d,-hit(b,x,y).distance)); }
        }
    }
    return d;
}
pub fn visible(brushes:List<Brush>,x:f64,y:f64,slot:u32)->f64 {
    var d:f64=math.infinity();
    var i:u32=1;
    for b in brushes {
        if i==slot && b.add { d=hit(b,x,y).distance; }
        if i>slot && relevant(b,x,y,-d) { d=math.max(d,-hit(b,x,y).distance); }
        i=i+1;
    }
    return d;
}
pub fn owner(brushes:List<Brush>,x:f64,y:f64)->u32 {
    var owner:u32=0;
    var i:u32=1;
    for b in brushes {
        if lower(b.extent,x,y)<=0f64 && hit(b,x,y).distance<=0f64 {
            owner=if b.add { i } else { 0 };
        }
        i=i+1;
    }
    return owner;
}
pub fn radius(brushes:List<Brush>,x:f64,y:f64)->f64 {
    var nearest:Hit=Hit{distance:math.infinity(),radius:1f64};
    for b in brushes {
        if b.add && relevant(b,x,y,nearest.distance) {
            let point=hit(b,x,y);
            if point.distance<nearest.distance { nearest=point; }
        }
    }
    return nearest.radius;
}
pub fn radiusSmooth(brushes:List<Brush>,x:f64,y:f64,blend:f64)->f64 {
    var nearest:f64=math.infinity();
    var points:Buffer<Hit>=Buffer.empty();
    for b in brushes {
        if b.add && relevant(b,x,y,nearest+blend) {
            let point=hit(b,x,y);
            nearest=math.min(nearest,point.distance);
            points=points.push(point);
        }
    }
    var sum:f64=0f64;
    var value:f64=0f64;
    for q in points.freeze() {
        let h=math.max(0f64,1f64-(q.distance-nearest)/blend);
        let w=h*h;
        if w>0f64 { sum=sum+w;value=value+w*q.radius; }
    }
    return if sum>0f64 { value/sum } else { 1f64 };
}
pub fn bounds(brushes:List<Brush>)->spatial.Box { return spatial.enclose(brushes.map(fn(b)=>b.bounds)); }
