module Studio.SceneWorld;
import "scene_solids.ink" as solid;
import "scene_layers.ink" as layers;
import "geometry_look.ink" as look;
import "scene_mesh.ink" as m;
import "scene_facets.ink" as facets;
import "scene_trace.ink" as trace;
import "splat_builder.ink" as builder;
import "portscene_core.ink" as c;
import "geometry_interchange.ink" as io;
import "geometry_profile.ink" as p;
import "geometry_spatial.ink" as space;
import "geometry_math.ink" as g;
import "js_math.ink" as math;
import "rig.ink" as r;

record Settings {id:String,material:String,resolution:f64,cells:u32,thickness:Option<f64>,emissive:Bool,facets:Bool,}
record Object {settings:Settings,mesh:m.Mesh,}
record Patch {center:r.Point,normal:r.Point,tangent:r.Point,along:f64,across:f64,u:r.Point,w:r.Point,
    color:r.Point,albedo:r.Point,object:String,material:String,surface:u32,emissive:Bool,}
record World {layers:layers.Layers,marks:List<solid.Mark>,data:builder.World,patches:List<Patch>,camera:trace.Camera,sun:trace.Sun,lights:List<trace.Light>,radius:f64,bounds:space.Box,cost:c.Bake,}
record Style {sky:f64,strength:f64,ambient:f64,direction:r.Point,seed:u32,background:r.Point,palette:List<r.Point>,}
pub fn object(raw:m.Mesh,o:Settings,tint:Option<r.Point>)->Result<Object,String> {
    if o.id==""||o.material==""||o.cells<8||o.cells>112||!(o.resolution>=0.0001f64&&o.resolution<=1000f64)||
        !o.thickness.fold(fn(v)=>v>=0f64&&v<=1000f64,fn(u)=>true) {return Err("Invalid scene object resolution, thickness, cells or labels");}
    let source=m.indexed(raw)?;
    if !tint.fold(fn(v)=>m.color(v),fn(u)=>true) {return Err("Expected normalized object color");}
    let mesh=tint.fold(fn(v)=>m.Mesh{..source,vcol:[],tmat:m.zeros(length(source.tmat)),mats:[io.Material{name:o.material,rgb:v}]},fn(u)=>source);
    return Ok(Object{settings:o,mesh:mesh});
}
fn pigment(mesh:m.Mesh,f:c.Facet)->r.Point {
    if length(mesh.vcol)==0 {
        let mat=mesh.mats.at_or(mesh.tmat.at_or(f.id,0),io.Material{name:"",rgb:r.point(0.5f64,0.5f64,0.5f64)});
        return r.scale(mat.rgb,255f64);
    }
    let a=m.point(mesh.vcol,f.indices.at_or(0,0));
    let b=m.point(mesh.vcol,f.indices.at_or(1,0));
    let d=m.point(mesh.vcol,f.indices.at_or(2,0));
    return r.point(c.facetChannel(a.x,b.x,d.x),c.facetChannel(a.y,b.y,d.y),c.facetChannel(a.z,b.z,d.z));
}
// p46-native-patches. The carrier is the covariance ellipse of the
// triangle's two half edges. Preserve those edges for polygon coverage.
fn carrier(obj:Object,f:c.Facet,u:r.Point,w:r.Point,a:r.Point,color:r.Point,albedo:r.Point)->Patch {
    let e=g.unit(u);
    let v=r.cross(f.normal,e);
    let x=r.dot(w,e);
    let y=r.dot(w,v);
    let extent=g.len(u);
    let aa=extent*extent+x*x;
    let d=y*y;
    let angle=0.5f64*math.atan2(2f64*x*y,aa-d);
    let delta=math.hypot(aa-d,2f64*x*y);
    let half=1.1774100225154747f64;
    return Patch{center:r.add(a,r.add(u,w)),normal:f.normal,tangent:r.add(r.scale(e,math.cos(angle)),r.scale(v,math.sin(angle))),
        along:sqrt((aa+d+delta)/2f64)/half,across:sqrt(r.max(1e-12f64,(aa+d-delta)/2f64))/half,u:u,w:w,color:color,
        albedo:albedo,object:obj.settings.id,material:obj.settings.material,surface:f.id,emissive:obj.settings.emissive};
}
fn patch(obj:Object,f:c.Facet,style:Style)->Patch {
    let base=pigment(obj.mesh,f);
    let h=facets.hash(facets.group(f,facets.paint(),[]),1);
    let color=c.facetTint(f.normal,g.unit(style.direction),r.min(1f64,style.ambient),6f64,obj.settings.emissive,0.06f64,h,base);
    let a=m.point(obj.mesh.pos,f.indices.at_or(0,0));
    let u=r.scale(r.sub(m.point(obj.mesh.pos,f.indices.at_or(1,0)),a),0.5f64);
    let w=r.scale(r.sub(m.point(obj.mesh.pos,f.indices.at_or(2,0)),a),0.5f64);
    return carrier(obj,f,u,w,a,color,g.divide(base,255f64));
}
fn draw(b:builder.Builder,x:Patch)->builder.Builder {
    let color=builder.pigment(x.color,1f64);
    return builder.dab(b,x.center,x.normal,x.tangent,x.along,x.across,0.00001f64,builder.Paint{..color,flags:if x.emissive {32} else {0}});
}
fn triangles(mesh:m.Mesh)->List<c.Facet> {
    let points=p.indices(quot_or(length(mesh.pos),3,0)).map(fn(i)=>m.point(mesh.pos,i));
    let faces=p.indices(length(mesh.tmat)).map(fn(i)=>[mesh.tri.at_or(i*3,0),mesh.tri.at_or(i*3+1,0),mesh.tri.at_or(i*3+2,0)]);
    return c.compileFacets(points,faces);
}
fn hex(rgb:r.Point)->u32 {return g.unsigned(c.byte(rgb.x)*65536f64+c.byte(rgb.y)*256f64+c.byte(rgb.z));}
fn include(a:List<u32>,v:u32)->List<u32> {
    if length(a)>=256||foldl(a,false,fn(x)=>fn(ok)=>ok||x==v) {return a;}
    return a.concat([v]);
}
fn palette(style:Style,views:List<look.Palette>,l:layers.Layers)->List<u32> {
    let bg=hex(style.background);
    var pal:List<u32>=[bg];
    for rgb in style.palette {pal=include(pal,hex(rgb));}
    if length(style.palette)==0 {
        pal=pal.concat(layers.palette(l,bg));
        for view in views {for h in view.pal.drop(1) {pal=include(pal,h);}}
    }
    return if length(pal)>1 {pal} else {[bg,if bg==16777215 {0} else {16777215}]};
}
fn frame(box:space.Box,radius:f64,cam:Option<trace.Camera>)->trace.Camera {
    let target=r.scale(r.add(box.min,box.max),0.5f64);
    return cam.fold(fn(v)=>v,fn(u)=>trace.Camera{..trace.options().camera,target:Some(target),dist:Some(c.sceneDistance(radius)),yaw:0.36f64,pitch:0.18f64});
}
fn bounds(mesh:m.Mesh)->space.Box {
    return space.boxOf(p.indices(quot_or(length(mesh.pos),3,0)).map(fn(i)=>m.point(mesh.pos,i)));
}
fn disc(b:builder.Builder,x:solid.Mark)->builder.Builder {
    let swatch=builder.swatch(b.settings,x.slot,3f64);
    return builder.disc(b,x.at,x.normal,x.res*0.46f64,x.res*0.3f64,builder.Paint{..swatch,flags:if x.emissive {32} else {0}});
}
fn finish(objects:List<Object>,style:Style,lights:trace.Options,cam:Option<trace.Camera>,cost:c.Bake,
    rows:List<Patch>,solids:List<solid.Solid>,pal:List<u32>,l:layers.Layers)->Result<World,String> {
    let boxes=l.meshes.map(fn(obj)=>bounds(obj.geometry)).concat(objects.map(fn(obj)=>bounds(obj.mesh)));
    let box=space.enclose(boxes);
    let radius=c.sceneRadius(g.dist(box.min,box.max));
    let start=builder.makeBuilder(style.seed,pal);
    let marks:List<solid.Mark>=if length(solids)==0 {[]} else {
        solid.bake(solids,solid.Light{sun:g.unit(style.direction),ambient:style.ambient,sky:style.sky,
            strength:style.strength,tables:builder.field(start.settings)})
    };
    // Facets draw immediately. S.bake emits all solids after the last facet.
    let b=foldl(rows,start,fn(x)=>fn(state)=>draw(state,x));
    let data=builder.finish(foldl(marks,b,fn(x)=>fn(state)=>disc(state,x)));
    if data.issue!=None {return Err(data.issue.fold(fn(v)=>v,fn(u)=>"Invalid scene surface"));}
    return Ok(World{layers:l,marks:marks,data:data,patches:rows,camera:frame(box,radius,cam),sun:lights.sun,lights:lights.locals,radius:radius,bounds:box,cost:cost});
}
pub fn world(objects:List<Object>,style:Style,lights:trace.Options,cam:Option<trace.Camera>)->Result<World,String> {
    return assemble(objects,style,lights,cam,layers.empty());
}
fn normalize(objects:List<Object>)->Result<List<Object>,String> {
    // Typed callers can construct Object directly. Normalize at the same
    // boundary as A.world before allocating a grid or indexing face ids.
    var normalized:Buffer<Object>=Buffer.empty();
    var problem:String="";
    for row in objects {
        let result=object(row.mesh,row.settings,None);
        problem=result.fold(fn(v)=>problem,fn(e)=>e);
        normalized=normalized.push(result.fold(fn(v)=>v,fn(e)=>row));
    }
    if problem!="" {return Err(problem);}
    return Ok(normalized.freeze());
}
pub fn assemble(rows:List<Object>,style:Style,lights:trace.Options,cam:Option<trace.Camera>,extra:layers.Layers)->Result<World,String> {
    let total=length(rows)+length(extra.meshes);
    if total==0||total>32 {return Err("Scene needs 1 to 32 mesh objects");}
    let l=layers.prepare(extra)?;
    let objects=normalize(rows)?;
    if !(style.sky>=0f64&&style.sky<=4f64&&style.strength>=0f64&&style.strength<=4f64) {return Err("Invalid baked scene lighting");}
    if !m.color(style.background)||!m.vector(style.direction)||g.len(style.direction)<1e-8f64||!(style.ambient>=0f64&&style.ambient<=4f64)||
        !foldl(style.palette,true,fn(v)=>fn(ok)=>ok&&m.color(v)) {return Err("Invalid scene lighting or palette");}
    var ids:List<String>=[];
    var cost:c.Bake=c.Bake{work:0f64,triangles:0f64,cells:0f64};
    var issue:String="";
    for obj in objects {
        if foldl(ids,false,fn(id)=>fn(found)=>found||id==obj.settings.id) {issue="Scene mesh objects need unique IDs";}
        ids=ids.concat([obj.settings.id]);
        let a=solid.area(obj.mesh);
        if !(a>0f64) {issue="Scene mesh has no surface";}
        cost=c.bakeCost(cost,obj.settings.facets,f64_from_u32(length(obj.mesh.tri)),a,obj.settings.resolution,f64_from_u32(obj.settings.cells));
    }
    if issue!="" {return Err(issue);}
    if !c.bakeAllowed(cost) {return Err("Scene mesh bake exceeds its surface or field budget");}
    return bake(objects,style,lights,cam,cost,l);
}
fn bake(objects:List<Object>,style:Style,lights:trace.Options,cam:Option<trace.Camera>,cost:c.Bake,l:layers.Layers)->Result<World,String> {
    let views=objects.map(fn(obj)=>solid.view(obj.mesh,hex(style.background)));
    let pal=palette(style,views,l);
    var rows:Buffer<Patch>=Buffer.empty();
    var solids:Buffer<solid.Solid>=Buffer.empty();
    var i:u32=0;
    let empty=look.Palette{hues:[],pal:[],ramps:[],triHue:[]};
    for obj in objects {
        let o=obj.settings;
        if o.facets {
            for f in triangles(obj.mesh) {rows=rows.push(patch(obj,f,style));}
        } else {
            solids=solids.push(solid.solid(obj.mesh,views.at_or(i,empty),pal,o.resolution,o.cells,o.thickness,o.id,o.material,o.emissive));
        }
        i=i+1;
    }
    return finish(objects,style,lights,cam,cost,rows.freeze(),solids.freeze(),pal,l);
}
