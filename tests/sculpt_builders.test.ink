module Studio.SculptBuilderTests;
import "../src/sculpt_capture.ink" as s;
import "../src/geometry_profile.ink" as p;
import "../src/rig.ink" as r;

// Original ee23e527 KIT.sculpt(makeSculpt(makeBuilder(8187))), res=.1.
fn begin()->s.Sculpt {return s.Sculpt{..s.makeSculpt(),res:0.1f64};}
fn near(x:f64,y:f64)->Bool {return x>y-1e-12f64 && x<y+1e-12f64;}
fn center()->r.Point {return r.point(0.2f64,0.1f64,0f64);}
fn opts()->s.Brush {return s.brush(s.defaults());}
fn planes()->List<p.Plane> {
    return p.regular("d6",0.1f64,r.identity()).concat([p.Plane{n:r.point(0.8f64,0.6f64,0f64),d:0.07f64}]);
}
fn check(a:s.Prepared,count:u32,radius:f64,x:f64,mid:f64,last:f64)->Bool {
    let pts=s.preview(a.recipe).points.at_or(0,[]);
    let size=a.recipe.solids.map(fn(row)=>near(row.part.geometry.bound,radius));
    return size==[true] && length(pts)==count &&
        near(pts.at_or(0,r.zero()).x,x) && near(pts.at_or(quot_or(count,2,0),r.zero()).y,mid) &&
        near(pts.at_or(count-1,r.zero()).z,last);
}
fn test_convex_clipped_face_origins()->Bool {
    let q=s.ready(s.convex(begin(),center(),planes(),None,0.02f64,None,opts()),8187);
    return check(q,48,0.1932050807568878f64,0.3f64,0f64,-0.1f64)&&
        near(s.distance(q,center()),-0.07f64)&&near(s.distance(q,r.point(0.3f64,0.2f64,0f64)),0.07f64)&&
        q.recipe.solids.map(fn(row)=>row.reach)==[0f64];
}
fn test_poly_staggered_plane_samples()->Bool {
    let q=s.ready(s.poly(begin(),center(),planes(),0.02f64,None,opts()),8187);
    return check(q,46,0.24166091947189144f64,0.3f64,0f64,-0.1f64)&&
        near(s.distance(q,center()),-0.07f64)&&near(s.distance(q,r.point(0.3f64,0.2f64,0f64)),0.07f64)&&
        q.recipe.solids.map(fn(row)=>row.reach)==[0.02f64];
}
fn die(name:String)->Result<s.Recipe,String> {
    return s.regular(s.retain(begin()),name,center(),0.1f64,r.identity(),0.02f64,None,opts());
}
fn reg(name:String,n:u32,radius:f64,x:f64,mid:f64,z:f64)->Bool {
    let a=die(name).fold(fn(q)=>q,fn(e)=>s.retain(begin()));
    return check(s.ready(s.resume(a),8187),n,radius,x,mid,z);
}
fn test_regular_all_face_orders()->Bool {
    return reg("d4",56,0.32680269276736396f64,0.045440730351969626f64,0.2287702294596748f64,0.19915638315627213f64) &&
        reg("d6",42,0.24166091947189144f64,0.3f64,0f64,-0.1f64) &&
        reg("d8",56,0.18493242008906927f64,0.2578972891299913f64,0.08669982437825043f64,0.012975651199692177f64) &&
        reg("d12",56,0.16878138210272217f64,0.15f64,0.047426888788086645f64,0.1f64) &&
        reg("d20",56,0.130619542310924f64,0.2578972891299913f64,-0.028770229459674758f64,0f64) &&
        die("d7").fold(fn(q)=>false,fn(e)=>e=="no regular solid called d7");
}
fn loops()->List<List<p.UV>> {
    return [[p.uv(0f64,0f64),p.uv(0.15f64,0f64),p.uv(0.15f64,0.3f64),p.uv(0f64,0.3f64)]];
}
fn outline(q:s.Sculpt,n:u32,d:f64,br:f64,reach:f64,firstZ:f64,lastY:f64)->Bool {
    let a=s.ready(q,8187);
    let pts=s.preview(a.recipe).points.at_or(0,[]);
    let size=a.recipe.solids.map(fn(row)=>near(row.part.geometry.bound,br)&&near(row.reach,reach));
    return size==[true] && length(pts)==n && near(s.distance(a,r.point(0.27f64,0.2f64,-0.03f64)),d) &&
        near(pts.at_or(0,r.zero()).z,firstZ)&&near(pts.at_or(n-1,r.zero()).y,lastY);
}
fn test_revolve_axis_and_alternating_seam()->Bool {
    let a=s.revolve(begin(),loops(),center(),None,opts());
    return outline(a,52,-0.07384226894136091f64,0.21213203435596426f64,0f64,0.032475952641916446f64,0.4f64);
}
fn test_extrude_caps_and_rounding()->Bool {
    let a=s.extrude(begin(),loops(),center(),0.12f64,r.identity(),0.02f64,None,opts());
    return outline(a,32,-0.03f64,0.3407345007480164f64,0.02f64,-0.03f64,0.361f64);
}
fn test_puff_automatic_width_and_back()->Bool {
    let a=s.puff(begin(),loops(),center(),0.12f64,r.identity(),0f64,0.5f64,None,opts());
    return outline(a,34,0.000036707498194657985f64,0.3407345007480164f64,0.15f64,1.5485740967710707e-9f64,0.13f64);
}

fn axes()->r.Matrix {return r.axes(r.point(0f64,0f64,1f64),r.point(0f64,1f64,0f64),r.point(-1f64,0f64,0f64));}
fn sizes()->r.Point {return r.point(0.15f64,0.1f64,0.06f64);}
fn rotated(p0:s.Stamp,n:u32,x:f64,z:f64,minX:f64,maxZ:f64)->Bool {
    let measure=s.geometryBound(p0);
    let samples=s.samples(p0);
    return measure.valid && near(measure.bounds.min.x,minX)&&near(measure.bounds.max.z,maxZ)&&
        length(samples)==n && near(samples.at_or(0,r.zero()).x,x)&&near(samples.at_or(n-1,r.zero()).z,z);
}
fn probe()->r.Point {return r.point(0.25f64,0.16f64,0.06f64);}
fn test_ball_rotated_analytic_and_measurement()->Bool {
    let a=s.ready(s.ball(begin(),center(),Some(axes()),sizes(),None,opts()),8187);
    let body=a.recipe.solids.map(fn(row)=>rotated(row,18,0.2f64,-0.04925855679833394f64,0.14f64,0.15f64));
    let metadata=a.recipe.solids.map(fn(row)=>s.analytic(row).fold(fn(v)=>v.kind=="ellipsoid"&&v.radii==sizes()&&v.frame==Some(axes()),fn(u)=>false));
    return body==[true] && metadata==[true] && near(s.distance(a,probe()),0.007318123968796553f64);
}
fn test_box_rotated_measurement_and_faces()->Bool {
    let a=s.ready(s.box(begin(),center(),Some(axes()),sizes(),0.015f64,None,opts()),8187);
    let body=a.recipe.solids.map(fn(row)=>rotated(row,22,0.2f64,0.1f64,0.14f64,0.15f64)&&s.analytic(row)==None);
    return body==[true] && near(s.distance(a,probe()),-0.01f64);
}
fn test_torus_analytic_and_support_fallback()->Bool {
    let a=s.ready(s.torus(begin(),center(),Some(axes()),0.12f64,0.025f64,None,opts()),8187);
    let body=a.recipe.solids.map(fn(row)=>rotated(row,40,0.2f64,0.09708203932499368f64,0.055f64,0.145f64));
    let metadata=a.recipe.solids.map(fn(row)=>s.analytic(row).fold(fn(v)=>v.kind=="torus"&&v.major==0.12f64&&v.minor==0.025f64,fn(u)=>false));
    return body==[true] && metadata==[true] && near(s.distance(a,probe()),0.04818060383615339f64);
}
fn lathe(bound:f64)->Result<s.Recipe,String> {
    return s.checkedLathe(s.retain(begin()),center(),Some(axes()),0.15f64,0.09f64,0.04f64,bound,None,opts());
}
fn test_lathe_rejects_invalid_override_and_respects_large_bound()->Bool {
    let a=s.ready(s.resume(lathe(0.12f64).fold(fn(recipe)=>recipe,fn(e)=>s.retain(begin()))),8187);
    let body=a.recipe.solids.map(fn(row)=>rotated(row,12,0.2f64,-0.020000000000000014f64,0.08f64,0.12f64));
    return body==[true] && near(s.distance(a,probe()),0.006481997407253238f64) &&
        lathe(-1f64).fold(fn(recipe)=>false,fn(e)=>e=="Lathe radius bound must be finite and nonnegative");
}
fn test_regular_rotated_face_frame()->Bool {
    let a=s.regular(s.retain(begin()),"d6",center(),0.1f64,axes(),0.015f64,None,opts());
    let rows=a.fold(fn(recipe)=>recipe.solids,fn(e)=>[]);
    let faces=rows.map(fn(row)=>s.faces(row));
    let face=faces.at_or(0,[]).take(1).map(fn(f)=>f.n==r.point(0f64,0f64,1f64)&&f.u==r.point(1f64,0f64,0f64)&&
        f.c==r.point(0.2f64,0.1f64,0.1f64)&&near(f.radius,0.1f64));
    return length(faces.at_or(0,[]))==6&&face==[true];
}
fn hole()->List<List<p.UV>> {
    return [[p.uv(0f64,-0.1f64),p.uv(0.2f64,-0.1f64),p.uv(0.2f64,0.1f64),p.uv(0f64,0.1f64)],
        [p.uv(0.07f64,-0.04f64),p.uv(0.15f64,-0.04f64),p.uv(0.15f64,0.04f64),p.uv(0.07f64,0.04f64)]];
}
fn holeDistances(q:s.Sculpt,n:u32,inside:f64,outside:f64)->Bool {
    let a=s.ready(q,8187);
    return length(s.preview(a.recipe).points.at_or(0,[]))==n &&
        near(s.distance(a,r.point(0.11f64,0f64,0f64)),outside) && near(s.distance(a,r.point(0.05f64,0f64,0f64)),inside);
}
fn test_profile_holes_use_parity_even_with_same_winding()->Bool {
    let a=s.revolve(begin(),hole(),r.zero(),None,opts());
    let b=s.extrude(begin(),hole(),r.zero(),0.14f64,r.identity(),0f64,None,opts());
    let c=s.puff(begin(),hole(),r.zero(),0.14f64,r.identity(),0.04f64,1f64,None,opts());
    return holeDistances(a,83,-0.02f64,0.04f64) && holeDistances(b,28,-0.02f64,0.04f64) &&
        holeDistances(c,34,-0.018f64,0.036f64);
}
fn test_explicit_zero_reach_overrides_poly_rounding()->Bool {
    let q=s.poly(begin(),center(),planes(),0.02f64,None,s.Brush{..opts(),autoReach:false});
    return s.retain(q).solids.map(fn(row)=>row.reach)==[0f64];
}
