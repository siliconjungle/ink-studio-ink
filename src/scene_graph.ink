module Studio.SceneGraph;
import "scene_layers.ink" as attached;
import "scene_camera_track.ink" as shots;
import "scene_world.ink" as world;
import "scene_revisions.ink" as rev;
import "scene_sampled.ink" as sampled;
import "portlens_core.ink" as lens;
import "js_trig.ink" as trig;
import "scene_sections.ink" as sections;
import "geometry_profile.ink" as profile;
import "scene_trace.ink" as trace;
import "scene_facets.ink" as facets;
import "scene_mesh.ink" as mesh;
import "scene_raster.ink" as raster;
import "portscene_core.ink" as core;
import "scene_shapes.ink" as shapes;
import "rig.ink" as r;
import "geometry_spatial.ink" as space;
import "geometry_planes.ink" as planes;
import "geometry_math.ink" as math;
import "portgraph_runtime.ink" as runtime;

// Stock operations from par-geometry.js. References use indices into the
// authored node list. The source order is a,b for Boolean operations and
// the exact array order for merge/combine. Named links carry vectors and field sample values.
record Vector {key:String,value:r.Point,}
record Number {key:String,value:f64,}
record Text {key:String,value:String,}
record Params {vectors:List<Vector>,numbers:List<Number>,strings:List<Text>,}
record Link {node:u32,output:String,input:String,}
record Node {
    op:String,sources:List<u32>,links:List<Link>,params:Params,options:Params,
    rings:List<List<List<f64>>>,planes:List<planes.Plane>,cap:Bool,bounds:Option<space.Box>,
    mesh:Option<mesh.Mesh>,field:Option<shapes.Field>,
    lattice:Option<sampled.Field>,
    retained:Option<rev.Source>,edit:Option<rev.Request>,location:Option<rev.Attachment>,
    section:Option<sections.Options>,loft:List<sections.Loft>,outline:List<List<profile.UV>>,
    track:Option<shots.Definition>,channels:Option<shots.Channels>,attachments:attached.Layers,render:Option<trace.Options>,palette:List<r.Point>,
    images:List<raster.Image>,sourcePort:String,useLayout:Bool,points:List<List<f64>>,closed:Bool,selection:mesh.Selection,
}
record Sample {value:f64,objectId:String,materialId:String,color:r.Point,hasColor:Bool,}
record Camera {view:trace.Camera,sensorHeight:f64,focalLength:f64,focusDistance:Option<f64>,}
record Light {id:String,kind:String,sun:Option<trace.Sun>,local:Option<trace.Light>,}
record Output {
    object:Option<world.Object>,world:Option<world.World>,
    document:Option<rev.Document>,patch:Option<rev.Patch>,anchor:Option<rev.Anchor>,
    track:Option<shots.Sample>,camera:Option<Camera>,light:Option<Light>,lattice:Option<sampled.Field>,
    mesh:Option<mesh.Mesh>,field:Option<shapes.Field>,measurement:Option<mesh.Measurement>,
    sample:Option<Sample>,vectors:List<Vector>,cells:u32,path:Option<mesh.Path>,scramble:Option<core.Scrambled>,
    frame:Option<trace.Frame>,voxels:Option<facets.Voxels>,facets:Option<facets.Plan>,
    layers:Option<raster.Slices>,front:Option<mesh.Mesh>,volume:Option<raster.Report>,bounds:Option<space.Box>,
}
pub fn params()->Params {return Params{vectors:[],numbers:[],strings:[]};}
pub fn node(op:String,sources:List<u32>)->Node {
    return Node{op:op,sources:sources,links:[],params:params(),options:params(),rings:[],planes:[],cap:false,bounds:None,mesh:None,field:None,
        retained:None,edit:None,location:None,lattice:None,section:None,loft:[],outline:[],track:None,channels:None,attachments:attached.empty(),render:None,palette:[],images:[],sourcePort:"value",useLayout:false,points:[],closed:false,selection:mesh.selection()};
}
pub fn vec(key:String,value:r.Point)->Vector {return Vector{key:key,value:value};}
pub fn num(key:String,value:f64)->Number {return Number{key:key,value:value};}
pub fn text(key:String,value:String)->Text {return Text{key:key,value:value};}
fn empty()->Output {return Output{object:None,world:None,document:None,patch:None,anchor:None,track:None,camera:None,light:None,lattice:None,mesh:None,field:None,measurement:None,sample:None,vectors:[],cells:0,
    frame:None,voxels:None,facets:None,path:None,scramble:None,layers:None,front:None,volume:None,bounds:None};}
fn rgb(x:f64)->r.Point {return r.point(x,x,x);}
fn find(rows:List<Vector>,key:String)->Option<r.Point> {
    let none:Option<r.Point>=None;
    return foldl(rows,none,fn(v)=>fn(old)=>if v.key==key {Some(v.value)} else {old});
}
fn point(p:Params,key:String,base:r.Point)->r.Point {return find(p.vectors,key).fold(fn(v)=>v,fn(unit)=>base);}
fn number(p:Params,key:String,base:f64)->f64 {
    return foldl(p.numbers,base,fn(v)=>fn(old)=>if v.key==key {v.value} else {old});
}
fn string(p:Params,key:String,base:String)->String {
    return foldl(p.strings,base,fn(v)=>fn(old)=>if v.key==key {v.value} else {old});
}
fn settings(n:Node)->Params {
    return Params{vectors:n.options.vectors.concat(n.params.vectors),numbers:n.options.numbers.concat(n.params.numbers),
        strings:n.options.strings.concat(n.params.strings)};
}
fn ports(b:space.Box,size:String)->List<Vector> {
    return [vec("min",b.min),vec("max",b.max),vec("center",r.scale(r.add(b.min,b.max),0.5f64)),vec(size,r.sub(b.max,b.min))];
}
fn inputMesh(n:Node,src:List<Output>)->Result<mesh.Mesh,String> {
    if n.sourcePort=="mesh"&&length(src)==1&&src.at_or(0,empty()).facets!=None {
        return src.at_or(0,empty()).mesh.fold(fn(m)=>Ok(m),fn(unit)=>Err("Expected a facet mesh"));
    }
    if n.sourcePort!="value"&&(n.sourcePort!="front"||length(src)==0) {return Err("Unknown mesh output");}
    let value=if length(src)==0 {n.mesh} else {if n.sourcePort=="front" {src.at_or(0,empty()).front} else {src.at_or(0,empty()).mesh}};
    if length(src)>1 {return Err("Expected one mesh source");}
    return value.fold(fn(m)=>Ok(m),fn(unit)=>Err("Expected a mesh source"));
}
fn inputField(n:Node,src:List<Output>)->Result<shapes.Field,String> {
    let value=if length(src)==0 {n.field} else {src.at_or(0,empty()).field};
    if length(src)>1 {return Err("Expected one field source");}
    return value.fold(fn(f)=>Ok(f),fn(unit)=>Err("Expected a signed field source"));
}
fn pose(p:Params)->Result<r.Transform,String> {
    let t=point(p,"position",r.zero());
    let a=point(p,"rotation",r.point(0f64,number(p,"rotation",0f64),0f64));
    let s=point(p,"scale",rgb(number(p,"scale",1f64)));
    if !is_finite(math.largest(t))||!is_finite(math.largest(a))||!is_finite(math.largest(s))||
        math.abs(s.x)<1e-8f64||math.abs(s.y)<1e-8f64||math.abs(s.z)<1e-8f64 {
        return Err("Transforms need finite position/rotation and nonzero scale");
    }
    return Ok(space.local(t,a,s));
}
fn produced(result:Result<mesh.Mesh,String>)->Result<Output,String> {
    let m=result?;
    return Ok(Output{..empty(),mesh:Some(m)});
}
fn field(result:Result<shapes.Field,String>)->Result<Output,String> {
    let f=result?;
    return Ok(Output{..empty(),field:Some(f)});
}
fn integer(x:f64)->u32 {return if x==floor(x) {math.unsigned(x)} else {0};}
fn geometry(n:Node,p:Params,src:List<Output>)->Result<Output,String> {
    let color=point(p,"color",mesh.tint());
    if n.op=="geo.box" {return produced(mesh.box(point(p,"center",r.zero()),point(p,"half",rgb(0.5f64)),color));}
    if n.op=="geo.tube" {
        if find(p.vectors,"start")==None||find(p.vectors,"end")==None {return Err("Tube needs start and end");}
        return produced(mesh.tube(point(p,"start",r.zero()),point(p,"end",r.zero()),
            number(p,"radius",0.2f64),integer(number(p,"sides",12f64)),color));
    }
    if n.op=="geo.triangulate" {
        let paths=src.map(fn(v)=>v.path.fold(fn(path)=>path.points,fn(unit)=>[]));
        return produced(mesh.triangulate(n.rings.concat(paths),number(p,"z",0f64),color));
    }
    if n.op=="proc.path" {return path(n,p);}
    if n.op=="geo.extrudeImage"||n.op=="geo.sliceStack" {return rasterMesh(n,p,src);}
    if n.op=="geo.merge" {return merge(n,src);}
    let m=inputMesh(n,src)?;
    if n.op=="geo.scrambleIndices" {return scramble(n,p,m);}
    if n.op=="geo.mesh" {return produced(mesh.indexed(m));}
    if n.op=="geo.transform" {
        let t=pose(p)?;
        return produced(mesh.transform(m,t));
    }
    if n.op=="geo.clip" {
        let cap:Option<r.Point>=if n.cap {Some(point(p,"capColor",mesh.capColor()))} else {None};
        return produced(mesh.clip(m,n.planes,cap));
    }
    if n.op=="geo.measure" {
        let result=mesh.measure(m)?;
        return Ok(Output{..empty(),measurement:Some(result),vectors:ports(result.bounds,"size")});
    }
    return Err(string_concat("Unknown geometry operation: ",n.op));
}
fn primitive(op:String,p:Params)->Result<Output,String> {
    let kind=string(p,"kind","sphere");
    let base=shapes.defaults();
    let radius=if op=="sdf.shape" {base.radius} else {if kind=="capsule" {0.32f64} else {if kind=="cylinder" {0.55f64} else {base.radius}}};
    let o=shapes.Shape{center:point(p,"center",r.zero()),rotation:point(p,"rotation",r.zero()),half:point(p,"half",base.half),
        radius:number(p,"radius",radius),round:number(p,"round",0f64),height:number(p,"length",1f64),
        major:number(p,"major",base.major),minor:number(p,"minor",base.minor)};
    return field(shapes.shape(kind,o));
}
fn combine(op:String,p:Params,src:List<Output>)->Result<Output,String> {
    if op=="sdf.boolean" && length(src)!=2 {return Err("Boolean needs two fields");}
    var fields:List<shapes.Field>=[];
    for row in src {fields=row.field.fold(fn(f)=>fields.concat([f]),fn(unit)=>fields);}
    if length(fields)!=length(src) {return Err("Expected signed field sources");}
    return field(shapes.combineSDF(fields,string(p,"operation","union")));
}
fn surface(f:shapes.Field,p:Params)->Result<Output,String> {
    // p29-sdf-conversion forwards only resolution and maxCells to the marcher.
    let o=shapes.Options{..shapes.options(),resolution:number(p,"resolution",0.12f64),
        maxCells:integer(number(p,"maxCells",30000f64)),color:point(p,"color",mesh.tint())};
    let result=shapes.sdfMesh(f,o)?;
    return Ok(Output{..empty(),mesh:Some(result.mesh),cells:result.sampling.cells});
}
fn query(f:shapes.Field,p:Params,colors:List<Pigment>)->Output {
    let hit=shapes.sample(f,point(p,"position",r.zero()));
    let id=hit.paint.pigment;
    let none:Option<r.Point>=None;
    let color=foldl(colors,none,fn(row)=>fn(c)=>if row.id==id {Some(row.value)} else {c});
    let value=Sample{value:hit.value,objectId:hit.paint.objectId,materialId:hit.paint.materialId,
        color:color.fold(fn(v)=>v,fn(unit)=>rgb(1f64)),hasColor:color!=None};
    return Output{..empty(),sample:Some(value)};
}
fn signed(n:Node,p:Params,src:List<Output>,id:u32,colors:List<Pigment>)->Result<Output,String> {
    if n.op=="sdf.shape"||n.op=="sdf.primitive" {return primitive(n.op,p);}
    if n.op=="sdf.boolean"||n.op=="sdf.combine" {return combine(n.op,p,src);}
    let source=inputField(n,src)?;
    let f=if n.op=="sdf.mesh"||n.op=="sdf.transform"||n.op=="sdf.slices"||n.op=="sdf.voxels" {
        shapes.Field{..source,bounds:n.bounds.fold(fn(b)=>b,fn(unit)=>source.bounds)}
    } else {source};
    if !shapes.domain(f.bounds) {return Err("Expected finite increasing XYZ bounds");}
    if n.op=="sdf.mesh" {return surface(f,p);}
    if n.op=="sdf.voxels" {return voxelOutput(n,p,f);}
    if n.op=="sdf.slices" {return layers(f,p,colors);}
    if n.op=="sdf.bounds" {return Ok(Output{..empty(),vectors:ports(f.bounds,"value")});}
    if n.op=="sdf.sample" {return Ok(query(f,p,colors));}
    if n.op=="sdf.attributes" {
        let color=find(p.vectors,"color");
        if !color.fold(fn(c)=>mesh.color(c),fn(unit)=>true) {return Err("Invalid signed field color");}
        return field(shapes.tagSDF(f,string(p,"objectId",""),string(p,"materialId",""),if color==None {0} else {id+1}));
    }
    if n.op=="sdf.bound" {
        let bounds=n.bounds.fold(fn(b)=>b,fn(unit)=>space.Box{min:point(p,"min",rgb(-1f64)),max:point(p,"max",rgb(1f64))});
        return field(shapes.boundSDF(f,bounds));
    }
    if n.op=="sdf.transform" {
        let t=pose(p)?;
        return field(shapes.transformSDF(f,t));
    }
    if n.op=="sdf.symmetry" {return field(shapes.symmetrySDF(f,string(p,"axis","x"),number(p,"plane",0f64)));}
    if n.op=="sdf.repeat" {
        let count=point(p,"count",r.point(2f64,1f64,1f64));
        return field(shapes.repeatSDF(f,integer(count.x),integer(count.y),integer(count.z),
            point(p,"spacing",rgb(1.5f64)),point(p,"center",r.zero()),string(p,"idPrefix","")));
    }
    return Err(string_concat("Unknown signed field operation: ",n.op));
}

// Resolve literal options first, then specialized typed sockets. A vector
// edge has the same precedence as a typed parameter in the pinned nodes.
fn sampleLink(p:Params,link:Link,hit:Sample)->Result<Params,String> {
    if link.output=="value" {return Ok(Params{..p,numbers:p.numbers.concat([num(link.input,hit.value)])});}
    if link.output=="color" {return Ok(Params{..p,vectors:p.vectors.concat([vec(link.input,hit.color)])});}
    if link.output=="objectId" {return Ok(Params{..p,strings:p.strings.concat([text(link.input,hit.objectId)])});}
    if link.output=="materialId" {return Ok(Params{..p,strings:p.strings.concat([text(link.input,hit.materialId)])});}
    return Err(string_concat("Unknown sample output: ",link.output));
}
fn attach(p:Params,link:Link,out:Output)->Result<Params,String> {
    let port=find(out.vectors,link.output);
    return out.sample.fold(fn(q)=>sampleLink(p,link,q),fn(unit)=>port.fold(
        fn(v)=>Ok(Params{..p,vectors:p.vectors.concat([vec(link.input,v)])}),
        fn(u)=>Err(string_concat("Unknown vector output: ",link.output))));
}
fn bind(n:Node,done:List<Output>)->Result<Params,String> {
    var result:Result<Params,String>=Ok(settings(n));
    var i:u32=0;
    for link in n.links {
        let out=done.at_or(i,empty());
        result=result.fold(fn(p)=>attach(p,link,out),fn(e)=>Err(e));
        i=i+1;
    }
    return result;
}
record Pigment {id:u32,value:r.Point,}
record Results {outputs:List<Output>,colors:List<Pigment>,error:String,}
record Eval {value:Output,colors:List<Pigment>,}
fn special(op:String)->Bool {
    return op=="scene.world"||op=="sectionMeshes.compile"||op=="sectionMeshes.plan"||op=="sectionMeshes.anchor"||
        op=="sdf.facets"||op=="voxels.mesh";
}
pub fn dispatch(n:Node,src:List<Output>,linked:List<Output>,id:u32,colors:List<Pigment>)->Result<Eval,String> {
    let p=bind(n,linked)?;
    // Keep recursive section hashes and field sweeps close to dispatch to
    // leave enough evaluator stack for their inner geometry loops.
    if special(n.op) {
        if n.op=="scene.world" {
            let scene=worldNode(n,p,src)?;
            return Ok(Eval{value:scene,colors:colors});
        }
        if n.op!="sdf.facets"&&n.op!="voxels.mesh" {
            let doc=retainedNode(n,src)?;
            return Ok(Eval{value:doc,colors:colors});
        }
        let b=batch(n,p,src)?;
        let out=publish(n,b,[])?;
        return Ok(Eval{value:out,colors:colors});
    }
    let signedOp=string_find(n.op,"sdf.",0).fold(fn(k)=>k==0,fn(unit)=>false);
    let sceneOp=string_find(n.op,"scene.",0).fold(fn(k)=>k==0,fn(u)=>false);
    let result=if signedOp {fieldNode(n,p,src,id,colors)} else {if sceneOp {resource(n,p,src,id)} else {model(n,p,src)}};
    let value=result?;
    let palette=if n.op=="sdf.attributes" && find(p.vectors,"color")!=None {
        colors.concat([Pigment{id:id+1,value:point(p,"color",rgb(1f64))}])
    } else {colors};
    return Ok(Eval{value:value,colors:palette});
}

// Reuse the graph runtime DFS. Each node closes once, each edge binds
// once, and independent roots are opened in author order.
record Frame {id:u32,slot:u32,}
record Job {node:Node,id:u32,batch:facets.Batch,}
record Walk {job:Option<Job>,root:u32,depth:u32,stack:Map<u32,Frame>,active:Map<u32,Bool>,ready:Map<u32,Bool>,data:Buffer<Output>,colors:List<Pigment>,error:String,}
fn prepareBatch(n:Node,src:List<Output>,linked:List<Output>)->Result<facets.Batch,String> {
    let p=bind(n,linked)?;
    return batch(n,p,src);
}
fn applyPaint(n:Node,b:facets.Batch,values:List<Option<r.Point>>,colors:List<Pigment>)->Result<Eval,String> {
    let out=publish(n,b,values)?;
    return Ok(Eval{value:out,colors:colors});
}
fn close(w:Walk,id:u32,n:Node,active:Bool)->Walk {
    var src:Buffer<Output>=Buffer.empty();
    var linked:Buffer<Output>=Buffer.empty();
    for i in n.sources {src=src.push(w.data.at_or(i,empty()));}
    for port in n.links {linked=linked.push(w.data.at_or(port.node,empty()));}
    let sources=src.freeze();
    let bindings=linked.freeze();
    if active&&(n.op=="sdf.facets"||n.op=="voxels.mesh") {
        let request=prepareBatch(n,sources,bindings);
        let job:Option<Job>=request.fold(fn(b)=>Some(Job{node:n,id:id,batch:b}),fn(e)=>None);
        return Walk{..w,job:job,error:request.fold(fn(b)=>"",fn(e)=>e)};
    }
    let result=dispatch(n,sources,bindings,id,w.colors);
    return commitNode(w,id,result);
}
fn commitNode(w:Walk,id:u32,result:Result<Eval,String>)->Walk {
    let message=result.fold(fn(v)=>"",fn(e)=>e);
    let out=result.fold(fn(v)=>v,fn(e)=>Eval{value:empty(),colors:[]});
    return Walk{..w,job:None,data:w.data.set(id,out.value),colors:out.colors,depth:w.depth-1,active:w.active.set(id,false),
        ready:w.ready.set(id,true),error:message};
}
fn visit(nodes:List<Node>,w:Walk,active:Bool)->Walk {
    let nested=w.depth>0;
    let top=if nested {w.depth-1} else {0};
    let frame=if nested {w.stack.get_or(top,Frame{id:0,slot:0})} else {Frame{id:w.root,slot:0}};
    let n=nodes.at_or(frame.id,node("",[]));
    let size=length(n.sources)+length(n.links);
    let id=if !nested {w.root} else {dependency(n,frame.slot)};
    let step=runtime.graph_walk(w.root,length(nodes),nested,frame.slot,size,true,w.ready.get_or(id,false),w.active.get_or(id,false));
    if step.action=="cycle" {return Walk{..w,error:"Cyclic geometry graph"};}
    if step.action=="close" {return close(w,frame.id,n,active);}
    if step.action=="open" {
        if id>=length(nodes) {return Walk{..w,error:"Missing geometry node"};}
        return Walk{..w,root:step.root,depth:w.depth+1,stack:w.stack.set(w.depth,Frame{id:id,slot:0}),active:w.active.set(id,true)};
    }
    if step.action=="bind" {return Walk{..w,stack:w.stack.set(top,Frame{..frame,slot:step.slot})};}
    return Walk{..w,root:step.root};
}
fn dependency(n:Node,slot:u32)->u32 {
    if slot<length(n.sources) {return n.sources.at_or(slot,0);}
    return n.links.at_or(slot-length(n.sources),Link{node:0,output:"",input:""}).node;
}
fn begin(nodes:List<Node>)->Walk {
    return Walk{job:None,root:0,depth:0,stack:Map.empty(),active:Map.empty(),ready:Map.empty(),data:buffer_fill(length(nodes),empty()),colors:[],error:""};
}
fn steps(nodes:List<Node>)->u32 {return foldl(nodes,length(nodes)*3,fn(n)=>fn(k)=>k+length(n.sources)+length(n.links));}
fn finish(end:Walk)->Results {return Results{outputs:end.data.freeze(),colors:end.colors,error:end.error};}
pub fn run(nodes:List<Node>)->Results {
    let end=repeat_until(steps(nodes),begin(nodes),fn(w)=>w.error!=""||(w.depth==0&&w.root==length(nodes)),fn(i)=>fn(w)=>visit(nodes,w,false));
    return finish(end);
}
fn inputs(job:Option<Job>)->List<facets.Context> {return job.fold(fn(j)=>facets.inputs(j.batch,j.id),fn(u)=>[]);}
fn resume(w:Walk,values:List<Option<r.Point>>)->Walk {
    if w.job==None {return w;}
    let result:Result<Eval,String>=w.job.fold(fn(j)=>applyPaint(j.node,j.batch,values,w.colors),fn(u)=>Err("Missing paint job"));
    let id=w.job.fold(fn(j)=>j.id,fn(u)=>0);
    return commitNode(w,id,result);
}
pub fn runWithMaterials(nodes:List<Node>,color:fn(facets.Context)->Option<r.Point>)->Results {
    var state:Walk=begin(nodes);
    for i in profile.indices(steps(nodes)) {
        if state.error==""&&(state.depth>0||state.root<length(nodes)) {
            let next=visit(nodes,state,true);
            let values=inputs(next.job).map(fn(v)=>color(v));
            state=resume(next,values);
        }
    }
    return finish(state);
}
pub fn output(results:Results,id:u32)->Output {return results.outputs.at_or(id,empty());}

fn optional(p:Params,key:String)->Option<u32> {
    let none:Option<u32>=None;
    return foldl(p.numbers,none,fn(v)=>fn(old)=>if v.key==key {Some(integer(v.value))} else {old});
}
fn path(n:Node,p:Params)->Result<Output,String> {
    let cfg=mesh.PathOptions{closed:n.closed,mode:string(p,"mode","spline"),steps:integer(number(p,"steps",8f64)),
        samples:optional(p,"samples")};
    let value=mesh.path(n.points,cfg)?;
    return Ok(Output{..empty(),path:Some(value)});
}
fn scramble(n:Node,p:Params,m:mesh.Mesh)->Result<Output,String> {
    let seed=number(p,"seed",0f64);
    let limit=number(p,"maxFaces",128f64);
    if limit<0f64||limit>4096f64||limit!=floor(limit)||!is_finite(seed)||seed!=trunc(seed)||math.abs(seed)>9007199254740991f64 {
        return Err("Mesh scramble needs a bounded face count, amount and maximum displacement");
    }
    let word=seed-floor(seed/4294967296f64)*4294967296f64;
    let cfg=mesh.Limits{maxFaces:integer(limit),amount:number(p,"amount",0.12f64),
        lo:number(p,"minDisplacement",0f64),hi:number(p,"maxDisplacement",0f64),seed:math.unsigned(word),bounds:n.bounds};
    let value=mesh.scrambleIndices(m,cfg,n.selection)?;
    return Ok(Output{..empty(),mesh:Some(value.value),scramble:Some(value.report)});
}
fn layers(f:shapes.Field,p:Params,colors:List<Pigment>)->Result<Output,String> {
    let o=raster.SliceOptions{width:integer(number(p,"width",32f64)),height:integer(number(p,"height",32f64)),
        count:integer(number(p,"count",20f64)),axis:string(p,"axis","z"),level:number(p,"level",0f64),
        color:point(p,"color",mesh.tint())};
    let stack=raster.sdfSlices(f,colors.map(fn(c)=>core.Swatch{id:c.id,rgb:c.value}),o)?;
    return Ok(Output{..empty(),layers:Some(stack)});
}
fn layerImages(stack:raster.Slices,port:String)->List<raster.Image> {
    if port=="objectId" {return stack.objectId;}
    if port=="materialId" {return stack.materialId;}
    return if port=="value" {stack.value} else {[]};
}
fn rasterOptions(p:Params,base:raster.Options)->raster.Options {
    let pixel=number(p,"pixelSize",base.step.x);
    let def=if optional(p,"pixelSize")!=None {rgb(pixel)} else {base.step};
    let size=point(p,"pixelSize",def);
    let spacing=if find(p.vectors,"pixelSize")!=None||optional(p,"pixelSize")!=None {size.x} else {base.step.z};
    return raster.Options{step:r.point(size.x,size.y,number(p,"spacing",spacing)),center:point(p,"center",base.center),
        axis:string(p,"axis",base.axis),threshold:integer(number(p,"alphaThreshold",128f64)),
        channel:string(p,"channel","alpha"),index:optional(p,"channel"),edge:find(p.vectors,"edgeColor"),front:base.front};
}
fn rasterMesh(n:Node,p:Params,src:List<Output>)->Result<Output,String> {
    if length(src)>1 {return Err("Expected one slice stack");}
    let stack=src.at_or(0,empty()).layers;
    let frame=src.at_or(0,empty()).frame;
    if frame!=None&&n.sourcePort!="value" {return Err("Expected a rendered image");}
    if length(src)>0&&stack==None&&frame==None {return Err("Expected a slice stack");}
    let channel=number(p,"channel",0f64);
    if channel<0f64||channel>3f64||channel!=floor(channel) {return Err("Invalid raster channel index");}
    let images=stack.fold(fn(s)=>layerImages(s,n.sourcePort),fn(unit)=>frame.fold(fn(f)=>[f.value],fn(u)=>n.images));
    let base=if n.useLayout {stack.fold(fn(s)=>raster.aligned(s.layout),fn(unit)=>raster.options())} else {raster.options()};
    let o=rasterOptions(p,base);
    if n.op=="geo.extrudeImage" && length(images)!=1 {return Err("Image extrusion requires a single raster");}
    let raw=if n.op=="geo.extrudeImage" {
        raster.extrudeImage(images.at_or(0,raster.Image{width:0,height:0,channels:0,data:[]}),number(p,"depth",0.24f64),o)
    } else {raster.sliceStack(images,o)};
    let result=raw?;
    return Ok(Output{..empty(),mesh:Some(result.value),front:result.front,volume:Some(result.report),bounds:Some(result.bounds)});
}

fn merge(n:Node,src:List<Output>)->Result<Output,String> {
    if n.sourcePort!="value"&&n.sourcePort!="front"&&n.sourcePort!="mesh" {return Err("Unknown mesh output");}
    if n.sourcePort=="mesh"&&!foldl(src,true,fn(v)=>fn(ok)=>ok&&v.facets!=None) {return Err("Expected facet sources");}
    let ports=src.map(fn(v)=>if n.sourcePort=="front" {v.front} else {v.mesh});
    if !foldl(ports,true,fn(v)=>fn(ok)=>ok&&v!=None) {return Err("Expected mesh sources");}
    let ms=ports.map(fn(v)=>v.fold(fn(m)=>m,fn(unit)=>mesh.source([],[])));
    return produced(mesh.merge(ms));
}

fn sampling(p:Params,voxel:Bool)->facets.Sampling {
    let base=facets.sampling(voxel);
    return facets.Sampling{size:point(p,"size",rgb(number(p,"size",base.size.x))),orientation:point(p,"orientation",r.zero()),
        origin:find(p.vectors,"origin"),iso:number(p,"iso",0f64),maxCells:integer(number(p,"maxCells",f64_from_u32(base.maxCells))),
        maxSamples:integer(number(p,"maxSamples",f64_from_u32(base.maxSamples)))};
}
fn paint(n:Node,p:Params,voxel:Bool)->Result<facets.Paint,String> {
    let base=facets.paint();
    let seed=number(p,"seed",1f64);
    if seed<0f64||seed>4294967295f64||seed!=floor(seed) {return Err("Invalid paint seed");}
    let palette=if length(n.palette)>0 {n.palette} else {base.palette};
    return Ok(facets.Paint{palette:find(p.vectors,"color").fold(fn(c)=>[c],fn(unit)=>palette),
        grouping:string(p,"grouping",if voxel {"block"} else {"normal"}),normalAngle:number(p,"normalAngle",base.normalAngle),
        groupSize:number(p,"groupSize",base.groupSize),seed:integer(seed),variation:number(p,"variation",0f64)});
}
fn voxelOutput(n:Node,p:Params,f:shapes.Field)->Result<Output,String> {
    let axis=number(p,"axis",1f64);
    if axis<0f64||axis>2f64||axis!=floor(axis) {return Err("Invalid voxel axis");}
    let o=facets.Blocks{sampling:sampling(p,true),mode:string(p,"mode","cubes"),axis:integer(axis),
        side:number(p,"side",1f64),thickness:number(p,"thickness",0.12f64),closed:n.closed,gap:number(p,"gap",0f64),
        maxBlocks:integer(number(p,"maxBlocks",30000f64)),maxFaces:integer(number(p,"maxFaces",180000f64))};
    let v=facets.voxels(f,o)?;
    return Ok(Output{..empty(),cells:v.cells,bounds:v.bounds,voxels:Some(v)});
}
fn voxelBatch(n:Node,p:Params,src:List<Output>)->Result<facets.Batch,String> {
    if length(src)!=1||n.sourcePort!="value" {return Err("Expected one voxel source");}
    let colors=paint(n,p,true)?;
    return src.at_or(0,empty()).voxels.fold(fn(v)=>facets.voxelBatch(v,colors),fn(unit)=>Err("Expected a voxel surface"));
}
fn batch(n:Node,p:Params,src:List<Output>)->Result<facets.Batch,String> {
    if n.op=="voxels.mesh" {return voxelBatch(n,p,src);}
    let field=inputField(n,src)?;
    let f=shapes.Field{..field,bounds:n.bounds.fold(fn(b)=>b,fn(u)=>field.bounds)};
    let count=number(p,"refine",2f64);
    if count<0f64||count>8f64||count!=floor(count) {return Err("Invalid facet refinement");}
    let o=facets.Options{sampling:sampling(p,false),method:string(p,"method","dualContour"),refine:integer(count),
        maxFacets:integer(number(p,"maxFacets",50000f64)),maxVertices:integer(number(p,"maxVertices",100000f64))};
    let colors=paint(n,p,false)?;
    let plan=facets.facets(f,o)?;
    return facets.facetBatch(plan,colors);
}
fn publish(n:Node,b:facets.Batch,colors:List<Option<r.Point>>)->Result<Output,String> {
    let m=facets.resolve(b,colors)?;
    if n.op=="voxels.mesh" {return Ok(Output{..empty(),mesh:Some(m)});}
    let plan=b.plan;
    return Ok(Output{..empty(),cells:plan.cells,bounds:plan.bounds,facets:Some(plan),mesh:Some(m)});
}

fn renderOptions(p:Params,base:trace.Options)->Result<trace.Options,String> {
    let shades=number(p,"shades",f64_from_u32(base.shades));
    if shades<0f64||shades>256f64||shades!=floor(shades) {return Err("Invalid shade count");}
    let o=trace.Options{..base,width:integer(number(p,"width",f64_from_u32(base.width))),height:integer(number(p,"height",f64_from_u32(base.height))),
        color:point(p,"color",base.color),background:point(p,"background",base.background),steps:integer(number(p,"steps",f64_from_u32(base.steps))),
        stepScale:number(p,"stepScale",base.stepScale),shades:integer(shades),
        epsilon:foldl(p.numbers,base.epsilon,fn(v)=>fn(old)=>if v.key=="epsilon" {Some(v.value)} else {old})};
    let solver=string(p,"raySolver",if base.intervals {"intervals"} else {"march"});
    if solver!="march"&&solver!="intervals" {return Err("Unknown signed-field ray solver");}
    return Ok(trace.Options{..o,intervals:solver=="intervals"});

}

// The pin exposes these section generators on P.sectionMeshes separately
// from the stock geometry nodes. In Ink their triangulated outputs use
// the same mesh sockets as geo.* and their sweep accepts proc.path.
fn model(n:Node,p:Params,src:List<Output>)->Result<Output,String> {
    if n.op=="geometry.sampledSDF" {
        return n.lattice.fold(fn(f)=>Ok(Output{..empty(),lattice:Some(f),bounds:Some(space.box(f.grid.lo,f.grid.hi))}),
            fn(u)=>Err("Expected a sampled SDF"));
    }
    if n.op=="sectionMeshes.sweep"||n.op=="sectionMeshes.loft"||n.op=="sectionMeshes.revolve" {
        return sectionMesh(n,p,src);
    }
    return geometry(n,p,src);
}
fn sectionMesh(n:Node,p:Params,src:List<Output>)->Result<Output,String> {
    let loft=n.op=="sectionMeshes.loft";
    let o=n.section.fold(fn(v)=>v,fn(u)=>if loft {sections.loftDefaults()} else {sections.defaults()});
    let sides=number(p,"sides",f64_from_u32(o.sides));
    if sides<0f64||sides>128f64||sides!=floor(sides) {return Err("Invalid section sampling");}
    let opts=sections.Options{..o,sides:integer(sides)};
    if n.op=="sectionMeshes.sweep" {
        if length(src)!=1 {return Err("Expected a spatial path");}
        return src.at_or(0,empty()).path.fold(fn(q)=>produced(sections.sweep(q,opts)),fn(unit)=>Err("Expected a spatial path"));
    }
    if length(src)!=0 {return Err("Expected authored section contours");}
    if loft {
        let t=pose(p)?;
        return produced(sections.loft(n.loft,Some(t),opts));
    }
    return produced(sections.revolve(n.outline,point(p,"origin",r.zero()),opts));
}

// Resource sockets are ordered after the field. The light list retains
// author order, including when camera and light nodes are forward references.
fn resource(n:Node,p:Params,src:List<Output>,id:u32)->Result<Output,String> {
    if n.op=="scene.object" {return objectNode(n,p,src,id);}
    if n.op=="scene.cameraTrack" {return cameraTrack(n,p);}
    if n.op=="scene.camera" {return camera(p);}
    if n.op=="scene.light" {return light(p,id);}
    return Err("Unknown scene operation");
}
fn numeric(p:Params,name:String)->Option<f64> {
    let none:Option<f64>=None;
    return foldl(p.numbers,none,fn(v)=>fn(old)=>if v.key==name {Some(v.value)} else {old});
}
fn flag(p:Params,name:String,base:Bool)->Bool {return number(p,name,if base {1f64} else {0f64})==1f64;}
fn positive(v:f64)->Bool {return is_finite(v)&&v>0f64;}
fn lensAngle(p:Params,height:f64)->Result<f64,String> {
    let standard=trace.options().camera.fov;
    let length=numeric(p,"focalLength");
    let fov=numeric(p,"fov");
    let mm=length.fold(fn(n)=>n,fn(u)=>12f64/trig.tan(standard/2f64));
    if !positive(mm)||!positive(height) {return Err("Expected positive focal length and sensor height");}
    let angle=lens.frameAngle(height/2f64/mm);
    let degrees=fov.fold(fn(v)=>v,fn(u)=>if length==None&&numeric(p,"sensorHeight")==None {standard} else {angle});
    if !(degrees>0f64&&degrees<r.pi())||(length!=None&&math.abs(degrees-angle)>=1e-10f64) {return Err("Choose field of view or focal length");}
    return Ok(if length!=None {angle} else {degrees});
}
fn camera(p:Params)->Result<Output,String> {
    let projection=string(p,"projection","perspective");
    if projection!="perspective"&&projection!="orthographic" {return Err("Unknown camera projection");}
    let height=number(p,"sensorHeight",24f64);
    let angle=lensAngle(p,height)?;
    let focus=numeric(p,"focusDistance");
    let d=number(p,"dist",12f64);
    if !positive(d)||!focus.fold(fn(x)=>positive(x),fn(u)=>true) {return Err("Expected positive camera distances");}
    let at=point(p,"target",r.zero());
    let aim=find(p.vectors,"composition").map(fn(v)=>lens.Pair{x:v.x,y:v.y});
    let yaw=number(p,"yaw",0f64);
    let pitch=number(p,"pitch",0f64);
    if !is_finite(yaw+pitch)||!mesh.vector(at)||!aim.fold(fn(v)=>lens.normalized(v.x)&&lens.normalized(v.y),fn(u)=>true) {return Err("Invalid camera framing");}
    let cam=trace.Camera{target:Some(at),dist:Some(d),yaw:yaw,pitch:pitch,fov:angle,composition:aim,
        ortho:flag(p,"ortho",projection=="orthographic"),pose:None};
    return Ok(Output{..empty(),camera:Some(Camera{view:cam,sensorHeight:height,focalLength:height/2f64/trig.tan(angle/2f64),focusDistance:focus})});
}
fn light(p:Params,index:u32)->Result<Output,String> {
    let kind=string(p,"kind","sun");
    let id=string(p,"id",mesh.text(f64_from_u32(index)));
    if id=="" {return Err("Lights need a name");}
    if kind!="sun" {return emitter(p,id,kind);}
    let base=trace.options().sun;
    let direction=point(p,"direction",base.direction);
    let ambient=number(p,"ambient",base.ambient);
    let gain=number(p,"intensity",base.intensity);
    if !mesh.vector(direction)||math.len(direction)<1e-8f64||!lens.interval(ambient,ambient,0f64,4f64)||!lens.interval(gain,gain,0f64,4f64) {
        return Err("Invalid directional light settings");
    }
    let sun=trace.Sun{direction:math.unit(direction),ambient:ambient,intensity:gain,shadows:flag(p,"shadows",true)};
    return Ok(Output{..empty(),light:Some(Light{id:id,kind:kind,sun:Some(sun),local:None})});
}
fn emitter(p:Params,id:String,kind:String)->Result<Output,String> {
    if kind!="rectangle"&&kind!="disk"&&kind!="line"&&kind!="point" {return Err("Unknown graph light kind");}
    let defaults=core.lightDefaults(kind);
    let line=defaults.shape=="line";
    let size=point(p,"size",r.point(defaults.size.at_or(0,0f64),defaults.size.at_or(1,0f64),0f64));
    let samples=number(p,"sampleGrid",if defaults.point {1f64} else {4f64});
    if !lens.interval(size.x,size.x,0.001f64,1000f64)||!lens.interval(size.y,size.y,0.001f64,1000f64)||(line&&size.x<size.y)||
        samples<1f64||samples>8f64||floor(samples)!=samples {return Err("Invalid area light sampling");}
    let normal=point(p,"normal",r.point(0f64,0f64,1f64));
    let up=find(p.vectors,"up");
    if !mesh.vector(normal)||math.len(normal)<1e-8f64||!up.fold(fn(v)=>math.len(r.cross(v,math.unit(normal)))>=1e-8f64,fn(u)=>true) {
        return Err("Invalid light orientation");
    }
    let l=trace.Light{at:point(p,"at",r.point(0f64,2f64,3f64)),normal:math.unit(normal),line:line,twoSided:flag(p,"twoSided",line),
        radius:number(p,"radius",6f64),intensity:number(p,"intensity",2f64),shadows:flag(p,"shadows",true),
        rgb:point(p,"color",math.divide(r.point(255f64,242f64,221f64),255f64))};
    if !trace.validLight(l)||l.radius<0.001f64||l.radius>1000f64||l.intensity>64f64 {return Err("Invalid area light settings");}
    return Ok(Output{..empty(),light:Some(Light{id:id,kind:kind,sun:None,local:Some(l)})});
}
fn resources(src:List<Output>,base:trace.Options)->Result<trace.Options,String> {
    var camera:Option<Camera>=None;
    var sun:Option<trace.Sun>=None;
    var lamps:List<trace.Light>=[];
    var names:List<String>=[];
    var bad:Bool=false;
    for row in src {
        if row.camera!=None {bad=bad||camera!=None;camera=row.camera;}
        if row.light!=None {
            let l=row.light.fold(fn(v)=>v,fn(u)=>Light{id:"",kind:"",sun:None,local:None});
            bad=bad||(l.sun!=None&&sun!=None)||foldl(names,false,fn(name)=>fn(found)=>found||name==l.id);
            names=names.concat([l.id]);
            if l.sun!=None {sun=l.sun;}
            lamps=l.local.fold(fn(v)=>lamps.concat([v]),fn(u)=>lamps);
        }
        if row.light==None&&row.camera==None {bad=true;}
    }
    if bad||length(names)>17||length(lamps)>16 {return Err("Expected one camera, one sun and uniquely named lights");}
    return Ok(trace.Options{..base,camera:camera.fold(fn(c)=>c.view,fn(u)=>base.camera),sun:sun.fold(fn(s)=>s,fn(u)=>base.sun),
        locals:if length(names)==0 {base.locals} else {lamps}});
}
fn fieldNode(n:Node,p:Params,src:List<Output>,id:u32,colors:List<Pigment>)->Result<Output,String> {
    let source=src.at_or(0,empty());
    if n.op=="sdf.render" {
        let base=resources(src.drop(1),n.render.fold(fn(o)=>o,fn(u)=>trace.options()))?;
        let o=renderOptions(p,base)?;
        let palette=colors.map(fn(v)=>core.Swatch{id:v.id,rgb:v.value});
        let result=source.lattice.fold(fn(v)=>trace.renderSampled(v,n.bounds,o),fn(u)=>drawField(n,src.take(1),o,palette));
        let frame=result?;
        return Ok(Output{..empty(),frame:Some(frame)});
    }
    if n.op=="sdf.sample"&&source.lattice!=None&&length(src)==1 {
        let v=source.lattice.fold(fn(f)=>sampled.sample(f,point(p,"position",r.zero())),fn(u)=>0f64);
        return Ok(Output{..empty(),sample:Some(Sample{value:v,objectId:"",materialId:"",color:rgb(1f64),hasColor:false})});
    }
    return signed(n,p,src,id,colors);
}
fn drawField(n:Node,src:List<Output>,o:trace.Options,palette:List<core.Swatch>)->Result<trace.Frame,String> {
    let f=inputField(n,src)?;
    return trace.render(shapes.Field{..f,bounds:n.bounds.fold(fn(v)=>v,fn(u)=>f.bounds)},o,palette);
}

fn document(doc:rev.Document,patch:Option<rev.Patch>)->Result<Output,String> {
    let m=sections.triangulate(doc.cage)?;
    return Ok(Output{..empty(),document:Some(doc),mesh:Some(m),patch:patch});
}
fn retainedNode(n:Node,src:List<Output>)->Result<Output,String> {
    if n.op=="sectionMeshes.compile" {
        if length(src)!=0 {return Err("Expected an authored section source");}
        let result=n.retained.fold(fn(v)=>rev.compile(v),fn(u)=>Err("Missing section source"));
        let doc=result?;
        return document(doc,None);
    }
    if length(src)!=1 {return Err("Expected a retained section document");}
    let result:Result<rev.Document,String>=src.at_or(0,empty()).document.fold(fn(v)=>Ok(v),fn(u)=>Err("Missing section document"));
    let doc=result?;
    if n.op=="sectionMeshes.plan" {
        let changed=n.edit.fold(fn(v)=>rev.plan(doc,v),fn(u)=>Err("Missing section request"));
        let patch=changed?;
        return document(patch.document,Some(patch));
    }
    let found=n.location.fold(fn(a)=>rev.anchor(doc,a),fn(u)=>Err("Missing attachment location"));
    let a=found?;
    return Ok(Output{..empty(),anchor:Some(a),vectors:[vec("p",a.point)]});
}

fn objectNode(n:Node,p:Params,src:List<Output>,id:u32)->Result<Output,String> {
    let m=inputMesh(n,src)?;
    let name=string(p,"id",mesh.text(f64_from_u32(id)));
    let o=world.Settings{id:name,material:string(p,"material",name),resolution:number(p,"resolution",0.075f64),
        cells:integer(number(p,"cells",52f64)),thickness:numeric(p,"thickness"),emissive:flag(p,"emissive",false),facets:flag(p,"facets",false)};
    let obj=world.object(m,o,find(p.vectors,"color"))?;
    return Ok(Output{..empty(),object:Some(obj)});
}
fn worldNode(n:Node,p:Params,src:List<Output>)->Result<Output,String> {
    var objects:List<world.Object>=[];
    var descriptors:List<Output>=[];
    var cam:Option<trace.Camera>=None;
    for row in src {
        if row.object==None {descriptors=descriptors.concat([row]);}
        objects=row.object.fold(fn(o)=>objects.concat([o]),fn(u)=>objects);
        cam=row.camera.fold(fn(c)=>Some(c.view),fn(u)=>cam);
    }
    let lights=resources(descriptors,trace.options())?;
    let seed=number(p,"seed",0f64);
    if !is_finite(seed)||floor(seed)!=seed||math.abs(seed)>9007199254740991f64 {return Err("Expected a finite scene seed");}
    let style=world.Style{sky:number(p,"sky",0.24f64),strength:number(p,"sunStrength",0.63f64),seed:math.unsigned(seed-floor(seed/4294967296f64)*4294967296f64),palette:n.palette,
        ambient:number(p,"ambient",0.38f64),direction:point(p,"direction",r.point(-0.58f64,0.8f64,0.42f64)),
        background:point(p,"background",math.divide(r.point(23f64,29f64,48f64),255f64))};
    let result=world.assemble(objects,style,lights,cam,n.attachments)?;
    return Ok(Output{..empty(),world:Some(result),bounds:Some(result.bounds)});
}

fn cameraTrack(n:Node,p:Params)->Result<Output,String> {
    let definition=n.track.fold(fn(d)=>shots.compile(d),fn(u)=>Err("Expected camera track definition"));
    let compiled=definition?;
    let channels=n.channels.fold(fn(v)=>v,fn(u)=>shots.channels());
    let target=find(p.vectors,"target").fold(fn(q)=>shots.Channels{..channels,target:Some(q)},fn(u)=>channels);
    let result=shots.sampleWith(compiled,number(p,"time",0f64),string(p,"shot",""),target)?;
    let v=result.camera;
    let view=trace.Camera{target:Some(v.target),dist:Some(v.dist),pitch:v.pitch,yaw:v.yaw,fov:v.fov,pose:None,
        composition:Some(lens.Pair{x:v.cx,y:v.cy}),ortho:v.incoming};
    let cam=Camera{view:view,sensorHeight:v.sensorHeight,focalLength:v.sensorHeight/2f64/trig.tan(v.fov/2f64),focusDistance:Some(v.focusDistance)};
    return Ok(Output{..empty(),track:Some(result),camera:Some(cam)});
}
