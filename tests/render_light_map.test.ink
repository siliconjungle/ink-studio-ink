module Studio.RenderLightMapTests;
import "../src/rig.ink" as rig;
import "../src/render_light_map.ink" as lm;

fn melt()->lm.Rectangle {
    return lm.Rectangle{x: -2f64,z:3f64,width:2,height:2,y:2.18f64,
        colour:[1f64,0.26f64,0.048f64],light:[0f64,125f64,250f64,50f64],index:Some(0)};
}
fn test_bake()->Bool {
    return lm.create(0.25f64,10f64,-5f64).fold(fn(m)=>lm.install(m,[melt()]).fold(
        fn(v)=>lm.mix(v,None).pixels.at_or(1,0)==0x5506217d,fn(error)=>false),fn(error)=>false);
}
// Slate Crossing's room-light.js paints lava and veil water using these
// colours. The overlapping texels include a tie, saturation and a loss.
fn stream()->lm.Rectangle {
    return lm.Rectangle{x: -2f64,z:3f64,width:2,height:2,y:1.18f64,
        colour:[0.437f64,0.226f64,0.824f64],light:[0f64,125f64,255f64,49f64],index:Some(1)};
}
fn baked(fields:List<lm.Rectangle>)->Result<lm.LightMap,String> {
    let m=lm.create(0.25f64,10f64,-5f64)?;
    return lm.install(m,fields);
}
fn mixed(v:lm.LightMap)->Bool {
    let a=lm.mix(v,None);
    let b=lm.mix(a,Some([false,false]));
    let c=lm.mix(b,Some([true,false]));
    return a.active&&a.version==1&&a.pixels.at_or(0,0)==0x4e000000&&a.pixels.at_or(1,0)==0x4e6d3db4&&
        a.pixels.at_or(2,0)==0x4ede7bff&&a.pixels.at_or(3,0)==0x552a1847&&
        !b.active&&b.version==2&&b.pixels.at_or(1,1)==0&&c.active&&c.version==3&&c.pixels.at_or(1,0)==0x5506217d;
}
fn test_switches_and_dominant_height()->Bool {
    return baked([melt(),stream()]).fold(fn(v)=>mixed(v),fn(error)=>false);
}
fn sparse(v:lm.LightMap)->Bool {
    let a=lm.mix(v,Some([]));
    let g=lm.grid(a,false);
    let local=lm.grid(a,true);
    return a.active&&a.width==5&&a.height==3&&g.x==9.5f64&&g.z== -4.25f64&&g.inverse==4f64&&
        local.x== -0.5f64&&local.z==0.75f64&&a.pixels.at_or(7,1)==0&&a.pixels.at_or(9,0)==0x4e671c37;
}
fn test_unindexed_and_sparse_bounds()->Bool {
    return baked([melt(),lm.Rectangle{..stream(),x:1f64,z:4f64,index:None}]).fold(fn(v)=>sparse(v),fn(error)=>false);
}
fn lifecycle(v:lm.LightMap)->Bool {
    let a=lm.mix(v,None);
    let b=lm.dispose(a);
    let same=lm.install(a,[stream()]).fold(fn(m)=>!m.active&&m.version==1&&m.pixels.at_or(1,0)==0x5506217d,fn(e)=>false);
    let cleared=lm.install(a,[]).fold(fn(m)=>!m.active&&length(m.pixels)==0&&lm.mix(m,None).version==2,fn(e)=>false);
    return same&&cleared&&!b.active&&b.version==1&&length(b.fields)==0&&lm.grid(b,false).width==0f64;
}
fn test_reinstall_clear_dispose()->Bool {return baked([melt()]).fold(fn(v)=>lifecycle(v),fn(e)=>false);}
fn rejected(b:lm.Rectangle)->Bool {return baked([b]).fold(fn(v)=>false,fn(e)=>e=="Invalid light rectangle");}
fn test_invalid_inputs()->Bool {
    let b=melt();
    let transform=lm.create(0f64,0f64,0f64).fold(fn(v)=>false,fn(e)=>e=="Invalid light map transform");
    let bounds=baked([b,lm.Rectangle{..b,x:9007199254740991f64}]).fold(fn(v)=>false,fn(e)=>e=="Invalid light map extents");
    return transform&&bounds&&rejected(lm.Rectangle{..b,width:0})&&rejected(lm.Rectangle{..b,x:1.1f64})&&
        rejected(lm.Rectangle{..b,colour:[0f64,1f64,-0.1f64]})&&rejected(lm.Rectangle{..b,light:[1f64]});
}
fn near(a:f64,b:f64)->Bool {return a-b<1e-12f64&&b-a<1e-12f64;}
fn test_atlas_edges()->Bool {
    let g=lm.Grid{x:1f64,z:2f64,inverse:4f64,width:3f64};
    let n=rig.point(0f64,1f64,0f64);
    let a=lm.page_uv(rig.point(1f64,0f64,2f64),n,g,8f64,4f64,2f64);
    let b=lm.page_uv(rig.point(1.5f64,0f64,2.25f64),n,g,8f64,4f64,2f64);
    let c=lm.page_uv(rig.point(1.5f64,0f64,2.251f64),n,g,8f64,4f64,2f64);
    let d=lm.page_uv(rig.point(1f64,0f64,2f64),rig.point(-1f64,0f64,0f64),g,8f64,4f64,2f64);
    return a.inside&&a.u==0.6875f64&&a.v==0.125f64&&b.inside&&b.u==0.9375f64&&b.v==0.375f64&&!c.inside&&!d.inside;
}
fn test_bilinear_rgba()->Bool {
    let v=lm.sample([0x00000000,0xff0000ff,0xff00ff00,0x00ff0000],2,2,lm.UV{u:0.5f64,v:0.5f64,inside:true});
    return v.r==0.25f64&&v.g==0.25f64&&v.b==0.25f64&&v.a==0.5f64;
}
fn test_receiver_and_prop()->Bool {
    let a=lm.page_light(rig.point(-0.25f64,3.21f64,0.75f64),rig.point(0f64,0.7f64,0f64),1.7f64,lm.unpack(0x5506217d));
    let b=lm.reflect_page_light(rig.point(0.6f64,0.2f64,0.9f64),a,0.55f64);
    return near(a.x,0.26204251275870777f64)&&near(a.y,0.06917922336829886f64)&&near(a.z,0.012578040612417974f64)&&
        near(b.x,0.6361599800546098f64)&&near(b.y,0.21909246946883398f64)&&near(b.z,0.9004339197606553f64);
}
fn evaluate_bake(v:lm.LightMap)->Bool {
    let a=lm.mix(v,None);
    let p=rig.point(-0.25f64,85f64/7f64-10f64,0.75f64);
    let n=rig.point(0f64,1f64,0f64);
    let at=lm.evaluate(a,true,p,n,0f64);
    let expected=lm.page_light(p,n,0f64,lm.unpack(0x5506217d));
    let outside=lm.evaluate(a,false,p,n,0f64);
    let off=lm.evaluate(v,true,p,n,0f64);
    return near(at.x,expected.x)&&near(at.y,expected.y)&&near(at.z,expected.z)&&outside.x==0f64&&off.x==0f64;
}
fn test_baked_evaluation()->Bool {
    return baked([melt()]).fold(fn(v)=>evaluate_bake(v),fn(e)=>false);
}
fn test_raised_walk_and_underside()->Bool {
    let top=rig.point(0f64,1f64,0f64);
    let bottom=rig.point(0f64,-1f64,0f64);
    let p=rig.point(0f64,2f64,0f64);
    let field=lm.unpack(0x46ff0000);
    let a=lm.page_light(p,top,1f64,field);
    let b=lm.page_light(p,bottom,1f64,field);
    let c=lm.page_light(p,bottom,2f64,field);
    return a.z==0f64&&b.z>0f64&&b.z==c.z;
}
fn test_clipped_height_and_byte_assignment()->Bool {
    let a=lm.Rectangle{..melt(),y:40f64,light:[255f64,0f64,0f64,0f64]};
    let b=lm.Rectangle{..melt(),y: -20f64,light:[1f64,0f64,0f64,0f64]};
    return baked([a,b]).fold(fn(v)=>lm.mix(v,None).pixels.at_or(0,0)==0xff0c42ff&&
        lm.mix(v,None).pixels.at_or(1,1)==0,fn(e)=>false);
}
fn uploads(v:lm.LightMap)->Result<Bool,String> {
    let a=lm.mix(v,None);
    let first=lm.bind(a,None)?;
    let again=lm.bind(a,Some(first.stamp))?;
    let changed=lm.bind(lm.mix(a,Some([true,false])),Some(first.stamp))?;
    let larger=lm.install(a,[melt(),lm.Rectangle{..stream(),x:1f64}])?;
    let resized=lm.bind(lm.mix(larger,None),Some(first.stamp))?;
    return Ok(first.allocate&&first.replace&&!first.update&&!again.allocate&&!again.replace&&!again.update&&
        !changed.allocate&&!changed.replace&&changed.update&&!resized.allocate&&resized.replace&&!resized.update);
}
fn test_texture_reuse()->Bool {
    return baked([melt(),stream()]).fold(fn(v)=>uploads(v).fold(fn(ok)=>ok,fn(e)=>false)&&
        lm.bind(v,None).fold(fn(a)=>false,fn(e)=>e=="Cannot bind an inactive light map"),fn(e)=>false);
}
// The reference compares e to the current accumulated RGB maximum,
// not to the maximum prior light[] value and not to the new tinted RGB.
fn test_compares_untinted_intensity_against_accumulated_rgb()->Bool {
    let a=lm.Rectangle{..melt(),light:[100f64,0f64,0f64,0f64]};
    let b=lm.Rectangle{..stream(),light:[100f64,0f64,0f64,0f64]};
    let c=lm.Rectangle{..a,y:0f64,light:[143f64,0f64,0f64,0f64]};
    return baked([a,b,c]).fold(fn(v)=>lm.mix(v,None).pixels.at_or(0,0)==0x4e5e56ff,fn(e)=>false);
}

// Original room planner + transport pixels from tests/rebirth-bounce.mjs.
// Daylight on a dry floor must not read snow weight as distance to ice.
fn test_incident_surface_response()->Bool {
    let p=rig.point(0f64,0f64,0f64);
    let n=rig.point(0f64,1f64,0f64);
    let meadow=lm.page_light(p,n,0f64,lm.unpack(0x491452cf));
    let abbey=lm.page_light(p,n,0f64,lm.unpack(0x46010616));
    let hearth=lm.page_light(p,n,0f64,lm.unpack(0x4a0b389f));
    let blue=lm.page_light(p,n,0f64,lm.unpack(0x4a8e4c17));
    return near(lm.surface_response(meadow,2f64,0f64,0.63f64),0.63f64) &&
        near(lm.surface_response(abbey,2f64,0.5f64,0.63f64),0.315f64) &&
        near(lm.surface_response(hearth,0.32f64,0f64,0.63f64),0.1134f64) &&
        near(lm.surface_response(hearth,0.92f64,0f64,0.63f64),0.3717f64) &&
        near(lm.surface_response(blue,0.32f64,0f64,0.63f64),0.63f64) &&
        near(lm.surface_response(blue,2f64,1f64,0.63f64),0f64);
}
