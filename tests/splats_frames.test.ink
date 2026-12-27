module Studio.SplatFrameTests;
import "../src/splats_frames.ink" as f;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as m;
fn test_selection()->Bool {
    return f.create(f.world([]),0f64,[0])==Err("Expected complete splat rows and in-range IDs");
}

// First IRC1 row of rimeGiant-coat.bin (fd8a6fdea83486e00dcf8928a354a6f46505e9ef)
// after the original SlateBirdCoats.decode strength of .30. Apply a shear
// and a quarter turn to its authored joints 16/17. Expected values below
// from splat-frames.js at ee23e527e767bd90a47edc8a817c6774dbfd7a83.
fn coat()->f.World {
    let bits:List<u32>=[0x3f6b9e68,0x3f567b8f,0xbe88d7b7,0x3e3f928b,0x399bac69,0xba3427d0,0xb8f51e8a,0x4b3bb2a6,
        0x3b8e4ac2,0x3a878ad1,0x3a150a52,0x41400000,0x41800000,0x41880000,0x3ef63ad8,0];
    let pad:Buffer<f32>=buffer_fill(192,0.0);
    let bones=pad.freeze().concat([1.0,0.25,0.0,0.0,2.0,-0.5,0.0,0.0,1.0,0.2,-0.4,0.6,
        0.0,0.0,1.0,0.0,1.0,0.0,-1.0,0.0,0.0,-0.7,0.9,0.2]);
    return f.World{..f.world(bits.map(fn(n)=>f32_from_bits(n))),bones:bones,
        pix:[1.0,0.0,0.0,1.0,2.0,3.0,0.0,0.0],normals:[0.0,0.0,1.0]};
}
fn near(a:r.Point,b:r.Point)->Bool {return m.dist(a,b)<1e-12f64;}
fn controls(p:f.Frame)->Bool {
    let a=r.point(1f64,2f64,3f64);
    return near(p.position,r.point(0.22511960051706836f64,1.5672826256617505f64,-0.1737324259782973f64)) &&
        near(p.normal.fold(fn(n)=>n,fn(unit)=>r.zero()),r.point(0.8485018353647692f64,0.1962084125353235f64,0.49147420505351713f64)) &&
        near(r.apply(p.localDirection,a),r.point(0.5625f64,1.75f64,3f64)) &&
        near(r.apply(p.localOffset,a),r.point(-2.1096837137262114f64,1.9700761921724745f64,3.8248573439362197f64)) &&
        near(r.apply(p.covector,a),r.point(4.157617886589522f64,0.9614117158691865f64,2.4081997946998337f64)) &&
        near(p.covariance.x,r.point(0.0002247047086711973f64,0.0007259042686200701f64,0.00014164434105623513f64)) &&
        p.opacity==0.1870824545621872f64;
}
fn test_rime()->Bool {
    let w=coat();
    return f.create(w,1.5f64,[0,0]).fold(fn(list)=>length(list)==2 &&
        foldl(list,true,fn(p)=>fn(ok)=>ok && controls(p)),fn(e)=>false);
}
fn test_rest_recovery_and_disable_bit()->Bool {
    let w=coat();
    let raw:Buffer<f32>=buffer_fill(16,0.0);
    let plain=f.World{..w,rest:w.data,data:raw.freeze()};
    let locked=f.World{..plain,data:buffer(plain.data).set(11,32768.0).freeze()};
    let a=f.sample(plain,0f64,0);
    let b=f.sample(locked,0f64,0);
    return a.position==r.zero() && a.normal==f.sample(w,0f64,0).normal &&
        a.basis.anchor!=r.identity() && a.basis.covariance==None && b.basis.anchor==r.identity();
}

fn orbitRow()->List<f32> {
    return [1.0,2.0,3.0,0.75,1.0,0.0,0.0,0.0,2.0,0.0,4.0,5.0,0.0,1.0,0.0,0.0];
}
fn test_orbit_and_reconstruction()->Bool {
    let w=f.World{..f.world(orbitRow()),surfaceData:[1.0,1.0,0.0,0.0,0.0,0.0,0.0,0.0]};
    let pose=f.sample(w,r.pi()/2f64,0);
    let rot=r.axes(r.identity().y,r.point(-1f64,0f64,0f64),r.identity().z);
    let fragment=f.Fragment{base:r.zero(),rotation:rot,transpose:r.transpose(rot)};
    let moved=f.sample(f.World{..w,fragments:[Some(fragment)]},r.pi()/2f64,0);
    return near(pose.position,r.point(3f64,2f64,-1f64)) && near(pose.covariance.x,r.point(4f64,0f64,0f64)) &&
        near(pose.normal.fold(fn(p)=>p,fn(unit)=>r.zero()),r.point(0f64,0f64,-1f64)) &&
        moved.rest==r.zero() && moved.basis.anchor==rot && moved.worldNormal==rot &&
        moved.restNormal==r.transpose(rot) && near(r.apply(moved.localDirection,r.identity().z),r.point(0f64,-1f64,0f64));
}
fn test_singular_and_free()->Bool {
    let data=buffer(orbitRow()).set(11,0.0).freeze();
    let zero:Buffer<f32>=buffer_fill(24,0.0);
    let w=f.World{..f.world(data),rig:zero.freeze(),bid:[1],normals:[0.0,0.0,2.0]};
    let singular=f.sample(w,0f64,0);
    let free=f.sample(f.World{..w,free:[true]},0f64,0);
    return singular.normal==Some(r.identity().z) && singular==free && singular.localOffset==r.identity();
}
