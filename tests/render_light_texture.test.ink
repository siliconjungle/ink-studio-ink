module Studio.RenderLightTextureTests;
import "../src/render_light_map.ink" as lm;
import "../src/rig.ink" as r;

// KIT.rendering.lightMap.create at ee23e527. Captured texImage2D,
// texSubImage2D and deleteTexture on two contexts. Texture unit changes
// leave the current bytes alone. Disabling blue in the next mix changes
// the source, but the device must retain its previous image until bind.
fn orange()->lm.Rectangle {
    return lm.Rectangle{x:1f64,z:3f64,height:1,width:2,y:1f64,colour:[1f64,0.4f64,0f64],
        light:[111f64,210f64],index:Some(0)};
}
fn blue()->lm.Rectangle {return lm.Rectangle{..orange(),index:Some(1),colour:[0f64,0f64,1f64]};}
fn first()->Result<lm.Binding,String> {
    let init=lm.create(0.5f64,2f64,1f64)?;
    let s=lm.installOn(lm.retain(init),[orange(),blue()])?;
    return lm.bindTo(lm.mixOn(s,fn(i)=>true),1,8);
}
fn words(s:lm.Instance)->List<u32> {
    return s.texture.fold(fn(t)=>t.pixels,fn(unit)=>[]);
}
fn stamp()->Result<Bool,String> {
    let a=first()?;
    let b=lm.bindTo(a.next,1,9)?;
    let pending=lm.mixOn(b.next,fn(i)=>i==0);
    let c=lm.bindTo(pending,1,8)?;
    let before:List<u32>=[1299131503,1305629906];
    let after:List<u32>=[1291857007,1291867346];
    return Ok(a.upload.replace && words(a.next)==before && !b.upload.replace && !b.upload.update && b.unit==9 &&
        words(pending)==before && pending.map.pixels==after && words(c.next)==after && c.upload.update && !c.upload.replace);
}
fn test_next_mix_does_not_leak_into_a_bound_unit_before_rebind()->Bool {
    return stamp().fold(fn(ok)=>ok,fn(error)=>false);
}
fn orangeBound()->Result<lm.Binding,String> {
    let a=first()?;
    let same=lm.bindTo(a.next,1,9)?;
    return lm.bindTo(lm.mixOn(same.next,fn(i)=>i==0),1,8);
}
fn inactive(off:lm.Instance,last:lm.Instance)->Bool {
    return lm.bindTo(off,1,7).fold(fn(v)=>false,fn(e)=>e=="Cannot bind an inactive light map") &&
        words(off)==words(last);
}
fn cleared()->Result<lm.Instance,String> {
    let b=orangeBound()?;
    let off=lm.installOn(b.next,[])?;
    if !inactive(off,b.next) {return Err("Inactive bind replaced live texture");}
    return Ok(off);
}
fn renew()->Result<lm.Binding,String> {
    let off=cleared()?;
    let next=lm.installOn(off,[blue()])?;
    return lm.bindTo(lm.mixOn(next,fn(i)=>true),1,7);
}
fn reshaped(s:lm.Binding)->Result<lm.Binding,String> {
    let source=lm.Rectangle{..blue(),width:1,height:2};
    let raw=lm.installOn(s.next,[source])?;
    return lm.bindTo(lm.mixOn(raw,fn(i)=>true),1,7);
}
fn edge(s:lm.Binding,x:f64,z:f64)->Bool {
    let p=r.point(x,1f64,z);
    let light=lm.sampleBound(s,false,p,r.identity().y,0f64);
    return light==lm.evaluate(s.next.map,false,p,r.identity().y,0f64) && light.z>0f64;
}
fn switched()->Result<Bool,String> {
    let horizontal=renew()?;
    let vertical=reshaped(horizontal)?;
    let top=r.point(3f64,1f64,2.5f64);
    let data:List<u32>=[1299120128,1305608192];
    return Ok(horizontal.upload.update && words(horizontal.next)==data && edge(horizontal,3f64,2.5f64) &&
        vertical.upload.replace && words(vertical.next)==data && edge(vertical,2.5f64,3f64) &&
        lm.sampleBound(vertical,false,top,r.identity().y,0f64)==r.zero());
}
fn test_reinstall_updates_then_reshape_replaces_even_with_identical_bytes()->Bool {
    return switched().fold(fn(ok)=>ok,fn(error)=>false);
}
fn moving()->Result<Bool,String> {
    let horizontal=renew()?;
    let firstDevice=reshaped(horizontal)?;
    let secondDevice=lm.bindTo(firstDevice.next,2,14)?;
    let gone=lm.disposeOn(secondDevice.next);
    let again=lm.disposeOn(gone.next);
    return Ok(secondDevice.upload.replace && secondDevice.upload.allocate && secondDevice.release==Some(1) &&
        words(secondDevice.next)==words(firstDevice.next) && secondDevice.unit==14 && edge(secondDevice,2.5f64,3f64) &&
        gone.release==Some(2) && again.release==None && length(words(again.next))==0);
}
fn test_device_handoff_rebuilds_the_unchanged_image_and_releases_each_owner_once()->Bool {
    return moving().fold(fn(ok)=>ok,fn(error)=>false);
}
