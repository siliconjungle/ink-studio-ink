module Studio.SceneRetainedGraphTests;
import "../src/geometry_profile.ink" as p;
import "../src/scene_sections.ink" as sec;
import "../src/scene_revisions.ink" as rev;
import "../src/scene_graph.ink" as g;
import "../src/rig.ink" as r;

fn vessel(top:f64)->rev.Source {
    let path=[p.uv(0f64,0f64),p.uv(1f64,0f64),p.uv(0.6f64,1f64),p.uv(0f64,top)];
    let opts=sec.Options{..sec.defaults(),sides:6};
    return rev.Source{..rev.source("revolve",opts),loops:[path],origin:r.point(1f64,0f64,2f64)};
}
fn test_edit_to_attachment_to_mesh()->Bool {
    // Source and cage revisions from P.sectionMeshes.revolve, ee23e527.
    let src=vessel(1f64);
    let edit=rev.Request{revision:Some("ev-c6im60-c94zjo"),meshRevision:Some("8us-rltlxj-m8obd7"),candidate:vessel(1.25f64)};
    let a=rev.Attachment{id:"handle",section:"section-0-3",u:0.42f64};
    let base=g.Node{..g.node("sectionMeshes.compile",[]),retained:Some(src)};
    let plan=g.Node{..g.node("sectionMeshes.plan",[0]),edit:Some(edit)};
    let handle=g.Node{..g.node("sectionMeshes.anchor",[1]),location:Some(a)};
    let block=g.Node{..g.node("geo.box",[]),links:[g.Link{node:2,output:"p",input:"center"}]};
    let state=g.run([base,plan,handle,block,g.node("geo.measure",[3])]);
    return state.error==""&&rev.revision(src)=="ev-c6im60-c94zjo"&&
        g.output(state,1).patch.fold(fn(v)=>v.changedSections==["section-0-3"],fn(u)=>false)&&
        g.find(g.output(state,4).vectors,"center")==Some(r.point(1f64,1.25f64,2f64));
}
