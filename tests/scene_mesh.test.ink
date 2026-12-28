module Studio.SceneMeshTests;
import "../src/scene_mesh.ink" as m;
import "../src/geometry_mesh.ink" as geo;
import "../src/portscene_core.ink" as graph;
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

// Stock geo.triangulate node, same-winding hole and closed exterior.
fn rings()->List<List<List<f64>>> {
    return [[[0f64,0f64],[5f64,0f64],[5f64,5f64],[0f64,5f64],[0f64,0f64]],
        [[1f64,1f64],[4f64,1f64],[4f64,4f64],[1f64,4f64]]];
}
fn test_closed_ring_and_hole()->Bool {
    return m.triangulate(rings(),1.25f64,m.tint()).fold(fn(q)=>digest(q.pos)==3061453989 &&
        q.tri==[0,1,4,3,0,4,2,3,7,3,4,7,1,2,5,4,1,5,2,7,6,5,2,6] && hash(q.tmat)==2615243109,fn(e)=>false);
}
fn test_concavity_collinear_edge_and_constraint_errors()->Bool {
    let concave=[[[0f64,0f64],[1f64,0f64],[3f64,0f64],[3f64,3f64],[2f64,1f64],[0f64,2f64]]];
    let cross=[[[0f64,0f64],[1f64,1f64],[0f64,1f64],[1f64,0f64]]];
    return m.triangulate(concave,1.25f64,m.tint()).fold(fn(q)=>q.tri==[5,1,4,2,3,4,1,5,0,1,2,4],fn(e)=>false) &&
        m.triangulate(cross,0f64,m.tint())==Err("Delaunay constraint segments cross away from a shared point") &&
        m.triangulatePolygon(rings(),1,30000)==Err("Delaunay exceeds its predicate budget");
}

fn pathMesh()->Result<Bool,String> {
    let controls=[[0f64,0f64],[3f64,0f64],[3f64,2f64],[0f64,2f64]];
    let p=m.path(controls,m.PathOptions{closed:true,steps:3,samples:Some(8),mode:"spline"})?;
    let q=m.triangulate([p.points],0f64,m.tint())?;
    return Ok(p.arcLength==10.458695333983968f64 && digest(q.pos)==3295588730 && hash(q.tri)==942746493);
}
fn test_resampled_closed_spline_cap()->Bool {return pathMesh()==Ok(true);}
fn editBox()->Result<Bool,String> {
    let half=r.point(0.5f64,0.5f64,0.5f64);
    let a=m.box(r.zero(),half,m.tint())?;
    let limits=m.Limits{..m.limits(1.2f64),amount:0.5f64,maxFaces:4,seed:17};
    let changed=m.scrambleIndices(a,limits,m.selection())?;
    let edits=changed.report.changes.map(fn(c)=>graph.Edit{face:c.face,corner:c.corner,vertex:c.to,valid:true});
    let replay=m.scrambleIndices(a,limits,m.Selection{..m.selection(),edits:Some(edits)})?;
    return Ok(replay==changed && changed.report.changes.map(fn(c)=>c.face)==[5,7,8,9] &&
        hash(changed.value.tri)==1045596611 && changed.value.pos==a.pos && changed.value.tmat==a.tmat);
}
fn test_random_and_explicit_index_edits()->Bool {return editBox()==Ok(true);}

// kb-mesh.js at ee23e527. Vertex storage rounds both before and after
// centering. Attachments rotate in double precision about that same box.
fn test_fit_named_socket_and_attributes()->Bool {
    let raw=m.make([1f64,2f64,3f64,4f64,3f64,7f64,0f64,-2f64,5f64],[0,1,2],[0.1f64,0f64,0f64],[65539],[]);
    let socket=m.Socket{id:"a",p:r.point(2f64,3f64,4f64),dir:r.point(0f64,1f64,0f64)};
    let result=m.fit(raw,[socket],r.point(1f64,2f64,3f64),0.7f64,true,6f64,false);
    let a=result.sockets.at_or(0,socket);
    let mesh=result.mesh;
    let info=m.info(mesh);
    return a.id=="a" && a.p.x>0.2638215476f64 && a.p.x<0.2638215478f64 &&
        a.dir.x< -0.6442176872f64 && a.dir.x> -0.6442176873f64 && mesh.tmat==[3] &&
        mesh.vcol==[0.10000000149011612f64,0f64,0f64] && info.mats==["default"] &&
        mesh.pos==[0.15075519680976868f64,0.12531691789627075f64,2.5284745693206787f64,
            1.6976581811904907f64,3.874683141708374f64,0f64,1.8492448329925537f64,2f64,6f64] &&
        info.tris==1 && info.verts==3 && info.open==1f64 &&
        info.lo==r.point(0.15075519680976868f64,0.12531691789627075f64,0f64) &&
        info.hi==r.point(1.8492448329925537f64,3.874683141708374f64,6f64);
}
fn test_info_nonmanifold_and_empty()->Bool {
    let empty=m.info(m.make([],[],[],[],[]));
    let mesh=m.make([0f64,0f64,0f64,1f64,0f64,0f64,0f64,1f64,0f64],[0,1,2,0,1,2,0,1,2],[],[],[]);
    return empty.open==1f64 && empty.lo.x==1e9f64 && empty.hi.y== -1e9f64 &&
        mesh.tmat==[0,0,0] && m.info(mesh).open==1f64 && m.info(m.Mesh{..mesh,tri:mesh.tri.take(6)}).open==0f64;
}
fn test_gltf_override_and_composition()->Bool {
    let a=m.NodeTransform{matrix:None,translation:Some(r.point(1f64,2f64,3f64)),rotation:Some([0f64,1f64,0f64,0f64]),
        scale:Some(r.point(2f64,3f64,4f64))};
    let b=m.NodeTransform{..a,matrix:Some(m.nodeMatrix(a)),translation:Some(r.point(10f64,20f64,30f64))};
    let c=m.NodeTransform{matrix:None,translation:Some(r.point(3f64,2f64,1f64)),rotation:None,scale:None};
    return geo.mat4(m.nodeMatrix(b),m.nodeMatrix(c))==[-2f64,0f64,0f64,0f64,0f64,3f64,0f64,0f64,
        0f64,0f64,-4f64,0f64,-5f64,8f64,-1f64,1f64];
}
