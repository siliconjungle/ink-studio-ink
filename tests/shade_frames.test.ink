module Studio.ShadeFrameTests;

import "../src/rig.ink" as r;
import "../src/splats_frames.ink" as frames;
import "../src/render_stage_select.ink" as selectors;
import "../src/render_shadow_art.ink" as art;
import "../src/shade_frames.ink" as carriers;
import "../src/shade_pbr.ink" as pbr;
import "shade_pbr_fixture.ink" as f;

fn row(xx:f32,yy:f32,zz:f32,flags:f32)->List<f32> {
    return [1.0,2.0,3.0,1.0,xx,0.0,0.0,0.0,yy,0.0,zz,flags,0.0,0.0,0.0,0.0];
}
fn world(data:List<f32>)->carriers.World {return carriers.world(frames.world(data));}
fn frame(w:carriers.World)->frames.Frame {return frames.sample(w.splats,0f64,0);}
fn normal(w:carriers.World)->r.Point {return carriers.splatNormal(w,0,frame(w));}
fn test_artist_normal_precedes_capture_and_regularized_covariance()->Bool {
    let plain=world(row(0.25,1.0,2.0,0.0));
    let capture=carriers.World{..plain,harmonics:[0.0,2.0,0.0]};
    let matrix=r.axes(r.point(1f64,1f64,0f64),r.point(0f64,0f64,1f64),r.point(0f64,0f64,0f64));
    let pose=frames.Frame{..frame(capture),worldNormal:matrix};
    let explicit=frames.Frame{..pose,normal:Some(r.identity().z)};
    let absent=carriers.World{..plain,harmonics:[0.0,-0.0,0.0]};
    return normal(plain)==r.identity().x && normal(absent)==r.identity().x && normal(capture)==r.identity().y &&
        carriers.splatNormal(capture,0,pose)==r.identity().x && carriers.splatNormal(capture,0,explicit)==r.identity().z;
}
fn test_unreliable_axes_stay_zero_and_posed_basis_changes_the_narrow_axis()->Bool {
    let w=world(row(0.25,1.0,2.0,0.0));
    let rotate=r.axes(r.identity().z,r.identity().y,r.scale(r.identity().x,-1f64));
    let basis=frames.Basis{anchor:r.identity(),covariance:Some(rotate)};
    let moved=frames.Frame{..frame(w),basis:basis};
    return normal(world(row(1.0,1.0,1.0,0.0)))==r.zero() && normal(world(row(0.0,0.0,0.0,0.0)))==r.zero() &&
        normal(world(row(-2.0,1.0,1.0,0.0)))==r.zero() && normal(world(row(1.0,1.0,0.98,0.0)))==r.zero() &&
        normal(world(row(1.0,1.0,0.97,0.0)))==r.identity().z && carriers.splatNormal(w,0,moved)==r.identity().z;
}
fn test_rigid_pose_maps_world_positions_back_to_rest_and_elides_identity()->Bool {
    let w=world(row(0.25,1.0,2.0,0.0));
    let pose=frame(w);
    let inverse=r.axes(r.identity().y,r.scale(r.identity().x,-1f64),r.identity().z);
    let moved=frames.Frame{..pose,localOffset:inverse,rest:r.point(-1f64,-3f64,7f64)};
    let map=carriers.restTransform(w,0,moved);
    let near=frames.Frame{..pose,rest:r.add(pose.position,r.point(1e-9f64,0f64,0f64))};
    let p=r.point(4f64,6f64,8f64);
    return carriers.restTransform(w,0,pose)==None && carriers.restTransform(w,0,near)==None &&
        carriers.restPoint(None,p)==p && carriers.restPoint(map,moved.position)==moved.rest &&
        carriers.restPoint(map,p)==r.point(3f64,-6f64,12f64) &&
        map==Some([[0f64,1f64,0f64,-3f64],[-1f64,-0f64,-0f64,-2f64],[0f64,0f64,1f64,4f64]]);
}
fn strand(profile:Bool,flip:Bool)->carriers.World {
    let data=[1.0,2.0,3.0,1.0,3.25,0.0,0.0,0.0,0.25,0.0,if profile {0.0625} else {0.25},
        0.0,0.5,3.0,0.5,if profile {-1048581.0} else {-161291.375}];
    let stored=[3.0,4.0,5.0,2.0,0.0,1.0,0.0,0.25,0.0,0.0,1.0,0.0,0.0,1.0,0.0,0.0];
    let stations:List<f64>=if flip {[0f64,0f64,0f64,0f64,-1f64,0f64,0f64]} else {[]};
    return carriers.World{..world(data),curveRest:stored,curveStations:stations};
}
fn reconstructed(w:carriers.World,p:r.Point)->r.Point {
    return carriers.restPoint(carriers.restTransform(w,0,frame(w)),p);
}
fn test_curve_stations_flip_axial_and_binormal_offsets_in_round_and_profiled_spans()->Bool {
    let p=r.point(4f64,4f64,7f64);
    let plain=strand(false,false);
    let flipped=strand(false,true);
    let invalid=frames.World{..plain.splats,data:buffer(plain.splats.data).set(12,0.0).freeze()};
    let fallback=carriers.World{..plain,splats:invalid};
    let transform=carriers.restTransform(plain,0,frame(plain));
    return carriers.restPoint(transform,p)==r.point(5f64,6.000000059604645f64,6f64) && reconstructed(flipped,p)==r.point(1f64,1.9999999403953552f64,6f64) &&
        reconstructed(strand(true,false),p)==r.point(5f64,6.000000059604645f64,6f64) && reconstructed(strand(true,true),p)==r.point(1f64,1.9999999403953552f64,6f64) &&
        reconstructed(plain,r.point(1f64,2f64,3f64))==r.point(3f64,4f64,5f64) && reconstructed(fallback,p)==p;
}
fn shift(base:frames.Frame,i:u32)->frames.Frame {
    let dx=f64_from_u32(i);
    return frames.Frame{..base,rest:r.add(base.position,r.point(dx,0f64,0f64))};
}
fn atlas(w:carriers.World,plan:pbr.Plan)->carriers.RestTable {
    let base=frame(w);
    return carriers.restTable(w,plan,fn(i)=>shift(base,i),fn(i)=>if i==2 {0} else {1});
}
fn test_rest_atlas_is_lazy_and_offsets_measure_four_lane_texels()->Bool {
    let raw=row(0.25,1.0,2.0,0.0);
    let scene=world(raw.concat(raw).concat(raw).concat(raw));
    let plan=f.plan(pbr.prepare(f.band(),None,pbr.options()));
    let base=frame(scene);
    let data=carriers.restTable(scene,plan,fn(i)=>shift(base,i),fn(i)=>if i==2 {0} else {1});
    let disabled=f.plan(pbr.prepare(f.band(),None,pbr.Options{..pbr.options(),paintShadowBands:false}));
    let blank=carriers.RestTable{offsets:None,transforms:[]};
    return data.offsets==Some([0.0,0.0,0.0,0.0,4.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,7.0,0.0,0.0,0.0]) &&
        length(data.transforms)==24 && data.transforms.take(4)==[1f64,0f64,0f64,1f64] &&
        data.transforms.drop(12).take(4)==[1f64,0f64,0f64,3f64] &&
        atlas(scene,disabled)==blank && atlas(world(raw),plan)==blank && atlas(world([]),plan)==blank;
}

fn bindingScene()->carriers.World {
    let raw=row(1.0,1.0,1.0,0.0);
    let glass=row(1.0,1.0,1.0,255.5);
    let rows=raw.concat(glass).concat(raw).concat(glass).concat(glass).concat(raw).concat(raw);
    let surface:List<f32>=[1.0,0.0,0.0,1.0,0.0,0.0,0.0,0.0];
    let slots=surface.concat(surface).concat(surface).concat(surface);
    let w=frames.World{..frames.world(rows),surfaceData:slots};
    let labels=art.Target{..art.target(),entity:art.Label.Id(7f64),tags:["hot"],prefabs:["sign"]};
    let meta=art.Metadata{objects:[art.Label.Text(""),art.Label.Text("gate")],materials:[art.Label.Text(""),art.Label.Id(42f64)],
        surfaces:["front"],targets:[art.target(),labels],objectIds:[1,1,1,1,1,1,0],materialIds:[1,1,1,1,1,1,0],targetIds:[0,0,1,1,0,0,0]};
    let selection=selectors.Selection{..selectors.selection(meta),media:[selectors.unnamed(),selectors.Medium{name:"ink",kind:"pool"}]};
    return carriers.World{..carriers.world(w),targets:selection};
}
fn test_splat_bindings_preserve_glass_surface_and_metadata_override_groups()->Bool {
    let plan=f.load("{\"materials\":{\"body\":{},\"glass\":{},\"liquid\":{},\"marker\":{}},\"bindings\":[{\"select\":{\"object\":\"gate\",\"material\":42},\"material\":\"body\"},{\"select\":{\"entity\":\"gate\",\"mediumKind\":\"glass\",\"medium\":\"front\"},\"material\":\"glass\"},{\"select\":{\"surface\":\"front\",\"entity\":7,\"prefab\":\"sign\",\"tag\":\"hot\",\"mediumKind\":\"pool\",\"medium\":\"ink\"},\"material\":\"liquid\"},{\"select\":{\"medium\":\"gate\"},\"material\":\"marker\"}]}");
    let w=bindingScene();
    let ids=carriers.splatBindings(w,plan);
    let changed=frames.World{..w.splats,data:buffer(w.splats.data).set(11,256.0).freeze()};
    let renamed=carriers.splatBindings(carriers.World{..w,splats:changed},plan);
    return ids==[1,2,3,3,4,1,0] && renamed==[2,2,3,3,4,1,0] && carriers.splatBindings(world([]),plan)==[];
}

fn test_six_inverse_iterations_recover_the_tilted_narrow_axis()->Bool {
    let data=buffer(row(0.5,0.5,1.0,0.0)).set(5,0.4).freeze();
    let w=world(data);
    let n=carriers.splatNormal(w,0,frame(w));
    return f.near(n,r.point(0.7071069384619604f64,-0.7071066239110996f64,0f64));
}
