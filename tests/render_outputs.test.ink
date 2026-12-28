module Studio.RenderOutputsTests;

import "../src/render_outputs.ink" as output;
import "../src/render_grid.ink" as grid;
import "../src/portlens_frames.ink" as lens;
import "../src/rig.ink" as rig;

// Source and expected planes from tests/render-outputs.test.js makeFrame
// run against src/render-outputs.js at ee23e527e767bd90a47edc8a817c6774dbfd7a83.
// Read each quartet of output bytes as a little-endian RGBA8 word.
fn infinity()->f64 {return f64_from_bits(9218868437227405312);}
fn camera()->lens.Camera {
    return lens.Camera{origin:rig.point(1f64,2f64,3f64),right:rig.point(1f64,0f64,0f64),
        up:rig.point(0f64,1f64,0f64),forward:rig.point(0f64,0f64,1f64),
        cx:1.5f64,cy:1f64,sx:2f64,sy:2f64,perspective:true};
}
fn signal()->output.Owner {return output.Owner{id:"signal",kind:"prop"};}
fn inputs()->output.Inputs {
    return output.Inputs{width:3,height:2,
        rgba:[4280161480,4280207380,4291302410,4281490160,4282135090,5908550],
        ids:[1,2,2,1,0,0],depth:[4f64,6f64,8f64,10f64,infinity(),infinity()],
        uv:[0.125f64,2.5f64,0.5f64,-1.5f64,0.75f64,0.25f64,1f64,0.5f64,0f64,0f64,0f64,0f64],
        owners:[None,Some(signal()),Some(output.surface("road"))],camera:Some(camera())};
}
fn failed(d:output.Inputs)->Bool {return output.create(d).fold(fn(f)=>false,fn(e)=>true);}
fn words(p:output.Plane)->List<u32> {
    let empty:List<u32>=[];
    return match p.data {output.Data.Words(a)=>a,output.Data.Values(v)=>empty,};
}
fn values(p:output.Plane)->List<f64> {
    let empty:List<f64>=[];
    return match p.data {output.Data.Words(a)=>empty,output.Data.Values(v)=>v,};
}
fn miss(r:Result<Option<output.Pick>,String>)->Bool {
    return r.fold(fn(p)=>p.fold(fn(row)=>false,fn(unit)=>true),fn(e)=>false);
}
fn masks()->Result<Bool,String> {
    let f=output.create(inputs())?;
    let all=output.mask(f,None)?;
    let one=output.mask(f,Some("signal"))?;
    let bad=output.mask(f,Some("missing")).fold(fn(p)=>false,fn(e)=>true);
    let empty=output.mask(f,Some("")).fold(fn(p)=>false,fn(e)=>true);
    return Ok(all.width==3 && all.height==2 && all.channels==1 && words(all)==[255,255,255,255,0,0] &&
        words(one)==[255,0,0,255,0,0] && bad && empty);
}
fn test_signal_mask_and_opaque_background_have_distinct_ownership()->Bool {
    return masks().fold(fn(ok)=>ok,fn(e)=>false);
}
fn selections()->Result<Bool,String> {
    let f=output.create(inputs())?;
    let p=output.pick(f,0.9f64,0.3f64)?;
    let exact=output.Pick{x:0,y:0,id:1,owner:signal(),depth:4f64,u:0.125f64,v:2.5f64,
        rgba:4280161480,position:Some(rig.point(-1f64,3f64,7f64))};
    let a=output.pickUV(f,0.3f64,0.1f64,false)?;
    let b=output.pickUV(f,0.3f64,0.1f64,true)?;
    let road=output.Pick{x:1,y:0,id:2,owner:output.surface("road"),depth:6f64,u:0.5f64,v:-1.5f64,
        rgba:4280207380,position:Some(rig.point(1f64,3.5f64,9f64))};
    return Ok(p.fold(fn(q)=>q==exact,fn(unit)=>false) && p==a && b.fold(fn(q)=>q==road,fn(unit)=>false));
}
fn test_surface_uvs_use_first_and_last_texel_centers()->Bool {
    return selections().fold(fn(ok)=>ok,fn(e)=>false);
}
fn outside()->Result<Bool,String> {
    let f=output.create(inputs())?;
    return Ok(miss(output.pick(f,1f64,1f64)) && miss(output.pick(f,3f64,0f64)) &&
        miss(output.pick(f,-0.01f64,0f64)) && miss(output.pick(f,f64_from_bits(9221120237041090560),0f64)) &&
        miss(output.pickUV(f,1f64,1f64,false)) && miss(output.pickUV(f,1.1f64,0f64,true)));
}
fn test_picking_outside_or_on_unowned_pixels_misses()->Bool {
    return outside().fold(fn(ok)=>ok,fn(e)=>false);
}
fn rasterPlanes()->Result<Bool,String> {
    let f=output.create(inputs())?;
    let z=output.raster(f,"depth",-1f64)?;
    let uv=output.raster(f,"uv",infinity())?;
    return Ok(z.channels==1 && z.width==3 && z.height==2 && values(z)==[4f64,6f64,8f64,10f64,-1f64,-1f64] &&
        uv.channels==3 && values(uv)==[0.125f64,2.5f64,1f64,0.5f64,-1.5f64,1f64,0.75f64,0.25f64,1f64,
            1f64,0.5f64,1f64,0f64,0f64,0f64,0f64,0f64,0f64]);
}
fn test_depth_and_uv_rasters_preserve_misses_and_wrapping_uvs()->Bool {
    return rasterPlanes().fold(fn(ok)=>ok,fn(e)=>false);
}
fn imagePlanes()->Result<Bool,String> {
    let d=inputs();
    let f=output.create(d)?;
    let a=output.raster(f,"color",0f64)?;
    let b=output.raster(f,"ids",0f64)?;
    let image=output.image(f);
    let settings=grid.defaults("diamond");
    let p=grid.prepare(grid.Definition{..settings,size:2f64})?;
    let filtered=grid.apply(image,Some(p))?;
    return Ok(a.channels==4 && words(a)==d.rgba && b.channels==1 && words(b)==d.ids &&
        image.alpha && image.pixels==d.rgba &&
        filtered.pixels==[4280161480,4291302410,4291302410,4281490160,5908550,5908550]);
}
fn test_color_and_id_planes_feed_a_grid_without_flipping_or_replacing_the_capture()->Bool {
    return imagePlanes().fold(fn(ok)=>ok,fn(e)=>false);
}
fn positions()->Result<Bool,String> {
    let d=inputs();
    let f=output.create(d)?;
    let a=output.raster(f,"position",-7f64)?;
    let c=camera();
    let flat=output.create(output.Inputs{..d,camera:Some(lens.Camera{..c,perspective:false})})?;
    let b=output.raster(flat,"position",-7f64)?;
    let picked=output.pick(flat,0f64,0f64)?;
    let q=picked.fold(fn(hit)=>hit.position.fold(fn(p)=>p,fn(unit)=>rig.zero()),fn(unit)=>rig.zero());
    return Ok(q==rig.point(0.5f64,2.25f64,7f64) && a.channels==3 && b.channels==3 &&
        values(a)==[-1f64,3f64,7f64,1f64,3.5f64,9f64,5f64,4f64,11f64,-4f64,-0.5f64,13f64,
            -7f64,-7f64,-7f64,-7f64,-7f64,-7f64] &&
        values(b)==[0.5f64,2.25f64,7f64,1f64,2.25f64,9f64,1.5f64,2.25f64,11f64,0.5f64,1.75f64,13f64,
            -7f64,-7f64,-7f64,-7f64,-7f64,-7f64]);
}
fn test_camera_rays_preserve_perspective_and_orthographic_positions()->Bool {
    return positions().fold(fn(ok)=>ok,fn(e)=>false);
}
fn unavailable(f:output.Frame,channel:String,z:f64)->Bool {
    return output.raster(f,channel,z).fold(fn(p)=>false,fn(e)=>true);
}
fn noCamera()->Result<Bool,String> {
    let d=inputs();
    let f=output.create(output.Inputs{..d,camera:None})?;
    let picked=output.pick(f,1f64,0f64)?;
    return Ok(picked.fold(fn(hit)=>hit.position.fold(fn(p)=>false,fn(unit)=>true),fn(unit)=>false) &&
        unavailable(f,"position",0f64) && unavailable(f,"depth",infinity()) && unavailable(f,"normals",1f64));
}
fn test_without_a_camera_the_hit_remains_valid_but_has_no_position()->Bool {
    return noCamera().fold(fn(ok)=>ok,fn(e)=>false);
}
fn exceeded()->Result<Bool,String> {
    let d=inputs();
    let c=camera();
    let tiny=lens.Camera{..c,sx:f64_from_bits(2024)};
    let f=output.create(output.Inputs{..d,camera:Some(tiny)})?;
    let bad=output.pick(f,0f64,0f64).fold(fn(hit)=>false,fn(e)=>true);
    return Ok(bad && unavailable(f,"position",0f64));
}
fn test_nonfinite_world_position_rejects_both_pick_and_plane()->Bool {
    return exceeded().fold(fn(ok)=>ok,fn(e)=>false);
}
fn test_camera_basis_and_transform_validation()->Bool {
    let d=inputs();
    let c=camera();
    return failed(output.Inputs{..d,camera:Some(lens.Camera{..c,right:rig.zero()})}) &&
        failed(output.Inputs{..d,camera:Some(lens.Camera{..c,up:c.right})}) &&
        failed(output.Inputs{..d,camera:Some(lens.Camera{..c,sx:0f64})}) &&
        failed(output.Inputs{..d,camera:Some(lens.Camera{..c,cy:infinity()})});
}
fn test_owners_must_be_present_distinct_and_untrimmed()->Bool {
    let d=inputs();
    let first=signal();
    let bad=output.Owner{id:"road",kind:"  "};
    let good=output.Inputs{..d,owners:[None,Some(first),Some(output.surface(" signal "))]};
    return failed(output.Inputs{..d,owners:[]}) &&
        failed(output.Inputs{..d,owners:[Some(first),Some(first),Some(output.surface("road"))]}) &&
        failed(output.Inputs{..d,owners:[None,Some(first),None]}) &&
        failed(output.Inputs{..d,owners:[None,Some(first),Some(output.surface("signal"))]}) &&
        failed(output.Inputs{..d,owners:[None,Some(first),Some(output.surface("　"))]}) &&
        failed(output.Inputs{..d,owners:[None,Some(first),Some(bad)]}) && !failed(good);
}
fn test_aligned_buffers_and_per_pixel_ownership()->Bool {
    let d=inputs();
    return failed(output.Inputs{..d,width:4294967295,height:4294967295}) && failed(output.Inputs{..d,uv:[]}) &&
        failed(output.Inputs{..d,ids:[1,9,2,1,0,0]}) &&
        failed(output.Inputs{..d,depth:[4f64,6f64,8f64,10f64,0f64,infinity()]}) &&
        failed(output.Inputs{..d,depth:[4f64,-1f64,8f64,10f64,infinity(),infinity()]}) &&
        failed(output.Inputs{..d,rgba:[0,4280207380,4291302410,4281490160,4282135090,5908550]}) &&
        failed(output.Inputs{..d,uv:[0f64,0f64,0f64,0f64,0f64,0f64,0f64,0f64,0f64,0f64,infinity(),0f64]});
}
