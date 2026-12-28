module Studio.SceneCameraAtlasTests;
import "../src/scene_camera_atlas.ink" as a;
import "../src/portlens_atlas.ink" as atlas;

fn view(id:String,x:u32,w:u32,fps:f64)->a.View {
    return a.View{id:id,rect:atlas.Tile{x:x,y:0,width:w,height:2},fps:fps,source:false};
}
fn plan()->a.Plan {
    return a.Plan{width:5,height:2,maxPixels:6,maxViews:4,views:[view("A",0,2,1f64),view("B",2,2,4f64),view("C",4,1,1f64)]};
}
fn test_atlas_tiles()->Bool {
    let overlap=a.Plan{..plan(),views:[view("A",0,2,1f64),view("B",1,2,1f64)]};
    return a.prepare(plan()).fold(fn(rows)=>rows.map(fn(t)=>t.uv)==[[0f64,0f64,0.4f64,1f64],
        [0.4f64,0f64,0.8f64,1f64],[0.8f64,0f64,1f64,1f64]],fn(e)=>false)&&
        a.prepare(overlap).fold(fn(rows)=>false,fn(e)=>true);
}
// camera-atlas.js ee23e527, successive captures with a six pixel budget.
fn replay()->Result<Bool,String> {
    let s=a.create(plan())?;
    let first=a.capture(s,0f64)?;
    let rest=a.capture(first.state,0f64)?;
    let idle=a.capture(rest.state,0.2f64)?;
    let fast=a.capture(idle.state,0.25f64)?;
    return Ok(first.updated==["A"]&&first.deferred==["B","C"]&&rest.updated==["B","C"]&&rest.pixels==6&&
        idle.updated==[]&&fast.updated==["B"]&&rewind(fast.state).fold(fn(ok)=>ok,fn(e)=>false));
}
fn rewind(s:a.State)->Result<Bool,String> {
    let wrapped=a.capture(s,1f64)?;
    let back=a.capture(wrapped.state,0.1f64)?;
    return Ok(wrapped.updated==["C","A"]&&wrapped.deferred==["B"]&&back.rewound&&back.updated==["A"]&&
        back.state.tiles.map(fn(t)=>t.version)==[4,3,3]&&a.capture(a.dispose(s),2f64).fold(fn(q)=>false,fn(e)=>true));
}
fn test_budget_rewind()->Bool {return replay().fold(fn(ok)=>ok,fn(e)=>false);}
