module Studio.AnimationSkin;

import "rig.ink" as r;
import "geometry_math.ink" as m;
import "animation_surface.ink" as surface;
import "animation_deform.ink" as deform;
import "animation_bones.ink" as bones;
import "animation_spine_pose.ink" as packed;
import "deform_splats.ink" as d;

// KIT.deform.skin uses zero-based bones. Coordinates are evaluated in
// double precision, then stored as Uint16/Float32 when bound to splats.
record Grid {x:u32,y:u32,z:u32,}
record Options {
    pieces:List<r.Point>,grid:Option<Grid>,slices:u32,axis:r.Point,from:Option<f64>,to:Option<f64>,
}
record Weight {first:u32,second:u32,w:f32,}
record Selection {ids:List<u32>,weights:List<Weight>,}
record Layout {pieces:Bool,grid:Option<surface.Grid>,slabs:surface.Slabs,cells:List<r.Point>,}
record Skin {layout:Layout,selection:Selection,}
pub fn slices(n:u32)->Options {
    return Options{pieces:[],grid:None,slices:n,axis:r.point(0f64,1f64,0f64),from:None,to:None};
}
pub fn weightsAt(l:Layout,p:r.Point)->surface.Weights {
    if l.pieces {
        let i=f64_from_u32(deform.nearest(p,l.cells));
        return surface.Weights{first:i,second:i,w:0f64};
    }
    return l.grid.fold(fn(g)=>surface.grid_weight(g,p),fn(unit)=>surface.slab_weight(l.slabs,p));
}
fn weight(l:Layout,p:r.Point)->Weight {
    let v=weightsAt(l,p);
    return Weight{first:m.unsigned(v.first)&65535,second:m.unsigned(v.second)&65535,w:f32_from_f64(v.w)};
}
fn box(points:List<r.Point>,size:Grid,s:surface.Slabs)->Result<Layout,String> {
    let n=r.point(f64_from_u32(size.x),f64_from_u32(size.y),f64_from_u32(size.z));
    if n.x*n.y*n.z<1f64 || n.x*n.y*n.z>65536f64 {return Err("Grid exceeds the 16-bit bone range");}
    let b=foldl(points,bones.empty_bounds(),fn(p)=>fn(a)=>bones.include(a,p));
    let g=surface.Grid{lo:b.lo,hi:b.hi,n:n};
    let cells=packed.indices(size.x*size.y*size.z).map(fn(i)=>surface.cell(g,
        f64_from_u32(rem_or(i,size.x,0)),f64_from_u32(rem_or(quot_or(i,size.x,0),size.y,0)),
        f64_from_u32(quot_or(i,size.x*size.y,0)),true));
    return Ok(Layout{pieces:false,grid:Some(g),slabs:s,cells:cells});
}
fn layout(points:List<r.Point>,o:Options)->Result<Layout,String> {
    let n=if o.slices==0 {1} else {o.slices};
    let a=surface.slabs(points,o.axis,f64_from_u32(n));
    if length(o.pieces)>0 {return Ok(Layout{pieces:true,grid:None,slabs:a,cells:o.pieces});}
    if o.grid!=None {return o.grid.fold(fn(g)=>box(points,g,a),fn(unit)=>Err("Invalid grid"));}
    if n>65536 {return Err("Slices exceed the 16-bit bone range");}
    let s=surface.Slabs{..a,lo:o.from.fold(fn(v)=>v,fn(unit)=>a.lo),hi:o.to.fold(fn(v)=>v,fn(unit)=>a.hi)};
    let cells=packed.indices(n).map(fn(i)=>surface.slab(s,f64_from_u32(i)));
    return Ok(Layout{pieces:false,grid:None,slabs:s,cells:cells});
}
pub fn skin(world:d.World,ids:List<u32>,o:Options)->Result<Skin,String> {
    if !d.valid(world,ids) || length(o.pieces)>65536 {return Err("Invalid skin selection or piece count");}
    let points=ids.map(fn(id)=>d.read(world.data,id*16));
    let l=layout(points,o)?;
    let selection=Selection{ids:ids,weights:points.map(fn(p)=>weight(l,p))};
    return Ok(Skin{layout:l,selection:selection});
}
pub fn identity()->r.Transform {return r.Transform{axes:r.identity(),offset:r.zero()};}
pub fn palette(n:u32)->packed.Rig {
    let flags:Buffer<u32>=buffer_fill(n,0);
    var out:Buffer<f32>=buffer_fill(n*12,0.0);
    for i in packed.indices(n) {out=packed.write(out,i,identity());}
    return packed.Rig{matrices:out.freeze(),dirty:flags.freeze()};
}
pub fn write(rig:packed.Rig,first:u32,poses:List<r.Transform>)->Result<packed.Rig,String> {
    let n=length(rig.dirty);
    if length(rig.matrices)!=12*n || first>n || length(poses)>n-first {return Err("Skin exceeds palette");}
    var out:Buffer<f32>=buffer(rig.matrices);
    var dirty:Buffer<u32>=buffer(rig.dirty);
    var i:u32=first;
    for t in poses {
        out=packed.write(out,i,t);
        dirty=dirty.set(i,1);
        i=i+1;
    }
    return Ok(packed.Rig{matrices:out.freeze(),dirty:dirty.freeze()});
}
// Supply the original map's analytic derivative where available.
pub fn fillWith(l:Layout,rig:packed.Rig,first:u32,sample:fn(r.Point)->d.Sample,post:r.Transform)->Result<packed.Rig,String> {
    return sampled(l,rig,first,l.cells.map(fn(c)=>sample(c)),post);
}
fn sampled(l:Layout,rig:packed.Rig,first:u32,samples:List<d.Sample>,post:r.Transform)->Result<packed.Rig,String> {
    let poses=samples.map_indexed(fn(i)=>fn(s)=>surface.bone(s.point,l.cells.at_or(i,r.zero()),s.axes,post,true));
    return write(rig,first,poses);
}
pub fn fill(l:Layout,rig:packed.Rig,first:u32,map:fn(r.Point)->r.Point,post:r.Transform)->Result<packed.Rig,String> {
    let samples=l.cells.map(fn(c)=>sample(probes(c).map(fn(p)=>map(p))));
    return sampled(l,rig,first,samples,post);
}

// Place several independently deformed parts in one palette. As in
// KIT.puppet, splats are ordered by world ID, bones by part declaration.
record Groups {selection:Selection,first:List<u32>,count:u32,}
fn shifted(w:Weight,first:u32)->Weight {
    return Weight{first:w.first+first,second:w.second+first,w:w.w};
}
pub fn groups(parts:List<Skin>,worldCount:u32)->Result<Groups,String> {
    var first:Buffer<u32>=Buffer.empty();
    let slots:Buffer<u32>=buffer_fill(worldCount,0);
    var acc:Parts=Parts{slots:slots,weights:Buffer.empty(),index:0,valid:true};
    var count:u32=0;
    for part in parts {
        first=first.push(count);
        acc=append(acc,part.selection,count,worldCount);
        count=count+length(part.layout.cells);
    }
    if !acc.valid {return Err("Expected disjoint parts with one weight per world ID");}
    return Ok(Groups{selection:reorder(acc.slots.freeze(),acc.weights.freeze()),first:first.freeze(),count:count});
}
record Parts {slots:Buffer<u32>,weights:Buffer<Weight>,index:u32,valid:Bool,}
fn append(acc:Parts,s:Selection,count:u32,worldCount:u32)->Parts {
    var slots:Buffer<u32>=acc.slots;
    var weights:Buffer<Weight>=acc.weights;
    var index:u32=acc.index;
    var valid:Bool=acc.valid;
    var j:u32=0;
    for id in s.ids {
        index=index+1;
        if id>=worldCount || slots.at_or(id,0)!=0 {valid=false;}
        else {slots=slots.set(id,index);}
        weights=weights.push(shifted(s.weights.at_or(j,zero()),count));
        j=j+1;
    }
    if j!=length(s.weights) {valid=false;}
    return Parts{slots:slots,weights:weights,index:index,valid:valid};
}
fn reorder(slots:List<u32>,values:List<Weight>)->Selection {
    var ids:Buffer<u32>=Buffer.empty();
    var sorted:Buffer<Weight>=Buffer.empty();
    var i:u32=0;
    for slot in slots {
        if slot>0 {
            ids=ids.push(i);
            sorted=sorted.push(values.at_or(slot-1,zero()));
        }
        i=i+1;
    }
    return Selection{ids:ids.freeze(),weights:sorted.freeze()};
}
fn zero()->Weight {return Weight{first:0,second:0,w:0.0};}
// KIT.rig reserves slot zero, so retain its slot numbers and omit unowned rows.
pub fn rigid(binding:packed.Binding,start:u32)->Selection {
    var ids:Buffer<u32>=Buffer.empty();
    var weights:Buffer<Weight>=Buffer.empty();
    var i:u32=start;
    for part in binding.ids {
        if part!=0 {
            ids=ids.push(i);
            weights=weights.push(Weight{first:part,second:0,w:0.0});
        }
        i=i+1;
    }
    return Selection{ids:ids.freeze(),weights:weights.freeze()};
}

// Preserve the six ordered KIT.deform.jac probes, then evaluate the centre.
fn probes(p:r.Point)->List<r.Point> {
    let x=r.point(0.001f64,0f64,0f64);
    let y=r.point(0f64,0.001f64,0f64);
    let z=r.point(0f64,0f64,0.001f64);
    return [r.add(p,x),r.sub(p,x),r.add(p,y),r.sub(p,y),r.add(p,z),r.sub(p,z),p];
}
fn sample(values:List<r.Point>)->d.Sample {
    let z=r.zero();
    let axes=deform.jacobian(values.at_or(0,z),values.at_or(1,z),values.at_or(2,z),
        values.at_or(3,z),values.at_or(4,z),values.at_or(5,z),0.001f64);
    return d.Sample{point:values.at_or(6,z),axes:axes};
}

// KIT.deform.skin.fill with no point map: the local derivative is
// exactly identity, even at coordinates larger than the stencil step.
pub fn fillRigid(l:Layout,rig:packed.Rig,first:u32,post:r.Transform)->Result<packed.Rig,String> {
    let poses=l.cells.map(fn(c)=>surface.bone(c,c,r.identity(),post,true));
    return write(rig,first,poses);
}
