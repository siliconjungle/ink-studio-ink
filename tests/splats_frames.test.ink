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

// splat-frames.js ee23e527. Only XYZ and the six covariance lanes
// interpolate. Pigment, alpha and the palette binding stay current.
fn previous()->List<f32> {return [1.0,2.0,3.0,0.8,2.0,1.0,0.2,123.0,3.0,0.42,6.0,12.0,1.0,2.0,0.25,5.0];}
fn current()->List<f32> {return [-2.0,-1.0,4.0,0.6,7.0,0.4,0.8,997.0,5.0,0.75,9.0,12.0,1.0,2.0,0.5,8.0];}
fn interpolated()->List<f32> {
    let words:List<u32>=[3192704205,1061997773,1079613850,1058642330,1082130432,1061326684,
        1054951342,1148796928,1081291571,1057837023,1088841318,1094713344,1065353216,
        1073741824,1056964608,1090519040];
    return words.map(fn(x)=>f32_from_bits(x));
}
fn test_pose_endpoints()->Bool {
    let a=previous();
    let b=current();
    let hidden=buffer(a).set(3,0.0).freeze();
    let changed=buffer(b).set(11,28.0).freeze();
    let x=a.concat(a).concat(a).concat(hidden);
    let y=b.concat(b).concat(changed).concat(b);
    let v=f.interpolateVisible(x,y,0.4f64,fn(p)=>p.offset!=16||p.data.at_or(p.offset,0.0)>0.0);
    return v==Ok(interpolated().concat(b).concat(changed).concat(b))&&
        f.interpolatePose(a,b,0.4f64)==Ok(interpolated())&&f.interpolatePose(a,b,1f64)==Ok(b)&&
        f.interpolatePose(x,y,1.1f64).fold(fn(v)=>false,fn(e)=>true)&&
        f.interpolatePose(a,b.take(15),0.5f64).fold(fn(v)=>false,fn(e)=>true);
}
fn instance(p:f.Frame,rig:Bool)->Bool {
    let axis=r.point(1f64,2f64,3f64);
    let direction=if rig {r.point(0.25f64,2f64,1.5f64)} else {r.point(0.5f64,2f64,3f64)};
    let offset=if rig {axis} else {r.point(2f64/3f64,1f64,3f64)};
    return p.position==r.point(0.6999999955296516f64,2.100000023841858f64,3.4000000953674316f64)&&
        near(r.apply(p.localDirection,axis),direction)&&near(r.apply(p.localOffset,axis),offset)&&
        (p.basis.covariance==None)==rig;
}
// The same numeric bone IDs address two distinct palettes. The rig lacks
// the secondary joint, but its primary localDirection is still invertible.
fn batch(rows:List<f.Frame>)->Bool {
    var i:u32=0;
    var ok:Bool=true;
    for p in rows {ok=ok&&instance(p,i==1);i=i+1;}
    return ok&&i==4;
}
fn test_matrix_palette_isolation()->Bool {
    let zero:Buffer<f32>=buffer_fill(12,0.0);
    let pad=zero.freeze();
    let bones=pad.concat([2.0,0.0,0.0,0.0,1.0,0.0,0.0,0.0,1.0,2.0,0.0,0.0,
        1.0,0.0,0.0,0.0,3.0,0.0,0.0,0.0,1.0,0.0,1.0,0.0]);
    let rig=pad.concat([4.0,0.0,0.0,0.0,1.0,0.0,0.0,0.0,2.0,1.0,0.0,0.0]);
    let a=interpolated();
    let w=f.World{..f.world(a.concat(a).concat(a)),bones:bones,rig:rig,bid:[0,1,0]};
    let truncated=f.World{..w,rig:rig.take(21)};
    return f.create(w,0f64,[0,1,2,0]).fold(fn(v)=>batch(v),fn(e)=>false)&&
        f.create(truncated,0f64,[0,1,2,0]).fold(fn(v)=>batch(v),fn(e)=>false);
}

fn test_two_bursts_keep_bright_paint()->Bool {
    var lanes:Buffer<u32>=Buffer.empty();
    for i in 0..830 {lanes=lanes.push(i);}
    let rows=lanes.freeze();
    let picked=f.visibleSamples(rows,415,8);
    let bright=picked.filter(fn(i)=>(i&7)==0);
    return length(picked)==415 && length(bright)==52 && picked==picked.sort() &&
        bright.at_or(0,0)==8 && bright.at_or(51,0)==824 &&
        f.visibleSamples([0,1,2,3],2,0)==[1,3] && f.visibleSamples([0,8,16,24],2,8)==[8,24] &&
        f.visibleSamples([0,8,16,19],4,8)==[0,8,16,19] && f.visibleSamples(rows,0,8)==[];
}
