module Studio.AuthorUVSolveTests;
import "../src/portauthor_uv_solve.ink" as s;
import "../src/portauthor_uv.ink" as u;
import "../src/portauthor_topology.ink" as t;
import "../src/portmesh_core.ink" as k;
import "../src/rig.ink" as r;
import "../src/portauthor_uv_edit.ink" as edit;
fn uv(x:f64,y:f64)->k.UV {return k.UV{x:x,y:y};}
fn panel()->Result<t.Mesh,String> {
    let points=[r.zero(),r.point(2f64,0f64,0f64),r.point(2f64,1f64,0f64),r.point(0f64,1f64,0f64)];
    let a=uv(0f64,0f64);
    let b=uv(1f64,1f64);
    return u.fromTriangles(u.input("panel",points,[0,1,2,0,2,3],[a,uv(1f64,0f64),b,a,b,uv(0f64,1f64)]));
}
fn near(x:f64,y:f64)->Bool {return x>y-1e-12f64&&x<y+1e-12f64;}
fn anchored()->Result<Bool,String> {
    let m=panel()?;
    let pinned=t.pin(m,["c/0/0"],true)?;
    let a=u.inspect(pinned,[])?;
    let result=s.local(a,["f/0","f/1"],s.defaults(),false)?;
    let ys=result.points.map(fn(q)=>q.uv.y);
    return Ok(result.fixed==1&&result.iterations==29&&near(result.delta,0.00000957104705889833f64)&&
        near(ys.at_or(1,0f64),0.5000000081081113f64)&&near(ys.at_or(3,0f64),0.5000000031569853f64));
}
fn test_anchor_propagation()->Bool {return anchored()==Ok(true);}
fn camera()->edit.Camera {
    let view=r.Transform{axes:r.identity(),offset:r.point(-1f64,-0.5f64,-2f64)};
    return edit.Camera{width:100,height:80,view:view,focal:80f64,ortho:false,near:0.1f64,far:5f64,rect:s.full(),positions:[]};
}
fn batch(ops:List<edit.Operation>)->Result<edit.Plan,String> {
    let m=panel()?;
    let a=u.inspect(m,[])?;
    return edit.plan(a,a.revision,ops);
}
fn all(action:edit.Action)->edit.Operation {return edit.operation("faces",["f/0","f/1"],action);}
fn test_project_camera()->Bool {
    let result=batch([all(edit.Action.Project(camera()))]);
    return result.fold(fn(p)=>p.canCommit&&p.outputRevision=="oc-ca1o7x-7ucl69",fn(e)=>false);
}
fn pin()->edit.Operation {return edit.operation("corners",["c/0/0"],edit.Action.Pin(true));}
fn test_rollback_on_pin()->Bool {
    let result=batch([pin(),all(edit.Action.Project(camera()))]);
    return result.fold(fn(p)=>!p.canCommit&&p.outputRevision==p.revision&&p.reports.map(fn(x)=>x.conflicts)==[[],["pinned-corner"]],fn(e)=>false);
}
fn test_unwrap_then_pin_constraints()->Bool {
    let op=all(edit.Action.Unwrap(s.defaults()));
    return batch([op]).fold(fn(p)=>p.outputRevision=="o0-68t8ts-13vk8xg",fn(e)=>false)&&
        batch([pin(),op]).fold(fn(p)=>p.outputRevision=="pd-kmnyof-f8egkb",fn(e)=>false);
}
fn test_island_rotation()->Bool {
    let move=edit.Transform{..edit.transform(),rotation:0.2f64,scale:uv(0.75f64,0.5f64)};
    return batch([edit.operation("islands",["f/0"],edit.Action.Move(move))]).fold(fn(p)=>p.outputRevision=="ta-eviel0-oucyk8",fn(e)=>false);
}
fn relaxCenter()->Result<Bool,String> {
    let points=[r.zero(),r.point(2f64,0f64,0f64),r.point(2f64,1f64,0f64),r.point(0f64,1f64,0f64),r.point(1f64,0.5f64,0f64)];
    let indices:List<u32>=[0,1,4,1,2,4,2,3,4,3,0,4];
    let coords=[uv(0f64,0f64),uv(1f64,0f64),uv(1f64,1f64),uv(0f64,1f64),uv(0.6f64,0.2f64)];
    let m=u.fromTriangles(u.input("fan",points,indices,indices.map(fn(i)=>coords.at_or(i,uv(0f64,0f64)))))?;
    let a=u.inspect(m,[])?;
    let result=s.local(a,a.keys.faces,s.Options{..s.defaults(),iterations:2},true)?;
    return Ok(result.fixed==4&&length(result.points)==4&&near(result.delta,41.28669713115838f64)&&
        foldl(result.points,true,fn(q)=>fn(ok)=>ok&&near(q.uv.x,0.50225f64)&&near(q.uv.y,0.49325f64)));
}
fn test_relax_fan_preserves_perimeter()->Bool {return relaxCenter()==Ok(true);}
fn test_reject_clipped_projection()->Bool {
    let cam=edit.Camera{..camera(),near:3f64};
    return batch([all(edit.Action.Project(cam))]).fold(fn(p)=>!p.canCommit&&p.revision==p.outputRevision&&
        p.reports.map(fn(x)=>length(x.conflicts)==6&&foldl(x.conflicts,true,fn(code)=>fn(ok)=>ok&&code=="camera-depth-clip"))==[true],fn(e)=>false);
}
record Setup {layout:u.Layout,selection:u.Selection,}
fn dedicated()->Result<Setup,String> {
    let m=panel()?;
    let original=u.inspect(m,[])?;
    let selected=u.select(original,"islands",["f/0"])?;
    let a=u.pivot(original,Some(uv(0f64,0f64)))?;
    return Ok(Setup{layout:a,selection:selected});
}
fn scalePivot(a:u.Layout,selected:u.Selection)->Result<Bool,String> {
    let move=edit.Action.Move(edit.Transform{..edit.transform(),scale:uv(0.5f64,0.5f64)});
    let result=edit.plan(a,selected.revision,[edit.retained(selected,move)])?;
    return Ok(result.outputRevision=="nu-1eg0o58-gqv56g"&&result.layout.pivot==a.pivot);
}
fn test_pivot_retains_selection()->Bool {return dedicated().fold(fn(q)=>scalePivot(q.layout,q.selection)==Ok(true),fn(e)=>false);}
