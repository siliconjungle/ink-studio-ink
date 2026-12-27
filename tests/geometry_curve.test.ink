module TestStudioGeometryCurve;
import "../src/geometry_curve.ink" as c;
import "../src/rig.ink" as r;
import "../src/js_math.ink" as m;

fn up()->r.Point {return r.point(0f64,1f64,0f64);}
fn example()->List<r.Point> {
    return [r.zero(),r.point(0f64,2f64,0f64),r.point(1f64,2f64,1f64),r.point(3f64,0f64,0f64)];
}
fn loopPts()->List<r.Point> {return [r.zero(),r.point(0f64,2f64,0f64),r.point(1f64,2f64,1f64),r.point(3f64,0f64,0f64),r.zero()];}
fn near(a:r.Point,b:r.Point)->Bool {return r.magnitude(r.sub(a,b))<1e-11f64;}
fn get(pts:List<r.Point>,i:u32)->r.Point {return pts.at_or(i,r.point(8f64,9f64,10f64));}
fn atFrame(rows:List<c.Frame>,i:u32)->c.Frame {return rows.at_or(i,c.frame(r.zero(),r.zero(),r.zero(),0f64));}

// kp-curve.js @ ee23e527. The incoming edge is vertical and the closed
// variant accumulates twist before returning to the repeated first point.
fn test_open_and_closed_frames_distribute_twist_by_distance()->Bool {
    let open=atFrame(c.frames(example(),up()),2);
    let rows=c.frames(loopPts(),up());
    let mid=atFrame(rows,2);
    let start=atFrame(rows,0);
    let end=atFrame(rows,4);
    return length(rows)==5 && m.abs(c.arcLength(loopPts())-9.414213562373096f64)<1e-12f64 &&
        near(open.normal,r.point(-0.4654709918057257f64,-0.6982064877085885f64,-0.5439158540703062f64)) &&
        near(mid.normal,r.point(-0.3673988312660609f64,-0.5510982468990914f64,-0.7492054598366731f64)) &&
        near(mid.binormal,r.point(0.4155844155844155f64,0.6233766233766234f64,-0.6623376623376623f64)) &&
        m.abs(mid.t-0.3626658286167511f64)<1e-12f64 &&
        start.normal==end.normal && start.tangent==end.tangent && start.binormal==end.binormal && end.t==1f64;
}
fn test_noise_and_reversed_trim_use_path_distance()->Bool {
    let offset=c.noise(loopPts(),0.2f64,1.5f64,5f64);
    let clip=c.trim(example(),0.83f64,0.26f64);
    return near(get(offset,0),r.zero()) && near(get(offset,4),r.zero()) &&
        near(get(offset,2),r.point(1.0510898581224415f64,2.0766347871836626f64,1.1141552570471072f64)) &&
        length(clip)==4 && near(get(clip,0),r.point(2.2730557962643827f64,0.7269442037356175f64,0.36347210186780876f64)) &&
        near(get(clip,3),r.point(0f64,1.6676955262170048f64,0f64));
}
fn test_duplicate_stations_clamp_and_spline_landmarks()->Bool {
    let pts=[r.zero(),r.zero(),up(),up()];
    let rows=c.resample(pts,4);
    let fitted=c.spline(example(),4);
    return length(rows)==5 && get(rows,0)==r.zero() && get(rows,4)==up() &&
        near(get(rows,1),r.scale(up(),0.25f64)) && c.at(pts,-1f64)==r.zero() && c.at(pts,2f64)==up() &&
        length(fitted)==13 && get(fitted,8)==get(example(),2) && get(fitted,12)==get(example(),3) &&
        get(fitted,5)==r.point(0.15625f64,2.1875f64,0.2265625f64);
}
fn test_cardinal_and_radial_primitives_use_sculpt_axes()->Bool {
    let z=r.zero();
    let ring=c.circle(z,2f64,0,up());
    let spring=c.helix(z,2f64,8f64,2f64,0);
    let curl=c.spiral(z,1f64,3f64,1f64,0);
    let cubic=c.bezier(z,up(),up(),z,0);
    return length(ring)==25 && near(get(ring,6),r.point(0f64,0f64,-2f64)) &&
        length(spring)==33 && near(get(spring,16),r.point(2f64,4f64,0f64)) &&
        length(curl)==21 && near(get(curl,10),r.point(-2f64,0f64,0f64)) &&
        length(cubic)==17 && get(cubic,8)==r.scale(up(),0.75f64) &&
        length(c.line(z,up(),0))==9 && length(c.star(z,1f64,0.5f64,5))==11;
}
fn test_projected_sections_keep_the_guide_across_joins_and_coincident_points()->Bool {
    let x=r.point(1f64,0f64,0f64);
    let y=up();
    let z=r.point(0f64,0f64,1f64);
    let basis=c.axes(r.zero(),y);
    let rows=c.projected([r.zero(),x,x,x,r.add(x,y)],x);
    let a=rows.at_or(0,basis);
    let b=rows.at_or(2,basis);
    return near(basis.x,x) && near(basis.y,y) && near(basis.z,z) && length(rows)==5 &&
        near(a.x,z) && near(a.y,x) && near(a.z,y) && near(b.x,z) && near(b.y,y) && near(b.z,r.scale(x,-1f64));
}

// kp-curve.js with the far and near courses from terrain/skyline.js.
fn test_ridge_spacing_uses_the_interpolated_arc()->Bool {
    let far=c.spline([r.point(-210f64,24f64,4f64),r.point(-170f64,46f64,-31f64),
        r.point(-179f64,35f64,-81f64),r.point(-119f64,85f64,-115f64),
        r.point(-91f64,61f64,-161f64),r.point(-18f64,22f64,-208f64)],10);
    let inner=c.spline([r.point(-143f64,13f64,-39f64),r.point(-134f64,45f64,-63f64),
        r.point(-116f64,48f64,-90f64),r.point(-81f64,28f64,-119f64),r.point(-56f64,15f64,-133f64)],10);
    let a=c.resample(far,9);
    let b=c.resample(inner,6);
    return length(far)==51 && length(inner)==41 && length(a)==10 && length(b)==7 &&
        m.abs(c.arcLength(far)-355.14253239004654f64)<1e-11f64 &&
        m.abs(c.arcLength(inner)-156.12246712044103f64)<1e-11f64 &&
        near(get(a,5),r.point(-120.20104650820444f64,84.45450525028704f64,-114.08649089993186f64)) &&
        near(get(b,3),r.point(-113.80848850926348f64,47.156078193660015f64,-92.21452754f64));
}
fn test_default_spline_and_explicit_zero_resample_are_distinct()->Bool {
    let line=c.spline([r.zero(),up()],0);
    let single=c.resample([up()],0);
    let repeated=c.resample([r.zero(),up(),up()],0);
    let invalid=c.resample([r.zero(),up()],0);
    return length(line)==7 && get(line,3)==r.scale(up(),0.5f64) &&
        length(single)==1 && get(single,0)==up() && length(repeated)==1 && get(repeated,0)==up() &&
        length(invalid)==1 && is_nan(get(invalid,0).y);
}
fn test_scaled_hypot_keeps_extreme_stations_finite()->Bool {
    let large=c.arcLength([r.zero(),r.point(3e200f64,4e200f64,0f64)]);
    let small=c.arcLength([r.zero(),r.point(3e-200f64,4e-200f64,0f64)]);
    return m.abs(large/1e200f64-5f64)<1e-12f64 && m.abs(small/1e-200f64-5f64)<1e-12f64;
}
