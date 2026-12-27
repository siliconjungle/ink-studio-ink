module Studio.NetsTest;
import "../src/geometry_surface_nets.ink" as n;
import "../src/rig.ink" as r;
fn planar()->Result<n.Surface,String> {
    let p=r.point(1f64,1f64,1f64);
    return n.surfaceNets(fn(v)=>v.x,r.scale(p,-1f64),p,n.options(1f64,0));
}
fn test_plane()->Bool {
    return planar().fold(fn(s)=>
        length(s.points)==4&&length(s.triangles)==2&&s.samples==81,fn(e)=>false);
}

fn bead()->Result<n.Surface,String> {
    let p=r.point(1.2f64,1.2f64,1.2f64);
    return n.surfaceNets(fn(v)=>r.dot(v,v)-1f64,r.scale(p,-1f64),p,n.options(0.34f64,0));
}
fn packed(s:n.Surface)->Bool {
    let packet=n.packet(s,true);
    let x=f64_from_f32(packet.vertices.at_or(0,f32_from_f64(0f64)));
    let y=f64_from_f32(packet.vertices.at_or(1,f32_from_f64(0f64)));
    let z=f64_from_f32(packet.vertices.at_or(2,f32_from_f64(0f64)));
    let length2=x*x+y*y+z*z;
    let normal=s.normals.at_or(0,r.zero());
    // p75-regular-dual-surfaces.js at ee23e527e767bd90a47edc8a817c6774dbfd7a83,
    // followed by render/inkling.js bead(). The fitted normal differs
    // from the projected position even for a sphere.
    var topology:u32=0;
    for index in packet.indices {topology=rem_or(topology*257+index,1000003,0);}
    return topology==934304 && packet.indices.take(12)==[4,5,0,5,1,0,1,22,0,22,21,0] &&
        packet.indices.drop(1320)==[217,218,222,217,222,221,218,219,223,218,223,222] &&
        x== -0.30410972237586975f64 && y==x && z== -0.9027926325798035f64 &&
        f64_from_f32(packet.vertices.at_or(3,0.0))== -0.30411091446876526f64 &&
        f64_from_f32(packet.vertices.at_or(5,0.0))== -0.9027918577194214f64 &&
        packet.written==1332&&length(packet.vertices)==1344&&length2>0.999999f64&&length2<1.000001f64
        &&r.dot(normal,r.point(x,y,z))>0.99f64;
}
fn test_rebirth_bead()->Bool {
    return bead().fold(fn(s)=>length(s.points)==224&&length(s.quads)==222
        &&length(s.triangles)==444&&s.samples==2061&&packed(s),fn(e)=>false);
}

fn test_plane_ring()->Bool {
    let s=planar().fold(fn(v)=>v.quads.at_or(0,[]),fn(e)=>[]);
    return s.at_or(0,9)==0&&s.at_or(1,9)==1&&s.at_or(2,9)==3&&s.at_or(3,9)==2;
}
fn refined(o:n.Options)->Result<n.Surface,String> {
    let p=r.point(1f64,1f64,1f64);
    return n.surfaceNets(fn(v)=>v.x*v.x,r.zero(),p,o);
}
fn test_refine()->Bool {
    let o=n.Options{..n.options(1f64,1),iso:0.25f64,topology:false};
    return refined(o).fold(fn(s)=>s.samples==36&&s.points.at_or(0,r.zero()).x==0.4f64
        &&s.normals.at_or(0,r.zero()).x==1f64&&length(s.triangles)==0,fn(e)=>false);
}
fn test_budget()->Bool {
    let o=n.Options{..n.options(1f64,1),iso:0.25f64,maxSamples:35};
    return refined(o).fold(fn(v)=>false,fn(e)=>true);
}
