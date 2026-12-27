module Studio.SculptCaptureTests;
import "../src/sculpt_capture.ink" as s;
import "../src/geometry_sdf.ink" as sdf;
import "../src/rig_bake.ink" as rig;
import "../src/splat_builder.ink" as b;
import "../src/noise.ink" as n;
import "../src/rig.ink" as r;

// Original makeSculpt with physics/character.js capture settings. Take one
// B.R() before each bake, and B.rr(-.06,.06) for each callback.
fn tag()->rig.Binding {
    return rig.Binding{joints:vec2(1,2),blend:None,palette:vec4(2,2,3,0),tones:3,bias:0f64,alpha:1.0,eye:false};
}
fn consume(q:b.Builder)->b.Builder {
    return b.rr(q,0f64,1f64).next;
}
fn first()->s.Capture {
    let q=consume(b.makeBuilder(8187,[2701120,1848870,3500854,8566098]));
    let sc=s.Sculpt{..s.makeSculpt(),res:0.055f64,aoR:0.07f64,aoK:1.3f64};
    let body=sdf.ball(r.zero(),None,r.point(0.1f64,0.05f64,0.06f64));
    return s.bake(s.add(sc,body,Some(tag()),s.defaults()),q);
}
fn test_body_capture()->Bool {
    let a=first();
    return length(a.points)==26 && a.next.nextGroup==2 &&
        n.range(a.scene.settings.random,0f64,1f64).value==0.025103001855313778f64 &&
        a.points.map(fn(p)=>p.center.x==0.0274670324174725 && p.center.y==0.04807692307692308 &&
        p.normal.z==0.08485837638434394 && p.shade==0.03480720476831431).at_or(0,false);
}
fn test_repeated_capture()->Bool {
    let a=first();
    let leg=s.taper([r.point(0f64,0.2f64,0f64),r.zero()],0.05f64,0.04f64);
    let z=s.bake(s.add(a.next,leg,Some(tag()),s.defaults()),consume(a.scene));
    return length(z.points)==40 && z.next.nextGroup==3 &&
        n.range(z.scene.settings.random,0f64,1f64).value==0.5474475095979869f64 &&
        z.points.map(fn(p)=>p.center.x==0.04875 && p.center.y==0.175 &&
        p.normal.z==0.12023702413546063 && p.shade==0.04829765017368176).at_or(0,false);
}
