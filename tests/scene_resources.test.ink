module Studio.SceneResourcesTests;
import "../src/scene_sampled.ink" as sampled;
import "../src/geometry_sampled.ink" as grid;
import "../src/geometry_math.ink" as math;
import "../src/scene_facets.ink" as paintTools;
import "../src/scene_world.ink" as world;
import "../src/scene_graph.ink" as g;
import "../src/rig.ink" as r;

fn primitive(kind:String)->g.Node {
    return g.Node{..g.node("sdf.primitive",[]),params:g.Params{..g.params(),strings:[g.text("kind",kind)]}};
}
fn hash(values:List<u32>)->u32 {
    let seed:u32=2166136261;
    return foldl(values,seed,fn(x)=>fn(h)=>(h^x)*16777619);
}
fn digest(values:List<f64>)->u32 {return hash(values.map(fn(x)=>f32_bits(f32_from_f64(x))));}

fn resources()->List<g.Node> {
    let lens=g.Params{..g.params(),vectors:[g.vec("composition",r.point(0.45f64,0.47f64,0f64))],numbers:[
        g.num("dist",4f64),g.num("yaw",0.27f64),g.num("pitch",0.13f64),g.num("focalLength",35f64),g.num("sensorHeight",22f64)]};
    let sun=g.Params{..g.params(),numbers:[g.num("ambient",0.12f64)],strings:[g.text("id","noon")]};
    let disk=g.Params{..g.params(),strings:[g.text("kind","disk"),g.text("id","disc")],
        vectors:[g.vec("at",r.point(1f64,1f64,2f64)),g.vec("normal",r.point(0f64,0f64,-1f64))]};
    let tag=g.Params{..g.params(),strings:[g.text("materialId","lake")],vectors:[g.vec("color",r.point(0.2f64,0.4f64,0.6f64))]};
    return [primitive("sphere"),g.Node{..g.node("sdf.attributes",[0]),params:tag},g.Node{..g.node("scene.camera",[]),options:lens},
        g.Node{..g.node("scene.light",[]),options:sun},g.Node{..g.node("scene.light",[]),options:disk}];
}
fn preview(ids:List<u32>)->g.Node {
    return g.Node{..g.node("sdf.render",ids),options:g.Params{..g.params(),numbers:[g.num("width",9f64),g.num("height",7f64)]}};
}
fn test_camera_and_lights()->Bool {
    let state=g.run(resources().concat([preview([1,2,3,4])]));
    return state.error==""&&g.output(state,2).camera.fold(fn(v)=>v.view.fov==0.609021766404225f64,fn(u)=>false)&&
        g.output(state,5).frame.fold(fn(f)=>f.queries==410&&hash(f.value.data.map(fn(x)=>math.unsigned(x)))==2948958448&&digest(f.depth)==69815159,fn(u)=>false);
}
fn test_conflicting_lights()->Bool {
    return g.run(resources().concat([preview([1,2,3,4,4])])).error!="";
}
fn sampledGraph()->Result<Bool,String> {
    let shape=grid.index(9,9,9);
    let points=grid.seq(729).map(fn(i)=>grid.point(grid.coordinate(shape,i)));
    let data=points.map(fn(pt)=>(math.dist(pt,r.point(4f64,4f64,4f64))-2.5f64)/4f64);
    let f=sampled.sampledSDF(r.point(-1f64,-1f64,-1f64),r.point(0.25f64,0.25f64,0.25f64),shape,data)?;
    let state=g.run([g.Node{..g.node("geometry.sampledSDF",[]),lattice:Some(f)},g.node("sdf.sample",[0]),preview([0])]);
    return Ok(state.error==""&&g.output(state,1).sample.fold(fn(v)=>v.value== -0.625f64,fn(u)=>false)&&
        g.output(state,2).frame.fold(fn(v)=>v.sampledRays==64&&digest(v.depth)==1120631205,fn(u)=>false));
}
fn test_sampled_source()->Bool {return sampledGraph()==Ok(true);}

fn pigment(v:paintTools.Context)->Option<r.Point> {
    if v.node==2 {
        return v.voxel.fold(fn(q)=>Some(if q.block.center.y>0f64 {r.point(200f64,100f64,0f64)} else {
            if q.face.normal.x>0f64 {r.point(240f64,240f64,240f64)} else {r.point(0f64,0f64,240f64)}}),fn(u)=>None);
    }
    return Some(if v.facet.normal.y>0f64 {r.point(255f64,255f64,255f64)} else {r.zero()});
}
fn test_voxel_and_facet_callbacks()->Bool {
    let opt=g.Params{..g.params(),numbers:[g.num("size",0.4f64)]};
    let solid=g.Node{..g.node("sdf.voxels",[0]),options:opt};
    let skin=g.Node{..g.node("sdf.facets",[0]),options:opt};
    let state=g.runWithMaterials([primitive("sphere"),solid,g.node("voxels.mesh",[1]),skin,g.node("geo.measure",[2])],fn(v)=>pigment(v));
    return state.error==""&&g.output(state,2).mesh.fold(fn(a)=>hash(a.tmat)==1834968769,fn(u)=>false)&&
        g.output(state,3).mesh.fold(fn(a)=>hash(a.tmat)==2354940944,fn(u)=>false)&&
        g.output(state,4).measurement.fold(fn(v)=>v.materialCount==3,fn(u)=>false);
}

// geo.box -> scene.object -> scene.world. The pin's p46-native-patches
// builder calls are checked before covariance packing.
fn xyz(v:r.Point)->List<f64> {return [v.x,v.y,v.z];}
fn native(q:world.World)->Bool {
    var dabs:List<f64>=[];
    var axes:List<f64>=[];
    var base:List<f64>=[];
    for x in q.patches {
        dabs=dabs.concat(xyz(x.center)).concat(xyz(x.normal)).concat(xyz(x.tangent))
            .concat([x.along,x.across,0.00001f64]).concat(xyz(x.color)).concat([1f64]);
        axes=axes.concat(xyz(x.u)).concat(xyz(x.w));
        base=base.concat(xyz(x.albedo));
    }
    return q.radius==0.8660254037844386f64&&q.camera.dist==Some(3.1609927238132007f64)&&q.data.count==12&&
        q.data.palette==[1514800,16777215]&&digest(dabs)==3349255877&&digest(axes)==1559223909&&digest(base)==9442693;
}
fn crate()->g.Node {
    let settings=g.Params{vectors:[g.vec("color",r.point(0.4f64,0.3f64,0.2f64))],numbers:[g.num("facets",1f64)],
        strings:[g.text("id","crate"),g.text("material","linen")]};
    return g.Node{..g.node("scene.object",[0]),options:settings};
}
fn test_facet_world()->Bool {
    let finish=g.Node{..g.node("scene.world",[1]),palette:[r.point(1f64,1f64,1f64)]};
    let state=g.run([g.node("geo.box",[]),crate(),finish]);
    return state.error==""&&g.output(state,2).world.fold(fn(q)=>native(q),fn(u)=>false);
}
fn test_world_duplicate_ids()->Bool {
    return g.run([g.node("geo.box",[]),crate(),g.node("scene.world",[1,1])]).error=="Scene mesh objects need unique IDs";
}
