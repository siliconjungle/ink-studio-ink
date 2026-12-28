module Studio.SceneSolidsTests;
import "../src/geometry_math.ink" as g;
import "../src/scene_solids.ink" as s;
import "../src/scene_mesh.ink" as m;
import "../src/rig.ink" as r;
import "../src/scene_world.ink" as w;
import "../src/scene_trace.ink" as trace;

// ee23e527: geo.box -> scene.object -> scene.world, cells 8, res .8.
fn box()->m.Mesh {
    let h=r.point(0.5f64,0.5f64,0.5f64);
    return m.box(r.zero(),h,r.point(0.4f64,0.3f64,0.2f64)).fold(fn(q)=>q,fn(e)=>m.source([],[]));
}
fn test_weighted_vertex_palette()->Bool {
    let q=box();
    let v=s.view(m.Mesh{..q,vcol:q.pos.map(fn(x)=>x+0.5f64)},1514800);
    return v.triHue==[0,6,2,5,1,1,7,2,3,3,4,5]&&v.pal==[1514800,1781520,2773257,4160515,5744387,7982609,2426159,4064068,
        6095199,8324477,10821019,3807813,6629995,10174109,13653711,16479991,2442287,4094020,6142303,8386685,10878875,
        399909,207409,81473,415317,2258541,1060677,1528171,2129053,3057615,5164791,3152400,5384713,8142339,11032067,
        13661713,4534053,7950641,12221505,16361301,16764525];
}
// The pin gives open faces 1.6 cells of thickness. Samples are emitted
// twice per seed with opposite normals and the emissive motion word.
fn sheet(mixed:Bool)->Result<Bool,String> {
    let tri=m.source([0f64,0f64,0f64,1f64,0f64,0f64,0f64,1f64,0f64],[0,1,2]);
    let settings=w.Settings{id:"paper",material:"paper",cells:8,resolution:0.5f64,thickness:None,emissive:true,facets:false};
    let obj=w.object(tri,settings,None)?;
    let style=w.Style{seed:0,direction:r.point(-0.58f64,0.8f64,0.42f64),ambient:0.38f64,sky:0.24f64,strength:0.63f64,
        background:r.zero(),palette:[r.point(1f64,1f64,1f64)]};
    let crate=box();
    let face=w.object(crate,w.Settings{..settings,id:"crate",material:"crate",facets:true,emissive:false},None)?;
    let rows=if mixed {[obj,face]} else {[obj]};
    let lighting=if mixed {w.Style{..style,palette:[],background:g.divide(r.point(23f64,29f64,48f64),255f64)}} else {style};
    let scene=w.world(rows,lighting,trace.options(),None)?;
    let seed:u32=2166136261;
    let hash=foldl(scene.data.data,seed,fn(x)=>fn(h)=>(h^f32_bits(x))*16777619);
    if mixed {
        return Ok(hash==6097345&&scene.data.count==18&&length(scene.patches)==12&&length(scene.marks)==6&&
            scene.data.palette==[1514800,3289404,5592412,8553092,11579310,14276306,2037788,3286561,4929576,6770228,9137480]);
    }
    return Ok(hash==2561680653&&scene.data.count==6&&scene.marks.map(fn(q)=>q.at.z).take(2)==[0.1f64,-0.1f64]);
}
fn test_emissive_sheet()->Bool {return sheet(false)==Ok(true);}
fn test_facets_precede_sheet_in_mixed_world()->Bool {return sheet(true)==Ok(true);}
