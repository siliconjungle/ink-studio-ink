module Studio.AuthorUVTests;
import "../src/portauthor_uv.ink" as u;
import "../src/portauthor_topology.ink" as t;
import "../src/portmesh_core.ink" as k;
import "../src/rig.ink" as r;

fn uv(x:f64,y:f64)->k.UV {return k.UV{x:x,y:y};}
fn panel()->u.Import {
    let points=[r.zero(),r.point(2f64,0f64,0f64),r.point(2f64,1f64,0f64),r.point(0f64,1f64,0f64)];
    let a=uv(0f64,0f64);
    let b=uv(1f64,1f64);
    return u.input("panel",points,[0,1,2,0,2,3],[a,uv(1f64,0f64),b,a,b,uv(0f64,1f64)]);
}
fn layout(input:u.Import)->Result<u.Layout,String> {
    let m=u.fromTriangles(input)?;
    return u.inspect(m,[u.atlas(8,5)]);
}
// ee23e527 meshTopology.uv.fromTriangles followed by inspect({atlas:[8,5]}).
fn check(a:u.Layout)->Bool {
    return a.revision=="ni-jb3jbc-c2l6c"&&a.edges.map(fn(e)=>e.kind)==["boundary","boundary","continuous","boundary","boundary"]&&
        a.islands.map(fn(i)=>i.id)==["f/0"]&&a.corners.map(fn(c)=>c.weld)==["c/0/0","c/0/1","c/0/2","c/0/0","c/0/2","c/1/2"]&&
        a.corners.map(fn(c)=>c.texel).at_or(4,None)==Some(uv(7f64,4f64));
}
fn test_import_and_layout()->Bool {return layout(panel()).fold(fn(a)=>check(a),fn(e)=>false);}
fn cut()->u.Import {return u.Import{..panel(),cuts:[[0,2]]};}
fn status(s:u.Selection)->String {return s.hit.fold(fn(h)=>h.status,fn(n)=>"");}
fn welded()->Result<Bool,String> {
    let a=layout(panel())?;
    let s=u.pickAtlas(a,u.at("corners",uv(0f64,0f64)))?;
    let pick=u.toTopologySelection(a,s,"match")?;
    let side=u.fromTopology(a,"corners",pick,"f/1")?;
    return Ok(status(s)=="hit"&&s.ids==["c/0/0","c/1/0"]&&s.faces==["f/0","f/1"]&&s.islands==["f/0"]&&
        length(s.edges)==3&&pick.ids==["v/0"]&&side.ids==["c/1/0"]);
}
fn test_weld_and_topology_roundtrip()->Bool {return welded()==Ok(true);}
fn seam()->Result<Bool,String> {
    let a=layout(cut())?;
    let q=u.Pick{..u.at("edges",uv(3.5f64,2f64)),pixels:true,size:Some(u.atlas(8,5))};
    let s=u.pickAtlas(a,q)?;
    let side=u.pickAtlas(a,u.Pick{..q,size:None,face:"f/1"})?;
    let again=u.restore(a,side)?;
    return Ok(a.revision=="nw-iqd8lj-10b8fkj"&&status(s)=="ambiguous"&&length(s.ids)==0&&
        status(side)=="hit"&&side.ids==[t.edgeId("v/0","v/2")]&&again.faces==["f/1"]&&
        again.corners==["c/1/0","c/1/1"]&&again.vertices==["v/0","v/2"]);
}
fn test_split_edge_side_and_restore()->Bool {return seam()==Ok(true);}
fn invalid()->Result<Bool,String> {
    let a=layout(cut())?;
    let s=u.pickAtlas(a,u.Pick{..u.at("edges",uv(0.5f64,0.5f64)),face:"f/1"})?;
    let bad=s.sides.map(fn(side)=>u.Side{..side,face:"f/5"});
    let stale=u.restore(a,u.Selection{..s,revision:"old"});
    let unknown=u.restore(a,u.Selection{..s,sides:bad});
    return Ok(length(bad)==1&&stale.fold(fn(x)=>false,fn(e)=>true)&&unknown.fold(fn(x)=>false,fn(e)=>true));
}
fn test_stale_and_unknown_sides()->Bool {return invalid()==Ok(true);}
fn joined()->Result<Bool,String> {
    let source=u.Import{..panel(),points:panel().points.concat([r.zero()]),indices:[0,1,2,4,2,3]};
    let split=layout(source)?;
    let merged=layout(u.Import{..source,join:true})?;
    return Ok(split.revision=="pz-1ntcvzf-nkwlsf"&&length(split.islands)==2&&length(split.mesh.vertices)==5&&
        merged.revision=="ni-jb3jbc-c2l6c"&&length(merged.mesh.vertices)==4&&length(merged.islands)==1);
}
fn test_import_coincident_policy()->Bool {return joined()==Ok(true);}
