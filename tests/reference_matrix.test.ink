module Studio.ReferenceMatrixTest;
import "../src/geometry_math.ink" as g;
import "../src/rig.ink" as r;
import "../src/js_number.ink" as num;

// Oracle, from the Studio checkout. Skip only the unrelated service bindings.
// P=ee23e527e767bd90a47edc8a817c6774dbfd7a83
// { echo 'const KIT={};'; git -C ../../ink-studio show "$P":src/kit/k0-math.js | sed -n '25,$p';
//   echo 'const M=KIT.M;'; echo 'console.log(JSON.stringify(M.polar([2,.5,0,0,1,.25,0,0,.125])))';
// } | node --max-old-space-size=80
// Replace the last expression with the call in each test. Matrices are flat
// row-major arrays, points are triples. Expected components are the original
// Node outputs (or exact rational forms), independent of the Ink operations.
fn a()->r.Matrix {
    return r.axes(r.point(2f64,1f64,-1f64),r.point(0f64,3f64,2f64),r.point(1f64,-2f64,1f64));
}
fn b()->r.Matrix {
    return r.axes(r.point(1f64,2f64,0f64),r.point(-1f64,0f64,3f64),r.point(2f64,1f64,1f64));
}
fn flat()->r.Matrix {
    return r.axes(r.point(1f64,2f64,3f64),r.point(2f64,4f64,6f64),r.point(0f64,1f64,1f64));
}
fn quarter()->r.Matrix {
    return r.axes(r.point(0f64,-1f64,0f64),r.point(1f64,0f64,0f64),r.point(0f64,0f64,1f64));
}
fn direction()->r.Point {return r.point(2f64/3f64,-1f64/3f64,2f64/3f64);}
fn sameRows(value:r.Matrix,expected:r.Matrix)->Bool {
    return g.dist(value.x,expected.x)<1e-13f64 && g.dist(value.y,expected.y)<1e-13f64 &&
        g.dist(value.z,expected.z)<1e-13f64;
}
fn test_identity()->Bool {
    return g.id()==r.axes(r.point(1f64,0f64,0f64),r.point(0f64,1f64,0f64),r.point(0f64,0f64,1f64));
}
fn test_columns()->Bool {
    let rows=a();
    return g.cols(rows.x,rows.y,rows.z)==r.axes(r.point(2f64,0f64,1f64),r.point(1f64,3f64,-2f64),r.point(-1f64,2f64,1f64));
}
fn test_transpose()->Bool {
    return g.tr(b())==r.axes(r.point(1f64,-1f64,2f64),r.point(2f64,0f64,1f64),r.point(0f64,3f64,1f64));
}
fn test_apply()->Bool {
    return g.app(a(),r.point(3f64,-2f64,4f64))==r.point(0f64,2f64,11f64);
}
fn test_product_order()->Bool {
    // M.mul(A,B), with neither input symmetric.
    return g.multiply(a(),b())==r.axes(r.point(-1f64,3f64,2f64),r.point(1f64,2f64,11f64),r.point(5f64,3f64,-5f64));
}
fn test_determinant()->Bool {
    return g.det(a())==19f64 && g.det(flat())==0f64 && g.det(r.diagonal(1f64,1f64,-1e-14f64))== -1e-14f64;
}
fn test_inverse()->Bool {
    let expected=r.axes(r.point(7f64/19f64,1f64/19f64,5f64/19f64),
        r.point(2f64/19f64,3f64/19f64,-4f64/19f64),r.point(-3f64/19f64,5f64/19f64,6f64/19f64));
    return sameRows(g.inv(a()),expected);
}
fn test_singular_and_tiny_inverse()->Bool {
    // M.inv substitutes 1e-12 for a zero determinant only.
    let row=r.point(-2e12f64,1e12f64,0f64);
    let singular=g.inv(flat());
    let small=g.inv(r.diagonal(1f64,1f64,-1e-14f64));
    // JSON.stringify hides the six negative zeros. Inspect M.inv directly.
    let z=f64_from_bits(9223372036854775808);
    let expected=r.axes(r.point(1f64,z,z),r.point(z,1f64,z),r.point(z,z,-1e14f64));
    return singular==r.axes(row,row,r.point(2e12f64,-1e12f64,0f64)) && small==expected;
}
fn test_aim_and_dot_floor()->Bool {
    let axis=r.point(1f64,0f64,0f64);
    let normal=g.aim(axis,r.point(0f64,0.6f64,0.8f64));
    let limited=g.aim(axis,r.point(-0.99f64,sqrt(0.0199f64),0f64));
    let expected=r.axes(r.point(0f64,-0.6f64,-0.8f64),r.point(0.6f64,0.64f64,-0.48f64),r.point(0.8f64,-0.48f64,0.36f64));
    let edge=r.axes(r.point(0.005f64,-0.14106735979665885f64,0f64),
        r.point(0.14106735979665885f64,0.005f64,0f64),r.point(0f64,0f64,1f64));
    return sameRows(normal,expected) && sameRows(limited,edge);
}
fn test_oblique_rotation()->Bool {
    let expected=r.axes(r.point(0.8509382604854561f64,-0.5140505358213736f64,-0.1079635283961429f64),
        r.point(0.3948011442097385f64,0.7615012167767297f64,-0.5140505358213736f64),
        r.point(0.3464623116194132f64,0.3948011442097385f64,0.8509382604854561f64));
    return sameRows(g.rot(direction(),0.75f64),expected);
}
fn test_axis_angle()->Bool {
    let q=g.axisAngle(quarter());
    let tiny=g.axisAngle(r.axes(r.point(1f64,0f64,1e-8f64),r.point(0f64,1f64,0f64),r.point(-1e-8f64,0f64,1f64)));
    return q.axis==r.point(0f64,0f64,1f64) && num.absolute(q.angle-1.5707963267948966f64)<1e-14f64 &&
        tiny.axis==r.point(1f64,0f64,0f64) && tiny.angle==0f64;
}
fn test_near_half_turn()->Bool {
    // Original M.rot([0,.6,-.8], Math.PI-.005) directly as input. The
    // dominant component is negative so the skew must resolve its sign.
    let matrix=r.axes(r.point(-0.9999875000260416f64,0.00399998333335418f64,0.0029999875000156348f64),
        r.point(-0.00399998333335418f64,-0.2799920000166668f64,-0.9599940000124999f64),
        r.point(-0.0029999875000156348f64,-0.9599940000124999f64,0.28000449999062504f64));
    let q=g.axisAngle(matrix);
    return g.dist(q.axis,r.point(0f64,0.6000000000000001f64,-0.8f64))<1e-13f64 &&
        num.absolute(q.angle-3.136592653589815f64)<1e-13f64;
}
fn test_stretch_and_volume_floor()->Bool {
    let expected=r.axes(r.point(13f64/9f64,-2f64/9f64,4f64/9f64),r.point(-2f64/9f64,10f64/9f64,-2f64/9f64),
        r.point(4f64/9f64,-2f64/9f64,13f64/9f64));
    let keep=g.stretch(r.point(0f64,1f64,0f64),0.01f64,true);
    return sameRows(g.stretch(direction(),2f64,false),expected) &&
        sameRows(keep,r.diagonal(4.47213595499958f64,0.009999999999999787f64,4.47213595499958f64));
}

fn shear()->r.Matrix {
    return r.axes(r.point(2f64,0.5f64,0f64),r.point(0f64,1f64,0.25f64),r.point(0f64,0f64,0.125f64));
}
fn test_polar_six_passes()->Bool {
    let expected=r.axes(r.point(0.9858355421673779f64,0.1668932459447571f64,-0.016580960987557673f64),
        r.point(-0.1591312791941746f64,0.962021128172434f64,0.22179401621231304f64),
        r.point(0.05296718258742629f64,-0.21601397059659466f64,0.9749528904925351f64));
    return sameRows(g.polar(shear()),expected);
}
fn test_polar_float32_storage()->Bool {
    // Array.from(M.polar(new Float32Array([2,.5,0,0,1,.25,0,0,.125])))
    let expected=r.axes(r.point(0.9858355522155762f64,0.16689324378967285f64,-0.016580963507294655f64),
        r.point(-0.1591312736272812f64,0.9620211124420166f64,0.2217940092086792f64),
        r.point(0.05296718329191208f64,-0.21601396799087524f64,0.9749528765678406f64));
    return sameRows(g.polar32(shear()),expected);
}
fn test_polar_input_rounding()->Bool {
    // Array.from(M.polar(new Float32Array([1,.1,0,0,1,.3,0,0,.7])))
    // Rounding only after the first inverse changes four components.
    let input=r.axes(r.point(1f64,0.1f64,0f64),r.point(0f64,1f64,0.3f64),r.point(0f64,0f64,0.7f64));
    let expected=r.axes(r.point(0.9986979365348816f64,0.05076200142502785f64,-0.005062372423708439f64),
        r.point(-0.04910779371857643f64,0.9835108518600464f64,0.17405422031879425f64),
        r.point(0.013814238831400871f64,-0.17357899248600006f64,0.9847230315208435f64));
    return g.polar32(input)==expected;
}
fn test_polar_input_becomes_singular()->Bool {
    // Array.from(M.polar(new Float32Array([2,0,0,0,1,0,0,0,1e-46])))
    // Float32 storage makes this rank two before det runs.
    return g.polar32(r.diagonal(2f64,1f64,1e-46f64))==r.diagonal(1f64,1f64,31249999872f64);
}
fn allNaN(p:r.Point)->Bool {return is_nan(p.x) && is_nan(p.y) && is_nan(p.z);}
fn test_polar_float32_overflow()->Bool {
    // Array.from(M.polar(new Float32Array([1,1,0,1,1.00000001,0,0,0,1])))
    // The first two rows coincide in float storage. The repeated singular
    // updates overflow and leave all nine entries NaN (JSON prints null).
    let input=r.axes(r.point(1f64,1f64,0f64),r.point(1f64,1.00000001f64,0f64),r.point(0f64,0f64,1f64));
    let out=g.polar32(input);
    return allNaN(out.x) && allNaN(out.y) && allNaN(out.z);
}
fn test_polar_singular_ranks()->Bool {
    // Rank one has a zero adjugate. Rank two retains a very large third
    // component from the determinant fallback even after the sixth pass.
    let one=g.polar(r.diagonal(0f64,0f64,2f64));
    let two=g.polar(r.diagonal(2f64,1f64,0f64));
    return one==r.diagonal(0f64,0f64,0.03125f64) && sameRows(two,r.diagonal(1f64,1.000000000000001f64,31250000000f64));
}
fn test_turn_from_quarter_guess()->Bool {
    let expected=r.axes(r.point(0.8760314873031123f64,-0.29177531554067254f64,-0.3839739554900019f64),
        r.point(0.45841641776639663f64,0.7510506606338192f64,0.4751602814669259f64),
        r.point(0.14974385187953956f64,-0.5922753332721571f64,0.7916986222178448f64));
    return sameRows(g.turnOf(a(),quarter(),1),expected);
}
fn test_turn_flat_eight_steps()->Bool {
    // M.turnOf(flat), M.turnOf(flat,M.id(),0) and explicit 8 agree.
    let expected=r.axes(r.point(0.7547013576896464f64,-0.35976508658249434f64,0.5486300604029049f64),
        r.point(0.035043651118827734f64,0.857150952439639f64,0.5138717614814823f64),
        r.point(-0.6551318975730511f64,-0.36859371563838395f64,0.6595004697301007f64));
    return sameRows(g.turnOf(flat(),r.identity(),8),expected) &&
        sameRows(g.turnOf(flat(),r.identity(),0),expected);
}
fn test_turn_no_torque()->Bool {
    // M.turnOf([0,0,0,0,0,0,0,0,0],[0,-1,0,1,0,0,0,0,1],0)
    return g.turnOf(r.diagonal(0f64,0f64,0f64),quarter(),0)==quarter();
}
