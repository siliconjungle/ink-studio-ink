module Studio.GeometryRecursive;
import "geometry_families.ink" as f;
import "geometry_path.ink" as p;
import "geometry_math.ink" as m;
import "geometry_adaptive.ink" as a;
import "portcurve_sampling.ink" as k;
import "rig.ink" as v;

// p02-recursive-curves.js. Addresses belong to the directed segment
// hierarchy for subdivisions, and to individual cells for lattices.
record Recipe {kind:String,generation:u32,frame:f.Options,}
record Series {recipe:Recipe,basis:k.Basis,branch:u32,side:u32,maxGeneration:u32,}
record Segment {id:String,parentId:Option<String>,generation:u32,from:u32,to:u32,}
record Cell {id:String,parentId:String,generation:u32,index:u32,grid:List<f64>,}
record Level {recipe:Recipe,path:p.Path,segments:List<Segment>,cells:List<Cell>,sampling:a.Sampling,}
record Morph {kind:String,from:u32,to:u32,progress:f64,points:List<v.Point>,segments:List<Segment>,cells:List<Cell>,}
pub fn defaults(kind:String)->Recipe {
    let n:u32=if kind=="dragon" {8} else {if kind=="hilbert" {4} else {3}};
    return Recipe{kind:kind,generation:n,frame:f.defaults()};
}
fn invalid(s:Series)->String {
    return string_concat("Recursive generation must be 0–",string_concat(f.decimal(s.maxGeneration),string_concat(" for ",s.recipe.kind)));
}
fn series(d:Recipe,b:k.Basis)->Result<Series,String> {
    let side:u32=if d.kind=="peano" {3} else {if d.kind=="hilbert" {2} else {0}};
    let branch:u32=if side>0 {side*side} else {if d.kind=="dragon" {2} else {4}};
    let max:u32=if branch==9 {3} else {if branch==2 {12} else {6}};
    let s=Series{recipe:d,basis:b,branch:branch,side:side,maxGeneration:max};
    if d.generation>max {return Err(invalid(s));}
    return Ok(s);
}
pub fn recursive(d:Recipe)->Result<Series,String> {
    if (d.kind!="peano" && d.kind!="hilbert" && d.kind!="koch" && d.kind!="dragon") ||
        d.frame.adaptive!=None || d.frame.segments!=None {
        return Err("Recursive curves need a supported type and frame settings");
    }
    return f.basis(d.frame).fold(fn(b)=>series(d,b),fn(e)=>Err(e));
}
fn digit(i:u32)->String {return string_slice("0123456789",i,i+1).fold(fn(x)=>x,fn(e)=>"");}
fn address(s:Series,index:u32,depth:u32)->String {
    var suffix:String="";
    var i:u32=index;
    for j in 0..12 {
        if j<depth {
            suffix=string_concat("/",string_concat(digit(rem_or(i,s.branch,0)),suffix));
            i=quot_or(i,s.branch,0);
        }
    }
    return string_concat(s.recipe.kind,suffix);
}
fn segment(s:Series,g:u32,i:u32)->Segment {
    let parent:Option<String>=if g==0 {None} else {Some(address(s,quot_or(i,s.branch,0),g-1))};
    return Segment{id:address(s,i,g),parentId:parent,generation:g,from:i,to:i+1};
}
fn bridge(s:Series,g:u32,i:u32)->Segment {
    // Adjacent addresses share every digit above their carry.
    var last:u32=i;
    var depth:u32=g;
    while depth>1 && rem_or(last,s.branch,0)==s.branch-1 limit 12 {
        last=quot_or(last,s.branch,0);
        depth=depth-1;
    }
    let owner=address(s,quot_or(last,s.branch,0),depth-1);
    let id=string_concat(owner,string_concat("/bridge-",digit(rem_or(last,s.branch,0))));
    return Segment{id:id,parentId:Some(owner),generation:depth,from:i,to:i+1};
}
record Spec {points:List<v.Point>,segments:List<Segment>,cells:List<Cell>,}
fn lattice(s:Series,g:u32)->Spec {
    let side=k.power(f64_from_u32(s.side),f64_from_u32(g));
    let n=m.unsigned(side*side);
    let grid=k.lattice(n,side,s.side==2);
    let cells=grid.map_indexed(fn(i)=>fn(row)=>Cell{id:address(s,i,g),parentId:address(s,quot_or(i,s.branch,0),g-1),
        generation:g,index:i,grid:row});
    return Spec{points:k.latticePositions(grid,side).map(fn(x)=>k.vec(x)),cells:cells,segments:k.ids(n-1).map(fn(i)=>bridge(s,g,i))};
}
fn divide(rows:List<v.Point>,dragon:Bool)->List<v.Point> {
    var points:Buffer<v.Point>=Buffer.empty();
    points=points.push(rows.at_or(0,v.zero()));
    for i in k.ids(length(rows)-1) {
        let x=rows.at_or(i,v.zero());
        let y=rows.at_or(i+1,v.zero());
        let side=if rem_or(i,2,0)==0 {1f64} else {-1f64};
        let peak=k.vec(k.peakSample(k.asList(x),k.asList(y),dragon,side));
        if !dragon {points=points.push(m.lerp(x,y,1f64/3f64));}
        points=points.push(peak);
        if !dragon {points=points.push(m.lerp(x,y,2f64/3f64));}
        points=points.push(y);
    }
    return points.freeze();
}
fn subdivide(s:Series,g:u32)->Spec {
    let y=if s.side>0 {-0.5f64} else {0f64};
    let end=if s.side==3 {0.5f64} else {y};
    var rows:List<v.Point>=[v.point(-0.5f64,y,0f64),v.point(0.5f64,end,0f64)];
    for i in k.ids(g) {rows=divide(rows,s.branch==2);}
    return Spec{points:rows,cells:[],segments:k.ids(length(rows)-1).map(fn(i)=>segment(s,g,i))};
}
fn finish(s:Series,g:u32,spec:Spec,rail:p.Path)->Result<Level,String> {
    let n=length(spec.segments);
    if length(rail.rail.points)!=n+1 {return Err("Recursive curve vertices collapse in this world frame");}
    return Ok(Level{recipe:Recipe{..s.recipe,generation:g},path:p.Path{..rail,parameters:k.uniform(n,[])},
        segments:spec.segments,cells:spec.cells,sampling:a.Sampling{..a.uniform("recursive"),segments:n}});
}
pub fn level(s:Series,g:u32)->Result<Level,String> {
    if g>s.maxGeneration {return Err(invalid(s));}
    let spec=if s.side>0 && g>0 {lattice(s,g)} else {subdivide(s,g)};
    let rows=spec.points.map(fn(x)=>k.vec(k.world(s.basis,k.asList(x))));
    return p.path(rows,p.Options{..p.defaults(),closed:Some(false)}).fold(fn(path)=>finish(s,g,spec,path),fn(e)=>Err(e));
}
pub fn create(d:Recipe)->Result<Level,String> {
    return recursive(d).fold(fn(s)=>level(s,d.generation),fn(e)=>Err(e));
}
pub fn evaluate(l:Level,u:f64)->Result<v.Point,String> {
    if !is_finite(u) {return Err("Recursive curve parameter must be finite");}
    let n=length(l.segments);
    let t=v.sat(u)*f64_from_u32(n);
    let i=m.unsigned(floor(t));
    let x=p.point(l.path,i);
    if i==n {return Ok(x);}
    return Ok(m.lerp(x,p.point(l.path,i+1),t-f64_from_u32(i)));
}
fn anchor(s:Series,l:Level,n:u32,i:u32)->v.Point {
    if i==0 {return p.point(l.path,0);}
    if i==n {return p.point(l.path,length(l.segments));}
    let parent=quot_or(i,s.branch,0);
    if s.side>0 {
        if l.recipe.generation>0 {return p.point(l.path,parent);}
        return m.lerp(p.point(l.path,0),p.point(l.path,1),f64_from_u32(i)/f64_from_u32(n));
    }
    let fraction=f64_from_u32(rem_or(i,s.branch,0))/f64_from_u32(s.branch);
    return m.lerp(p.point(l.path,parent),p.point(l.path,parent+1),fraction);
}
fn blend(s:Series,l:Level,h:Level,t:f64)->Morph {
    let n=length(h.segments);
    let rows=if t==1f64 {h.path.rail.points} else {h.path.rail.points.map_indexed(fn(i)=>fn(pt)=>m.lerp(anchor(s,l,n,i),pt,t))};
    return Morph{kind:s.recipe.kind,from:l.recipe.generation,to:h.recipe.generation,progress:t,points:rows,segments:h.segments,cells:h.cells};
}
pub fn morph(s:Series,from:u32,progress:f64)->Result<Morph,String> {
    if from>=s.maxGeneration {return Err(invalid(s));}
    if !(progress>=0f64 && progress<=1f64) {return Err("Recursive morph progress must be in [0, 1]");}
    return level(s,from).fold(fn(l)=>level(s,from+1).fold(fn(h)=>Ok(blend(s,l,h,progress)),fn(e)=>Err(e)),fn(e)=>Err(e));
}
fn points(kind:String,generation:u32,o:f.Options)->Result<List<v.Point>,String> {
    return create(Recipe{kind:kind,generation:generation,frame:o}).fold(fn(l)=>Ok(l.path.rail.points),fn(e)=>Err(e));
}
pub fn koch(generation:u32,o:f.Options)->Result<List<v.Point>,String> {return points("koch",generation,o);}
pub fn dragon(generation:u32,o:f.Options)->Result<List<v.Point>,String> {return points("dragon",generation,o);}
pub fn peano(generation:u32,o:f.Options)->Result<List<v.Point>,String> {return points("peano",generation,o);}
pub fn hilbert(generation:u32,o:f.Options)->Result<List<v.Point>,String> {return points("hilbert",generation,o);}
