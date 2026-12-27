module Studio.RigContactsTests;
import "../src/rig_contacts.ink" as p;
import "../src/geometry_math.ink" as m;
import "../src/rig.ink" as r;
fn near(a:f64,b:f64)->Bool {return m.abs(a-b)<1e-9f64;}
fn beat()->p.Step {
    return p.Step{turn:0f64,yaw:0f64,dx:0f64,dz:0.08f64,amount:0.08f64,stride:0.586f64,
        beat:0.08f64/0.586f64,dt:0.04f64,walking:true};
}
fn test_pinned_first_stride_keeps_stance_and_predicts_next_landing()->Bool {
    let q=p.step(p.blank(),beat(),0.316f64);
    let a=q.feet.at_or(0,p.flat());
    let b=q.feet.at_or(1,p.flat());
    let d=q.feet.at_or(3,p.flat());
    return !a.air && near(a.at.z,-0.08f64) && b.air && near(b.at.z,-0.06250364031707761f64)
        && near(b.lift,0.22567616242708688f64) && near(b.toe,0.18964149433914637f64)
        && d.air && near(d.start,0.816f64);
}
fn turnPlant()->p.Anchor {
    let s=beat();
    let q=p.step(p.blank(),s,0.316f64);
    let turn=p.step(q,p.Step{..s,turn:r.pi()*0.5f64,dx:0f64,dz:0f64},0.316f64);
    let a=turn.feet.at_or(0,p.flat());
    return a.at;
}
fn test_plant_is_fixed_in_world_during_a_quarter_turn()->Bool {
    let at=turnPlant();
    return near(at.x,0.08f64) && near(at.z,0f64) && near(at.angle,-r.pi()*0.5f64);
}
fn test_stopping_settles_the_toe()->Bool {
    let s=beat();
    let q=p.step(p.blank(),s,0.316f64);
    let stop=p.step(q,p.Step{..s,walking:false,dx:0f64,dz:0f64,amount:0f64},0.316f64);
    let b=stop.feet.at_or(1,p.flat());
    return !b.air && near(b.lift,0.22567616242708688f64*0.5488116360940264f64)
        && length(p.step(p.blank(),p.Step{..s,dt:0.0001f64},0.316f64).feet)==0;
}
