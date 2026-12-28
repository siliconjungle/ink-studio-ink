module Studio.SceneGraphTests;
import "../src/geometry_profile.ink" as p;
import "../src/scene_sections.ink" as sections;
import "../src/portscene_services.ink" as services;
import "../src/geometry_math.ink" as math;
import "../src/scene_graph.ink" as g;
import "../src/geometry_planes.ink" as planes;
import "../src/rig.ink" as r;
import "../src/scene_raster.ink" as raster;
import "../src/geometry_spatial.ink" as space;

// KIT.procedural.sceneGraph.operations from ee23e527e767bd90a47edc8a817c6774dbfd7a83.
// Each node was specialized with its supplied params before filling defaults.
fn primitive(kind:String)->g.Node {
    return g.Node{..g.node("sdf.primitive",[]),params:g.Params{..g.params(),strings:[g.text("kind",kind)]}};
}
fn program()->List<g.Node> {
    let cut=g.Node{..g.node("sdf.boolean",[0,1]),params:g.Params{..g.params(),strings:[g.text("operation","subtract")]}};
    let sample=g.Node{..g.node("sdf.sample",[2]),params:g.Params{..g.params(),vectors:[g.vec("position",r.point(0.34f64,0f64,0f64))]}};
    let shape=g.Node{..g.node("sdf.mesh",[2]),options:g.Params{..g.params(),numbers:[g.num("resolution",0.32f64),g.num("edgeRefinements",4f64)]}};
    let poly=g.Node{..g.node("geo.triangulate",[]),rings:[[[0f64,0f64],[1f64,0f64],[1f64,1f64],[0f64,1f64]]]};
    let opt=g.Params{..g.params(),vectors:[g.vec("position",r.point(0f64,0f64,4f64)),g.vec("scale",r.point(4f64,4f64,4f64))]};
    let moved=g.Node{..g.node("geo.transform",[6]),options:opt,params:g.Params{..g.params(),vectors:[g.vec("scale",r.point(-1f64,1f64,1f64))]}};
    return [primitive("cylinder"),primitive("capsule"),cut,g.node("sdf.bounds",[2]),sample,shape,poly,moved,
        g.node("geo.merge",[5,7]),g.node("geo.measure",[8])];
}
fn hash(values:List<u32>)->u32 {
    let seed:u32=2166136261;
    return foldl(values,seed,fn(x)=>fn(h)=>(h^x)*16777619);
}
fn digest(values:List<f64>)->u32 {return hash(values.map(fn(x)=>f32_bits(f32_from_f64(x))));}
fn result(data:g.Results)->Bool {
    let body=g.output(data,5);
    let all=g.output(data,8);
    let report=g.output(data,9);
    return body.cells==64 && body.mesh.fold(fn(q)=>digest(q.pos)==3456131017 && hash(q.tri)==2504614589,fn(unit)=>false) &&
        all.mesh.fold(fn(q)=>digest(q.pos)==820397433 && hash(q.tri)==2264969343 && hash(q.tmat)==2701942135,fn(unit)=>false) &&
        report.measurement.fold(fn(v)=>v.vertices==156 && v.triangles==290 && v.materialCount==2,fn(unit)=>false) &&
        g.find(report.vectors,"center")==Some(r.point(-0.22659099102020264f64,0.25127190351486206f64,1.7265909910202026f64)) &&
        g.find(g.output(data,3).vectors,"value")==Some(r.point(1.1022f64,1.002f64,1.1022f64)) &&
        g.output(data,4).sample.fold(fn(q)=>q.value== -0.020000000000000018f64&&!q.hasColor,fn(unit)=>false);
}
fn test_mixed_mesh_field_nodes()->Bool {return result(g.run(program()));}

fn painted()->List<g.Node> {
    let capsule=g.Node{..primitive("capsule"),op:"sdf.shape"};
    let opt=g.Params{..g.params(),vectors:[g.vec("scale",r.point(1f64,2f64,1f64)),g.vec("position",r.point(5f64,0f64,0f64))]};
    let moved=g.Node{..g.node("sdf.transform",[0]),options:opt,params:g.Params{..g.params(),vectors:[g.vec("position",r.point(1f64,0f64,0f64))]}};
    let labels=g.Params{..g.params(),vectors:[g.vec("color",r.point(0.5f64,0.25f64,0.125f64))],
        strings:[g.text("objectId","root"),g.text("materialId","clay")]};
    let paint=g.Node{..g.node("sdf.attributes",[1]),params:labels};
    let copies=g.Node{..g.node("sdf.repeat",[2]),params:g.Params{..g.params(),strings:[g.text("idPrefix","pair")]}};
    let probe=g.Node{..g.node("sdf.sample",[4]),params:g.Params{..g.params(),vectors:[g.vec("position",r.point(1.75f64,0f64,0f64))]}};
    return [capsule,moved,paint,copies,g.node("sdf.combine",[3]),probe,g.node("sdf.bounds",[4])];
}
fn test_shape_defaults_repeat_and_pigment()->Bool {
    let data=g.run(painted());
    return data.error=="" && g.find(g.output(data,6).vectors,"value")==Some(r.point(2.9028f64,4.8096f64,1.4027999999999998f64)) &&
        g.output(data,5).sample.fold(fn(q)=>q.hasColor && q.objectId=="pair/1/0/0" && q.materialId=="clay" &&
            q.color==r.point(0.5f64,0.25f64,0.125f64) && q.value== -0.6999999999999975f64,fn(unit)=>false);
}
fn test_forward_ports_and_shared_measurement()->Bool {
    let links=[g.Link{node:2,output:"min",input:"start"},g.Link{node:2,output:"max",input:"end"}];
    let pipe=g.Node{..g.node("geo.tube",[]),links:links,params:g.Params{..g.params(),numbers:[g.num("radius",0.125f64),g.num("sides",4f64)]}};
    let block=g.Node{..g.node("geo.box",[]),params:g.Params{..g.params(),vectors:[g.vec("center",r.point(1f64,2f64,3f64))]}};
    let cut=g.Node{..g.node("geo.clip",[1]),cap:true,planes:[planes.Plane{normal:r.point(0f64,0f64,1f64),offset:3f64,id:0}]};
    let data=g.run([cut,pipe,g.node("geo.measure",[3]),block,g.node("geo.mesh",[0])]);
    return data.error=="" && g.output(data,1).mesh.fold(fn(q)=>digest(q.pos)==1870461614 && hash(q.tri)==455160457,fn(unit)=>false) &&
        g.output(data,4).mesh.fold(fn(q)=>digest(q.pos)==4172836067 && hash(q.tri)==204529858 &&
            hash(q.tmat)==1118802053 && digest(q.normals)==3217709064 && digest(q.uvs)==3615420909,fn(unit)=>false);
}
fn test_graph_rejects_cycles_bad_ids_and_wrong_port_types()->Bool {
    return g.run([g.node("geo.merge",[1]),g.node("geo.merge",[0])]).error=="Cyclic geometry graph" &&
        g.run([g.node("geo.mesh",[1])]).error=="Missing geometry node" &&
        g.run([g.node("geo.box",[]),g.node("sdf.mesh",[0])]).error=="Expected a signed field source";
}

fn test_specialized_bounds_and_explicit_sampling_domain()->Bool {
    let b=space.Box{min:r.point(-1f64,-1f64,-1f64),max:r.point(1f64,1f64,1f64)};
    let pair=g.Node{..g.node("sdf.symmetry",[0]),params:g.Params{..g.params(),numbers:[g.num("plane",1f64)]}};
    let bound=g.Node{..g.node("sdf.bound",[1]),bounds:Some(b)};
    let clipped=g.Node{..g.node("sdf.mesh",[2]),options:g.Params{..g.params(),numbers:[g.num("resolution",1f64)]}};
    let direct=g.Node{..clipped,sources:[1],bounds:Some(b)};
    let result=g.run([primitive("sphere"),pair,bound,clipped,direct,g.node("sdf.bounds",[1])]);
    let output=g.output(result,3);
    return result.error=="" && g.find(g.output(result,5).vectors,"center")==Some(r.point(1f64,0f64,0f64)) &&
        output.mesh==g.output(result,4).mesh && output.mesh.fold(fn(q)=>digest(q.pos)==983206203 && hash(q.tri)==4217146017,fn(unit)=>false);
}

fn test_proc_path_to_polygon()->Bool {
    let params=g.Params{..g.params(),numbers:[g.num("steps",3f64),g.num("samples",8f64)]};
    let source=g.Node{..g.node("proc.path",[]),closed:true,options:params,points:[[0f64,0f64],[3f64,0f64],[3f64,2f64],[0f64,2f64]]};
    let state=g.run([source,g.node("geo.triangulate",[0])]);
    return state.error=="" && g.output(state,1).mesh.fold(fn(q)=>digest(q.pos)==3295588730 && hash(q.tri)==942746493,fn(unit)=>false);
}
fn test_sdf_slices_to_stack()->Bool {
    let shape=g.Node{..primitive("cylinder"),options:g.Params{..g.params(),numbers:[g.num("radius",0.6f64)]}};
    let tags=g.Params{..g.params(),vectors:[g.vec("color",r.point(0.2f64,0.4f64,0.6f64))],
        strings:[g.text("objectId","body"),g.text("materialId","blue")]};
    let layer=g.Params{..g.params(),numbers:[g.num("width",4f64),g.num("height",4f64),g.num("count",2f64)],strings:[g.text("axis","y")]};
    let state=g.run([shape,g.Node{..g.node("sdf.attributes",[0]),params:tags},g.Node{..g.node("sdf.slices",[1]),options:layer},
        g.Node{..g.node("geo.sliceStack",[2]),useLayout:true},g.node("geo.measure",[3])]);
    let output=g.output(state,3);
    return state.error=="" && output.volume.fold(fn(q)=>q.solid==24 && q.axis=="y",fn(unit)=>false) &&
        output.mesh.fold(fn(q)=>digest(q.pos)==2141491 && hash(q.tri)==2227806605 && digest(q.uvs)==1729695701,fn(unit)=>false);
}
fn test_extrusion_front_socket()->Bool {
    let img=raster.Image{width:2,height:2,channels:4,data:[255f64,0f64,0f64,255f64,0f64,0f64,0f64,127f64,
        0f64,0f64,0f64,0f64,0f64,128f64,255f64,128f64]};
    let opt=g.Params{..g.params(),numbers:[g.num("depth",0.3f64)],vectors:[g.vec("pixelSize",r.point(0.5f64,0.75f64,0f64)),
        g.vec("edgeColor",r.point(0.1f64,0.2f64,0.3f64))]};
    let state=g.run([g.Node{..g.node("geo.extrudeImage",[]),images:[img],options:opt},g.Node{..g.node("geo.mesh",[0]),sourcePort:"front"}]);
    return state.error=="" && g.output(state,1).mesh.fold(fn(q)=>digest(q.pos)==3796714309 && hash(q.tmat)==3964367191,fn(unit)=>false);
}
fn test_seeded_scramble_in_graph()->Bool {
    let opt=g.Params{..g.params(),numbers:[g.num("seed",17f64),g.num("maxDisplacement",1.2f64),g.num("amount",0.5f64),g.num("maxFaces",4f64)]};
    let state=g.run([g.node("geo.box",[]),g.Node{..g.node("geo.scrambleIndices",[0]),options:opt}]);
    return state.error=="" && g.output(state,1).scramble.fold(fn(q)=>q.changedFaces==4 && hash(q.indices)==1045596611,fn(unit)=>false);
}

fn test_field_distance_and_pigment_links()->Bool {
    let attrs=g.Params{..g.params(),vectors:[g.vec("color",r.point(0.125f64,0.25f64,0.5f64))],
        strings:[g.text("objectId","tip"),g.text("materialId","blue")]};
    let at=g.Params{..g.params(),vectors:[g.vec("position",r.point(1.25f64,0f64,0f64))]};
    let ends=g.Params{..g.params(),vectors:[g.vec("start",r.zero()),g.vec("end",r.point(0f64,1f64,0f64))]};
    let tube=g.Node{..g.node("geo.tube",[]),params:ends,links:[g.Link{node:2,output:"value",input:"radius"}]};
    let copy=g.Node{..g.node("sdf.attributes",[0]),links:[g.Link{node:2,output:"color",input:"color"},
        g.Link{node:2,output:"objectId",input:"objectId"},g.Link{node:2,output:"materialId",input:"materialId"}]};
    let state=g.run([primitive("sphere"),g.Node{..g.node("sdf.attributes",[0]),params:attrs},
        g.Node{..g.node("sdf.sample",[1]),params:at},tube,copy,g.Node{..g.node("sdf.sample",[4]),params:at}]);
    return state.error=="" && g.output(state,2).sample==g.output(state,5).sample &&
        g.output(state,3).mesh.fold(fn(q)=>digest(q.pos)==3780385001 && hash(q.tri)==3377983185,fn(unit)=>false);
}
fn test_invalid_counts_and_sockets()->Bool {
    let box=g.node("geo.box",[]);
    let opt=g.Params{..g.params(),numbers:[g.num("maxDisplacement",1f64),g.num("maxFaces",0.5f64)]};
    let bad=g.Node{..g.node("geo.scrambleIndices",[0]),options:opt};
    let image=raster.Image{width:1,height:1,channels:1,data:[255f64]};
    let idx=g.Params{..g.params(),numbers:[g.num("channel",-1f64)]};
    let paint=g.Node{..g.node("geo.extrudeImage",[]),images:[image],options:idx};
    return g.run([box,bad]).error!="" && g.run([paint]).error!="" &&
        g.run([box,g.Node{..g.node("geo.measure",[0]),sourcePort:"missing"}]).error!="" &&
        g.run([box,g.Node{..g.node("geo.merge",[0]),sourcePort:"front"}]).error!="" &&
        g.run([box,g.Node{..g.node("geo.sliceStack",[0]),images:[image]}]).error!="";
}

fn test_voxels_and_facets_as_geometry()->Bool {
    let opt=g.Params{..g.params(),numbers:[g.num("size",0.4f64)]};
    let plan=g.Node{..g.node("sdf.voxels",[0]),options:opt};
    let facets=g.Node{..g.node("sdf.facets",[0]),options:opt};
    let result=g.run([primitive("sphere"),plan,g.node("voxels.mesh",[1]),facets,g.Node{..g.node("geo.measure",[3]),sourcePort:"mesh"}]);
    return result.error==""&&g.output(result,2).mesh.fold(fn(m)=>digest(m.pos)==2219082261,fn(u)=>false)&&
        g.output(result,4).measurement.fold(fn(v)=>v.vertices==56&&v.triangles==108,fn(u)=>false);
}
fn test_render_to_extrusion()->Bool {
    let opt=g.Params{..g.params(),numbers:[g.num("width",9f64),g.num("height",7f64)]};
    let state=g.run([primitive("sphere"),g.Node{..g.node("sdf.render",[0]),options:opt},g.node("geo.extrudeImage",[1])]);
    return state.error==""&&g.output(state,1).frame.fold(fn(q)=>q.queries==145&&q.hits==9,fn(u)=>false)&&
        g.output(state,2).volume.fold(fn(v)=>v.solid==63,fn(u)=>false);
}
fn test_voxel_sample_preflight()->Bool {
    let opt=g.Params{..g.params(),numbers:[g.num("size",0.4f64),g.num("maxSamples",63f64)]};
    return g.run([primitive("sphere"),g.Node{..g.node("sdf.voxels",[0]),options:opt}]).error=="Cell/sample budget exceeded before sampling";
}

fn test_path_section_measure()->Bool {
    let path=g.Node{..g.node("proc.path",[]),points:[[0f64,0f64,0f64],[0f64,0f64,2f64]]};
    let shape=services.SweepProfile{..sections.defaults().profile,shape:"round",w:0.25f64,h:0.125f64};
    let cfg=sections.Options{..sections.defaults(),sides:4,profile:shape};
    let swept=g.Node{..g.node("sectionMeshes.sweep",[0]),section:Some(cfg)};
    let result=g.run([path,swept,g.node("geo.measure",[1])]);
    return result.error==""&&g.output(result,1).mesh.fold(fn(q)=>digest(q.pos)==1549261661&&hash(q.tri)==4097790925,fn(u)=>false)&&
        g.output(result,2).measurement.fold(fn(v)=>v.vertices==18&&v.triangles==12,fn(u)=>false);
}

fn test_loft_and_revolve_graph()->Bool {
    let tri=[p.uv(-1f64,-1f64),p.uv(1f64,-1f64),p.uv(0f64,1f64)];
    let loft=g.Node{..g.node("sectionMeshes.loft",[]),loft:[sections.loftRow(tri,0f64),sections.loftRow(tri,1f64)]};
    let path=[p.uv(0f64,0f64),p.uv(1f64,0f64),p.uv(0.6f64,1f64),p.uv(0f64,1f64)];
    let opt=g.Params{..g.params(),vectors:[g.vec("origin",r.point(1f64,0f64,2f64))],numbers:[g.num("sides",6f64)]};
    let lathe=g.Node{..g.node("sectionMeshes.revolve",[]),outline:[path],options:opt};
    let result=g.run([loft,lathe,g.node("geo.merge",[0,1]),g.node("geo.measure",[2])]);
    return result.error==""&&g.output(result,1).mesh.fold(fn(q)=>digest(q.pos)==2082231402&&hash(q.tri)==132728421,fn(u)=>false)&&
        g.output(result,3).measurement.fold(fn(v)=>v.triangles==32,fn(u)=>false);
}
