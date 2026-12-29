module Studio.ShadeCutoutTests;

import "../src/rig.ink" as r;
import "../src/shade_cutouts.ink" as cutouts;
import "../src/shade_shadow_shell.ink" as shell;
import "../src/shade_shadow_mesh.ink" as mesh;
import "../src/shade_shadow_map.ink" as projection;
import "../src/shade_shadow_scene.ink" as scene;
import "../src/shade_depth.ink" as depth;
import "../src/render_shadow_art.ink" as art;
import "../src/splats_frames.ink" as frames;
import "shade_shadow_fixture.ink" as f;
import "shade_pbr_fixture.ink" as approx;

fn fail(q:cutouts.Source)->Bool {return cutouts.prepare(q,None).fold(fn(items)=>false,fn(e)=>true);}
fn planeCount(q:cutouts.Source)->u32 {return cutouts.prepare(q,None).fold(fn(items)=>length(items),fn(e)=>999);}
fn test_alpha_masks_reject_bad_face_ranges_nonplanar_faces_and_partial_slips()->Bool {
    let layer=f.layer();
    let face=f.face(false);
    let changed=mesh.Layer{..layer,vertices:buffer(layer.vertices).set(27,2.0).freeze()};
    let slip=mesh.Change{first:0,end:3,scale:mesh.uv(1f64,1f64),offset:mesh.uv(0f64,0f64),region:face.region};
    let partial=mesh.Layer{..layer,changes:[slip]};
    let whole=mesh.Layer{..layer,changes:[mesh.Change{..slip,end:6}]};
    let outside=cutouts.Face{..face,region:mesh.Region{..face.region,width:9}};
    return planeCount(f.source(whole,[face]))==1 && fail(f.source(partial,[face])) && fail(f.source(changed,[face])) &&
        fail(f.source(layer,[cutouts.Face{..face,first:1}])) && fail(f.source(layer,[outside])) &&
        fail(f.source(layer,[cutouts.Face{..face,subdivisions:0}])) && fail(f.source(layer,[cutouts.Face{..face,subdivisions:17}])) &&
        fail(f.source(mesh.Layer{..layer,pixels:[]},[face])) && fail(f.source(layer,buffer_fill(17,face).freeze()));
}
fn test_cutouts_respect_cast_masks_shell_switches_and_transparent_images()->Bool {
    let source=f.cutout(true);
    let clear:Buffer<u32>=buffer_fill(64,0);
    let transparent=mesh.Layer{..f.layer(),pixels:clear.freeze()};
    let masked=art.Mask{include:Some([art.Rule{fields:[art.text("object","gate")]}]),exclude:None};
    let disabled=cutouts.Source{..source,enabled:false};
    let plain=cutouts.prepare(cutouts.Source{..source,shells:false},None).fold(fn(rows)=>rows,fn(e)=>[]);
    let shapes=cutouts.geometry(plain);
    return planeCount(source)==1 && planeCount(disabled)==0 && planeCount(f.source(transparent,[f.face(true)]))==0 &&
        cutouts.prepare(source,Some(masked))==Ok([]) && length(shapes.triangles)==2 && shapes.shells==[];
}
fn test_shell_quantizes_depth_pairs_and_crops_and_resamples_words()->Bool {
    let shape=shell.shell(2,2,[1f64,0f64,1f64,0f64],[-1f64,-1f64,0f64,0f64]);
    let empty=shell.Shell{width:0,height:0,min:0f64,max:0f64,data:[]};
    let s=shape.fold(fn(optional)=>optional.fold(fn(q)=>q,fn(e)=>empty),fn(e)=>empty);
    let fitted=shell.fit(s,4,1);
    let cropped=shell.crop(s,mesh.Region{x:1,y:0,width:1,height:2});
    return s.min== -1f64 && s.max==1f64 && s.data==[4095,2048,8392703,8390656] &&
        fitted.data==[8392703,8392703,8390656,8390656] && cropped.data==[2048,8390656] &&
        shell.shell(2,2,[0f64],[0f64])==Ok(None) && shell.shell(1,1,[0f64],[1f64]).fold(fn(x)=>false,fn(e)=>true) &&
        shell.shell(1025,1,[1f64],[0f64]).fold(fn(x)=>false,fn(e)=>true);
}
fn test_mesh_alpha_modes_slips_and_signed_tile_addressing()->Bool {
    let l=f.layer();
    let atlas=mesh.image(l,f.region());
    let t=mesh.texture(atlas,l,0);
    let opaque=mesh.Texture{..t,opaque:true};
    let shifted=mesh.Change{first:0,end:6,scale:mesh.uv(1f64,1f64),offset:mesh.uv(-1f64,0f64),region:f.region()};
    let slide=mesh.Texture{..t,change:Some(shifted)};
    let repeat=mesh.Axis{start:0f64,size:8f64,scale:1f64,phase:0f64,mode:2};
    let mirror=mesh.Axis{..repeat,mode:3};
    let p=mesh.uv(0.5f64,0.5f64);
    return !mesh.sample(t,p) && mesh.sample(opaque,p) && mesh.sample(t,mesh.uv(1.5f64,1f64)) &&
        !mesh.sample(slide,mesh.uv(1.5f64,1f64)) && mesh.coordinate(-0.5f64,repeat)==7 &&
        mesh.coordinate(-0.5f64,mirror)==0 && mesh.coordinate(9.5f64,mirror)==6 && mesh.coordinate(9.5f64,repeat)==1;
}
fn sprite()->cutouts.Placement {
    let mask=cutouts.Band{depth:0.25f64,bounds:Some(mesh.Region{x:2,y:1,width:3,height:2}),alpha:[0,200,255,0,128,230,127,1]};
    return cutouts.Placement{id:"gate",visible:true,opacity:0.75f64,castsShadow:true,anchor:r.point(1f64,2f64,3f64),
        scale:2f64,yaw:0f64,pitch:0f64,rect:mesh.Region{x:1,y:1,width:4,height:2},pivot:mesh.uv(2f64,1f64),
        unitsPerPixel:0.125f64,bands:[mask],shell:None};
}
fn test_scenery_band_uses_frame_pivot_depth_crop_and_opacity_threshold()->Bool {
    let item=sprite();
    let source=cutouts.Source{..cutouts.empty(),sprites:[item]};
    let prepared=cutouts.prepare(source,None).fold(fn(rows)=>rows,fn(e)=>[]);
    let low=cutouts.Source{..source,sprites:[cutouts.Placement{..item,opacity:0.5f64}]};
    let hidden=cutouts.Source{..source,sprites:[cutouts.Placement{..item,visible:false}]};
    return length(prepared)==1 && planeCount(low)==0 && planeCount(hidden)==0 && planeCount(cutouts.Source{..source,scenery:false})==0 &&
        length(prepared.filter(fn(q)=>q.image.alpha==[200,255,0,230,127,1] && q.cutoff==171f64 &&
            approx.near(q.origin,r.point(0.75f64,2.25f64,2.5f64))))==1;
}
fn shadow(input:cutouts.Source,layers:List<mesh.Layer>,splats:List<frames.Frame>)->depth.Depth {
    let sun=f.sun();
    let axes=projection.axes(sun.direction);
    let built=scene.compile(input,layers,None).fold(fn(q)=>q,fn(e)=>scene.Scene{triangles:[],shells:[]});
    let footprint=scene.project(built,splats,axes);
    let grid=projection.grid(sun,axes,footprint.bounds);
    let values=scene.raster(footprint,grid);
    return depth.depth(grid,values.freeze(),[]);
}
fn read(d:depth.Depth,p:r.Point)->f64 {
    let s=depth.settings([Some(d)],None,0f64,None);
    return depth.visibility(s,0,p,r.identity().z);
}
fn test_original_projected_cutout_and_shell_grid_extents()->Bool {
    let base=frames.sample(f.world([]).splats,0f64,0);
    let card=shadow(f.cutout(false),[],[base]);
    let volume=shadow(f.cutout(true),[],[base]);
    let hole=r.point(-2.9f64,0f64,0f64);
    return card.grid.width==127 && card.grid.height==20 && volume.grid.width==127 && volume.grid.height==22 &&
        approx.close(volume.grid.minV,-0.47398630407424824f64) && approx.close(card.grid.texel,0.04878048780487805f64) &&
        read(card,f.center())==0f64 && read(volume,f.center())==0f64 && read(card,hole)==1f64 && read(volume,hole)==1f64;
}
fn test_original_splat_and_masked_mesh_block_on_the_plate()->Bool {
    let w=f.world(f.disk());
    let a=frames.sample(w.splats,0f64,0);
    let b=frames.sample(w.splats,0f64,2);
    let disk=shadow(cutouts.empty(),[],[a,b]);
    let triangles=shadow(cutouts.empty(),[f.layer()],[a]);
    return disk.grid.width==127 && disk.grid.height==105 && approx.close(disk.grid.bias,0.03627314694800256f64) &&
        read(disk,f.center())==0f64 && read(triangles,f.center())==0f64 && read(triangles,r.point(-2.9f64,0f64,0f64))==1f64;
}
