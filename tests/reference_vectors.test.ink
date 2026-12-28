module Studio.ReferenceVectorsTest;
import "../src/geometry_math.ink" as v;
import "../src/rig.ink" as r;

// Run from studio/ to reproduce the expected values. Extract only the
// original V declaration, skipping the host globals that precede it.
// pin=ee23e527e767bd90a47edc8a817c6774dbfd7a83
// { echo 'const K = {};'
//   git -C ../../ink-studio show "$pin":src/kit/k0-math.js | sed -n '26,42p'
//   cat <<'JS'
// const a=[3,-4,12], b=[-5,8,6], s=-.25, z=[0,0,0], f=[7,-8,9];
// for(const op of ['add','sub','dot','cross','dist']) console.log(op,V[op](a,b),V[op](b,a));
// console.log(V.mul(a,s),V.mul(b,0),V.mad(a,b,s),V.mad(b,a,2));
// console.log(V.lerp(a,b,s),V.lerp(a,b,1.5),V.lerp(a,b,.375));
// for(const p of [z,a,[3e200,-4e200,0],[0,-4e-200,3e-200],[0,6e-10,-8e-10],[0,6.06e-10,-8.08e-10],
//     [0,0,1e-9],[1e-10,0,0],[NaN,0,0],[Infinity,2,3]]) console.log(p,V.len(p),V.dist(p,z),V.norm(p,f),V.norm(p));
// for(const p of [z,[0,.899999,0],[0,-.9,0],[1,.9,1.2],[3,.89,4],[0,-.9,-1.2],
//     [1e-9,.75,0],[1.01e-9,.75,0]]) console.log(p,V.perp(p));
// console.log(V.dist([3e200,2e200,1e200],[0,6e200,1e200]),V.dist([1e-200,5e-200,4e-200],[1e-200,2e-200,0]));
// const n=NaN, i=Infinity, m=Number.MAX_VALUE, t=Number.MIN_VALUE;
// for (const p of [[n,0,0],[0,n,0],[0,0,n],[i,2,3],[1,-i,-4],[n,-2,-i],[i,n,-1],[-0,-0,0],[t,t,t],[m,0,0],[m,-m,0]]) {
//   console.log(p,V.len(p),V.dist(p,z),V.norm(p,f));
// }
// for (const [p,q] of [[[m,-1,0],[-m,2,3]],[[i,2,3],[i,2,3]],[[i,n,-1],[0,1,2]],[[0,1,-i],[n,0,i]]]) console.log(p,q,V.dist(p,q));
// JS
// } | node --max-old-space-size=128

fn first()->r.Point {return r.point(3f64,-4f64,12f64);}
fn second()->r.Point {return r.point(-5f64,8f64,6f64);}

// Compare rounded hypot and division results without using the vector API.
// The relative bound also distinguishes a tiny nonzero result from zero.
fn near(x:f64,want:f64)->Bool {
    if want==0f64 {return x==0f64;}
    let ratio=x/want;
    return ratio>=1f64-2e-15f64 && ratio<=1f64+2e-15f64;
}
fn xyz(p:r.Point,x:f64,y:f64,z:f64)->Bool {
    return near(p.x,x)&&near(p.y,y)&&near(p.z,z);
}

fn test_add_components()->Bool {
    return v.add(first(),second())==r.point(-2f64,4f64,18f64);
}
fn test_sub_order()->Bool {
    return v.sub(first(),second())==r.point(8f64,-12f64,6f64) &&
        v.sub(second(),first())==r.point(-8f64,12f64,-6f64);
}
fn test_mul_scalar_and_signed_zero()->Bool {
    let p=v.mul(second(),0f64);
    return v.mul(first(),-0.25f64)==r.point(-0.75f64,1f64,-3f64) &&
        f64_bits(p.x)==9223372036854775808 && f64_bits(p.y)==0 && f64_bits(p.z)==0;
}
fn test_dot_mixed_signs()->Bool {
    return v.dot(first(),second())==25f64 && v.dot(second(),first())==25f64;
}
fn test_cross_handedness()->Bool {
    return v.cross(first(),second())==r.point(-120f64,-78f64,4f64) &&
        v.cross(second(),first())==r.point(120f64,78f64,-4f64);
}
fn test_len_scaled_hypot()->Bool {
    return v.len(r.zero())==0f64 && near(v.len(first()),13f64) &&
        near(v.len(r.point(3e200f64,-4e200f64,0f64)),4.9999999999999995e200f64) &&
        near(v.len(r.point(0f64,-4e-200f64,3e-200f64)),5e-200f64);
}
fn test_norm_threshold_and_fallback()->Bool {
    let f=r.point(7f64,-8f64,9f64);
    return v.norm(r.zero(),f)==f && v.norm(r.point(1e-10f64,0f64,0f64),f)==f &&
        v.norm(r.point(0f64,0f64,1e-9f64),f)==f &&
        v.norm(r.point(0f64,6e-10f64,-8e-10f64),f)==f &&
        xyz(v.norm(r.point(0f64,6.06e-10f64,-8.08e-10f64),f),0f64,0.6f64,-0.7999999999999999f64);
}
fn test_norm_default_and_scaled()->Bool {
    let up=r.point(0f64,1f64,0f64);
    return v.unit(r.zero())==up && v.unit(r.point(0f64,-4e-200f64,3e-200f64))==up &&
        xyz(v.norm(first(),up),0.23076923076923078f64,-0.3076923076923077f64,0.9230769230769231f64) &&
        xyz(v.norm(r.point(3e200f64,-4e200f64,0f64),up),0.6000000000000001f64,-0.8f64,0f64);
}
fn test_lerp_extrapolation()->Bool {
    return v.lerp(first(),second(),-0.25f64)==r.point(5f64,-7f64,13.5f64) &&
        v.lerp(first(),second(),1.5f64)==r.point(-9f64,14f64,3f64) &&
        v.lerp(first(),second(),0.375f64)==r.point(0f64,0.5f64,9.75f64);
}
fn test_mad_scales_second_operand()->Bool {
    return v.mad(first(),second(),-0.25f64)==r.point(4.25f64,-6f64,10.5f64) &&
        v.mad(second(),first(),2f64)==r.point(1f64,0f64,30f64);
}
fn test_dist_scaled_differences()->Bool {
    let big=v.dist(r.point(3e200f64,2e200f64,1e200f64),r.point(0f64,6e200f64,1e200f64));
    let tiny=v.dist(r.point(1e-200f64,5e-200f64,4e-200f64),r.point(1e-200f64,2e-200f64,0f64));
    return near(v.dist(first(),second()),15.620499351813308f64) &&
        near(v.dist(second(),first()),15.620499351813308f64) &&
        near(big,4.9999999999999995e200f64) && near(tiny,5e-200f64);
}
fn test_perp_raw_axis_and_direction()->Bool {
    return xyz(v.perp(r.point(3f64,0.89f64,4f64)),0.8f64,0f64,-0.6f64) &&
        xyz(v.perp(r.point(1f64,0.9f64,1.2f64)),0f64,-0.7999999999999999f64,0.6f64) &&
        xyz(v.perp(r.point(0f64,-0.9f64,-1.2f64)),0f64,0.7999999999999999f64,-0.6f64);
}
fn test_perp_small_cross_fallback()->Bool {
    let up=r.point(0f64,1f64,0f64);
    return v.perp(r.zero())==up && v.perp(r.point(0f64,0.899999f64,0f64))==up &&
        v.perp(r.point(0f64,-0.9f64,0f64))==r.point(0f64,0f64,-1f64) &&
        v.perp(r.point(1e-9f64,0.75f64,0f64))==up &&
        v.perp(r.point(1.01e-9f64,0.75f64,0f64))==r.point(0f64,0f64,-1f64);
}

// Binary64 constants avoid decimal rounding at the ends of the range.
fn infValue()->f64 {return f64_from_bits(9218868437227405312);}
fn nanValue()->f64 {return f64_from_bits(9221120237041090560);}
fn largestFinite()->f64 {return f64_from_bits(9218868437227405311);}
fn test_len_nonfinite_precedence()->Bool {
    let n=nanValue();
    let i=infValue();
    return is_nan(v.len(r.point(n,0f64,0f64))) && is_nan(v.len(r.point(0f64,n,0f64))) &&
        is_nan(v.len(r.point(0f64,0f64,n))) && v.len(r.point(i,2f64,3f64))==i &&
        v.len(r.point(1f64,-i,-4f64))==i && v.len(r.point(n,-2f64,-i))==i &&
        v.len(r.point(i,n,-1f64))==i;
}
fn test_len_binary64_limits()->Bool {
    let t=f64_from_bits(1);
    let m=largestFinite();
    let minusZero=f64_from_bits(9223372036854775808);
    return f64_bits(v.len(r.point(minusZero,minusZero,0f64)))==0 &&
        f64_bits(v.len(r.point(t,t,t)))==2 && v.len(r.point(m,0f64,0f64))==m &&
        v.len(r.point(m,-m,0f64))==infValue();
}
fn test_dist_nonfinite_differences()->Bool {
    let n=nanValue();
    let i=infValue();
    let m=largestFinite();
    let p=r.point(i,2f64,3f64);
    return is_nan(v.dist(p,p)) && is_nan(v.dist(r.point(n,0f64,0f64),r.zero())) &&
        v.dist(r.point(m,-1f64,0f64),r.point(-m,2f64,3f64))==i &&
        v.dist(r.point(i,n,-1f64),r.point(0f64,1f64,2f64))==i &&
        v.dist(r.point(0f64,1f64,-i),r.point(n,0f64,i))==i;
}
fn test_norm_nonfinite_division()->Bool {
    let f=r.point(7f64,-8f64,9f64);
    let n=nanValue();
    let i=infValue();
    let p=v.norm(r.point(1f64,-i,-4f64),f);
    let q=v.norm(r.point(n,-2f64,-i),f);
    return v.norm(r.point(n,0f64,0f64),f)==f &&
        f64_bits(p.x)==0 && is_nan(p.y) && f64_bits(p.z)==9223372036854775808 &&
        is_nan(q.x) && f64_bits(q.y)==9223372036854775808 && is_nan(q.z);
}
fn test_norm_binary64_limits()->Bool {
    let f=r.point(7f64,-8f64,9f64);
    let m=largestFinite();
    let t=f64_from_bits(1);
    let p=v.norm(r.point(m,-m,0f64),f);
    return v.norm(r.point(t,t,t),f)==f && v.norm(r.point(m,0f64,0f64),f)==r.point(1f64,0f64,0f64) &&
        f64_bits(p.x)==0 && f64_bits(p.y)==9223372036854775808 && f64_bits(p.z)==0;
}
