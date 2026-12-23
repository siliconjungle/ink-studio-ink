module StudioProjection;
import "portmesh_patch.ink" as patch;
import "portmesh_audit.ink" as audit;
import "geometry_profile.ink" as p;
import "geometry_spatial.ink" as s;
import "rig.ink" as r;

// Retopology reuses the median tree from the mesh audit. Keep candidates
// inside Ink so a large patch doesn't marshal every broad-phase hit.
record Surface {rows:List<patch.Triangle>,boxes:List<s.Box>,tree:List<audit.Node>,}
fn rounded(x:f64)->f64 {return f64_from_f32(f32_from_f64(x));}
fn vertex(v:r.Point)->r.Point {return r.point(rounded(v.x),rounded(v.y),rounded(v.z));}
fn tri(i:u32,ps:List<r.Point>)->patch.Triangle {
    let row=ps.map(fn(v)=>vertex(v));
    return patch.triangle(i,row.at_or(0,r.zero()),row.at_or(1,r.zero()),row.at_or(2,r.zero()));
}
pub fn prepare(ps:List<List<r.Point>>)->Surface {
    let rows=ps.map_indexed(fn(i)=>fn(row)=>tri(i,row));
    let boxes=rows.map(fn(t)=>s.boxOf([t.a,t.b,t.c]));
    return Surface{rows:rows,boxes:boxes,tree:audit.build(boxes)};
}
record Scan {stack:Buffer<u32>,top:u32,rows:Buffer<patch.Triangle>,}
fn step(a:Scan,g:Surface,box:s.Box)->Scan {
    let i=a.top-1;
    let node=g.tree.at_or(a.stack.at_or(i,0),audit.leaf([]));
    if !s.overlap(box,node.bounds) {return Scan{..a,top:i};}
    if node.left!=0 {return Scan{..a,top:a.top+1,stack:a.stack.set(i,node.right).set(a.top,node.left)};}
    var rows:Buffer<patch.Triangle>=a.rows;
    for j in node.ids {
        if s.overlap(g.boxes.at_or(j,box),box) {rows=rows.push(g.rows.at_or(j,tri(0,[])));}
    }
    return Scan{top:i,stack:a.stack,rows:rows};
}
fn cast(g:Surface,q:patch.Query)->patch.Hit {
    let box=patch.search(q);
    let start=Scan{stack:buffer_fill(32,0),top:1,rows:Buffer.empty()};
    let rows=repeat_until(length(g.tree),start,fn(v)=>v.top==0,fn(i)=>fn(v)=>step(v,g,box)).rows.freeze();
    return patch.project(q,rows,if q.directed {patch.rays(q,rows)} else {[]});
}
record Point {seed:r.Point,limit:f64,}
pub fn project(g:Surface,q:patch.Query,ps:List<Point>)->List<patch.Hit> {
    return ps.map(fn(row)=>cast(g,patch.Query{..q,seed:row.seed,limit:row.limit}));
}
record Job {i:u32,j:u32,}
pub fn path(row:Bool,slot:u32,w:u32,h:u32)->List<Job> {
    return p.indices(if row {w+1} else {h+1}).map(fn(i)=>if row {Job{i:i,j:slot}} else {Job{i:slot,j:i}});
}
pub fn side(slot:u32,w:u32,h:u32)->List<Job> {
    let row=slot==0 || slot==2;
    return path(row,if slot==2 {h} else {if slot==1 {w} else {0}},w,h);
}
pub fn schedule(w:u32,h:u32)->List<Job> {
    var work:Buffer<Job>=Buffer.empty();
    for j in p.indices(h+1) {
        for i in p.indices(w+1) {work=work.push(Job{i:i,j:j});}
    }
    return work.freeze();
}
pub fn profile(i:u32,anchors:List<u32>,ps:List<r.Point>)->List<patch.Node> {
    var nodes:Buffer<patch.Node>=Buffer.empty();
    for k in p.indices(length(anchors)-1) {
        let a=anchors.at_or(k,0);
        let b=anchors.at_or(k+1,0);
        for off in p.indices(b-a-1) {
            let q=patch.interpolate(ps.at_or(k,r.zero()),ps.at_or(k+1,r.zero()),patch.ratio(a+off+1,a,b));
            nodes=nodes.push(patch.Node{i:i,j:a+off+1,p:q});
        }
    }
    return nodes.freeze();
}
record Fit {missing:List<r.Point>,deviation:f64,exceeds:Bool,orientation:patch.Oriented,}
record FitPlan {rows:List<Fit>,maxDeviation:f64,maxSnapDistance:f64,bounds:s.Box,}
pub fn probes(quads:List<patch.Quad>)->List<r.Point> {
    var ps:Buffer<r.Point>=Buffer.empty();
    for q in quads {for v in q.probes {ps=ps.push(v);}}
    return ps.freeze();
}
pub fn assess(quads:List<patch.Quad>,distances:List<f64>,w:u32,h:u32,flip:Bool,limit:f64,ps:List<r.Point>,snap:List<f64>)->FitPlan {
    var rows:Buffer<Fit>=Buffer.empty();
    var offset:u32=0;
    var maxDeviation:f64=0f64;
    for q in quads {
        var missing:Buffer<r.Point>=Buffer.empty();
        var deviation:f64=0f64;
        for v in q.probes {
            let d=distances.at_or(offset,-1f64);
            if d<0f64 {missing=missing.push(v);}
            deviation=r.max(deviation,d);
            offset=offset+1;
        }
        maxDeviation=r.max(maxDeviation,deviation);
        rows=rows.push(Fit{missing:missing.freeze(),deviation:deviation,exceeds:limit>=0f64 && deviation>limit,
            orientation:patch.orient(q.i,q.j,w,h,q.score,flip)});
    }
    return FitPlan{rows:rows.freeze(),maxDeviation:maxDeviation,bounds:s.boxOf(ps),
        maxSnapDistance:foldl(snap,0f64,fn(d)=>fn(best)=>r.max(best,d))};
}
