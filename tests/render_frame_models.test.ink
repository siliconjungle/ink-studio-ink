module Studio.RenderFrameModelsTests;

import "../src/render_frame_models.ink" as models;
import "../src/render_frame_splats.ink" as frame;
import "../src/particle_stage.ink" as ps;
import "../src/rig.ink" as r;
import "../src/splat_builder.ink" as builder;
import "../src/splats_frames.ink" as world;

// tests/splat-effects.test.js and KIT.frameSplats on the JS source at
// ee23e527e767bd90a47edc8a817c6774dbfd7a83. One visible model splat,
// a hidden row, local pivot [2,0,0] and a sheared destination.
fn source()->world.World {
    let a=builder.makeBuilder(1,[0x0b1114,0x1c3626,0x356b36,0x82b552]);
    let visible=builder.Paint{..builder.swatch(a.settings,3,3f64),flags:38};
    let hidden=builder.swatch(a.settings,1,0f64);
    let b=builder.iso(a,r.point(3f64,1f64,2f64),0.5f64,visible);
    let c=builder.iso(b,r.point(0f64,-99f64,0f64),0.5f64,hidden);
    return world.world(builder.finish(c).data);
}
fn span()->ps.Pool {return ps.Pool{first:0,n:2};}
fn destination()->Result<frame.Frame,String> {
    let s=ps.create(builder.makeBuilder(2,[0,0xffffff]),2)?;
    return frame.bind(frame.frame(s),span(),false);
}
fn snapshot()->Result<models.Model,String> {
    return models.capture(source(),r.point(2f64,0f64,0f64),None);
}
fn at()->r.Point {return r.point(10f64,20f64,30f64);}
fn pair(d:frame.Draw,m:models.Model)->frame.Draw {
    let shear=r.axes(r.point(2f64,1f64,0f64),r.point(0f64,3f64,0f64),r.point(0f64,0f64,0.5f64));
    let p=models.Pose{..models.pose(at()),matrix:shear,opacity:0.5f64};
    let first=models.model(d,m,p);
    return models.model(first,m,models.pose(r.zero()));
}
fn transform()->Result<List<f32>,String> {
    let m=snapshot()?;
    let f=destination()?;
    let g=frame.update(f,span(),0f64,0f64,fn(dt)=>fn(t)=>fn(d)=>pair(d,m))?;
    if length(m.rows)!=1 || g.stage.rows!=[1] || g.stage.scene.base.at_or(3,0.0)!=1.5 {
        return Err("Unexpected capture size, dirty rows or painter alpha");
    }
    return Ok(g.stage.scene.data);
}
fn test_capture_includes_the_local_pivot_flags_and_full_covariance()->Bool {
    let data=transform().fold(fn(q)=>q,fn(e)=>[]);
    let covariance=[data.at_or(4,0.0),data.at_or(5,0.0),data.at_or(6,0.0),
        data.at_or(8,0.0),data.at_or(9,0.0),data.at_or(10,0.0)];
    return data.take(4)==[13.0,23.0,31.0,1.5] && covariance==[1.25,0.75,0.0,2.25,0.0,0.0625] &&
        data.at_or(7,0.0)==5420418.0 && data.drop(11).take(5)==[32.0,0.0,0.0,0.0,0.0] &&
        data.drop(16).take(4)==[1.0,1.0,2.0,3.0];
}
fn bent(p:r.Point)->r.Point {return r.point(p.x+p.z*p.z,p.y*p.z,p.x*p.y);}
fn bend(d:frame.Draw,m:models.Model)->frame.Draw {
    let p=models.Pose{..models.pose(at()),color:Some(1)};
    return models.deformed(d,m,p,fn(q)=>bent(q));
}
fn warp()->Result<Bool,String> {
    let m=snapshot()?;
    let f=destination()?;
    let g=frame.update(f,span(),0f64,0f64,fn(dt)=>fn(t)=>fn(d)=>bend(d,m))?;
    return Ok(g.stage.scene.data.take(12)==[15.0,22.0,31.0,3.0,4.25,1.0,0.25,16777215.0,1.25,0.5,0.5,32.0]);
}
fn test_point_map_and_its_local_derivatives_reshape_a_splat_before_submission()->Bool {
    return warp().fold(fn(q)=>q,fn(e)=>false);
}
fn derivative(d:frame.Draw,m:models.Model)->frame.Draw {
    let a=r.axes(r.point(1f64,0f64,1f64),r.point(0f64,1f64,-1f64),r.point(1f64,2f64,3f64));
    let p=models.Pose{..models.pose(at()),color:Some(0)};
    return models.modelMapped(d,m,p,fn(q)=>models.Warp{point:q,jacobian:a});
}
fn analytic()->Result<Bool,String> {
    let m=snapshot()?;
    let f=destination()?;
    let g=frame.update(f,span(),0f64,0f64,fn(dt)=>fn(t)=>fn(d)=>derivative(d,m))?;
    return Ok(g.stage.scene.data.take(12)==[11.0,21.0,32.0,3.0,0.5,-0.25,1.0,0.0,0.5,-0.25,3.5,32.0]);
}
fn test_analytic_derivative_and_explicit_black_override_are_preserved()->Bool {
    return analytic().fold(fn(q)=>q,fn(e)=>false);
}

fn duplicates()->Result<Bool,String> {
    let w=source();
    let origin=r.point(0.1f64,0.2f64,0.3f64);
    let m=models.capture(w,origin,Some([0,1,0]))?;
    let empty:List<u32>=[];
    let none=models.capture(w,r.zero(),Some(empty))?;
    let positions=m.rows.map(fn(q)=>q.center);
    let p=r.point(2.9000000953674316f64,0.800000011920929f64,1.7000000476837158f64);
    return Ok(length(none.rows)==0 && positions==[p,p] &&
        models.capture(w,origin,Some([2])).fold(fn(q)=>false,fn(e)=>true) &&
        models.capture(world.world([1.0]),r.zero(),None).fold(fn(q)=>false,fn(e)=>true));
}
fn test_explicit_selection_preserves_duplicates_and_rounds_the_pivot_to_float32()->Bool {
    return duplicates().fold(fn(ok)=>ok,fn(e)=>false);
}
fn place(d:frame.Draw,m:models.Model)->frame.Draw {
    let p=models.pose(r.zero());
    let transparent=models.model(d,m,models.Pose{..p,opacity:0f64});
    let first=frame.point(transparent,r.zero(),frame.defaults());
    let next=models.model(first,m,p);
    if next.accepted || next.used!=1 {return frame.failed(next,"A model must fit in the remaining slots");}
    return next;
}
fn clipped()->Result<Bool,String> {
    let m=models.capture(source(),r.zero(),Some([0,0]))?;
    let f=destination()?;
    let q=frame.update(f,span(),0f64,0f64,fn(dt)=>fn(t)=>fn(d)=>place(d,m))?;
    return Ok(q.stage.scene.data.at_or(3,0.0)==2.0 && q.stage.scene.data.at_or(19,1.0)==0.0);
}
fn test_models_refuse_partial_reservations_and_transparent_instances_are_free()->Bool {
    return clipped().fold(fn(ok)=>ok,fn(e)=>false);
}
fn broken(d:frame.Draw,m:models.Model)->frame.Draw {
    let invalid=r.diagonal(1f64,f64_from_bits(9221120237041090560),1f64);
    return models.modelMapped(d,m,models.pose(at()),fn(p)=>models.Warp{point:p,jacobian:invalid});
}
fn badDerivative()->Result<Bool,String> {
    let m=snapshot()?;
    let f=destination()?;
    let p=ps.Stage{..f.stage,physicsOwned:[true]};
    let locked=frame.Frame{..f,stage:p};
    let kept=frame.update(locked,span(),0f64,0f64,fn(dt)=>fn(t)=>fn(d)=>broken(d,m))?;
    let denied=frame.update(f,span(),0f64,0f64,fn(dt)=>fn(t)=>fn(d)=>broken(d,m));
    return Ok(kept.stage.scene.data==f.stage.scene.data && kept.stage.rows==[0] &&
        denied.fold(fn(q)=>false,fn(e)=>true));
}
fn test_invalid_derivatives_are_rejected_only_for_rows_which_are_written()->Bool {
    return badDerivative().fold(fn(ok)=>ok,fn(e)=>false);
}
