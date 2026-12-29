module Studio.TypeSurfaceTests;
import "../src/porttype_core.ink" as t;
import "../src/porttype_geometry.ink" as g;
import "../src/sprite_surface.ink" as surface;
import "../src/rig_bake.ink" as rig;
import "../src/gaussian.ink" as gaussian;
import "../src/sculpt_capture.ink" as sculpt;
import "../src/splat_builder.ink" as builder;
import "../src/rig.ink" as r;

fn blank()->t.TextRun {
    return t.TextRun{font:t.bitmap(),text:"",size:0f64,glyphs:[],lines:[],width:0f64,height:0f64};
}
fn bitmapRun(word:String)->t.TextRun {
    return t.layout(word,t.bitmap(),t.LayoutOptions{..t.layoutDefaults(),size:0.8f64}).fold(fn(v)=>v,fn(e)=>blank());
}
fn settings()->g.SpriteOptions {
    return g.SpriteOptions{..g.spriteDefaults(),width:256,pixelsPerEm:8f64,scrambleChars:"VA"};
}
fn emptySprites()->g.Sprites {
    let image=surface.Raster{width:0,height:0,pixels:[]};
    let mesh=surface.Mesh{atlas:surface.Atlas{image:image,history:surface.fresh()},vertices:[],
        normalPixels:[],geometry:surface.freshGeometry()};
    return g.Sprites{mesh:mesh,tiles:[],range:surface.Range{first:0,count:0},next:g.Cursor{x:0,y:0,shelf:0}};
}
fn scrambled(run:t.TextRun,time:f64)->List<g.Frame> {
    let s=g.Scramble{..g.scramble(),chars:"VA",seed:6f64};
    let options=g.Options{..g.defaults(),position:r.point(0f64,time,0f64),scramble:Some(s)};
    return g.pose(run,time,options).fold(fn(v)=>v,fn(e)=>[]);
}
fn update(s:g.Sprites,frames:List<g.Frame>)->g.Sprites {
    return g.updateSprites(s,frames).fold(fn(v)=>v,fn(e)=>emptySprites());
}
fn test_sprite_geometry_history()->Bool {
    let run=bitmapRun("AV A");
    let before=g.sprites(run,settings()).fold(fn(v)=>v,fn(e)=>emptySprites());
    let a=update(before,scrambled(run,0.4f64));
    let again=update(a,scrambled(run,0.4f64));
    let b=update(again,scrambled(run,2f64));
    let pixels=before.mesh.atlas.image;
    let change=surface.GeometryChange{revision:1f64,first:0,count:24};
    return a.mesh.geometry.revision==1f64 && again.mesh.geometry.revision==1f64 && b.mesh.geometry.revision==2f64 &&
        a.mesh.geometry.changes==[change] && length(b.mesh.vertices)==length(run.glyphs)*6*5 &&
        a.mesh.vertices!=before.mesh.vertices && a.mesh.vertices==again.mesh.vertices &&
        a.mesh.atlas==before.mesh.atlas && b.mesh.atlas==before.mesh.atlas && pixels.width==256 && pixels.height==9 &&
        length(pixels.pixels.filter(fn(v)=>v>0))==116 && before.tiles.map(fn(tile)=>tile.ch)==["A","V"," "] &&
        before.mesh.vertices.take(5)==[-0.1,0.8,0.0,0.5,0.5] && a.mesh.vertices.take(5)==[-0.1,1.2,0.0,7.5,0.5] &&
        b.mesh.vertices.take(5)==[-0.1,2.8,0.0,0.5,0.5];
}
fn invalid(f:g.Frame)->g.Frame {
    let p=r.point(f64_from_bits(0x7ff8000000000000),0f64,0f64);
    return g.Frame{..f,transform:r.Transform{..f.transform,offset:p}};
}
fn test_reject_bad_frames_before_writing()->Bool {
    let run=t.kitLayout("AV",None,t.layoutDefaults()).fold(fn(v)=>v,fn(e)=>blank());
    let atlas=g.sprites(run,g.SpriteOptions{..g.spriteDefaults(),width:256}).fold(fn(v)=>v,fn(e)=>emptySprites());
    let before=atlas.mesh.vertices;
    let frames=g.pose(run,0f64,g.defaults()).fold(fn(v)=>v,fn(e)=>[]);
    let bad=frames.map(fn(f)=>if f.index==1 {invalid(f)} else {f});
    let wrong=frames.map(fn(f)=>g.Frame{..f,index:1});
    let missing=frames.map(fn(f)=>if f.index==1 {g.Frame{..f,ch:"?"}} else {g.Frame{..f,progress:0f64}});
    return g.updateSprites(atlas,bad)==Err("expected one finite, ordered pose per glyph") &&
        atlas.mesh.vertices==before && length(before)==60 && atlas.mesh.geometry.revision==0f64 &&
        !g.validFrames(wrong,2) && !g.validFrames(frames.take(1),2) &&
        !g.validFrames(frames.map(fn(f)=>g.Frame{..f,progress:1.1f64}),2) &&
        !g.validFrames(frames.map(fn(f)=>g.Frame{..f,opacity:-1f64}),2) &&
        !g.validFrames(frames.map(fn(f)=>g.Frame{..f,scale:0f64}),2) &&
        !g.validFrames(frames.map(fn(f)=>g.Frame{..f,ch:"AV"}),2) &&
        g.updateSprites(atlas,missing)==Err("reserve every scramble character") && update(atlas,frames)==atlas;
}
fn test_shelf_wrapping_tabs_and_sprite_reveal()->Bool {
    let run=bitmapRun("A\tV\nA");
    let options=g.SpriteOptions{..settings(),width:10,color:0x336699};
    let atlas=g.sprites(run,options).fold(fn(v)=>v,fn(e)=>emptySprites());
    let frames=g.pose(run,0f64,g.defaults()).fold(fn(v)=>v,fn(e)=>[]);
    let half=update(atlas,frames.map(fn(f)=>g.Frame{..f,progress:0.5f64}));
    let hidden=update(half,frames.map(fn(f)=>g.Frame{..f,opacity:0f64}));
    let image=atlas.mesh.atlas.image;
    return atlas.tiles.map(fn(v)=>v.ch)==["A"," ","V"] && atlas.tiles.map(fn(v)=>v.rect.y)==[0f64,0f64,9f64] &&
        image.width==10 && image.height==18 && image.pixels.filter(fn(v)=>v!=0).take(4)==[51,102,153,255] &&
        half.mesh.vertices.drop(5).take(5)==[0.25,0.8,0.0,3.5,0.5] &&
        hidden.mesh.vertices.take(5)==hidden.mesh.vertices.drop(5).take(5) && hidden.mesh.geometry.revision==2f64 &&
        g.sprites(run,g.SpriteOptions{..options,limit:17})==Err("sprite surface atlas is full") &&
        g.sprites(run,g.SpriteOptions{..options,width:6})==Err("sprite surface atlas is full") &&
        g.sprites(run,g.SpriteOptions{..options,color:0x1000000})==Err("invalid glyph raster options");
}
fn test_empty_atlas_no_dirty_range()->Bool {
    let a=g.sprites(bitmapRun(""),g.SpriteOptions{..g.spriteDefaults(),width:8}).fold(fn(v)=>v,fn(e)=>emptySprites());
    return a.range.count==0 && length(a.mesh.atlas.image.pixels)==32 && g.updateSprites(a,[])==Ok(a);
}

fn material()->rig.Binding {
    return rig.Binding{joints:vec2(0,0),blend:None,palette:vec4(1,2,0,0),tones:2,bias:0f64,alpha:3.0,eye:false};
}
fn label(text:String)->t.TextRun {
    return t.kitLayout(text,None,t.layoutDefaults()).fold(fn(v)=>v,fn(e)=>blank());
}
fn extrusion()->g.ExtrudeOptions {
    return g.ExtrudeOptions{..g.extrusionDefaults(material()),position:r.point(0f64,1f64,0f64),
        resolution:Some(0.07f64),firstJoint:7};
}
fn emptyLabel()->g.Extrusion {
    return g.Extrusion{parts:[],initial:[],firstJoint:0,depth:0f64,resolution:0f64,material:material()};
}
fn bake(run:t.TextRun,res:f64)->g.BoundText {
    let x=g.extrude(run,g.ExtrudeOptions{..extrusion(),resolution:Some(res)}).fold(fn(v)=>v,fn(e)=>emptyLabel());
    let s=g.stampText(sculpt.makeSculpt(),x);
    let baked=sculpt.bake(s,builder.makeBuilder(5,[0x0a1020,0x2e71ab,0xf8b855]));
    return g.bindText(x,baked.points);
}
fn animated(run:t.TextRun,time:f64)->List<g.Frame> {
    let w=g.Timing{..g.timing(),stagger:0.1f64};
    let a=g.Local{..g.local(),rotation:r.point(0f64,0.2f64,0f64)};
    let b=g.Local{..a,position:r.point(0f64,0.2f64,0f64)};
    let opts=g.Options{..g.defaults(),writeOn:Some(w),position:r.point(0f64,1f64,0f64),transforms:[a,b]};
    return g.pose(run,time,opts).fold(fn(v)=>v,fn(e)=>[]);
}
fn apply(state:g.BoundText,frames:List<g.Frame>)->g.BoundText {
    return g.updateText(state,frames).fold(fn(v)=>v,fn(e)=>g.BoundText{..state,samples:[],frames:[]});
}
fn visible(rows:List<g.Painted>)->u32 {return length(rows.filter(fn(p)=>p.alpha>0f64));}
fn sample(joint:u32,x:f32,y:f32)->gaussian.SkinPoint {
    let z=vec3(0.0,0.0,0.0);
    return gaussian.SkinPoint{center:vec3(x,y,-0.06),covariance0:z,covariance1:z,normal:z,joints:vec2(joint,joint),
        weight:0.0,shade:0.0,palette:vec4(1,2,0,0),tones:2,eye:false,alpha:3.0};
}
// ee23e527 tests/typography.test.js AV splats 0, 69, 72, 229, 283 and 286.
// Each glyph contributes a revealed, transitional and hidden sample at t=.5.
// An unrelated joint in the same stage is intentionally left alone.
fn selected(run:t.TextRun)->g.BoundText {
    let x=g.extrude(run,extrusion()).fold(fn(v)=>v,fn(e)=>emptyLabel());
    return g.bindText(x,[sample(7,0.010454545728862286,1.031818151473999),sample(7,0.5695454478263855,1.031818151473999),
        sample(7,0.550000011920929,1.0),sample(5,0.0,0.0),sample(8,0.6150000095367432,1.7000000476837158),
        sample(8,1.0166666507720947,1.6091666221618652),sample(8,1.0355556011199951,1.6697221994400024)]);
}
fn test_sdf_write_on_and_stable_ids()->Bool {
    let run=label("AV");
    let start=selected(run);
    let hidden=apply(start,animated(run,0f64));
    let half=apply(hidden,animated(run,0.5f64));
    let end=apply(half,animated(run,2f64));
    let rows=g.paintText(half);
    let first=rows.map(fn(p)=>p.position).at_or(0,r.zero());
    let other=rows.map(fn(p)=>p.position).at_or(3,r.zero());
    return length(end.frames)==2 && length(start.samples)==6 && length(start.samples.filter(fn(p)=>p.owner==0))==3 &&
        visible(g.paintText(hidden))==0 && visible(rows)==4 && visible(g.paintText(end))==6 &&
        end.repaint==[0,1,2,4,5,6] && start.samples==end.samples && length(apply(end,animated(run,2f64)).repaint)==0 &&
        rows.map(fn(p)=>p.alpha)==[3f64,1.3872894048690796f64,0f64,3f64,0.7104105353355408f64,0f64] &&
        first==r.point(-0.0016740084392949939f64,1.031818151473999f64,-0.06088099256157875f64) &&
        other==r.point(0.6024818420410156f64,1.9000000953674316f64,-0.06476407498121262f64);
}
fn test_live_bake()->Bool {
    let run=label(".");
    let start=bake(run,0.12f64);
    let hidden=apply(start,animated(run,0f64));
    let shown=apply(hidden,animated(run,2f64));
    let positions=start.samples.map(fn(p)=>p.base);
    return length(start.samples)==8 && visible(g.paintText(hidden))==0 &&
        visible(g.paintText(shown))==8 && shown.samples==start.samples &&
        positions.at_or(0,r.zero())==r.point(0.054999999701976776f64,1f64,-0.04500000178813934f64) &&
        positions.at_or(7,r.zero())==r.point(0f64,1.0549999475479126f64,0.04500000178813934f64);
}
fn test_baked_outline_contract()->Bool {
    let run=label("A V");
    let o=g.extrusionDefaults(material());
    let x=g.extrude(run,o).fold(fn(v)=>v,fn(e)=>emptyLabel());
    let noPoints=g.bindText(x,[]);
    let changed=x.initial.map(fn(f)=>g.Frame{..f,ch:"X"});
    let nan=f64_from_bits(0x7ff8000000000000);
    return x.depth==0.18f64 && x.resolution==1f64/38f64 && x.parts.map(fn(p)=>length(p.loops))==[2,0,1] &&
        x.parts.map(fn(p)=>p.index)==[0,1,2] && g.updateText(noPoints,changed)==Err("baked SDF glyph topology is fixed") &&
        g.updateText(noPoints,x.initial.take(2))==Err("expected one finite, ordered pose per glyph") &&
        g.extrude(run,g.ExtrudeOptions{..o,depth:Some(0f64)})==Err("expected positive depth/resolution and a finite position") &&
        g.extrude(run,g.ExtrudeOptions{..o,resolution:Some(nan)})==Err("expected positive depth/resolution and a finite position") &&
        g.extrude(run,g.ExtrudeOptions{..o,position:r.point(nan,0f64,0f64)})==Err("expected positive depth/resolution and a finite position") &&
        g.extrude(run,g.ExtrudeOptions{..o,tolerance:Some(-1f64)})==Err("invalid outline tolerance") &&
        g.extrude(run,g.ExtrudeOptions{..o,firstJoint:4294967295})==Err("glyph joint range overflow");
}

fn spriteStyle()->g.SpriteOptions {
    return g.SpriteOptions{..g.spriteDefaults(),width:14,pixelsPerEm:8f64};
}
fn firstGroup()->g.Sprites {
    let blue=g.SpriteOptions{..spriteStyle(),color:0x336699};
    return g.sprites(bitmapRun("A"),blue).fold(fn(v)=>v,fn(e)=>emptySprites());
}
fn secondGroup(first:g.Sprites)->g.Sprites {
    return g.appendSprites(bitmapRun("AV"),spriteStyle(),first.mesh,first.next).fold(fn(v)=>v,fn(e)=>emptySprites());
}
fn moved(group:g.Sprites,mesh:surface.Mesh,text:String,delta:r.Point)->g.Sprites {
    let bound=g.bindSprites(group,mesh).fold(fn(v)=>v,fn(e)=>emptySprites());
    let frames=g.pose(bitmapRun(text),0f64,g.Options{..g.defaults(),position:delta}).fold(fn(v)=>v,fn(e)=>[]);
    return update(bound,frames);
}
fn test_shared_atlas_geometry_ranges()->Bool {
    let a=firstGroup();
    let b=secondGroup(a);
    let first=moved(a,b.mesh,"A",r.point(0f64,0.25f64,0f64));
    let second=moved(b,first.mesh,"AV",r.point(0.5f64,0f64,0f64));
    let output=second.mesh.vertices;
    let history=[surface.GeometryChange{revision:1f64,first:0,count:6},surface.GeometryChange{revision:2f64,first:6,count:12}];
    return b.range.first==6 && b.range.count==12 && b.mesh.atlas.image.height==18 &&
        first.mesh.vertices.drop(30)==b.mesh.vertices.drop(30) && output.take(30)==first.mesh.vertices.take(30) &&
        output.take(5)==[-0.1,1.05,0.0,0.5,0.5] && output.drop(30).take(5)==[0.4,0.8,0.0,7.5,0.5] &&
        output.drop(60).take(5)==[1.0,0.8,0.0,0.5,9.5] && second.mesh.atlas==b.mesh.atlas &&
        surface.geometryUpdatesSince(second.mesh.geometry,0f64)==Some(history);
}
fn test_shared_atlas_rejections()->Bool {
    let a=firstGroup();
    let b=secondGroup(a);
    let start=g.Cursor{..a.next,x:15};
    let bad=g.SpriteOptions{..spriteStyle(),width:15};
    return g.bindSprites(b,a.mesh)==Err("invalid sprite geometry range") &&
        g.appendSprites(bitmapRun("AV"),spriteStyle(),a.mesh,start)==Err("invalid sprite packing cursor") &&
        g.appendSprites(bitmapRun("AV"),bad,a.mesh,a.next)==Err("invalid sprite atlas");
}
