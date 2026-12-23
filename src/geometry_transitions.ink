module StudioGeometryTransitions;

import "rig.ink" as r;
import "geometry_math.ink" as m;
import "geometry_hermite.ink" as h;
import "geometry_octree.ink" as tree;

record Grid {row:f64,plane:f64,volume:f64,epsilon:f64,zero:f64,}
record Segment {key:f64,lo:u32,hi:u32,a:r.Point,b:r.Point,axis:u32,run:f64,splittable:Bool,}
pub fn grid(edge:f64,spacing:r.Point,zero:f64)->Grid {
    let row=edge+1f64;
    let q=r.min(spacing.x,r.min(spacing.y,spacing.z));
    return Grid{row:row,plane:row*row,volume:row*row*row,epsilon:q*0.08f64,zero:zero};
}
fn index(g:Grid,p:r.Point)->u32 {
    return m.unsigned(p.x+g.row*p.y+g.plane*p.z);
}
fn move(p:r.Point,axis:u32,d:f64)->r.Point {
    return h.replace(p,axis,h.component(p,axis)+d);
}
fn segment(g:Grid,p:r.Point,axis:u32,run:f64)->Segment {
    let q=move(p,axis,run);
    let lo=index(g,p);
    // With a 512-wide lattice the length-strided identifier exceeds u32.
    let key=f64_from_u32(axis)*g.volume+f64_from_u32(lo)+run*3f64*g.volume;
    return Segment{key:key,lo:lo,hi:index(g,q),a:p,b:q,axis:axis,run:run,splittable:run>1f64};
}
pub fn seeds(g:Grid,origin:r.Point,width:f64,bits:u32)->List<Segment> {
    if bits==0||bits==255 {return [];}
    let corners=tree.corners().map(fn(p)=>m.mad(origin,p,width));
    return h.edges().map(fn(edge)=>segment(g,corners.at_or(edge.from,origin),edge.axis,width));
}
pub fn split(g:Grid,s:Segment)->List<Segment> {
    let half=s.run*0.5f64;
    let middle=move(s.a,s.axis,half);
    return [segment(g,s.a,s.axis,half),segment(g,middle,s.axis,half)];
}
pub fn incident(s:Segment,probe:u32)->List<r.Point> {
    let offset=if probe==0 {s.run*0.5f64} else {if probe==1 {0.25f64} else {s.run-0.25f64}};
    let p=move(s.a,s.axis,offset);
    let u=rem_or(s.axis+1,3,0);
    let v=rem_or(s.axis+2,3,0);
    let left=move(p,u,-0.25f64);
    let right=move(p,u,0.25f64);
    return [move(left,v,-0.25f64),move(right,v,-0.25f64),move(right,v,0.25f64),move(left,v,0.25f64)];
}
pub fn finer(widths:List<f64>,run:f64)->Bool {
    var split:Bool=false;
    for w in widths {if w>0f64&&w<run {split=true;}}
    return split;
}
pub fn signed(value:f64,g:Grid)->f64 {return tree.normalize(value,g.zero);}
pub fn opposed(lo:f64,hi:f64)->Bool {return (lo<0f64)!=(hi<0f64);}
pub fn far(origin:r.Point,width:f64)->r.Point {
    return r.add(origin,r.point(width,width,width));
}
record Face {indices:List<u32>,transition:Bool,}
pub fn face(depths:List<u32>,lo:f64,complete:Bool)->Face {
    if !complete||length(depths)<3 {return Face{indices:[],transition:false};}
    let d=depths.at_or(0,0);
    let n=length(depths);
    let indices=depths.map_indexed(fn(i)=>fn(depth)=>if lo<0f64 {i} else {n-1-i});
    return Face{indices:indices,transition:length(depths.filter(fn(depth)=>depth!=d))>0};
}
pub fn identity(slots:List<u32>)->List<u32> {return slots.sort();}
