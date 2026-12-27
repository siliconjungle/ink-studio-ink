module Studio.DeformSplatsTests;

import "../src/deform_splats.ink" as ink;
import "../src/animation_deform.ink" as d;
import "../src/geometry_math.ink" as m;
import "../src/rig.ink" as r;

// Pinned ki-deform.js at ee23e527, driven by the actual SlateHammer
// hammerMesh.write in e1d8ce65. Identity weapon rotation, strike phase,
// no contact, velocity [2.1,-5.3,.9], drive scale 1.36 and smear .73.
fn head()->r.Point {return r.point(0f64,0.604f64,0.016f64);}
fn hammer(p:r.Point)->r.Point {
    let band=r.smooth((p.y-0.23f64)/0.28f64);
    if band<=0.001f64 {return p;}
    let v=r.point(2.1f64,-5.3f64,0.9f64);
    let axis=m.unit(v);
    let bevel=r.dot(r.point(m.abs(axis.x),m.abs(axis.y),m.abs(axis.z)),r.point(0.253f64,0.19f64,0.15f64))*1.36f64;
    let map=d.smearMap(d.Smear{..d.smearDefaults(),extent:0.71f64,power:1.46f64,threshold:2f64,gain:0.082f64,max:1.08f64});
    let pull=d.smearFrom(map,v,Some(m.mad(head(),axis,bevel)));
    let swollen=m.mad(p,r.sub(p,head()),(1.36f64-1f64)*band);
    let pulled=d.smearPoint(d.Smear{..pull,len:pull.len*(0.73f64*0.64f64)},swollen);
    return m.lerp(swollen,d.squash(pulled,head(),axis,1f64,true),band);
}
fn world()->ink.World {
    return ink.World{data:[
        0.19,0.41,-0.08,0.74,0.005,0.001,-0.002,0.808,0.009,0.003,0.012,13.0,7.0,11.0,0.11,0.21,
        -0.11,0.68,0.041,0.83,0.002,0.0004,-0.0001,0.61,0.004,0.0005,0.008,3.0,8.0,12.0,0.42,0.39,
        0.015,0.22,0.01,0.53,0.004,0.001,0.001,0.32,0.007,0.002,0.016,9.0,3.0,4.0,0.52,0.38],
        frames:[0.32,-0.43,0.21,0.1,0.1,0.9,-0.2,0.41,0.31,0.8,0.12,0.19],rows:[0]};
}
fn selected()->List<u32> {return [1,0,2];}
fn test_capture_compacts_covariance_and_retains_sparse_brush_slots()->Bool {
    let expected:List<f32>=[-0.11,0.68,0.041,0.002,0.0004,-0.0001,0.004,0.0005,0.008,
        0.19,0.41,-0.08,0.005,0.001,-0.002,0.009,0.003,0.012,0.015,0.22,0.01,0.004,0.001,0.001,0.007,0.002,0.016];
    let axes:List<f32>=[-0.2,0.41,0.31,0.8,0.12,0.19,0.32,-0.43,0.21,0.1,0.1,0.9,0.0,0.0,0.0,0.0,0.0,0.0];
    return ink.rest(world(),selected()).fold(fn(s)=>s.data==expected && s.frames==axes,fn(issue)=>false);
}
fn test_jacobian_samples_the_live_hammer_pressure_band()->Bool {
    let p=m.f32Point(r.point(0.19f64,0.41f64,-0.08f64));
    let j=ink.jac(fn(q)=>hammer(q),p,0f64);
    return m.dist(j.x,r.point(1.2694173664274806f64,0.29780336337259516f64,0.006160135963426128f64))<1e-10f64 &&
        m.dist(j.y,r.point(-0.03627633200506408f64,1.0091332420016363f64,-0.015547009812461043f64))<1e-10f64 &&
        m.dist(j.z,r.point(0.006160131849911044f64,-0.18661448006384446f64,1.2576837837143875f64))<1e-10f64;
}
fn expected()->ink.World {
    return ink.World{data:[
        0.23624350130558014,0.36611127853393555,-0.1054333969950676,0.74,
        0.009591540321707726,0.00378819671459496,-0.00267610652372241,0.808,
        0.00900502409785986,0.0019900156185030937,0.017853334546089172,13.0,7.0,11.0,0.11,0.21,
        -0.18469730019569397,0.7959389090538025,0.03495830297470093,0.83,
        0.0038777589797973633,-0.00016493866860400885,-0.0000020633378881029785,0.61,
        0.010828027501702309,0.00026857652119360864,0.014920772984623909,3.0,8.0,12.0,0.42,0.39,
        0.015,0.22,0.01,0.53,0.004,0.001,0.001,0.32,0.007,0.002,0.016,9.0,3.0,4.0,0.52,0.38],
        frames:[0.27945172786712646,-0.44880059361457825,0.34632906317710876,
            0.16226619482040405,0.0832933858036995,1.1138699054718018,
            -0.3239014744758606,0.6885893940925598,0.39935651421546936,
            1.1152516603469849,0.09442204982042313,0.27007928490638733],rows:[1]};
}
fn unpack(result:Result<ink.World,String>)->ink.World {
    return result.fold(fn(w)=>w,fn(issue)=>ink.World{data:[],frames:[],rows:[]});
}
fn strike(w:ink.World,s:ink.Rest)->ink.World {
    return unpack(ink.apply(w,selected(),s,fn(p)=>hammer(p),true));
}
fn replay(s:ink.Rest)->Bool {
    let a=strike(world(),s);
    let b=strike(a,s);
    let reset=unpack(ink.apply(b,selected(),s,fn(p)=>p,true));
    return a==expected() && b==a && reset==ink.World{..world(),rows:[1]};
}
fn test_brush_and_covariance_match_binary32_output_without_accumulation()->Bool {
    return ink.rest(world(),selected()).fold(fn(s)=>replay(s),fn(issue)=>false);
}
fn axes()->r.Matrix {
    return r.axes(r.point(-2f64,0.1f64,0f64),r.point(0.3f64,0.5f64,0.2f64),r.point(-0.1f64,0.4f64,3f64));
}
fn affine(p:r.Point)->r.Point {return r.add(r.point(0.12f64,-0.07f64,0.2f64),r.apply(axes(),p));}
fn redirected(s:ink.Rest)->Bool {
    let w=world();
    let a=unpack(ink.applyWith(w,[1],s,fn(p)=>affine(p),fn(p)=>axes()));
    let row:List<f32>=[-0.21899999678134918,0.17599999904632568,0.10500000417232513,0.83,
        0.019689999520778656,-0.0026599999982863665,0.013450000435113907,0.61,
        0.0038399999029934406,0.011900000274181366,0.11781000345945358,3.0,8.0,12.0,0.42,0.39];
    let frame:List<f32>=[-0.6829999685287476,-0.07700000703334808,0.4259999692440033,
        -0.1899999976158142,0.25999999046325684,2.7300000190734863];
    return a.data==w.data.take(16).concat(row).concat(w.data.drop(32)) && a.frames==w.frames.take(6).concat(frame);
}
fn test_supplied_jacobian_redirects_a_brush_without_moving_the_destination_paint()->Bool {
    return ink.rest(world(),[0]).fold(fn(s)=>redirected(s),fn(issue)=>false);
}
fn positionOnly(s:ink.Rest)->Bool {
    let a=unpack(ink.apply(world(),[1],s,fn(p)=>affine(p),false));
    let w=world();
    let placed:List<f32>=[-0.21899999678134918,0.17599999904632568,0.10500000417232513];
    return a.data==w.data.take(16).concat(placed).concat(w.data.drop(19)) && a.frames==w.frames && a.rows==[1];
}
fn test_shape_false_writes_only_the_translated_center_and_dirty_bit()->Bool {
    return ink.rest(world(),[0]).fold(fn(s)=>positionOnly(s),fn(issue)=>false);
}
fn pageTwo(s:ink.Rest)->Bool {
    let w=ink.World{data:buffer_fill(513*16,0.0).freeze(),frames:[],rows:[0,0,1]};
    let a=unpack(ink.apply(w,[512],s,fn(p)=>p,true));
    return a.frames==[] && a.rows==[0,1,1] && a.data.at_or(8192,0.0)==0.19 &&
        a.data.at_or(8196,0.0)==0.005 && a.data.at_or(8191,1.0)==0.0;
}
fn test_dirty_rows_are_groups_of_512_and_untracked_frames_stay_absent()->Bool {
    return ink.rest(world(),[0]).fold(fn(s)=>pageTwo(s),fn(issue)=>false);
}
fn badDerivative(s:ink.Rest)->Bool {
    let inf=f64_from_bits(9218868437227405312);
    let a=ink.applyWith(world(),[0],s,fn(p)=>p,fn(p)=>r.diagonal(inf,1f64,1f64));
    return a.fold(fn(w)=>false,fn(issue)=>issue=="A deformation Jacobian must contain nine finite values");
}
fn test_invalid_matrix_and_malformed_capture_are_rejected()->Bool {
    return ink.rest(world(),[0]).fold(fn(s)=>badDerivative(s),fn(issue)=>false) &&
        ink.rest(world(),[3]).fold(fn(s)=>false,fn(issue)=>true);
}

// Rebirth tests/rebirth-deform-reference.mjs drives these through
// SlateRime's original body and palm maps, including the default step.
fn test_rime_chest_at_spine_and_throwing_palm()->Bool {
    let base=r.point(0f64,0.332f64,-0.055f64);
    let center=r.point(0f64,0.539f64,-0.055f64);
    let j=ink.jac(fn(q)=>d.body(r.identity(),base,q,0.553f64,-0.0504f64,0.82f64,0.0216f64,0.1876f64),center,0f64);
    let to=r.point(0.1f64,0.43f64,-0.2f64);
    let v=r.point(1.3f64,2.1f64,-0.8f64);
    let config=d.Smear{..d.smearDefaults(),extent:0.294f64,power:1.32f64,max:0.087f64,threshold:0.83f64,gain:0.037f64};
    let pull=d.smearFrom(config,v,Some(m.mad(to,m.unit(v),0.117f64)));
    let a=ink.jac(fn(q)=>d.smearPoint(pull,q),to,0f64);
    return m.dist(j.x,r.point(1.1187443135696693f64,0.008085352622061611f64,0f64))<1e-11f64 &&
        m.dist(j.y,r.point(0f64,0.82f64,0f64))<1e-11f64 &&
        m.dist(j.z,r.point(0f64,0.07022278481012834f64,1.1187443135696715f64))<1e-11f64 &&
        m.dist(a.x,r.point(1.0547811323813745f64,0.08849250384752178f64,-0.033711479994640026f64))<1e-11f64 &&
        m.dist(a.y,r.point(0.0884925984622198f64,1.1429494292921338f64,-0.05445700614517546f64))<1e-11f64 &&
        m.dist(a.z,r.point(-0.0337114660808463f64,-0.05445692544461811f64,1.0207455261505571f64))<1e-11f64;
}
fn shearWorld()->ink.World {
    return ink.World{data:[1.0,2.0,3.0,1.0,4.0,1.0,-1.0,0.0,3.0,2.0,7.0,0.0,0.0,0.0,0.0,0.0],frames:[],rows:[]};
}
fn shearRow(s:ink.Rest)->List<f32> {
    return unpack(ink.apply(shearWorld(),[0],s,fn(p)=>r.point(2f64*p.x-p.y,p.y+p.z,p.x+2f64*p.z),true)).data;
}
fn test_shear_transports_the_six_covariance_lanes()->Bool {
    let expected:List<f32>=[0.0,5.0,7.0,1.0,15.0,-5.0,-1.0,0.0,14.0,18.0,28.0,0.0,0.0,0.0,0.0,0.0];
    return ink.rest(shearWorld(),[0]).fold(fn(s)=>shearRow(s)==expected,fn(issue)=>false);
}
