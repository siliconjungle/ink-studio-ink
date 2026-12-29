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
    let quadrant=c.arc(z,2f64,0f64,1.5707963267948966f64,6,up());
    let spring=c.helix(z,2f64,8f64,2f64,0);
    let curl=c.spiral(z,1f64,3f64,1f64,0);
    let cubic=c.bezier(z,up(),up(),z,0);
    return length(quadrant)==7 && near(get(quadrant,0),get(ring,0)) && near(get(quadrant,6),get(ring,6)) &&
        length(ring)==25 && near(get(ring,6),r.point(0f64,0f64,-2f64)) &&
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

// Remaining seven MeadowSkyline courses. Run the same spline, length,
// ceil and resample as terrain/skyline.js e1d8ce650ac93bf3b952ac1a9534eec9da2aa4fc.
// The weighted coordinate sum checks all returned samples in order
// against kp-curve.js ee23e527e767bd90a47edc8a817c6774dbfd7a83.
fn course(points:List<r.Point>,spacing:f64,distance:f64,count:u32,reference:f64)->Bool {
    let dense=c.spline(points,10);
    let arc=c.arcLength(dense);
    let n=u32_from_f64(ceil(arc/spacing)).fold(fn(v)=>v,fn(unit)=>0);
    let chain=c.resample(dense,n);
    var sum:f64=0f64;
    var j:f64=1f64;
    for p in chain {
        sum=sum+j*(p.x+2f64*p.y+3f64*p.z);
        j=j+1f64;
    }
    return length(chain)==count && m.abs(arc-distance)<1e-11f64 && m.abs(sum-reference)<1e-9f64;
}
fn test_east_ranges()->Bool {
    return course([r.point(20f64,8f64,-187f64),r.point(80f64,55f64,-168f64),r.point(129f64,36f64,-145f64),
        r.point(166f64,84f64,-120f64),r.point(187f64,62f64,-83f64),r.point(218f64,28f64,-61f64)],
        41f64,305.6427678897813f64,9,-3169.0286256953545f64) &&
        course([r.point(44f64,16f64,-127f64),r.point(77f64,32f64,-137f64),r.point(115f64,57f64,-103f64),
        r.point(143f64,42f64,-87f64),r.point(139f64,19f64,-46f64)],27f64,180.95069555613563f64,8,-2386.947703329449f64);
}
fn test_southeast_ranges()->Bool {
    return course([r.point(202f64,18f64,-22f64),r.point(179f64,37f64,18f64),r.point(199f64,55f64,78f64),
        r.point(133f64,73f64,138f64),r.point(87f64,38f64,148f64),r.point(36f64,65f64,196f64)],
        41f64,346.87520672758615f64,10,34363.34169589891f64) &&
        course([r.point(137f64,14f64,17f64),r.point(146f64,28f64,52f64),r.point(114f64,37f64,87f64),
        r.point(59f64,26f64,110f64),r.point(31f64,9f64,141f64)],27f64,194.85681245216227f64,9,19600.307553462233f64);
}
fn test_southern_ranges()->Bool {
    return course([r.point(-107f64,13f64,174f64),r.point(-164f64,36f64,151f64),r.point(-175f64,61f64,95f64),
        r.point(-225f64,34f64,72f64)],41f64,192.32401937859132f64,6,4508.891959685908f64) &&
        course([r.point(-127f64,8f64,36f64),r.point(-143f64,16f64,69f64),r.point(-102f64,35f64,117f64),
        r.point(-79f64,17f64,130f64),r.point(-42f64,7f64,166f64)],27f64,191.45156869818092f64,9,14795.582176077665f64) &&
        course([r.point(-11f64,15f64,236f64),r.point(32f64,21f64,214f64),r.point(68f64,54f64,204f64),
        r.point(101f64,48f64,216f64)],41f64,135.83260474473698f64,5,11759.324793945521f64);
}
fn test_stationary_and_empty()->Bool {
    let p=r.point(2f64,3f64,4f64);
    let path=c.path([p,p]);
    return c.arcLength([])==0f64 && c.arcLength([r.point(m.infinity(),0f64,0f64)])==0f64 &&
        c.sampleSection(c.path([]),0f64,1f64,2)==Err("A curve needs at least one point") &&
        c.sampleSection(path,1f64,0f64,2)==Ok([p,p,p]) && c.spline([p],2)==[p,p,p] &&
        c.spline([p,p],2)==[p,p,p];
}

// kp-curve.js uses ceil(turns * density) without abs or a minimum.
// Explicit intervals still trace the reverse winding for negative turns.
fn test_signed_turns_and_zero_intervals()->Bool {
    let p=r.point(1f64,2f64,3f64);
    let helix=c.helix(p,1f64,2f64,0f64,0);
    let spiral=c.spiral(p,1f64,2f64,-0.01f64,0);
    let h=get(helix,0);
    let s=get(spiral,0);
    return length(c.helix(p,1f64,2f64,-1f64,0))==0 && length(c.spiral(p,1f64,2f64,-1f64,0))==0 &&
        length(helix)==1 && is_nan(h.x) && is_nan(h.y) && is_nan(h.z) &&
        length(spiral)==1 && is_nan(s.x) && s.y==2f64 && is_nan(s.z) &&
        near(get(c.helix(p,1f64,2f64,-1f64,4),1),r.point(1f64,2.5f64,2f64)) &&
        near(get(c.spiral(p,1f64,2f64,-1f64,4),1),r.point(1f64,2f64,1.75f64));
}
fn test_seeded_placement()->Bool {
    let pts=[r.zero(),r.point(3f64,0f64,0f64),r.point(3f64,4f64,0f64)];
    let o=c.Spacing{..c.spacing(),n:3,roll:0.3f64,tilt:Some(c.Tilt{lo: -0.2f64,hi:0.4f64}),seed:23f64};
    let copies=c.place(pts,o);
    return length(copies)==3 && length(c.place(pts,c.spacing()))==15 &&
        foldl(copies,true,fn(a)=>fn(ok)=>ok && a.matrix==r.axes(a.tangent,a.normal,a.binormal) &&
            (a.t!=0.5f64 || (near(a.p,r.point(3f64,0.5f64,0f64)) &&
                near(a.tangent,r.point(0.07669649888473673f64,0.9970544855015816f64,0f64)) &&
                near(a.normal,r.point(-0.9445542879958579f64,0.07265802215352724f64,0.3202155662134108f64)) &&
                near(a.binormal,r.point(0.31927236662050995f64,-0.024559412816962202f64,0.9473447055610881f64))))) &&
        copies.map(fn(a)=>a.t)==[0f64,0.5f64,1f64] &&
        c.place(pts,c.Spacing{..o,n:1,from:0.75f64,to:0.25f64}).map(fn(a)=>a.t)==[0.5f64];
}
