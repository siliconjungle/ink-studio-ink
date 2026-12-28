module Studio.SceneMeshTests;
import "../src/scene_mesh.ink" as m;
import "../src/rig.ink" as r;
import "../src/geometry_spatial.ink" as s;
import "../src/geometry_planes.ink" as planes;

// ee23e527e767bd90a47edc8a817c6774dbfd7a83. Fold every Uint32 word of
// the original Float32 buffers (including signed zero), plus every index in order.
fn hash(a:List<u32>)->u32 {
    let seed:u32=2166136261;
    return foldl(a,seed,fn(x)=>fn(h)=>(h^x)*16777619);
}
fn digest(a:List<f64>)->u32 {return hash(a.map(fn(x)=>f32_bits(f32_from_f64(x))));}
fn block()->Result<m.Mesh,String> {return m.box(r.zero(),r.point(1f64,2f64,3f64),m.tint());}
fn pipe()->Result<m.Mesh,String> {return m.tube(r.zero(),r.point(0f64,2f64,0f64),0.25f64,5,m.tint());}
fn primitives()->Result<Bool,String> {
    let a=block()?;
    let b=pipe()?;
    return Ok(length(a.pos)==24 && length(a.tri)==36 && digest(a.pos)==1824134309 && hash(a.tri)==2529627137 &&
        length(b.pos)==30 && length(b.tri)==48 && digest(b.pos)==973348821 && hash(b.tri)==3314855889);
}
fn test_pieces_winding()->Bool {return primitives()==Ok(true);}

fn flip()->r.Transform {return s.local(r.point(2f64,3f64,4f64),r.zero(),r.point(-2f64,0.5f64,1f64));}
fn batch()->Result<Bool,String> {
    let a=block()?;
    let b=pipe()?;
    let stream=m.toStream(a)?;
    let flat=m.fromStream(stream,false)?;
    let q=m.transform(flat,flip())?;
    let mix=m.merge([q,b])?;
    return checked(flat,q,mix);
}
fn checked(flat:m.Mesh,q:m.Mesh,mix:m.Mesh)->Result<Bool,String> {
    let info=m.measure(mix)?;
    return Ok(digest(flat.pos)==2541395509 && digest(flat.normals)==276471349 && hash(flat.tri)==3204996433 &&
        digest(q.pos)==1438293557 && hash(q.tri)==1497569953 && digest(q.normals)==2423954997 &&
        info.vertices==46 && info.triangles==28 && info.materialCount==2 && length(info.attributes)==4 &&
        digest(mix.pos)==3279949893 && hash(mix.tri)==2455253821 && hash(mix.tmat)==3180438789 &&
        digest(mix.normals)==2671906413 && digest(mix.uvs)==2392684277);
}
fn test_mirror_merge_smooth_and_unshaded()->Bool {return batch()==Ok(true);}
fn limits()->List<planes.Plane> {return [
    planes.Plane{normal:r.point(2f64,0f64,0f64),offset:0.5f64,id:0},
    planes.Plane{normal:r.point(0f64,1f64,0f64),offset:1f64,id:1}];}
fn sections()->Result<Bool,String> {
    let a=block()?;
    let open=m.clip(a,limits(),None)?;
    let closed=m.clip(a,limits(),Some(m.capColor()))?;
    return Ok(length(open.tri)==36 && digest(open.pos)==2247794229 && digest(open.normals)==3648691765 &&
        length(closed.tri)==96 && digest(closed.pos)==2712218765 && hash(closed.tri)==3952732837 &&
        hash(closed.tmat)==3524112689 && digest(closed.normals)==1079646277 && digest(closed.uvs)==2287878966);
}
fn test_section_with_and_without_cap()->Bool {return sections()==Ok(true);}
fn triangle()->m.Mesh {
    let a=m.source([0f64,0f64,0f64,2f64,0f64,0f64,0f64,2f64,0f64],[0,1,2]);
    return m.Mesh{..a,uvs:[0f64,0f64,1f64,0f64,0f64,1f64],normals:[1f64,0f64,0f64,0f64,1f64,0f64,0f64,0f64,1f64]};
}
fn test_interpolated_uv_and_normals()->Bool {
    return m.clip(triangle(),limits(),None).fold(fn(q)=>digest(q.pos)==2735842573 && digest(q.normals)==4054884886 &&
        q.uvs==[0f64,0f64,0.125f64,0f64,0.125f64,0.5f64,0f64,0f64,0.125f64,0.5f64,0f64,0.5f64],fn(e)=>false);
}
fn test_channel_and_index_errors()->Bool {
    let a=triangle();
    let c=m.Mesh{..a,vcol:a.normals};
    return m.indexed(m.Mesh{..a,tri:[0,0,2]})==Err("Expected a bounded indexed mesh") &&
        m.indexed(m.Mesh{..a,tmat:[1]})==Err("Invalid mesh material, color, normal or UV buffer") &&
        m.merge([a,c])==Err("Merged meshes need either vertex colors on all inputs or face materials on all inputs") &&
        m.clip(c,limits(),None)==Err("Clipping requires mesh face materials");
}

fn test_obj_colors_rounding_and_one_based_faces()->Bool {
    let a=triangle();
    let p:List<f64>=[-0.015625f64,0f64,0f64,1f64/3f64,0f64,0f64,0f64,2f64,0f64];
    let data=m.Mesh{..a,pos:p,vcol:a.normals};
    return m.toObj(data)==Ok("v -0.01563 0 0 1 0 0\nv 0.33333 0 0 0 1 0\nv 0 2 0 0 0 1\nusemtl default\nf 1 2 3\n");
}
