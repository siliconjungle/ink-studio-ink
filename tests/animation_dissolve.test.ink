module Test.AnimationDissolve;
import "../src/animation_dissolve.ink" as d;
import "../src/geometry_math.ink" as m;
import "../src/rig.ink" as r;

// Extracted physics/character.js at e1d8ce650ac93bf3b952ac1a9534eec9da2aa4fc,
// using kn-effects.js ee23e527e767bd90a47edc8a817c6774dbfd7a83.
fn life()->d.Life {
    return d.Life{dead:-1f64,born:0f64,ground:0.3f64,origin:r.point(3f64,0.1f64,-1f64),size:1.25f64,goo:0.38f64,facingCos:-1f64};
}
fn control()->d.Control {return d.Control{normal:r.point(0.4f64,-0.3f64,0.6f64),jitter:-0.32f64,hidden:false};}
fn matches(s:d.Life,i:u32,p:r.Point,scale:f64)->Bool {
    let v=d.place(s,i,r.point(4f64,0.2f64,-2f64),control());
    return !v.hidden && m.f32Point(v.point)==p && m.abs(v.variance-scale)<1e-10f64;
}
fn test_arrival_then_death()->Bool {
    return matches(life(),9,r.point(3.743964910507202f64,0.38749998807907104f64,-0.041127607226371765f64),0.011589129217849686f64) &&
        matches(d.Life{..life(),dead:0.125f64,born:0.1f64,facingCos:1f64},5,
            r.point(4.796963214874268f64,1.1528022289276123f64,-1.4616438150405884f64),1.0859647386786573f64) &&
        matches(d.Life{..life(),born:0.7f64},5,r.point(4.7972002029418945f64,0.8816400170326233f64,-1.4292000532150269f64),1.5625f64);
}
fn test_hide_and_restore_subrange()->Bool {
    let row:List<f32>=[4.0,0.2,-2.0,0.5,1.0,2.0,3.0,19.0,4.0,5.0,6.0,7.0,0.0,0.0,0.0,0.0];
    let pose=row.concat(row);
    let prev=buffer(pose).set(16,7.0).set(17,8.0).set(18,9.0).freeze();
    let gone=d.apply(d.Life{..life(),dead:0.45f64},1,[control()],pose,prev).fold(fn(v)=>v,fn(e)=>[]);
    let live=d.Life{..life(),born:0.7f64};
    let moved=d.apply(live,1,[control()],pose,gone).fold(fn(v)=>v,fn(e)=>[]);
    return gone==buffer(prev).set(17,-50.0).freeze() && moved.take(16)==row &&
        moved.drop(19).take(8)==[0.5,1.5625,3.125,4.6875,19.0,6.25,7.8125,9.375] &&
        d.apply(live,1,[control()],pose,moved)==Ok(moved);
}
