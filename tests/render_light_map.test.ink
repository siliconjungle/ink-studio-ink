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

// Pinned InkLightMap mixes the same switch id twice and never queries
// unindexed transport. Words are the original little-endian RGBA8 rows.
fn runtimeSwitches(v:lm.LightMap)->Bool {
    let a=lm.mixWith(v,fn(i)=>i==4000000001);
    let b=lm.mixWith(a,fn(i)=>false);
    let c=lm.mixWith(b,fn(i)=>i==73);
    return a.active&&b.active&&c.active&&a.width==4&&a.height==3&&c.version==3&&
        a.pixels==[0x55000000,0x5506217d,0,0,0x550c41fa,0x55020d32,0x4e671c37,0x00020b29,0,0x4ed23a6f,0x4e280b16,0x000a34c8]&&
        b.pixels==[0,0,0,0,0,0x4e000000,0x4e671c37,0,0,0x4ed23a6f,0x4e280b15,0]&&
        c.pixels==[0x4e000000,0x4e671c37,0,0,0x4ed23a6f,0x4e280b15,0x4e671c37,0,0,0x4ed23a6f,0x4e280b15,0];
}
fn test_repeated_sparse_switch_and_unswitched_overlap()->Bool {
    let lit=lm.Rectangle{..melt(),index:Some(4000000001)};
    let dark=lm.Rectangle{..stream(),index:Some(73)};
    let fixed=lm.Rectangle{..stream(),index:None,x: -1f64,z:4f64};
    let extra=lm.Rectangle{..lit,x:0f64,z:4f64,y: -11f64,light:[0f64,41f64,1f64,200f64]};
    return baked([lit,dark,fixed,extra]).fold(fn(m)=>runtimeSwitches(m),fn(e)=>false);
}
fn test_typed_bytes_follow_javascript_intensity_conversion()->Bool {
    let inf=f64_from_bits(9218868437227405312);
    let nan=f64_from_bits(9221120237041090560);
    let odd=lm.Rectangle{..melt(),colour:[1f64,0f64,0.5f64],light:[-1.5f64,nan,inf,-inf]};
    return baked([odd]).fold(fn(m)=>lm.mix(m,None).pixels==[0x00ff00ff,0,0x55ff00ff,0],fn(e)=>false);
}
fn inactive(s:lm.Instance)->Bool {
    return lm.bindTo(s,0,0).fold(fn(b)=>false,fn(e)=>e=="Cannot bind an inactive light map");
}
fn firstUpload(b:lm.Binding)->Bool {
    return b.upload.allocate&&b.upload.replace&&!b.upload.update;
}
fn unitOnly(b:lm.Binding)->Bool {
    return !b.upload.allocate&&!b.upload.replace&&!b.upload.update&&b.release==None;
}
// One map moves from context 0 to 9. Both devices use multiple units.
// Compare the image, subimage and delete calls of the original binding.
fn beforeMove(v:lm.LightMap)->Result<lm.Binding,String> {
    let raw=lm.retain(v);
    let a=lm.bindTo(lm.mixOn(raw,fn(i)=>true),0,0)?;
    let again=lm.bindTo(a.next,0,3)?;
    let changed=lm.bindTo(lm.mixOn(again.next,fn(i)=>i==1),0,2)?;
    if !inactive(raw)||!firstUpload(a)||a.release!=None||a.unit!=0||!unitOnly(again)||again.unit!=3||
        changed.upload.allocate||changed.upload.replace||!changed.upload.update||changed.release!=None||
        changed.unit!=2||changed.upload.stamp.version!=2 {return Err("Unexpected initial texture actions");}
    return Ok(changed);
}
fn afterMove(changed:lm.Binding)->Result<lm.Instance,String> {
    let moved=lm.bindTo(changed.next,9,4)?;
    let again=lm.bindTo(moved.next,9,2)?;
    let off=lm.mixOn(again.next,fn(i)=>false);
    if !firstUpload(moved)||moved.release!=Some(0)||moved.unit!=4||moved.upload.stamp!=changed.upload.stamp||
        !unitOnly(again)||again.unit!=2||!inactive(off)||off.map.version!=3||off.map.active {
        return Err("Unexpected texture migration");
    }
    return Ok(off);
}
fn test_migrate_texture_without_a_version_change()->Bool {
    return baked([melt(),stream()]).fold(fn(m)=>beforeMove(m).fold(fn(b)=>afterMove(b).fold(
        fn(v)=>v.texture.fold(fn(t)=>t.context==9&&t.stamp.version==2,fn(u)=>false),fn(e)=>false),fn(e)=>false),fn(e)=>false);
}
fn renew(s:lm.Instance)->Result<lm.Binding,String> {
    let empty=lm.installOn(s,[])?;
    let fresh=lm.installOn(empty,[melt()])?;
    let back=lm.bindTo(lm.mixOn(fresh,fn(i)=>true),9,5)?;
    if !inactive(empty)||!inactive(fresh)||empty.map.version!=4||length(empty.map.pixels)!=0||
        back.release!=None||back.upload.allocate||back.upload.replace||!back.upload.update||back.upload.stamp.version!=5 {
        return Err("Failed to reuse context after empty install");
    }
    return Ok(back);
}
fn resize(back:lm.Binding)->Result<lm.Binding,String> {
    let column=lm.installOn(back.next,[lm.Rectangle{..melt(),width:1,height:4}])?;
    let resized=lm.bindTo(lm.mixOn(column,fn(i)=>true),9,6)?;
    if resized.release!=None||resized.upload.allocate||!resized.upload.replace||resized.upload.update||
        resized.upload.stamp!=lm.UploadStamp{width:1,height:4,version:6} {return Err("Stale dimensions");}
    return Ok(resized);
}
fn destroy(column:lm.Binding)->Result<Bool,String> {
    let first=lm.disposeOn(column.next);
    let again=lm.disposeOn(first.next);
    let fresh=lm.installOn(again.next,[melt()])?;
    let back=lm.bindTo(lm.mixOn(fresh,fn(i)=>true),9,7)?;
    return Ok(inactive(first.next)&&first.release==Some(9)&&again.release==None&&again.next==first.next&&
        first.next.map.version==6&&back.release==None&&firstUpload(back)&&back.upload.stamp.version==7);
}
fn test_clear_reuse_reshape_dispose_and_rebind()->Bool {
    let first=baked([melt(),stream()]).fold(fn(m)=>beforeMove(m),fn(e)=>Err(e));
    let off=first.fold(fn(b)=>afterMove(b),fn(e)=>Err(e));
    let back=off.fold(fn(s)=>renew(s),fn(e)=>Err(e));
    let column=back.fold(fn(b)=>resize(b),fn(e)=>Err(e));
    return column.fold(fn(b)=>destroy(b).fold(fn(ok)=>ok,fn(e)=>false),fn(e)=>false);
}

// SPILL_MAP in the surface shader uses rows 0 and 1 of a bigger texture.
// White neighbours on the left and underneath expose a wrong offset,
// vertical clip or filter coordinate. The map itself was remixed to make
// stale sampling from map.pixels observable.
fn atlasSample(v:lm.LightMap)->Bool {
    let texels:List<u32>=[0xffffffff,0xffffffff,0xffffffff,0x55000000,0x5506217d,
        0xffffffff,0xffffffff,0xffffffff,0x550c41fa,0x55020d32,
        0xffffffff,0xffffffff,0xffffffff,0xffffffff,0xffffffff,
        0xffffffff,0xffffffff,0xffffffff,0xffffffff,0xffffffff];
    let local=rig.point(-0.25f64,3.21f64,0.75f64);
    let middle=rig.point(9.625f64,85f64/7f64-10f64,-4.125f64);
    let past=rig.point(9.5f64,85f64/7f64-10f64,-3.999f64);
    let n=rig.point(0f64,0.7f64,0f64);
    let a=lm.mix(v,Some([false,true]));
    let edge=lm.evaluateAtlas(a,true,local,n,1.7f64,texels,5,4);
    let center=lm.evaluateAtlas(a,false,middle,n,1.7f64,texels,5,4);
    let expected=lm.evaluate(lm.mix(v,Some([true,false])),false,middle,n,1.7f64);
    return near(edge.x,0.26204251275870777f64)&&near(edge.y,0.06917922336829886f64)&&
        near(edge.z,0.012578040612417974f64)&&near(center.x,expected.x)&&near(center.y,expected.y)&&
        near(center.z,expected.z)&&expected.z>0f64&&lm.evaluateAtlas(a,false,past,n,1.7f64,texels,5,4)==rig.zero()&&
        lm.evaluateAtlas(v,true,local,n,1.7f64,texels,5,4)==rig.zero()&&
        lm.evaluateAtlas(a,true,local,n,1.7f64,texels,5,1)==rig.zero()&&
        lm.evaluateAtlas(a,true,local,n,1.7f64,texels.take(19),5,4)==rig.zero();
}
fn test_shared_atlas_uses_occupied_rows_and_instance_transform()->Bool {
    return baked([melt(),stream()]).fold(fn(v)=>atlasSample(v),fn(e)=>false);
}
