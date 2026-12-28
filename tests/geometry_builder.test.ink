module StudioGeometryBuilderTests;
import "../src/geometry_builder.ink" as b;
import "../src/geometry_profile.ink" as p;
import "../src/geometry_spatial.ink" as s;
import "../src/geometry_math.ink" as m;
import "../src/scene_mesh.ink" as mesh;
import "../src/rig.ink" as r;
fn original()->Result<b.Mesh,String> {
    let a=r.point(2f64,0f64,0f64);
    let d=r.point(0f64,1f64,0f64);
    let n=r.point(1f64,1f64,0f64);
    let info=b.attributes("leg","cap","ink");
    let ignored=b.triangle(b.builder(),r.zero(),r.zero(),a,info);
    let base=b.quad(ignored,r.zero(),a,r.point(2f64,1f64,0f64),d,info);
    let side=b.Attributes{..b.attributes("leg","side","ink"),normals:Some([n,n,n])};
    return b.finish(b.triangle(base,r.zero(),d,r.point(0f64,0f64,1f64),side));
}
fn mirror()->Result<b.Mesh,String> {
    let src=original()?;
    let t=b.local(r.point(1f64,2f64,3f64),r.zero(),r.point(-2f64,3f64,0.5f64))?;
    return b.finish(b.append(b.builder(),src,t));
}
fn test_mirror()->Bool {
    let n=r.point(-0.8320503234863281f64,0.5547001957893372f64,0f64);
    return mirror().fold(fn(v)=>v.groups.map(fn(g)=>g.count)==[6,3]&&v.corners.drop(6).map(fn(x)=>x.n)==[n,n,n]&&
        v.corners.map(fn(x)=>x.u).take(3)==[0f64,1f64,0f64]&&v.corners.map(fn(x)=>x.v).take(3)==[0f64,1f64,1f64]&&
        v.bounds==Some(s.Box{min:r.point(-3f64,2f64,3f64),max:r.point(1f64,5f64,3.5f64)}),fn(err)=>false);
}
fn kit()->Result<Bool,String> {
    let src=mirror()?;
    let out=b.toKitMesh(src,fn(owner,material)=>r.point(1f64,0.5f64,0f64))?;
    return Ok(check(src,out));
}
fn check(src:b.Mesh,out:mesh.Mesh)->Bool {
    return out.pos==[1f64,2f64,3f64,-3f64,5f64,3f64,-3f64,2f64,3f64,1f64,5f64,3f64,1f64,2f64,3.5f64]&&
        out.tri==[0,1,2,0,3,1,0,4,3]&&out.tmat==[0,0,0]&&out.mats.map(fn(v)=>v.name)==["[\"leg\",\"ink\"]"]&&
        b.toKitMesh(src,fn(owner,material)=>r.point(2f64,0f64,0f64))==Err("Material resolver must return normalized RGB");
}
fn test_kit_mesh()->Bool {return kit()==Ok(true);}
fn test_transforms()->Bool {
    let pos=r.point(1f64,2f64,3f64);
    let t=s.local(pos,r.zero(),r.point(-2f64,3f64,0.5f64));
    let both=s.combine(t,s.local(pos,r.zero(),r.point(1f64,1f64,1f64)));
    let box=s.Box{min:r.zero(),max:r.point(2f64,1f64,1f64)};
    return s.point(both,r.zero())==s.point(t,pos)&&s.inversePoint(t,s.point(t,pos))==pos&&
        s.bounds(t,box)==s.Box{min:r.point(-3f64,2f64,3f64),max:r.point(1f64,5f64,3.5f64)}&&
        m.abs(s.normal(t,r.point(1f64,1f64,0f64)).x+0.8320502943378437f64)<1e-12f64&&
        m.abs(s.distanceScale(t.axes)-0.4999999999999991f64)<1e-14f64&&b.local(pos,pos,r.zero())==Err("Invalid affine transform");
}
fn extrusion()->Result<Bool,String> {
    let loop=[p.uv(0f64,0f64),p.uv(2f64,0f64),p.uv(2f64,2f64),p.uv(1f64,1f64),p.uv(0f64,2f64)];
    let cap=b.attributes("step","end","wood").meta;
    let wall=b.attributes("step","wall","ink").meta;
    let packed=b.finish(b.extrude(b.builder(),loop,0f64,1f64,cap,wall))?;
    let out=b.toKitMesh(packed,fn(owner,material)=>if material=="wood" {r.point(1f64,0f64,0f64)} else {r.zero()})?;
    return Ok(closed(out,loop));
}
fn closed(out:mesh.Mesh,loop:List<p.UV>)->Bool {
    let info=mesh.info(out);
    return info.open==0f64&&info.verts==10&&info.tris==16&&length(info.mats)==2&&
        p.triangulate(loop,true).faces==[p.Face{a:1,b:2,c:3},p.Face{a:0,b:1,c:3},p.Face{a:0,b:3,c:4}];
}
fn test_concave_extrusion()->Bool {return extrusion()==Ok(true);}
