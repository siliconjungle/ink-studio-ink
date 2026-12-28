module Studio.SceneSectionsTests;
import "../src/geometry_profile.ink" as p;
import "../src/rig.ink" as r;
import "../src/scene_sections.ink" as s;
import "../src/scene_mesh.ink" as m;
import "../src/geometry_interchange.ink" as io;
import "../src/portscene_services.ink" as services;

// ee23e527e767bd90a47edc8a817c6774dbfd7a83: sectionMeshes.sweep
// followed by meshTopology.triangulate with p04v area-angle shading.
fn hash(values:List<u32>)->u32 {
    let seed:u32=2166136261;
    return foldl(values,seed,fn(x)=>fn(h)=>(h^x)*16777619);
}
fn digest(values:List<f64>)->u32 {return hash(values.map(fn(x)=>f32_bits(f32_from_f64(x))));}
fn options(sides:u32,twist:f64)->s.Options {
    let shape=services.SweepProfile{..s.defaults().profile,shape:"round",w:0.25f64,h:0.125f64};
    return s.Options{..s.defaults(),sides:sides,profile:shape,twist:twist,
        material:io.Material{name:"tube",rgb:m.tint()},capMaterial:Some(io.Material{name:"end",rgb:m.capColor()})};
}
fn straight()->Result<Bool,String> {
    let path=m.path([[0f64,0f64,0f64],[0f64,0f64,2f64]],m.pathOptions())?;
    let a=s.sweep(path,options(4,0f64))?;
    return Ok(length(a.pos)==54 && digest(a.pos)==1549261661 && digest(a.uvs)==2245630819 &&
        digest(a.normals)==2421676893 && hash(a.tri)==4097790925 && hash(a.tmat)==2884918809);
}
fn turn()->Result<Bool,String> {
    let path=m.path([[0f64,0f64,0f64],[0f64,0f64,1f64],[1f64,0f64,2f64]],m.PathOptions{..m.pathOptions(),mode:"linear"})?;
    let a=s.sweep(path,options(6,0.08f64))?;
    return Ok(length(a.pos)==99 && digest(a.pos)==2854793034 && digest(a.uvs)==3461387557 &&
        digest(a.normals)==1810296838 && hash(a.tri)==1931752806 && hash(a.tmat)==4129828173);
}
fn test_seams_caps_and_smooth_bands()->Bool {return straight()==Ok(true);}
fn test_transport_rolled_profile_and_normals()->Bool {return turn()==Ok(true);}

// The JS corner fan sums cancel to within 8e-17 on symmetrical sides.
fn loopSweep()->Result<Bool,String> {
    let path=m.path([[0f64,0f64,0f64],[1f64,0f64,0f64],[1f64,0f64,1f64],[0f64,0f64,1f64]],
        m.PathOptions{..m.pathOptions(),mode:"linear",closed:true})?;
    let a=s.sweep(path,s.Options{..options(4,0f64),capMaterial:None})?;
    return Ok(length(a.pos)==75 && digest(a.pos)==2828185407 && digest(a.uvs)==1389693306 &&
        digest(a.normals.map(fn(x)=>if x<1e-15f64&&x> -1e-15f64 {0f64} else {x}))==1192860793 && hash(a.tri)==1130914032 && hash(a.tmat)==187360325);
}
fn test_closed_seam_and_normals()->Bool {return loopSweep()==Ok(true);}

// p59a-section-meshes.js, meshTopology.triangulate. Canonicalize only
// near-zero cancellation in the order-dependent corner fan reduction.
fn same(a:m.Mesh,n:u32,xyz:u32,uv:u32,ns:u32,tri:u32,mat:u32)->Bool {
    let directions=a.normals.map(fn(x)=>if x<1e-14f64&&x> -1e-14f64 {0f64} else {x});
    return length(a.pos)==3*n&&digest(a.pos)==xyz&&digest(a.uvs)==uv&&digest(directions)==ns&&hash(a.tri)==tri&&hash(a.tmat)==mat;
}
fn material(name:String)->Option<io.Material> {return Some(io.Material{name:name,rgb:m.tint()});}
fn varied()->Result<m.Mesh,String> {
    let path=m.path([[0f64,0f64,0f64],[0f64,0f64,1f64],[0f64,0f64,2f64]],m.PathOptions{..m.pathOptions(),mode:"linear"})?;
    let first=s.Override{..s.style(),material:material("a")};
    let mid=s.Override{..s.style(),material:material("b"),width:Some(0.4f64),roll:Some(0.2f64),crease:0.3f64};
    let last=s.Override{..s.style(),height:Some(0.24f64)};
    return s.sweep(path,s.Options{..options(6,0f64),rows:[first,mid,last],creases:[0,3]});
}
fn test_override_and_hard_edges()->Bool {
    return varied().fold(fn(a)=>same(a,52,2660179817,1661689141,1950678010,148687464,1332852497),fn(e)=>false);
}
fn box(a:f64,b:f64)->List<p.UV> {return [p.uv(a,a),p.uv(b,a),p.uv(b,b),p.uv(a,b)];}
fn test_mixed_loft()->Bool {
    let square=s.loftRow(box(-1f64,1f64),0f64);
    let tri=[p.uv(-1f64,-1f64),p.uv(1f64,-1f64),p.uv(0f64,1f64)];
    let top=s.Loft{..s.loftRow(tri,1f64),scale:0.6f64,roll:0.2f64,center:p.uv(0.1f64,0.2f64)};
    return s.loft([square,top],None,s.loftDefaults()).fold(fn(a)=>same(a,26,1245334653,2356247939,2476288168,1284538890,3120489557),fn(e)=>false);
}
fn test_meridian_poles()->Bool {
    let path=[p.uv(0f64,0f64),p.uv(1f64,0f64),p.uv(0.6f64,1f64),p.uv(0f64,1f64)];
    let result=s.revolve([path],r.point(1f64,0f64,2f64),s.Options{..s.defaults(),sides:6});
    return result.fold(fn(a)=>same(a,26,2082231402,466407900,1937036913,132728421,3803845797),fn(e)=>false);
}
fn test_nested_meridians()->Bool {
    let outer=[p.uv(0.1f64,0f64),p.uv(1f64,0f64),p.uv(1f64,1f64),p.uv(0.1f64,1f64)];
    let result=s.revolve([outer,box(0.2f64,0.8f64)],r.zero(),s.Options{..s.defaults(),sides:4});
    return result.fold(fn(a)=>same(a,50,2308173000,545077247,938633219,604106979,3755895493),fn(e)=>false);
}

fn test_invalid_section_settings()->Bool {
    let raw=box(0.1f64,1f64);
    let a=s.loftRow(raw,0f64);
    let duplicate=s.Options{..s.defaults(),sides:4,creases:[1,1]};
    let override=s.Options{..s.defaults(),sides:4,rows:[s.style()]};
    return s.loft([a,a],None,s.loftDefaults()).fold(fn(v)=>false,fn(e)=>true)&&
        s.revolve([raw,raw],r.zero(),s.defaults()).fold(fn(v)=>false,fn(e)=>true)&&
        s.revolve([raw],r.zero(),duplicate).fold(fn(v)=>false,fn(e)=>true)&&
        s.revolve([raw],r.zero(),override).fold(fn(v)=>false,fn(e)=>true);
}

// Same original p59a fixture as varied(), with station callbacks supplying
// w, h and twist instead of fully expanded section rows.
fn generatedProfile(t:f64)->s.Dimensions {
    return s.Dimensions{width:0.25f64+0.6f64*t*(1f64-t),height:if t==1f64 {0.24f64} else {0.125f64},
        twist:if t==1f64 {0f64} else {0.2f64/r.pi()}};
}
fn authored()->Result<m.Mesh,String> {
    let path=m.path([[0f64,0f64,0f64],[0f64,0f64,1f64],[0f64,0f64,2f64]],m.PathOptions{..m.pathOptions(),mode:"linear"})?;
    let first=s.Override{..s.style(),material:material("a")};
    let mid=s.Override{..s.style(),material:material("b"),crease:0.3f64};
    let last=s.Override{..s.style(),width:Some(0.25f64)};
    let o=s.Options{..options(6,0f64),rows:[first,mid,last],creases:[0,3]};
    let rows=s.author(path,o,fn(t)=>generatedProfile(t))?;
    return s.sweep(path,rows);
}
fn test_variable_section_callbacks()->Bool {
    return authored().fold(fn(a)=>same(a,52,2660179817,1661689141,1950678010,148687464,1332852497),fn(e)=>false);
}
