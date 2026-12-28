module Test.AnimationSpinePose;
import "../src/animation_spine.ink" as sp;
import "../src/animation_spine_pose.ink" as p;
import "../src/rig.ink" as r;

// k2-motion.js + k1-stage.js rig.set, ee23e527e767bd90a47edc8a817c6774dbfd7a83
fn line()->sp.Spine {
    return sp.orient(sp.line(sp.dense([r.zero(),r.point(0f64,3f64,0f64)]),3),fn(site)=>r.identity().y);
}
fn reverse(s:sp.Spine)->p.Pose {
    let a=p.create(s);
    let pos=buffer(a.positions).set(3,r.point(1f64,3f64,0f64)).freeze();
    let b=p.wish(p.Pose{..a,positions:pos},[
        p.Target{index:2,value:r.point(1.12f64,2.77f64,0.3f64)},
        p.Target{index:1,value:r.point(0.2f64,2f64,0.5f64)},
        p.Target{index:0,value:r.point(0.1f64,1.43f64,0f64)}]);
    return p.lay(s,b,3,0).fold(fn(v)=>v,fn(e)=>a);
}
fn near(a:r.Point,b:r.Point)->Bool {return r.magnitude(r.sub(a,b))<1e-12f64;}
fn test_reverse_and_resume()->Bool {
    let s=line();
    let a=reverse(s);
    let b=p.lay(s,a,1,3).fold(fn(v)=>v,fn(e)=>a);
    return near(a.positions.at_or(0,r.zero()),r.point(0.018626166222867613f64,0.9661690507539398f64,-0.40686917027341957f64)) &&
        near(a.positions.at_or(2,r.zero()),r.point(0.6635877087396154f64,2.3880027433681392f64,0.3992200701681826f64)) &&
        b.positions.take(2)==a.positions.take(2) && b.positions!=a.positions && p.lay(s,b,0,0)==Ok(b);
}
fn test_rig_palette()->Bool {
    let s=line();
    let zero:Buffer<f32>=buffer_fill(84,0.0);
    let rig=p.Rig{matrices:zero.freeze(),dirty:[0,0,0,0,0,0,0]};
    let c=p.Controls{twist:[0f64,0.18f64,0.36f64,0.54f64],squash:[1f64,1.07f64,1.14f64,1.21f64]};
    let d=p.drive(s,reverse(s),2,rig,c).fold(fn(v)=>v,fn(e)=>p.Driven{rig:rig,last:r.zero()});
    return near(d.last,r.point(0.41820510583850384f64,0.7607937763620602f64,-0.49628350697898593f64)) &&
        d.rig.dirty==[0,0,1,1,1,1,0] && d.rig.matrices.drop(36).take(12)==[
            0.8963951468467712,0.3927566111087799,0.07165797054767609,-0.26971912384033203,
            0.8658416867256165,-0.49986732006073,-0.2414679080247879,0.4908771514892578,
            0.8243647217750549,-0.24337519705295563,0.8456323742866516,-0.24397002160549164];
}
fn test_owner_lists()->Bool {
    let zero:Buffer<f32>=buffer_fill(80,0.0);
    let base=zero.set(17,0.51).set(65,2.57).freeze();
    let source=p.Binding{ids:[2,2,5,6,2],lists:[[],[],[0,1,4],[],[],[2],[3]]};
    return p.settle(line(),2,base,source,[0.16f64,0.21f64,0.26f64,0.31f64])==
        Ok(p.Binding{ids:[2,3,5,6,5],lists:[[],[],[0],[1],[],[2,4],[3]]});
}
fn sampled()->List<p.Sample> {
    let skin=p.Skin{start:0.17f64,end:1.1f64,scale:1.25f64,resolution:0.4f64,offset:0.15f64};
    return p.rings(line(),skin,fn(l)=>0.16f64+l*0.05f64,fn(site)=>site.angle<2f64).fold(fn(v)=>v,fn(e)=>[]);
}
fn test_stagger_and_keep()->Bool {
    let samples=sampled();
    let v=p.Sample{point:r.zero(),distance:0f64,angle:0f64,segment:0f64};
    let a=samples.at_or(0,v);
    let b=samples.at_or(8,v);
    return length(samples)==9 && a.segment==0f64 && b.segment==1f64 &&
        near(a.point,r.point(-0.13519060802726884f64,0.4800000000000001f64,-0.21367390870623787f64)) &&
        near(b.point,r.point(0.2377641290737884f64,0.8000000000000002f64,-0.10725424859373683f64));
}
