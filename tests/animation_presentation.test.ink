module StudioAnimationPresentationTests;
import "../src/animation_presentation.ink" as p;
import "../src/animation_clip.ink" as c;
import "../src/geometry_math.ink" as m;
fn close(x:f64,y:f64)->Bool {return m.abs(x-y)<1e-9f64;}
fn shot()->c.Shot {return c.shot(c.clip("impact",2f64,false,[]),p.presetAt("heavy-impact",0.5f64));}
fn test_preset()->Bool {
    let s=shot();
    let v=c.present(s,0.56f64);
    return s.cues.map(fn(row)=>row.id)==["heavy-impact-0","heavy-impact-1","heavy-impact-2","heavy-impact-3"]&&
        v.animTime==0.5f64&&c.time(s.source,0.56f64)==v.animTime&&close(v.camera.rotation,-0.40972966803902133f64)&&
        close(v.camera.scale,1.0423586380057632f64)&&v.overlays.map(fn(row)=>row.blend)==["screen"];
}
fn test_show()->Bool {
    let a=p.show(c.present(shot(),0.56f64),[0x204060,0x102030],p.defaults());
    let b=p.show(c.present(shot(),0.9f64),[0x204060,0x102030],p.defaults());
    return a.kick.fold(fn(v)=>close(v.x,-0.002592979373743058f64)&&close(v.y,-0.03921050586221655f64),fn(unit)=>false)&&
        a.grade==Some([0.125490203499794,0.250980406999588,0.3764705955982208,0.5834422707557678,0.5579819679260254,0.49419453740119934])&&b.grade==None&&b.zoom==None&&b.kick==None;
}
