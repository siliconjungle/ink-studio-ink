module Studio.AnimationPlaybackTests;
import "../src/animation_playback.ink" as play;
import "../src/animation_curve_binding.ink" as cb;
import "../src/animation_skin_layers.ink" as layers;
import "../src/animation_correctives.ink" as corrective;
import "../src/animation_spine.ink" as spine;
import "../src/animation_spine_pose.ink" as packed;
import "../src/animation_clip.ink" as clip;
import "../src/animation_skin.ink" as skin;
import "../src/animation_skin_pose.ink" as live;
import "../src/rig.ink" as r;
import "../src/deform_splats.ink" as d;

// KIT.acts.clip("attack") drives KIT.puppet at 0, .21 and .33.
fn rig()->Result<play.Rig,String> {
    let w=d.World{frames:[],rows:[],data:[
        0.0,0.0,0.0,1.0,1.0,0.0,0.0,2.0,1.0,0.0,1.0,0.0,0.0,0.0,0.0,0.0,
        0.0,0.5,0.0,1.0,1.0,0.0,0.0,2.0,1.0,0.0,1.0,0.0,0.0,0.0,0.0,0.0,
        0.0,1.0,0.0,1.0,1.0,0.0,0.0,2.0,1.0,0.0,1.0,0.0,0.0,0.0,0.0,0.0]};
    let body=play.part(w,[0,1,2],skin.slices(2),1,Some(r.zero()),None)?;
    return play.create(w,[body],true);
}
fn run()->Result<Bool,String> {
    let s=rig()?;
    let a=clip.Clip{..clip.action("attack",clip.defaults()),cues:[clip.Cue{at:0.05f64,id:"start"},clip.Cue{at:0.3f64,id:"impact"}]};
    let first=play.update(s,a,0f64,0f64,[])?;
    let mid=play.update(first.rig,a,0.21f64,0.21f64,[])?;
    let last=play.update(mid.rig,a,0.33f64,0.12f64,[])?;
    let p=live.posed(mid.draw.display);
    return Ok(live.posed(first.draw.display).at_or(16,0.0)==-0.044122506 && p.at_or(16,0.0)==0.18367238 &&
        p.at_or(17,0.0)==0.46386832 && p.at_or(21,0.0)==-0.02076474 &&
        live.posed(last.draw.display).at_or(16,0.0)==0.0919602 && mid.play.passed==["start"] && last.play.passed==["impact"]);
}
fn test_playback()->Bool {return run().fold(fn(ok)=>ok,fn(e)=>false);}

// One curve shares the spine's two stations. Slot 0 is the unmoved root.
// Its carriers must be driven before the sculpt adds private bone slots.
fn connected()->Result<play.Rig,String> {
    let w=d.World{frames:[],rows:[],data:[
        0.0,0.0,0.0,1.0,1.0,0.0,0.0,2.0,1.0,0.0,1.0,0.0,0.0,0.0,0.0,0.0,
        0.0,0.5,0.0,1.0,1.0,0.0,0.0,2.0,1.0,0.0,1.0,0.0,0.0,0.0,0.0,0.0,
        0.0,1.0,0.0,1.0,1.0,0.0,0.0,2.0,1.0,0.0,1.0,0.0,0.0,0.0,0.0,0.0,
        0.0,0.75,0.0,1.0,1.0,0.0,0.0,2.0,1.0,0.0,1.0,0.0,0.1,0.25,0.0,-161291.375]};
    let body=play.part(w,[0,1,2],skin.slices(3),1,Some(r.zero()),None)?;
    let s=play.create(w,[body],true)?;
    let k=cb.Knots{points:[r.point(0f64,0.5f64,0f64),r.identity().y],normals:[],up:r.identity().x};
    let b=cb.bind(3,k,false,false,[cb.segment(0,0.1f64,1f64)])?;
    let curve=play.Curve{binding:b,weights:[cb.joint(1),cb.joint(2)],autoClosed:false,active:[]};
    return Ok(play.Rig{..s,bindings:[curve]});
}
fn painted(s:play.Rig)->Result<play.Rig,String> {
    let j=layers.driver(0,90f64,[r.identity()]);
    let stroke=corrective.Stroke{at:r.point(0f64,0.5f64,0f64),move:r.point(0.1f64,0f64,0f64),radius:0.2f64};
    let layer=layers.capture(s.surface.state,"mark",[j],[stroke],[],[])?;
    return play.setLayers(s,[layer],[]);
}
fn palette(s:play.Rig)->Result<play.Pose,String> {
    let line=spine.spine([r.point(0f64,0.5f64,0f64),r.identity().y],1)?;
    let rest=packed.create(line);
    let moved=packed.Pose{..rest,positions:rest.positions.map(fn(p)=>r.add(p,r.identity().x))};
    let c=packed.Controls{twist:[],squash:[]};
    let result=packed.drive(line,moved,1,s.surface.state.bones,c)?;
    return Ok(play.Pose{palette:result.rig,rotations:[r.identity()]});
}
fn draw()->Result<Bool,String> {
    let s=connected()?;
    let a=painted(s)?;
    let pose=palette(a)?;
    let sample=clip.play(clip.clip("still",1f64,false,[]),0f64,0.2f64);
    let frame=play.frame(a,sample,pose,0.2f64,0.2f64,[])?;
    let data=live.posed(frame.draw.display);
    let cleared=play.setLayers(frame.rig,[],[])?;
    return Ok(data.at_or(16,0.0)==1.1 && data.at_or(48,0.0)==1.0 && frame.draw.weights==[1f64] &&
        live.posed(cleared.surface.state).at_or(16,0.0)==1.0 && cleared.editor.count==3);
}
fn test_spine_curve_and_sculpt()->Bool {return draw().fold(fn(ok)=>ok,fn(e)=>false);}
