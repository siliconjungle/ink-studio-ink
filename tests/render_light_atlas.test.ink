module Studio.RenderLightAtlasTests;
import "../src/render_light_atlas.ink" as atlas;
import "../src/render_light_map.ink" as lm;
import "../src/rig.ink" as rig;

// Recorded texImage2D / texSubImage2D offsets and complete little-endian
// words from Slate Crossing render/sprite-surfaces.js bindSheet with
// KIT.rendering.lightMap.create({step:.5,dx:10,dz:-4}). Two indexed
// lamps overlap. The nine sheet texels are distinct to catch pitch errors.
fn warm()->lm.Rectangle {
    return lm.Rectangle{x: -1f64,z:0f64,y:1f64,width:2,height:2,colour:[1f64,0.6f64,0.15f64],
        light:[255f64,10f64,20f64,30f64],index:Some(0)};
}
fn cool()->lm.Rectangle {
    return lm.Rectangle{..warm(),index:Some(1),colour:[0f64,0.5f64,1f64],light:[255f64,20f64,40f64,60f64]};
}
record Frame {image:atlas.Sheet,lights:lm.LightMap,view:atlas.Binding,}
fn frame(old:atlas.Atlas,image:atlas.Sheet,lights:lm.LightMap)->Result<Frame,String> {
    let view=atlas.bind(old,image,atlas.spill(2,lights))?;
    return Ok(Frame{image:image,lights:lights,view:view});
}
fn initial()->Result<Frame,String> {
    let m=lm.create(0.5f64,10f64,-4f64)?;
    let both=lm.install(m,[warm(),cool()])?;
    return frame(atlas.empty(),atlas.sheet(1,1,3,3,[1,2,3,4,5,6,7,8,9]),lm.mix(both,None));
}
fn column()->atlas.Region {return atlas.Region{x:1,y:1,width:1,height:2};}
fn brush()->Result<Frame,String> {
    let s=initial()?;
    let base=atlas.sheet(1,2,3,3,[1,2,3,4,55,6,7,88,9]);
    return frame(s.view.next,atlas.Sheet{..base,patch:Some(column())},s.lights);
}
fn switched()->Result<Frame,String> {
    let s=brush()?;
    return frame(s.view.next,s.image,lm.mix(s.lights,Some([false,true])));
}
fn missed()->Result<Frame,String> {
    let s=switched()?;
    let base=atlas.sheet(1,4,3,3,[77,2,3,4,55,6,7,88,9]);
    return frame(s.view.next,atlas.Sheet{..base,patch:Some(column())},s.lights);
}
fn resized()->Result<Frame,String> {
    let s=missed()?;
    let field=lm.install(s.lights,[lm.Rectangle{..warm(),width:1,height:4}])?;
    return frame(s.view.next,s.image,lm.mix(field,None));
}
fn paintAll()->atlas.Write {return atlas.Write{x:0,y:0,width:3,height:3,stride:3,first:0};}
fn side()->atlas.Write {return atlas.Write{x:3,y:0,width:2,height:2,stride:2,first:0};}
fn initialized(v:atlas.Binding)->Bool {
    return v.replaced && v.next.width==5 && v.next.height==3 &&
        v.paint==Some(paintAll()) && v.glow==Some(side()) &&
        v.next.pixels==[1,2,3,1308622847,1293291530,4,5,6,1294671892,1296117790,7,8,9,0,0];
}
fn unchanged(s:Frame)->Bool {
    return frame(s.view.next,s.image,s.lights).fold(fn(t)=> !t.view.replaced &&
        t.view.paint==None && t.view.glow==None && t.view.next==s.view.next,fn(error)=>false);
}
fn test_allocate_and_reuse_the_higher_sheet()->Bool {
    return initial().fold(fn(s)=>initialized(s.view) && unchanged(s),fn(error)=>false);
}
fn test_a_vertical_brush_has_pitch_and_byte_offset_independent_of_the_strip()->Bool {
    let patch=atlas.Write{x:1,y:1,width:1,height:2,stride:3,first:4};
    return brush().fold(fn(s)=> !s.view.replaced && s.view.paint==Some(patch) && s.view.glow==None &&
        s.view.next.pixels==[1,2,3,1308622847,1293291530,4,55,6,1294671892,1296117790,7,88,9,0,0],fn(error)=>false);
}
fn test_switching_a_lamp_uploads_the_strip_and_preserves_both_brush_pixels()->Bool {
    return switched().fold(fn(s)=> !s.view.replaced && s.view.paint==None && s.view.glow==Some(side()) &&
        s.view.next.pixels==[1,2,3,1308590080,1293158912,4,55,6,1294472192,1295785472,7,88,9,0,0],fn(error)=>false);
}
fn test_a_skipped_brush_revision_refreshes_the_whole_sheet()->Bool {
    return missed().fold(fn(s)=> !s.view.replaced && s.view.paint==Some(paintAll()) && s.view.glow==None &&
        s.view.next.pixels==[77,2,3,1308590080,1293158912,4,55,6,1294472192,1295785472,7,88,9,0,0],fn(error)=>false);
}
fn test_light_strip_taller_than_the_sheet_changes_stride_and_clears_old_padding()->Bool {
    let glow=atlas.Write{x:3,y:0,width:1,height:4,stride:1,first:0};
    return resized().fold(fn(s)=>s.view.replaced && s.view.next.width==4 && s.view.next.height==4 &&
        s.view.paint==Some(paintAll()) && s.view.glow==Some(glow) &&
        s.view.next.pixels==[77,2,3,1294375423,4,55,6,1291978250,7,88,9,1292045332,0,0,0,1292177950],fn(error)=>false);
}
fn off(s:Frame)->Bool {
    let lamps=lm.mix(s.lights,Some([false,false]));
    return frame(s.view.next,s.image,lamps).fold(fn(t)=>t.view.replaced && t.view.glow==None &&
        t.view.next.width==3 && t.view.next.height==3 && t.view.next.pixels==[77,2,3,4,55,6,7,88,9] &&
        atlas.sample(t.view,true,rig.zero(),rig.point(0f64,1f64,0f64),0f64)==rig.zero(),fn(error)=>false);
}
fn test_extinguishing_the_last_lamp_restores_a_sheet_only_image()->Bool {
    return resized().fold(fn(s)=>off(s),fn(error)=>false);
}
// The same world receiver is evaluated by the original single-texture
// filter and by the shared texture. The first column touches the paint.
fn agrees(s:Frame,local:Bool,p:rig.Point)->Bool {
    let n=rig.point(0f64,1f64,0f64);
    let expected=lm.evaluate(s.lights,local,p,n,0.48f64);
    let actual=atlas.sample(s.view,local,p,n,0.48f64);
    let delta=rig.sub(expected,actual);
    return expected.z>0f64 && rig.dot(delta,delta)<0.00000000000000000001f64;
}
fn receiving(s:Frame)->Bool {
    let n=rig.point(0f64,1f64,0f64);
    return agrees(s,true,rig.point(-0.5f64,1f64,0f64)) &&
        agrees(s,true,rig.point(-0.25f64,1f64,0.25f64)) &&
        agrees(s,false,rig.point(9.75f64,1f64,-3.75f64)) &&
        atlas.sample(s.view,true,rig.point(-0.51f64,1f64,0f64),n,0f64)==rig.zero() &&
        atlas.sample(s.view,true,rig.point(0f64,1f64,0.51f64),n,0f64)==rig.zero();
}
fn test_local_world_and_edge_samples_ignore_the_sheet_and_unused_rows()->Bool {
    return brush().fold(fn(s)=>receiving(s),fn(error)=>false) && switched().fold(fn(s)=>receiving(s),fn(error)=>false);
}
fn changed(s:Frame)->Bool {
    let other=atlas.sheet(7,1,3,3,[88,2,3,4,5,6,7,8,9]);
    let fresh=frame(s.view.next,other,s.lights).fold(fn(t)=>t.view.replaced &&
        t.view.next.pixels.at_or(0,0)==88 && t.view.glow==Some(side()),fn(error)=>false);
    return fresh && atlas.bind(s.view.next,s.image,atlas.spill(3,s.lights)).fold(fn(v)=>initialized(v),fn(error)=>false);
}
fn test_replacing_either_source_at_an_equal_revision_repaints_the_atlas()->Bool {
    return initial().fold(fn(s)=>changed(s),fn(error)=>false);
}
fn rejected(s:Frame)->Bool {
    let base=atlas.sheet(1,2,3,3,s.image.pixels);
    let bad=atlas.Region{x:2,y:0,width:2,height:1};
    let image=atlas.Sheet{..base,patch:Some(bad)};
    let short=atlas.Sheet{..base,pixels:[1]};
    let map=lm.LightMap{..s.lights,pixels:[1]};
    return frame(s.view.next,image,s.lights).fold(fn(v)=>false,fn(error)=>true) &&
        frame(s.view.next,short,s.lights).fold(fn(v)=>false,fn(error)=>true) &&
        frame(s.view.next,s.image,map).fold(fn(v)=>false,fn(error)=>true) && unchanged(s);
}
fn test_invalid_row_crossing_or_short_input_leaves_the_resident_image_usable()->Bool {
    return initial().fold(fn(s)=>rejected(s),fn(error)=>false);
}
