module Studio.SceneShapes;
import "rig.ink" as r;
import "scene_mesh.ink" as mesh;
import "geometry_math.ink" as math;
import "geometry_mesh.ink" as geo;
import "geometry_views.ink" as views;
import "geometry_interchange.ink" as io;
import "geometry_spatial.ink" as space;
import "geometry_implicit.ink" as marching;
import "geometry_profile.ink" as profile;
import "portscene_core.ink" as graph;
import "portscene_sdf.ink" as sdf;
import "std:binary64_decimal" as decimal;

// par-geometry-sdf.js. Keep the sampling domain alongside the compiled
// expression. A disjoint intersection still needs a valid sampling domain.
record Field {plan:sdf.Plan,bounds:space.Box,}
record Shape {center:r.Point,radius:f64,half:r.Point,round:f64,major:f64,minor:f64,height:f64,rotation:r.Point,}
pub fn defaults()->Shape {
    return Shape{center:r.zero(),radius:0.7f64,half:r.point(0.6f64,0.6f64,0.6f64),round:0f64,
        major:0.68f64,minor:0.19f64,height:1f64,rotation:r.zero()};
}
fn positive(x:f64)->Bool {return x>=0.0001f64&&x<=1e4f64;}
fn sizes(p:r.Point)->Bool {return positive(p.x)&&positive(p.y)&&positive(p.z);}
fn domain(b:space.Box)->Bool {
    return mesh.vector(b.min)&&mesh.vector(b.max)&&b.min.x<b.max.x&&b.min.y<b.max.y&&b.min.z<b.max.z;
}
fn checked(plan:sdf.Plan,b:space.Box)->Result<Field,String> {
    if plan.work>4096 {return Err("Signed field exceeds its composition budget");}
    if !domain(b) {return Err("Expected finite increasing XYZ bounds");}
    return Ok(Field{plan:plan,bounds:b});
}
pub fn transformSDF(f:Field,t:r.Transform)->Result<Field,String> {
    let det=math.det(t.axes);
    if det==0f64||det-det!=0f64 {return Err("Transforms need finite position/rotation and nonzero scale");}
    return checked(sdf.transform(f.plan,t),space.bounds(t,f.bounds));
}
pub fn boundSDF(f:Field,b:space.Box)->Result<Field,String> {return checked(sdf.bound(f.plan),b);}
fn primitive(kind:String,d:r.Point,half:r.Point,round:f64)->Field {
    let extent=r.scale(half,1.002f64);
    return Field{plan:sdf.primitive(kind,d,round),bounds:space.Box{min:r.scale(extent,-1f64),max:extent}};
}
fn local(kind:String,o:Shape)->Result<Field,String> {
    let a=o.radius;
    let h=o.half;
    if kind=="sphere" && positive(a) {
        let dims=r.point(a,a,a);
        return Ok(primitive(kind,dims,dims,0f64));
    }
    if kind=="box" && sizes(h) && o.round>=0f64 && o.round<=r.min(h.x,r.min(h.y,h.z)) {
        return Ok(primitive(kind,h,h,o.round));
    }
    if kind=="torus" && positive(o.major)&&positive(o.minor)&&o.minor<o.major {
        let x=o.major+o.minor;
        return Ok(primitive(kind,r.point(o.major,o.minor,0f64),r.point(x,o.minor,x),0f64));
    }
    if (kind=="cylinder"||kind=="capsule") && positive(o.height)&&positive(a) {
        let y=o.height/2f64+(if kind=="capsule" {a} else {0f64});
        return Ok(primitive(kind,r.point(a,o.height,0f64),r.point(a,y,a),0f64));
    }
    return Err("Invalid sphere, rounded box, torus, capsule or cylinder dimensions");
}
pub fn shape(kind:String,o:Shape)->Result<Field,String> {
    if !mesh.vector(o.center)||!mesh.vector(o.rotation) {return Err("SDF shape needs a finite center and rotation");}
    let f=local(kind,o)?;
    if o.center==r.zero()&&o.rotation==r.zero() {return Ok(f);}
    return transformSDF(f,space.local(o.center,o.rotation,r.point(1f64,1f64,1f64)));
}
pub fn sample(f:Field,p:r.Point)->sdf.Hit {return sdf.evaluate(f.plan,p);}
fn intersect(a:space.Box,b:space.Box)->space.Box {
    return space.Box{min:space.hi(a.min,b.min),max:space.lo(a.max,b.max)};
}
fn combined(fs:List<Field>,operation:String)->Result<Field,String> {
    let zero=space.Box{min:r.zero(),max:r.zero()};
    let bounds=fs.map(fn(f)=>f.bounds);
    let first=bounds.at_or(0,zero);
    let b=if operation=="subtract" {first} else {if operation=="intersection" {
        foldl(bounds,first,fn(q)=>fn(box)=>intersect(box,q))
    } else {space.enclose(bounds)}};
    return checked(sdf.combine(fs.map(fn(f)=>f.plan),operation),if domain(b) {b} else {space.enclose(bounds)});
}
pub fn combineSDF(fs:List<Field>,operation:String)->Result<Field,String> {
    if length(fs)==0||length(fs)>32||(operation=="subtract"&&length(fs)<2)||
        (operation!="subtract"&&operation!="union"&&operation!="intersection") {return Err("Invalid signed-field combination");}
    return combined(fs,operation);
}
pub fn symmetrySDF(f:Field,axis:String,plane:f64)->Result<Field,String> {
    if plane-plane!=0f64||(axis!="x"&&axis!="y"&&axis!="z") {return Err("Signed field symmetry needs an axis and a finite plane");}
    let u=if axis=="x" {r.point(1f64,0f64,0f64)} else {if axis=="y" {r.point(0f64,1f64,0f64)} else {r.point(0f64,0f64,1f64)}};
    let x=r.sub(r.point(1f64,1f64,1f64),r.scale(u,2f64));
    let other=transformSDF(f,r.Transform{offset:r.scale(u,2f64*plane),axes:r.diagonal(x.x,x.y,x.z)})?;
    return combined([f,other],"union");
}
fn suffix(n:u32)->String {return string_concat("/",decimal.finite(f64_from_u32(n)).fold(fn(s)=>s,fn(unit)=>"0"));}
fn copy(f:Field,q:graph.Copy,prefix:String)->Field {
    let pose=r.Transform{axes:r.identity(),offset:q.position};
    let plan=sdf.transform(f.plan,pose);
    let id=string_concat(prefix,string_concat(suffix(q.ix),string_concat(suffix(q.iy),suffix(q.iz))));
    let tag=sdf.Paint{objectId:id,materialId:"",pigment:0,fixed:1};
    return Field{bounds:space.bounds(pose,f.bounds),plan:if prefix=="" {plan} else {sdf.tag(plan,tag)}};
}
pub fn repeatSDF(f:Field,x:u32,y:u32,z:u32,spacing:r.Point,center:r.Point,prefix:String)->Result<Field,String> {
    if x<1||y<1||z<1||x>32||y>32||z>32||x*y*z>256||!sizes(spacing)||!mesh.vector(center) {
        return Err("Signed field repeat needs positive spacing and 1–256 copies, up to 32 per axis");
    }
    if !validId(prefix,92) {return Err("Signed field repeat needs an ID prefix up to 92 characters without surrounding whitespace");}
    let extra:u32=if prefix=="" {1} else {2};
    if (f.plan.work+extra)*x*y*z>=4096 {return Err("Signed field exceeds its composition budget");}
    let fs=graph.repeats(x,y,z,spacing,center).map(fn(q)=>copy(f,q,prefix));
    return combined(fs,"union");
}

// p29-sdf-conversion.js and p06-implicit-meshing.js. Two adjacent z
// planes suffice. Each lattice point is sampled once, x fastest. Only
// positions cross the Float32 seam before exact welding by toKitMesh.
record Options {resolution:f64,maxCells:u32,maxTriangles:Option<u32>,color:r.Point,}
pub fn options()->Options {return Options{resolution:0.12f64,maxCells:30000,maxTriangles:None,color:mesh.tint()};}
record Surface {sampling:marching.Grid,mesh:mesh.Mesh,}
// Geometry and sampling metadata of the geometry.implicitSurface callback.
// The ordinary sceneGraph.sdfMesh conversion deliberately requests zero
// refinements. A missing lattice value and a missing refinement midpoint
// have different meanings in p06-implicit-meshing.js.
record Sampling {resolution:f64,maxCells:u32,maxTriangles:Option<u32>,edgeRefinements:u32,allowMissing:Bool,}
pub fn sampling()->Sampling {
    return Sampling{resolution:0.12f64,maxCells:30000,maxTriangles:None,edgeRefinements:0,allowMissing:false};
}
record Triangles {sampling:marching.Grid,positions:List<r.Point>,normals:List<r.Point>,bounds:Option<space.Box>,}
record Plane {rows:List<List<f64>>,error:String,}
fn invalid()->String {return "Implicit mesh field must return finite values";}
fn checkedPlane(hits:List<Option<f64>>,g:marching.Grid,start:u32,allow:Bool)->Plane {
    var rows:Buffer<List<f64>>=Buffer.empty();
    var error:String="";
    for y in profile.indices(g.y.n+1) {
        var row:Buffer<f64>=Buffer.empty();
        for x in profile.indices(g.width) {
            let hit=hits.at_or(start+y*g.width+x,None);
            let value=hit.fold(fn(v)=>v,fn(unit)=>f64_from_bits(9221120237041090560));
            if !is_finite(value) && !(allow&&hit==None) {error=invalid();}
            row=row.push(value);
        }
        rows=rows.push(row.freeze());
    }
    return Plane{rows:rows.freeze(),error:error};
}
fn plane(field:fn(r.Point)->Option<f64>,g:marching.Grid,k:u32,allow:Bool)->Plane {
    return checkedPlane(profile.indices(g.plane).map(fn(i)=>field(site(g,k*g.plane+i))),g,0,allow);
}
record Search {edge:marching.Edge,done:Bool,error:String,}
fn midpoint(hit:Option<f64>,edge:marching.Edge,allow:Bool)->Search {
    let v=hit.fold(fn(x)=>x,fn(unit)=>0f64);
    if !is_finite(v)||(hit==None&&!allow) {return Search{edge:edge,done:true,error:invalid()};}
    return Search{edge:marching.bisect(edge,v,hit==None),done:hit==None,error:""};
}
fn assemble(patches:List<marching.Patch>,searches:List<Search>)->Result<List<r.Point>,String> {
    var out:Buffer<r.Point>=Buffer.empty();
    var error:String="";
    var index:u32=0;
    for patch in patches {
        var q:Buffer<r.Point>=Buffer.empty();
        for edge in patch.edges {
            let search=searches.at_or(index,Search{edge:edge,done:true,error:invalid()});
            if error=="" {error=search.error;}
            q=q.push(search.edge.p);
            index=index+1;
        }
        for face in marching.faces(q.freeze(),patch.inside,false) {
            if math.len(face.normal)>=1e-8f64*1e-8f64 {out=out.push(face.a).push(face.b).push(face.c);}
        }
    }
    if error!="" {return Err(error);}
    return Ok(out.freeze());
}
fn edges(patches:List<marching.Patch>)->List<marching.Edge> {
    var out:Buffer<marching.Edge>=Buffer.empty();
    for patch in patches {for edge in patch.edges {out=out.push(edge);}}
    return out.freeze();
}
record Sweep {lower:List<List<f64>>,points:Buffer<r.Point>,pending:Buffer<marching.Patch>,remaining:u32,error:String,}
fn consume(state:Sweep,faces:List<marching.Face>)->Sweep {
    var points:Buffer<r.Point>=state.points;
    var remaining:u32=state.remaining;
    var error:String="";
    for face in faces {
        if remaining==0 {error="Implicit mesh exceeds its triangle budget";} else {
            remaining=remaining-1;
            if math.len(face.normal)>=1e-8f64*1e-8f64 {points=points.push(face.a).push(face.b).push(face.c);}
        }
    }
    return Sweep{..state,points:points,remaining:remaining,error:error};
}
fn advance(state:Sweep,o:Sampling,g:marching.Grid,i:u32,a:List<f64>,b:List<f64>,c:List<f64>,d:List<f64>)->Sweep {
    if o.edgeRefinements==0 {return consume(state,marching.triangles(g,i,a,b,c,d,false));}
    let patches=marching.patches(g,i,a,b,c,d);
    if length(patches)==0 {return state;}
    // Charge before retaining patches. A four-edge crossing emits two
    // candidate triangles, even if one is later rejected as degenerate.
    let zero:u32=0;
    let count=foldl(patches,zero,fn(p)=>fn(n)=>n+length(p.edges)-2);
    if count>state.remaining {return Sweep{..state,error:"Implicit mesh exceeds its triangle budget"};}
    return Sweep{..state,remaining:state.remaining-count,pending:foldl(patches,state.pending,fn(p)=>fn(acc)=>acc.push(p))};
}
fn layer(o:Sampling,g:marching.Grid,k:u32,state:Sweep,next:Plane)->Sweep {
    let a=state.lower;
    let b=next.rows;
    let init=Sweep{..state,lower:b,error:next.error};
    return repeat_until(g.y.n,init,fn(s)=>s.error!="",fn(j)=>fn(s)=>advance(s,o,g,
        k*g.plane+j*g.width,a.at_or(j,[]),a.at_or(j+1,[]),b.at_or(j,[]),b.at_or(j+1,[])));
}
fn checkedGrid(b:space.Box,o:Sampling)->Result<marching.Grid,String> {
    if o.maxTriangles==Some(0) {return Err("Implicit mesh triangle budget must be a positive integer");}
    if !(b.min.x<b.max.x&&b.min.y<b.max.y&&b.min.z<b.max.z)||!is_finite(math.largest(b.min))||
        !is_finite(math.largest(b.max))||!(o.resolution>0f64)||!is_finite(o.resolution)||o.maxCells<8 {
        return Err("Implicit meshes need a finite box, field and sampling budget");
    }
    if o.maxCells>2000000||o.edgeRefinements>12||!is_finite(math.largest(r.sub(b.max,b.min))) {
        return Err("Implicit mesh extent and sampling budget exceed supported limits");
    }
    return Ok(marching.grid(b.min,b.max,o.resolution,o.maxCells));
}
fn begin(first:Plane,o:Sampling)->Sweep {
    let max:u32=o.maxTriangles.fold(fn(n)=>n,fn(unit)=>24000000);
    return Sweep{lower:first.rows,points:Buffer.empty(),pending:Buffer.empty(),remaining:max,error:first.error};
}
fn lattice(field:fn(r.Point)->Option<f64>,g:marching.Grid,o:Sampling)->Sweep {
    return repeat_until(g.z.n,begin(plane(field,g,0,o.allowMissing),o),fn(s)=>s.error!="",fn(k)=>fn(state)=>layer(o,g,k,state,plane(field,g,k+1,o.allowMissing)));
}
record PreparedEdges {patches:List<marching.Patch>,edges:List<marching.Edge>,points:List<r.Point>,error:String,}
fn requests(out:Sweep)->PreparedEdges {
    let patches=out.pending.freeze();
    let es:List<marching.Edge>=if out.error=="" {edges(patches)} else {[]};
    return PreparedEdges{patches:patches,edges:es,points:out.points.freeze(),error:out.error};
}
fn resolve(g:marching.Grid,q:PreparedEdges,searches:List<Search>)->Result<Triangles,String> {
    if q.error!="" {return Err(q.error);}
    if length(q.patches)==0 {return Ok(finish(g,q.points));}
    return complete(g,assemble(q.patches,searches));
}
pub fn implicitSurface(field:fn(r.Point)->Option<f64>,bounds:space.Box,o:Sampling)->Result<Triangles,String> {
    return through(field,prepared(bounds,o));
}
// Callback extraction evaluates the complete lattice before refinement,
// as in march(). Only the linear signed graph path streams two planes.
fn sampled(q:Preparation,values:List<Option<f64>>)->PreparedEdges {
    if q.error!="" {return PreparedEdges{patches:[],edges:[],points:[],error:q.error};}
    let g=q.grid;
    let init=begin(checkedPlane(values,g,0,q.o.allowMissing),q.o);
    return requests(repeat_until(g.z.n,init,fn(s)=>s.error!="",fn(k)=>fn(state)=>layer(q.o,g,k,state,
        checkedPlane(values,g,(k+1)*g.plane,q.o.allowMissing))));
}
fn indices(q:Preparation)->List<u32> {return if q.error=="" {profile.indices(q.grid.samples)} else {[]};}
fn site(g:marching.Grid,i:u32)->r.Point {return marching.at(g,marching.site(g,i));}
fn through(field:fn(r.Point)->Option<f64>,q:Preparation)->Result<Triangles,String> {
    let batch=sampled(q,indices(q).map(fn(i)=>field(site(q.grid,i))));
    return resolve(q.grid,batch,batch.edges.map(fn(edge)=>repeat_until(q.o.edgeRefinements,Search{edge:edge,done:false,error:""},
        fn(state)=>state.done,fn(i)=>fn(state)=>midpoint(field(state.edge.p),state.edge,q.o.allowMissing))));
}
record Preparation {grid:marching.Grid,error:String,o:Sampling,}
fn prepared(bounds:space.Box,o:Sampling)->Preparation {
    return checkedGrid(bounds,o).fold(fn(g)=>Preparation{grid:g,error:"",o:o},
        fn(e)=>Preparation{grid:marching.grid(r.zero(),r.point(1f64,1f64,1f64),1f64,8),error:e,o:o});
}
fn complete(g:marching.Grid,result:Result<List<r.Point>,String>)->Result<Triangles,String> {
    return result.fold(fn(ps)=>Ok(finish(g,ps)),fn(e)=>Err(e));
}
fn finish(g:marching.Grid,ps:List<r.Point>)->Triangles {
    let box:Option<space.Box>=if length(ps)==0 {None} else {Some(space.boxOf(ps))};
    var normals:Buffer<r.Point>=Buffer.empty();
    for i in profile.indices(quot_or(length(ps),3,0)) {
        let a=ps.at_or(i*3,r.zero());
        let raw=geo.face(a,ps.at_or(i*3+1,r.zero()),ps.at_or(i*3+2,r.zero()));
        let n=geo.roundPoint(raw.normal);
        normals=normals.push(n).push(n).push(n);
    }
    return Triangles{sampling:g,positions:ps.map(fn(p)=>geo.roundPoint(p)),normals:normals.freeze(),bounds:box};
}
pub fn sdfMesh(f:Field,o:Options)->Result<Surface,String> {
    if !domain(f.bounds) {return Err("Expected finite increasing XYZ bounds");}
    let cfg=Sampling{..sampling(),resolution:o.resolution,maxCells:o.maxCells,maxTriangles:o.maxTriangles};
    let g=checkedGrid(f.bounds,cfg)?;
    if g.samples>quot_or(120000000,f.plan.work,0) {return Err("Signed field exceeds its sampling work budget");}
    return welded(f,o.color,g,cfg);
}
fn welded(f:Field,color:r.Point,g:marching.Grid,cfg:Sampling)->Result<Surface,String> {
    let out=lattice(fn(p)=>Some(sample(f,p).value),g,cfg);
    if out.error!="" {return Err(out.error);}
    let result=mesh.solid(out.points.freeze(),color)?;
    return Ok(Surface{sampling:g,mesh:result});
}

// JavaScript checks the UTF-16 length of names and rejects whitespace
// only at the two ends. Multi-byte continuation bytes never add a unit.
fn byte(s:String,i:u32)->u32 {return string_byte_at(s,i).fold(fn(b)=>b,fn(unit)=>0);}
fn whitespace(s:String,i:u32)->Bool {
    let a=byte(s,i);
    let b=byte(s,i+1);
    let c=byte(s,i+2);
    if a<128 {return (a>=9&&a<=13)||a==32;}
    if a==194 {return b==160;}
    if a==225 {return b==154&&c==128;}
    if a==226 {return (b==128&&(c<=138||c==168||c==169||c==175))||(b==129&&c==159);}
    return (a==227&&b==128&&c==128)||(a==239&&b==187&&c==191);
}
fn validId(s:String,limit:u32)->Bool {
    let n=string_byte_len(s);
    if n==0 {return true;}
    if n>limit*3 {return false;}
    var units:u32=0;
    var last:u32=0;
    for i in profile.indices(n) {
        let a=byte(s,i);
        if a<128||a>=192 {
            units=units+1;
            if a>=240 {units=units+1;}
            last=i;
        }
    }
    return units<=limit&&!whitespace(s,0)&&!whitespace(s,last);
}
// Pigment zero inherits the existing color, other values index the
// caller's palette using the same handles as StudioSceneFields.
pub fn tagSDF(f:Field,objectId:String,materialId:String,pigment:u32)->Result<Field,String> {
    if !validId(objectId,100)||!validId(materialId,100) {
        return Err("Signed field IDs need up to 100 characters without surrounding whitespace");
    }
    let paint=sdf.Paint{objectId:objectId,materialId:materialId,pigment:pigment,fixed:1};
    return checked(sdf.tag(f.plan,paint),f.bounds);
}

// p84-field-views.js. Scalar fields use the opposite interior convention
// from signed distance fields unless the caller selects "below".
record Iso {level:f64,inside:String,resolution:Option<f64>,maxCells:u32,maxTriangles:u32,edgeRefinements:u32,}
pub fn isoOptions()->Iso {
    return Iso{level:0f64,inside:"above",resolution:None,maxCells:64000,maxTriangles:250000,edgeRefinements:0};
}
fn levelValue(hit:Option<f64>,o:Iso)->Option<f64> {
    return hit.fold(fn(v)=>Some(views.signed(v,o.level,o.inside=="above")),fn(unit)=>None);
}
fn isoSampling(bounds:space.Box,o:Iso)->Sampling {
    return Sampling{resolution:o.resolution.fold(fn(v)=>v,fn(unit)=>views.spacing(bounds)),
        maxCells:o.maxCells,maxTriangles:Some(o.maxTriangles),edgeRefinements:o.edgeRefinements,allowMissing:true};
}
fn validIso(o:Iso)->Bool {
    return is_finite(o.level)&&(o.inside=="above"||o.inside=="below")&&o.maxCells>=8&&o.maxCells<=160000&&
        o.maxTriangles>0&&o.maxTriangles<=500000;
}
pub fn isosurface(field:fn(r.Point)->Option<f64>,bounds:space.Box,o:Iso)->Result<Triangles,String> {
    return through(fn(p)=>levelValue(field(p),o),isoPreparation(bounds,o));
}
fn isoPreparation(bounds:space.Box,o:Iso)->Preparation {
    let q=prepared(bounds,isoSampling(bounds,o));
    if !validIso(o) {return Preparation{..q,error:"Field views: invalid isosurface level, interior or cell budget"};}
    return q;
}
// Equivalent of sceneGraphSupport.fromStream for the single material
// emitted by the implicit builder. Retain flat normal and UV seams.
pub fn fromImplicit(surface:Triangles,color:r.Point)->Result<mesh.Mesh,String> {
    if length(surface.positions)==0 {return Err("Geometry has no triangles");}
    let data=mesh.source(mesh.flatten(surface.positions),profile.indices(length(surface.positions)));
    let mats=data.mats.map(fn(mat)=>io.Material{..mat,rgb:color});
    return mesh.indexed(mesh.Mesh{..data,mats:mats,normals:mesh.flatten(surface.normals),
        uvs:buffer_fill(2*length(surface.positions),0f64).freeze()});
}
