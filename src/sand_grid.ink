module Studio.SandGrid;

import "rig.ink" as r;
import "js_number.ink" as n;
import "sand_materials.ink" as mat;
import "geometry_profile.ink" as seq;

// Cell indices follow x, then z, then y. The one-cell wall belongs to
// the field, not to the requested world bounds. Coordinates used in
// callbacks are world positions at cell centres.
record Size { x:u32,y:u32,z:u32, }
record Source { at:r.Point,material:String,radius:f64,every:u32,amount:u32,velocity:Option<r.Point>,temp:Option<f64>, }
record Heater { at:r.Point,radius:f64,temp:f64,rate:f64, }
record Sink { at:r.Point,radius:f64, }
record Ramp { name:String,values:List<u32>, }
record Grid {
    n:Size,at:r.Point,cell:f64,amb:f64,names:List<String>,
    material:List<u32>,temp:List<f64>,baked:List<u32>,
    sources:List<Source>,heaters:List<Heater>,sinks:List<Sink>,ramps:List<Ramp>,catalog:mat.Catalog,
    sun:r.Point,tool:String,open:Bool,rate:f64,seed:f64,
}
record Spec { field:Grid,table:mat.Resolved,colors:List<List<u32>>,wall:mat.Row, }

// These coordinates use the same conventions in the simulation and
// the drawing pass. A particle is in continuous cell coordinates.
record Particle { p:r.Point,v:r.Point,material:u32,temp:f64, }
record Frame {
    spec:Spec,material:List<u32>,temp:List<f64>,baked:List<u32>,tone:List<u32>,life:List<u32>,
    redraw:List<u32>,flying:List<Particle>,steps:u32,
}

pub fn volume(ncells:Size)->u32 { return ncells.x*ncells.z*ncells.y; }
pub fn chunks(ncells:Size)->Size {
    return Size{x:wrapping_shr(ncells.x+7,3),y:wrapping_shr(ncells.y+7,3),z:wrapping_shr(ncells.z+7,3)};
}
pub fn index(ncells:Size,x:u32,y:u32,z:u32)->u32 { return x+ncells.x*(z+ncells.z*y); }
pub fn mid(g:Grid,x:f64,y:f64,z:f64)->r.Point {
    return r.point(g.at.x+(x-0.5f64)*g.cell,g.at.y+(y-0.5f64)*g.cell,g.at.z+(z-0.5f64)*g.cell);
}
pub fn toCell(g:Grid,p:r.Point)->r.Point {
    return r.point(f64_div(p.x-g.at.x,g.cell)+1f64,f64_div(p.y-g.at.y,g.cell)+1f64,f64_div(p.z-g.at.z,g.cell)+1f64);
}
pub fn cellOf(g:Grid,p:r.Point)->r.Point {
    let d=r.sub(p,g.at);
    return r.point(floor(f64_div(d.x,g.cell))+1f64,floor(f64_div(d.y,g.cell))+1f64,floor(f64_div(d.z,g.cell))+1f64);
}
pub fn cellAt(g:Grid,p:r.Point)->Option<u32> {
    let c=cellOf(g,p);
    if !(c.x>=0f64 && c.y>=0f64 && c.z>=0f64 && c.x<f64_from_u32(g.n.x) &&
        c.y<f64_from_u32(g.n.y) && c.z<f64_from_u32(g.n.z)) {return None;}
    return Some(index(g.n,n.uint32(c.x),n.uint32(c.y),n.uint32(c.z)));
}
pub fn single(v:f64)->f64 {return f64_from_f32(f32_from_f64(v));}

fn border(dim:Size,total:u32)->List<u32> {
    let clear:u32=0;
    var cells:Buffer<u32>=buffer_fill(total,clear);
    let xs=seq.indices(dim.x);
    let zs=seq.indices(dim.z);
    for y in seq.indices(dim.y) {
        for z in zs {
            let i=index(dim,0,y,z);
            if y==0 || z==0 || y+1==dim.y || z+1==dim.z {
                for x in xs {cells=cells.set(i+x,1);}
            } else {
                cells=cells.set(i,1);
                cells=cells.set(i+dim.x-1,1);
            }
        }
    }
    return cells.freeze();
}
pub fn grid(at:r.Point,size:r.Point,spacing:f64,ambient:Option<f64>)->Result<Grid,String> {
    let cell=choose(spacing==0f64,0.1f64,spacing);
    let amb=mat.ambient(ambient);
    if !(cell>0f64 && size.x>0f64 && size.y>0f64 && size.z>0f64 &&
         is_finite(cell+at.x+at.y+at.z+size.x+size.y+size.z+amb)) {return Err("Invalid sandbox dimensions");}
    let width=ceil(f64_div(size.x,cell))+2f64;
    let height=ceil(f64_div(size.y,cell))+2f64;
    let depth=ceil(f64_div(size.z,cell))+2f64;
    if !(width*height*depth<=4294967295f64) {return Err("Sandbox cell index overflow");}
    let dim=Size{x:n.uint32(width),y:n.uint32(height),z:n.uint32(depth)};
    let total=volume(dim);
    let clear:u32=0;
    return Ok(Grid{n:dim,at:at,cell:cell,amb:amb,names:["air","wall"],material:border(dim,total),
        temp:buffer_fill(total,single(amb)).freeze(),baked:buffer_fill(total,clear).freeze(),
        sources:[],heaters:[],sinks:[],ramps:[],catalog:mat.standard(),sun:r.point(-0.5f64,0.7f64,-0.5f64),
        tool:"flame",open:true,rate:30f64,seed:1f64});
}
// Register before painting. Cells take their initial temperature from
// the current table, while the final table drives subsequent simulation.
pub fn register(g:Grid,materials:List<mat.Material>,reactions:List<mat.Rule>)->Grid {
    let catalog=mat.Catalog{materials:g.catalog.materials.concat(materials),reactions:g.catalog.reactions.concat(reactions)};
    return Grid{..g,catalog:catalog};
}
pub fn population(g:Grid,name:String)->u32 {
    let code=mat.idOf(g.names,name);
    if code<0 {return 0;}
    let id=n.uint32(f64_from_i32(code));
    var total:u32=0;
    for value in g.material {if value==id {total=total+1;}}
    return total;
}
pub fn source(g:Grid,name:String,at:r.Point)->Source {
    return Source{material:name,at:at,radius:g.cell,every:1,amount:1,velocity:None,temp:None};
}
pub fn emitter(g:Grid,s:Source)->Result<Grid,String> {
    if !mat.find(mat.entries(g.catalog),s.material).fold(fn(m)=>true,fn(unit)=>false) {
        return Err("Unknown sandbox source material");
    }
    let next=if mat.idOf(g.names,s.material)<0 {g.names.concat([s.material])} else {g.names};
    return Ok(Grid{..g,names:next,sources:g.sources.concat([s])});
}
pub fn heater(g:Grid,at:r.Point,radius:f64,temp:f64)->Grid {
    return Grid{..g,heaters:g.heaters.concat([Heater{at:at,radius:radius,temp:temp,rate:0.2f64}])};
}
pub fn sink(g:Grid,at:r.Point)->Grid {
    return Grid{..g,sinks:g.sinks.concat([Sink{at:at,radius:g.cell*2f64}])};
}

fn inBox(p:r.Point,lo:r.Point,hi:r.Point)->Bool {
    return p.x>=lo.x && p.y>=lo.y && p.z>=lo.z && p.x<=hi.x && p.y<=hi.y && p.z<=hi.z;
}
record Place { id:u32,names:List<String>,temp:f64, }
fn registered(values:List<mat.Material>,names:List<String>,name:String,amb:f64)->Result<Place,String> {
    let m=mat.find(values,name).ok_or("Unknown sandbox material")?;
    let old=mat.idOf(names,name);
    let id=if old<0 {length(names)} else {n.uint32(f64_from_i32(old))};
    let known=if old<0 {names.concat([name])} else {names};
    let t=if id<=1 {amb} else {m.temp.fold(fn(v)=>v,fn(unit)=>amb)};
    return Ok(Place{id:id,names:known,temp:single(t)});
}

record MapEdit {
    cells:Buffer<u32>,heat:Buffer<f64>,hidden:Buffer<u32>,names:List<String>,
    last:String,id:u32,temp:f64,failed:Bool,
}
fn begin(g:Grid)->MapEdit {
    return MapEdit{cells:buffer(g.material),heat:buffer(g.temp),hidden:buffer(g.baked),names:g.names,
        last:"",id:0,temp:g.amb,failed:false};
}
fn committed(g:Grid,s:MapEdit)->Result<Grid,String> {
    if s.failed {return Err("Unknown sandbox material");}
    return Ok(Grid{..g,material:s.cells.freeze(),temp:s.heat.freeze(),baked:s.hidden.freeze(),names:s.names});
}
fn selectName(s:MapEdit,values:List<mat.Material>,name:String,amb:f64)->MapEdit {
    if name==s.last {return s;}
    let change=registered(values,s.names,name,amb);
    return change.fold(fn(p)=>MapEdit{..s,last:name,id:p.id,names:p.names,temp:p.temp},
        fn(e)=>MapEdit{..s,failed:true});
}
fn paint(s:MapEdit,g:Grid,values:List<mat.Material>,i:u32,name:String,solid:Bool)->MapEdit {
    if name=="" || s.failed {return s;}
    if solid && name=="wall" {
        return MapEdit{..s,cells:s.cells.set(i,1),hidden:s.hidden.set(i,0)};
    }
    let active=selectName(s,values,name,g.amb);
    return MapEdit{..active,cells:active.cells.set(i,active.id),heat:active.heat.set(i,active.temp)};
}
fn canFill(g:Grid,i:u32,solid:Bool)->Bool {
    let owned=g.baked.at_or(i,0)!=0;
    return if solid {owned} else {!owned && g.material.at_or(i,1)!=1};
}
fn advance(dim:Size,c:Size)->Size {
    if c.x+1<dim.x {return Size{..c,x:c.x+1};}
    if c.z+1<dim.z {return Size{..c,x:0,z:c.z+1};}
    return Size{x:0,y:c.y+1,z:0};
}
fn centre(g:Grid,c:Size)->r.Point {
    return mid(g,f64_from_u32(c.x),f64_from_u32(c.y),f64_from_u32(c.z));
}
fn edit(g:Grid,solid:Bool,f:fn(r.Point,String)->String)->Result<Grid,String> {
    let values=mat.entries(g.catalog);
    var c:Size=Size{x:0,y:0,z:0};
    var i:u32=0;
    var s:MapEdit=begin(g);
    for id in g.material {
        if canFill(g,i,solid) {
            let key=f(centre(g,c),g.names.at_or(id,"air"));
            s=paint(s,g,values,i,key,solid);
        }
        c=advance(g.n,c);
        i=i+1;
    }
    return committed(g,s);
}
// Return "" to leave a cell alone. "air" explicitly clears it.
pub fn fill(g:Grid,f:fn(r.Point)->String)->Result<Grid,String> {
    return edit(g,false,fn(p,old)=>f(p));
}
pub fn box(g:Grid,lo:r.Point,hi:r.Point,name:String)->Result<Grid,String> {
    return fill(g,fn(p)=>if inBox(p,lo,hi) {name} else {""});
}
pub fn ball(g:Grid,c:r.Point,radius:f64,name:String)->Result<Grid,String> {
    return fill(g,fn(p)=>if r.dot(r.sub(p,c),r.sub(p,c))<radius*radius {name} else {""});
}
pub fn baked(g:Grid,f:fn(r.Point,String)->String)->Result<Grid,String> {
    return edit(g,true,f);
}
pub fn bakedBox(g:Grid,lo:r.Point,hi:r.Point,name:String)->Result<Grid,String> {
    return baked(g,fn(p,old)=>if inBox(p,lo,hi) {name} else {""});
}

// A block is accepted or rejected from its middle only when the entire
// block lies beyond the SDF bound. Partial blocks at the far edge use
// the same centre as a full block, then clip the cells to the interior.
fn blockShape(s:Size)->Size {
    return Size{x:wrapping_shr(s.x+1,2),y:wrapping_shr(s.y+1,2),z:wrapping_shr(s.z+1,2)};
}
fn corner(b:Size)->Size {return Size{x:b.x*4+1,y:b.y*4+1,z:b.z*4+1};}
fn blockPoint(b:Size,k:u32)->Size {
    return Size{x:b.x+(k&3),z:b.z+(wrapping_shr(k,2)&3),y:b.y+wrapping_shr(k,4)};
}
fn inside(bound:Size,c:Size)->Bool {return c.x+1<bound.x && c.y+1<bound.y && c.z+1<bound.z;}
fn blockCentre(g:Grid,b:Size)->r.Point {
    return mid(g,f64_from_u32(b.x)+1.5f64,f64_from_u32(b.y)+1.5f64,f64_from_u32(b.z)+1.5f64);
}
fn makeWall(s:MapEdit,g:Grid,values:List<mat.Material>,c:Size,key:String)->MapEdit {
    let i=index(g.n,c.x,c.y,c.z);
    if key=="" || key=="wall" {return MapEdit{..s,cells:s.cells.set(i,1)};}
    let next=paint(s,g,values,i,key,false);
    return MapEdit{..next,hidden:next.hidden.set(i,1)};
}
fn blockOrigin(dim:Size,i:u32)->Size {
    let row=n.uint32(f64_div(f64_from_u32(i),f64_from_u32(dim.x)));
    let y=n.uint32(f64_div(f64_from_u32(row),f64_from_u32(dim.z)));
    return corner(Size{x:i-row*dim.x,y:y,z:row-y*dim.z});
}
record Block {origin:Size,full:Bool,}
fn candidates(g:Grid,shape:Size,distances:List<f64>,edge:f64)->List<Block> {
    let reach=g.cell*3.6f64;
    var rows:Buffer<Block>=Buffer.empty();
    var i:u32=0;
    for distance in distances {
        if distance-edge<=reach {
            rows=rows.push(Block{origin:blockOrigin(shape,i),full:distance-edge < -reach});
        }
        i=i+1;
    }
    return rows.freeze();
}
pub fn walls(g:Grid,sdf:fn(r.Point)->f64,inset:Option<f64>,kind:fn(r.Point)->String)->Result<Grid,String> {
    let edge=inset.fold(fn(x)=>x,fn(unit)=>g.cell*0.25f64);
    let shape=blockShape(g.n);
    let distances=seq.indices(volume(shape)).map(fn(i)=>sdf(blockCentre(g,blockOrigin(shape,i))));
    let blocks=candidates(g,shape,distances,edge);
    let values=mat.entries(g.catalog);
    var s:MapEdit=begin(g);
    for b in blocks {
        for k in 0..64 {
            let c=blockPoint(b.origin,k);
            if inside(g.n,c) && (b.full || sdf(centre(g,c))<edge) {s=makeWall(s,g,values,c,kind(centre(g,c)));}
        }
    }
    return committed(g,s);
}
fn paletteFor(ramps:List<Ramp>,name:String)->Option<List<u32>> {
    var found:Option<List<u32>>=None;
    for row in ramps {if row.name==name {found=Some(row.values);}}
    return found;
}
fn rampsFor(g:Grid,names:List<String>,palette:Option<List<u32>>)->List<List<u32>> {
    let values=mat.entries(g.catalog);
    var bands:Buffer<List<u32>>=Buffer.empty();
    for key in names {
        let custom=paletteFor(g.ramps,key);
        let colors=mat.find(values,key).fold(fn(m)=>mat.colors(m,custom,palette),fn(unit)=>[]);
        bands=bands.push(colors);
    }
    return bands.freeze();
}
pub fn spec(g:Grid,palette:Option<List<u32>>,overrides:List<mat.Material>,extra:List<mat.Rule>)->Result<Spec,String> {
    let rules=g.catalog.reactions.concat(extra);
    let names=mat.namesWith(g.names,g.catalog);
    let props=mat.resolve(names,g.amb,g.catalog.materials.concat(overrides),rules);
    if !props.valid || length(names)<2 || length(names)>256 {return Err("Invalid sandbox material list");}
    let normalized=Grid{..g,names:names,rate:choose(n.truthy(g.rate),g.rate,30f64),seed:choose(n.truthy(g.seed),g.seed,1f64)};
    let wall=mat.resolveRow(names,g.amb,mat.base("wall",1,0f64,0f64,0f64,[]));
    return Ok(Spec{field:normalized,table:props,colors:rampsFor(g,names,palette),wall:props.rows.at_or(1,wall)});
}
