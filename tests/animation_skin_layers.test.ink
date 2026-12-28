module Studio.AnimationSkinLayersTests;
import "../src/animation_skin_layers.ink" as layers;
import "../src/animation_skin_pose.ink" as live;
import "../src/animation_skin.ink" as skin;
import "../src/animation_correctives.ink" as c;
import "../src/deform_splats.ink" as d;
import "../src/rig.ink" as r;

// ee23e527 KIT.puppet, body slices [0,1.2], weighted at y=.75.
fn bind()->Result<live.Live,String> {
    let world=d.World{data:[0.0,0.75,0.0,1.0,1.0,0.0,0.0,2.0,1.0,0.0,1.0,0.0,0.0,0.0,0.0,0.0],frames:[],rows:[]};
    let v=skin.skin(world,[0],skin.Options{..skin.slices(2),from:Some(0f64),to:Some(1.2f64)})?;
    return live.bind(world,v.selection,skin.palette(2),true);
}
fn capture(s:live.Live)->Result<layers.Layer,String> {
    let j=layers.driver(0,90f64,[r.identity()]);
    let stroke=c.Stroke{at:r.point(0f64,0.65f64,0f64),move:r.point(0.1f64,0f64,0f64),radius:0.5f64};
    return layers.capture(s,"crease",[j],[stroke],[],[]);
}
fn check(s:live.Live,editor:layers.Editor,angle:f64)->Result<layers.Frame,String> {
    let rot=r.rotate_z(angle*r.pi()/180f64);
    let a=r.Transform{axes:rot,offset:r.zero()};
    let rig=skin.write(s.bones,0,[a,a])?;
    let posed=live.update(s,0f64,0f64,fn(t)=>rig,[])?;
    return layers.frame(editor,posed,[rot]);
}
fn run(s:live.Live,editor:layers.Editor)->Result<Bool,String> {
    let a=check(s,editor,0f64)?;
    let b=check(s,editor,45f64)?;
    let v=live.posed(b.display);
    let end=check(s,editor,90f64)?;
    return Ok(a.display.world.data.at_or(12,0.0)==2.0 && a.display.world.data.at_or(13,0.0)==3.0 &&
        live.posed(a.display).at_or(0,0.0)==0.092159994 && b.weights.at_or(0,0f64)>0.499999f64 &&
        v.at_or(0,0.0)==-0.49774659 && v.at_or(1,0.0)==0.56291354 && v.at_or(5,0.0)==0.002949119 &&
        end.weights==[0f64] && live.posed(end.display).at_or(0,0.0)==-0.75 && s.world.data.at_or(12,0.0)==1.0);
}
fn sequence()->Result<Bool,String> {
    let s=bind()?;
    let layer=capture(s)?;
    let editor=layers.set(s,[layer],[])?;
    return run(s,editor);
}
fn test_corrective_sequence()->Bool {return sequence().fold(fn(v)=>v,fn(e)=>false);}
fn reject()->Result<Bool,String> {
    let s=bind()?;
    let l=capture(s)?;
    return Ok(layers.set(s,[l,l],[]).fold(fn(v)=>false,fn(e)=>true) &&
        layers.set(s,[l],[true]).fold(fn(v)=>false,fn(e)=>true));
}
fn test_duplicate_and_external_owner()->Bool {return reject().fold(fn(v)=>v,fn(e)=>false);}
