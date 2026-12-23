module StudioAnimationCage;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "js_math.ink" as math;
import "js_number.ink" as number;
import "animation_surface.ink" as s;
import "animation_raised.ink" as raised;
import "splats_curve.ink" as curve;
import "splats_strands.ink" as strands;

record Lattice {grid:s.Grid,offsets:List<f64>,}
record Fold {cell:r.Point,determinant:f64,point:r.Point,}
record Cells {minimum:f64,folds:List<Fold>,}
record Triangle {a:r.Point,b:r.Point,c:r.Point,}
record Faces {rest:Triangle,posed:Triangle,}
record Strain {expansion:f64,compression:f64,}
record Warning {index:u32,expansion:f64,compression:f64,collapsed:Bool,}
record Stretch {maxExpansion:f64,minRatio:f64,failures:List<Warning>,}
record Attachment {available:Bool,value:r.Point,}
record Ray {width:f64,trace:Bool,origin:r.Point,direction:r.Point,maxDistance:f64,}
record Clearance {change:f64,violated:Bool,}
record Residual {valid:Bool,normal:r.Matrix,delta:r.Point,}

pub fn anchor(weights:r.Point)->Bool {
    return math.abs(weights.x+weights.y+weights.z-1f64)<=1e-6f64;
}
pub fn bounded(p:r.Point)->Bool {
    return raised.cage_coordinate(p.x)&&raised.cage_coordinate(p.y)&&raised.cage_coordinate(p.z);
}
pub fn move(handle:r.Point,offset:r.Point)->Bool {return bounded(offset)&&bounded(r.add(handle,offset));}
pub fn inside(g:s.Grid,p:r.Point)->Bool {
    return p.x>=g.lo.x&&p.y>=g.lo.y&&p.z>=g.lo.z&&p.x<=g.hi.x&&p.y<=g.hi.y&&p.z<=g.hi.z;
}
pub fn enclosed(g:s.Grid,vertices:List<r.Point>)->Bool {
    var ok:Bool=true;
    for p in vertices {ok=ok&&inside(g,p);}
    return ok;
}
pub fn lattice(grid:s.Grid,rest:List<f64>,posed:List<f64>)->Lattice {
    let diff=posed.map_indexed(fn(i)=>fn(v)=>v-rest.at_or(i,v));
    return Lattice{grid:grid,offsets:diff};
}
fn triplet(v:List<f64>,i:u32)->r.Point {
    return r.point(v.at_or(i,0f64),v.at_or(i+1,0f64),v.at_or(i+2,0f64));
}
fn sample(cage:Lattice,p:r.Point)->s.Sample {
    let cell=s.lattice_cell(cage.grid,p);
    let corners=cell.indices.map(fn(i)=>triplet(cage.offsets,i));
    return s.lattice(p,cell,corners);
}
pub fn vertices(cage:Lattice,points:List<r.Point>)->List<r.Point> {
    return points.map(fn(p)=>sample(cage,p).p);
}
fn coordinate(index:u32,n:r.Point)->r.Point {
    let width=number.uint32(n.x);
    let height=number.uint32(n.y);
    let row=quot_or(index,width,0);
    let layer=quot_or(row,height,0);
    return r.point(f64_from_u32(index-row*width),f64_from_u32(row-layer*height),f64_from_u32(layer));
}
fn grid_count(n:r.Point)->u32 {return number.uint32(n.x*n.y*n.z);}
pub fn handles(g:s.Grid)->List<r.Point> {
    let rows:Buffer<r.Point>=Buffer.empty();
    let filled=repeat_until(grid_count(g.n),rows,fn(out)=>false,fn(i)=>fn(out)=>out.push(coordinate(i,g.n)));
    return filled.freeze();
}
fn corner(index:u32,mask:u32)->f64 {
    if index==0 {return 0.5f64;}
    return if ((index-1)&mask)!=0 {0.9999f64} else {0.0001f64};
}
// Sample the centre and eight inset corners. Querying a corner exactly
// would select the adjacent cell's trilinear derivative at a shared face.
fn inspect(cage:Lattice,cell:r.Point)->Fold {
    var minimum:f64=math.infinity();
    var center:r.Point=r.zero();
    for i in 0..9 {
        let p=s.cell(cage.grid,cell.x+corner(i,1),cell.y+corner(i,2),cell.z+corner(i,4),false);
        let result=sample(cage,p);
        minimum=math.min(minimum,m.det(result.j));
        if i==0 {center=result.p;}
    }
    return Fold{cell:cell,determinant:minimum,point:center};
}
pub fn cells(cage:Lattice)->Cells {
    let n=r.sub(cage.grid.n,r.point(1f64,1f64,1f64));
    let rows:Buffer<Fold>=Buffer.empty();
    let filled=repeat_until(grid_count(n),rows,fn(out)=>false,
        fn(i)=>fn(out)=>out.push(inspect(cage,coordinate(i,n))));
    var worst:f64=math.infinity();
    var failed:Buffer<Fold>=Buffer.empty();
    for item in filled.freeze() {
        worst=math.min(worst,item.determinant);
        if item.determinant<=1e-6f64 {failed=failed.push(item);}
    }
    return Cells{minimum:worst,folds:failed.freeze()};
}
fn area(t:Triangle)->f64 {return m.len(r.cross(r.sub(t.b,t.a),r.sub(t.c,t.a)));}
pub fn attach(t:Triangle,w:r.Point)->Attachment {
    let p=r.add(r.add(r.scale(t.a,w.x),r.scale(t.b,w.y)),r.scale(t.c,w.z));
    return Attachment{available:area(t)>1e-12f64,value:p};
}
fn edge(q:Strain,a:r.Point,b:r.Point,c:r.Point,d:r.Point)->Strain {
    let rest=m.dist(a,b);
    if rest<=1e-9f64 {return q;}
    let k=m.dist(c,d)/rest;
    return Strain{expansion:math.max(q.expansion,k),compression:math.min(q.compression,k)};
}
fn strain(t:Triangle,p:Triangle)->Strain {
    let ab=edge(Strain{expansion:1f64,compression:1f64},t.a,t.b,p.a,p.b);
    let bc=edge(ab,t.b,t.c,p.b,p.c);
    return edge(bc,t.c,t.a,p.c,p.a);
}
pub fn stretch(rows:List<Faces>,limit:f64,maximum:f64,minimum:f64)->Stretch {
    var hi:f64=maximum;
    var lo:f64=minimum;
    var failed:Buffer<Warning>=Buffer.empty();
    var index:u32=0;
    for row in rows {
        let q=strain(row.rest,row.posed);
        hi=math.max(q.expansion,hi);
        lo=math.min(q.compression,lo);
        let collapsed=area(row.rest)>1e-12f64&&area(row.posed)<=1e-12f64;
        if collapsed||q.expansion>limit||q.compression<1f64/limit {
            failed=failed.push(Warning{index:index,expansion:q.expansion,compression:q.compression,collapsed:collapsed});
        }
        index=index+1;
    }
    return Stretch{maxExpansion:hi,minRatio:lo,failures:failed.freeze()};
}
pub fn ray(from:r.Point,to:r.Point)->Ray {
    let width=m.dist(from,to);
    let pad=math.min(width*0.01f64,1e-5f64);
    let direction=m.unit(r.sub(to,from));
    return Ray{width:width,trace:width>1e-8f64,origin:m.mad(from,direction,pad),direction:direction,
        maxDistance:width-2f64*pad};
}
pub fn clearance(rest:f64,posed:f64,minimum:f64,blocked:Bool)->Clearance {
    return Clearance{change:posed-rest,violated:!is_finite(posed)||posed+1e-7f64<minimum||blocked};
}
pub fn plain(marker:f64,flags:f64,radius:f64,half:f64)->Bool {
    let section=strands.section(marker,curve.curveGroup(marker));
    return number.remainder(number.round(flags),16f64)==0f64&&!strands.isRow(section,flags,radius,half);
}
pub fn residual(j:r.Matrix,rest:r.Point,posed:r.Point)->Residual {
    return Residual{valid:m.det(j)>1e-6f64,normal:r.transpose(m.inv(j)),delta:r.sub(posed,rest)};
}
pub fn shift(p:r.Point,delta:r.Point)->r.Point {return r.add(p,delta);}
fn quantize(value:f64)->f64 {return m.clamp(number.round(value),-127f64,127f64);}
pub fn normal(matrix:r.Matrix,n:r.Point,packed:Bool)->r.Point {
    let size=m.len(n);
    if size<=1e-9f64 {return n;}
    let value=r.scale(m.unit(r.apply(matrix,n)),size);
    return if packed {r.point(quantize(value.x),quantize(value.y),quantize(value.z))} else {value};
}
pub fn ready(failures:u32,folds:u32,collapsed:List<Bool>,gaps:List<Bool>)->Bool {
    var good:Bool=failures==0&&folds==0;
    for hit in collapsed {good=good&&!hit;}
    for hit in gaps {good=good&&!hit;}
    return good;
}
