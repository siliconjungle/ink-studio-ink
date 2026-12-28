module Studio.AnimationCurveBindingTests;
import "../src/animation_curve_binding.ink" as cb;
import "../src/animation_skin.ink" as skin;
import "../src/animation_skin_pose.ink" as live;
import "../src/deform_splats.ink" as d;
import "../src/rig.ink" as r;
import "../src/animation_spine_pose.ink" as packed;

// examples/curve-splat-bindings.js supply-line, ee23e527, at t=0.9.
// Numeric influences from CurvePoseDrivers.bones, width .17, hard edge.
fn hose()->Result<cb.Binding,String> {
    let k=cb.Knots{up:r.point(0f64,1f64,0f64),normals:[],points:[
        r.point(-1.72f64,0.09f64,0.2f64),r.point(-0.98f64,0.19f64,0.25f64),
        r.point(-0.46f64,0.42f64,0.18f64),r.point(0.02f64,0.44f64,0.23f64),
        r.point(0.52f64,0.31f64,0.22f64),r.point(0.99f64,0.15f64,0.18f64),r.point(1.63f64,0.09f64,0.20f64)]};
    let rows=packed.indices(6).map(fn(i)=>cb.Row{..cb.segment(i,0.085f64,1f64),
        start:if i==0 {Some(cb.Cut{segment:0,blend:0f64,sign:1f64})} else {None}});
    return cb.bind(0,k,false,false,rows);
}
fn floats(n:u32)->List<f32> {let a:Buffer<f32>=buffer_fill(n,0.0);return a.freeze();}
fn surface()->Result<cb.Surface,String> {
    var data:Buffer<f32>=buffer_fill(112,0.0);
    for i in 0..6 {
        let q=i*16;
        data=data.set(q+3,1.0).set(q+12,0.085).set(q+13,0.1).set(q+15,-1048580.0);
    }
    let world=d.World{data:data.freeze(),frames:[],rows:[]};
    let arm=r.Transform{axes:r.rotate_z(0.68f64),offset:r.zero()};
    let rig=skin.write(skin.palette(2),1,[arm])?;
    let state=live.bind(world,skin.Selection{ids:[6],weights:[skin.zero()]},rig,false)?;
    return Ok(cb.Surface{state:state,clips:floats(72),stations:floats(42),rest:[],normals:[],timing:[],pattern:[]});
}
fn placed(s:cb.Surface,b:cb.Binding)->Result<cb.ResultPose,String> {
    let a=cb.joint(0);
    let z=cb.joint(1);
    let k=cb.bones(b.rest,[a,a,a,cb.Influence{bone:0,second:1,weight:0.46f64},z,z,z],false,s.state.bones)?;
    return cb.pose(s,b,k,[],false);
}
fn moving()->Result<Bool,String> {
    let s=surface()?;
    let b=hose()?;
    let q=placed(s,b)?;
    let data=q.surface.state.world.data;
    return Ok(data.at_or(32,0.0)==-0.28465703 && data.at_or(36,0.0)==0.017473387 &&
        data.at_or(48,0.0)==0.050048966 && data.at_or(61,0.0)==0.18004185 &&
        q.surface.clips.at_or(0,0.0)==-0.37 && q.surface.clips.at_or(3,0.0)==0.9887783 &&
        q.surface.state.rows==[1]);
}
fn test_original_hose()->Bool {return moving().fold(fn(ok)=>ok,fn(e)=>false);}
fn hide()->Result<Bool,String> {
    let s=surface()?;
    let b=hose()?;
    let active=[false,true,true,true,true,true];
    let a=cb.pose(s,b,b.rest,active,false)?;
    let preview=cb.pose(a.surface,a.binding,b.rest,[],true)?;
    let restored=cb.pose(a.surface,a.binding,b.rest,[],false)?;
    return Ok(a.surface.state.world.data.at_or(3,1.0)==0.0 && preview.binding.hidden.at_or(0,false) &&
        !restored.binding.hidden.at_or(0,true) && restored.surface.state.world.data.at_or(3,0.0)==1.0);
}
fn test_hidden_recovery()->Bool {return hide().fold(fn(ok)=>ok,fn(e)=>false);}
fn profile()->Result<Bool,String> {
    let s=surface()?;
    let b=hose()?;
    let rows=b.rows.map(fn(a)=>cb.Row{..a,aspect:0.5f64,timed:true,pattern:true,side:true});
    let v=cb.Surface{..s,normals:floats(18),rest:floats(96),timing:floats(48),pattern:floats(96)};
    let q=placed(v,cb.Binding{..b,rows:rows})?;
    let a=q.surface;
    return Ok(a.normals.at_or(6,0.0)==-0.142216 && a.rest.at_or(45,0.0)==0.99832124 &&
        a.state.world.data.at_or(36,0.0)==0.028296117 && a.state.world.data.at_or(37,0.0)==-0.0011774177 &&
        a.pattern.at_or(40,0.0)==a.stations.at_or(18,0.0) && a.timing.at_or(21,0.0)==a.pattern.at_or(40,0.0) &&
        a.pattern.at_or(44,0.0)==a.rest.at_or(45,0.0));
}
fn test_elliptical_sidecars()->Bool {return profile().fold(fn(ok)=>ok,fn(e)=>false);}
fn invalid()->Result<Bool,String> {
    let s=surface()?;
    let b=hose()?;
    let moved=cb.Binding{..b,first:1};
    let wrong=cb.Knots{..b.rest,points:b.rest.points.take(6)};
    let bad=packed.indices(7).map(fn(i)=>cb.joint(i));
    return Ok(cb.pose(s,moved,b.rest,[],false).fold(fn(v)=>false,fn(e)=>true) &&
        cb.pose(s,b,wrong,[],false).fold(fn(v)=>false,fn(e)=>true) &&
        cb.bones(b.rest,bad,false,s.state.bones).fold(fn(v)=>false,fn(e)=>true));
}
fn test_reject_detached_range_topology_and_joint()->Bool {return invalid().fold(fn(ok)=>ok,fn(e)=>false);}
