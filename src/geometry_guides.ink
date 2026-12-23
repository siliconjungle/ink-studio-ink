module StudioGeometryGuides;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "geometry_paths.ink" as p;

record Guide {center:r.Point,radius:f64,axis:r.Point,slice:Bool,}
record Face {ids:List<u32>,original:u32,}
record Locks {known:Map<u32,Bool>,rows:Buffer<u32>,}
record State {points:List<r.Point>,faces:List<Face>,locks:Locks,}
fn lock(locks:Locks,id:u32)->Locks {
    if locks.known.get_or(id,false) {return locks;}
    return Locks{known:locks.known.set(id,true),rows:locks.rows.push(id)};
}
fn protect(state:State,guide:Guide)->State {
    var locks:Locks=state.locks;
    var id:u32=0;
    for v in state.points {
        if p.distance(v,guide.center)<guide.radius {locks=lock(locks,id);}
        id=id+1;
    }
    return State{..state,locks:locks};
}

// A split can affect a sub-triangle created by the previous cut on this
// same face. Preserve winding and splice into that sub-triangle's slot.
fn triangle(a:u32,b:u32,c:u32)->Face {return Face{ids:[a,b,c],original:0};}
fn has(f:Face,id:u32)->Bool {return length(f.ids.filter(fn(i)=>i==id))>0;}
fn split(pieces:List<Face>,a:u32,b:u32,c:u32)->List<Face> {
    var next:Buffer<Face>=Buffer.empty();
    var found:Bool=false;
    for tri in pieces {
        if !found && has(tri,a) && has(tri,b) {
            let other=tri.ids.filter(fn(i)=>i!=a && i!=b).at_or(0,0);
            next=next.push(triangle(a,c,other));
            next=next.push(triangle(c,b,other));
            found=true;
        } else {next=next.push(tri);}
    }
    return next.freeze();
}

record Plane {points:List<r.Point>,dots:List<f64>,guide:Guide,}
record Cuts {index:Map<u64,u32>,extra:Buffer<r.Point>,size:u32,locks:Locks,}
record Piece {cuts:Cuts,faces:List<Face>,}
fn cut(plane:Plane,a:u32,b:u32,row:Piece)->Piece {
    let d0=plane.dots.at_or(a,0f64);
    let d1=plane.dots.at_or(b,0f64);
    if (d0<0f64)==(d1<0f64) {return row;}
    let t=d0/(d0-d1);
    let point=m.lerp(plane.points.at_or(a,r.zero()),plane.points.at_or(b,r.zero()),t);
    if p.distance(point,plane.guide.center)>=plane.guide.radius {return row;}
    if t<0.015f64 || t>0.985f64 {
        let id=if t<0.5f64 {a} else {b};
        let held=Cuts{index:row.cuts.index,extra:row.cuts.extra,size:row.cuts.size,locks:lock(row.cuts.locks,id)};
        return Piece{cuts:held,faces:row.faces};
    }
    let key=if a<b {p.key(a,b)} else {p.key(b,a)};
    let known=row.cuts.index.get_or(key,0);
    if known>0 {return Piece{..row,faces:split(row.faces,a,b,known)};}
    let id=row.cuts.size;
    let cuts=Cuts{index:row.cuts.index.set(key,id),extra:row.cuts.extra.push(point),
        size:id+1,locks:lock(row.cuts.locks,id)};
    return Piece{cuts:cuts,faces:split(row.faces,a,b,id)};
}
fn section(state:State,guide:Guide)->State {
    let axis=m.unit(guide.axis);
    let dots=state.points.map(fn(v)=>r.dot(r.sub(v,guide.center),axis));
    let plane=Plane{points:state.points,dots:dots,guide:guide};
    var cuts:Cuts=Cuts{index:Map.empty(),extra:Buffer.empty(),size:length(state.points),locks:state.locks};
    var faces:Buffer<Face>=Buffer.empty();
    for face in state.faces {
        var row:Piece=Piece{cuts:cuts,faces:[face]};
        for e in 0..3 {
            row=cut(plane,face.ids.at_or(e,0),face.ids.at_or(rem_or(e+1,3,0),0),row);
        }
        cuts=row.cuts;
        for tri in row.faces {faces=faces.push(tri);}
    }
    return State{points:state.points.concat(cuts.extra.freeze()),faces:faces.freeze(),locks:cuts.locks};
}
fn apply(guide:Guide,state:State)->State {
    if guide.slice {return section(state,guide);}
    return protect(state,guide);
}
record Topology {extra:List<r.Point>,faces:List<Face>,locked:List<u32>,}
pub fn topology(points:List<r.Point>,faces:List<List<u32>>,guides:List<Guide>)->Topology {
    let original=faces.map_indexed(fn(i)=>fn(ids)=>Face{ids:ids,original:i+1});
    let start=State{points:points,faces:original,locks:Locks{known:Map.empty(),rows:Buffer.empty()}};
    let end=foldl(guides,start,fn(g)=>fn(s)=>apply(g,s));
    return Topology{extra:end.points.drop(length(points)),faces:end.faces,locked:end.locks.rows.freeze()};
}
