module Studio.ReferenceQuats;
import "../src/geometry_quaternion.ink" as q;
import "../src/geometry_math.ink" as m;
import "../src/rig.ink" as r;

// Reference capture with Node 26.1.0 from studio, no installed wrapper.
// const read = n => require('node:child_process').execFileSync('git',
//   ['-C','../../ink-studio','show','ee23e527e767bd90a47edc8a817c6774dbfd7a83:src/kit/'+n+'.js'],{encoding:'utf8'});
// const k = read('k0-math');
// const Q = Function('const KIT={};\n'+k.slice(k.indexOf('(function (K)'))+'\n'+
//   read('p00-procedural')+'\n'+read('p02-quaternion')+'\nreturn KIT.Q;')();
// Print JSON.stringify(Q.<operation>(...)) with the inputs below, using
// [x,y,z,w], [x,y,z] and flat row-major matrices. Compare signed components,
// allowing binary64 math differences. The original throws TypeError for
// norm <= 1e-12, a zero axis or too few keys (2 open, 3 closed minimum).
// Raw operations expect valid input. checkedSpline and checkedSample
// expose the original TypeError messages through Result.
fn xyzw(x:f64,y:f64,z:f64,w:f64)->q.Q { return q.Q{x:x,y:y,z:z,w:w}; }
fn a()->q.Q { return xyzw(1f64,-2f64,3f64,-4f64); }
fn b()->q.Q { return xyzw(2f64,1f64,0f64,2f64); }
fn opposite()->q.Q { return xyzw(-1f64,2f64,-3f64,4f64); }
fn unit()->q.Q { return xyzw(0f64,0f64,0f64,1f64); }
fn normalizedA()->q.Q {
    return xyzw(0.18257418583505536f64,-0.3651483716701107f64,0.5477225575051661f64,-0.7302967433402214f64);
}
fn alignedB()->q.Q { return xyzw(-0.6666666666666666f64,-0.3333333333333333f64,0f64,-0.6666666666666666f64); }
fn close(x:f64,y:f64)->Bool { return m.abs(x-y)<2e-12f64; }
fn same(p:q.Q,t:q.Q)->Bool {
    return close(p.x,t.x) && close(p.y,t.y) && close(p.z,t.z) && close(p.w,t.w);
}
fn point(p:r.Point,x:f64,y:f64,z:f64)->Bool { return close(p.x,x) && close(p.y,y) && close(p.z,z); }

fn test_id()->Bool { return q.id()==unit(); }
fn test_normalize()->Bool {
    return same(q.normalize(a()),normalizedA()) &&
        same(q.normalize(xyzw(1e200f64,-2e200f64,3e200f64,-4e200f64)),normalizedA()) &&
        q.normalize(xyzw(0f64,0f64,-2e-12f64,0f64))==xyzw(0f64,0f64,-1f64,0f64);
}
fn test_inverse()->Bool {
    return same(q.inverse(a()),xyzw(-0.18257418583505536f64,0.3651483716701107f64,-0.5477225575051661f64,-0.7302967433402214f64));
}
fn test_mul()->Bool {
    return same(q.mul(a(),b()),xyzw(-0.5477225575051662f64,-0.12171612389003691f64,0.669438681395203f64,-0.4868644955601477f64)) &&
        same(q.mul(b(),a()),xyzw(-0.18257418583505539f64,-0.8520128672302584f64,0.06085806194501847f64,-0.48686449556014766f64));
}
fn test_angle()->Bool {
    return close(q.angle(a(),b()),2.124599719269008f64) &&
        close(q.angle(a(),opposite()),2.775557561562892e-17f64) &&
        close(q.angle(unit(),xyzw(0f64,0f64,2f64,0f64)),3.141592653589793f64);
}
fn test_fromAxisAngle()->Bool {
    return same(q.fromAxisAngle(r.point(2f64,-1f64,2f64),-2.2f64),
            xyzw(-0.5941382400409569f64,0.29706912002047847f64,-0.5941382400409569f64,0.4535961214255773f64)) &&
        same(q.fromAxisAngle(r.point(2e-12f64,0f64,0f64),3.141592653589793f64),xyzw(1f64,0f64,0f64,6.123233995736766e-17f64));
}
fn test_rotate()->Bool {
    return point(q.rotate(a(),r.point(3f64,-5f64,2f64)),-1.4666666666666663f64,-4.733333333333333f64,3.6666666666666665f64);
}
fn test_toMatrix()->Bool {
    let t=q.toMatrix(a());
    return point(t.x,0.13333333333333353f64,0.6666666666666666f64,0.7333333333333332f64) &&
        point(t.y,-0.9333333333333332f64,0.3333333333333335f64,-0.13333333333333336f64) &&
        point(t.z,-0.33333333333333326f64,-0.6666666666666665f64,0.6666666666666667f64);
}
fn test_fromMatrix()->Bool {
    let turn=r.axes(r.point(0f64,-1f64,0f64),r.point(1f64,0f64,0f64),r.point(0f64,0f64,1f64));
    let tie=r.axes(turn.x,r.point(-1f64,0f64,0f64),r.point(0f64,0f64,-1f64));
    let y=r.axes(tie.y,r.point(0f64,0.6f64,0.8f64),r.point(0f64,0.8f64,-0.6f64));
    let z=r.axes(tie.y,r.point(0f64,-0.6f64,-0.8f64),r.point(0f64,-0.8f64,0.6f64));
    // Both invalid matrices throw "matrix must be a proper orthonormal rotation".
    // The typed API exposes the guard separately. Shear has determinant one.
    let reflection=r.axes(r.point(1f64,0f64,0f64),r.point(0f64,1f64,0f64),tie.z);
    let shear=r.axes(r.point(1f64,0.001f64,0f64),reflection.y,turn.z);
    return !q.proper(reflection) && !q.proper(shear) && q.proper(turn) && q.proper(tie) && q.proper(y) && q.proper(z) &&
        same(q.fromMatrix(turn),xyzw(0f64,0f64,0.7071067811865475f64,0.7071067811865476f64)) &&
        same(q.fromMatrix(tie),xyzw(0.7071067811865476f64,-0.7071067811865475f64,0f64,0f64)) &&
        same(q.fromMatrix(y),xyzw(0f64,0.8944271909999159f64,0.447213595499958f64,0f64)) &&
        same(q.fromMatrix(z),xyzw(0f64,-0.447213595499958f64,0.8944271909999159f64,0f64));
}
fn test_nlerp()->Bool {
    return same(q.nlerp(a(),b(),0.25f64),xyzw(-0.03308961640201237f64,-0.3974785393950139f64,0.45712047743280926f64,-0.7949570787900277f64)) &&
        same(q.nlerp(a(),opposite(),0.5f64),normalizedA()) &&
        same(q.nlerp(a(),b(),-1f64),normalizedA()) && same(q.nlerp(a(),b(),2f64),alignedB());
}
fn test_slerp()->Bool {
    return same(q.slerp(a(),b(),0.25f64),xyzw(-0.05085725943270461f64,-0.3990885274186062f64,0.44839187724270463f64,-0.7981770548372124f64)) &&
        same(q.slerp(a(),opposite(),0.5f64),normalizedA()) &&
        same(q.slerp(a(),b(),-1f64),normalizedA()) && same(q.slerp(a(),b(),2f64),alignedB()) &&
        same(q.slerp(unit(),xyzw(0f64,0f64,-0.025f64,-1f64),0.25f64),xyzw(0f64,0f64,0.006248413747231988f64,0.9999804784722767f64)) &&
        same(q.slerp(unit(),xyzw(0f64,0f64,-1f64,0f64),0.5f64),xyzw(0f64,0f64,-0.7071067811865475f64,0.7071067811865475f64));
}

// Q.spline(keys, options) for {}, {method:'slerp'}, {closed:true}.
// Read snapshot().rotations, count, sample(u) and matrix(0.375).
fn test_spline()->Bool {
    let keys:List<q.Q>=[unit(),a(),b()];
    let path=q.spline(keys,false,true);
    let linear=q.spline(keys,false,false);
    let cycle=q.spline(keys,true,true);
    let t=q.toMatrix(q.sample(path,0.375f64));
    let boundary=q.toMatrix(q.sample(cycle,1f64/3f64));
    return length(path.keys)==3 && !path.closed && path.squad && !linear.squad && cycle.closed &&
        same(path.keys.at_or(1,unit()),normalizedA()) &&
        same(path.keys.at_or(2,unit()),xyzw(0.6666666666666666f64,0.3333333333333333f64,0f64,0.6666666666666666f64)) &&
        same(q.sample(path,-0.125f64),unit()) && same(q.sample(path,1.25f64),alignedB()) &&
        same(q.sample(path,0.375f64),xyzw(-0.22404900296218627f64,0.2936215695786757f64,-0.48677528527172254f64,0.7916048507926403f64)) &&
        same(q.sample(linear,0.375f64),xyzw(-0.1428768897263092f64,0.2857537794526184f64,-0.4286306691789275f64,0.8451075205853427f64)) &&
        same(q.sample(cycle,-0.125f64),xyzw(0.3094808308968459f64,0.07670077264753929f64,0.09364757136106047f64,0.9431695177224736f64)) &&
        same(q.sample(cycle,1.25f64),xyzw(-0.2450683302041605f64,0.2738384918335042f64,-0.4756471883227013f64,0.7991956870266538f64)) &&
        point(boundary.x,0.1333333333333333f64,0.6666666666666667f64,0.7333333333333333f64) &&
        point(boundary.y,-0.9333333333333336f64,0.33333333333333304f64,-0.1333333333333332f64) &&
        point(boundary.z,-0.33333333333333315f64,-0.6666666666666667f64,0.6666666666666667f64) &&
        point(t.x,0.35367239105357606f64,0.6390961143095447f64,0.6829875522151834f64) &&
        point(t.y,-0.9022385939587226f64,0.42570373184056676f64,0.06886110853306099f64) &&
        point(t.z,-0.24674148288813041f64,-0.6405720017074241f64,0.7271768362996103f64);
}

// Q.spline([unit(),a(),b()],{closed:true,method}).sample(u) for both
// methods. JS rounds 1/3 just below the key, but -2/3 reaches it.
// The two signs describe the same matrix, so check all four components.
fn test_spline_knots()->Bool {
    let keys:List<q.Q>=[unit(),a(),b()];
    let curve=q.spline(keys,true,true);
    let arc=q.spline(keys,true,false);
    let third=1f64/3f64;
    let before=xyzw(-0.18257418583505544f64,0.36514837167011066f64,-0.5477225575051662f64,0.7302967433402215f64);
    let after=xyzw(0.6666666666666666f64,0.3333333333333333f64,0f64,0.6666666666666666f64);
    return same(q.sample(curve,third-1e-15f64),before) &&
        same(q.sample(curve,third),before) && same(q.sample(curve,third+1e-15f64),normalizedA()) &&
        same(q.sample(curve,-2f64/3f64),normalizedA()) &&
        same(q.sample(curve,2f64/3f64),alignedB()) && same(q.sample(curve,-third),after) &&
        same(q.sample(arc,third),before) && same(q.sample(arc,-2f64/3f64),normalizedA()) &&
        same(q.sample(arc,-1.25f64),xyzw(0.5275261852363f64,0.26376309261815f64,0f64,0.8075550475741862f64)) &&
        same(q.sample(curve,-1e-17f64),unit()) && same(q.sample(curve,1e16f64),unit());
}

// Capture TypeError.message for Q.spline(keys,{closed}) and sample(Infinity).
// The last case samples the smallest open path with a just-valid norm.
fn test_spline_validation()->Bool {
    let countError="Quaternion: spline needs 2–4096 rotations (three for a loop)";
    let bad=xyzw(1f64,f64_from_bits(9221120237041090560),2f64,3f64);
    let small=xyzw(1e-12f64,0f64,0f64,0f64);
    let path=q.spline([unit(),a()],false,true);
    let empty:Buffer<q.Q>=Buffer.empty();
    let many=repeat_until(4097,empty,fn(buf)=>false,fn(i)=>fn(buf)=>buf.push(unit()));
    return q.checkedSpline([a()],false,true)==Err(countError) &&
        q.checkedSpline([a(),b()],true,true)==Err(countError) &&
        q.checkedSpline(many.freeze(),false,true)==Err(countError) &&
        q.checkedSpline([unit(),bad],false,true)==Err("Quaternion: expected four finite components") &&
        q.checkedSpline([a(),small],false,true)==Err("Quaternion: rotation must have nonzero finite norm") &&
        q.checkedSample(path,f64_from_bits(9218868437227405312))==Err("Quaternion: spline coordinate must be finite") &&
        q.checkedSpline([unit(),xyzw(2e-12f64,0f64,0f64,0f64)],false,true).fold(
            fn(p)=>q.checkedSample(p,0.5f64).fold(
                fn(v)=>same(v,xyzw(0.7071067811865475f64,0f64,0f64,0.7071067811865475f64)),fn(e)=>false),
            fn(e)=>false);
}

// p02-quaternion.js at ee23e527. Q.spline([[0,0,0,2],a(),b()])
// takes a snapshot before any shortest-arc sign changes.
fn authorKeys()->List<q.Q> {return [xyzw(0f64,0f64,0f64,2f64),a(),b()];}
fn test_spline_snapshot()->Bool {
    return q.configuredSpline(authorKeys(),q.splineDefaults()).fold(fn(path)=>
        q.count(path)==3 && q.options(path)==q.SplineOptions{closed:false,method:"squad"} &&
        q.snapshot(path).options==q.options(path) && length(q.snapshot(path).rotations)==3 &&
        q.snapshot(path).rotations.at_or(0,a())==unit() &&
        same(q.snapshot(path).rotations.at_or(1,unit()),normalizedA()) &&
        same(q.snapshot(path).rotations.at_or(2,unit()),xyzw(0.6666666666666666f64,0.3333333333333333f64,0f64,0.6666666666666666f64)) &&
        q.matrix(path,0.375f64).fold(fn(t)=>
            point(t.x,0.35367239105357606f64,0.6390961143095447f64,0.6829875522151834f64) &&
            point(t.y,-0.9022385939587226f64,0.42570373184056676f64,0.06886110853306099f64) &&
            point(t.z,-0.24674148288813041f64,-0.6405720017074241f64,0.7271768362996103f64),fn(e)=>false),
        fn(e)=>false);
}
fn test_spline_loop_matrix()->Bool {
    let settings=q.SplineOptions{closed:true,method:"slerp"};
    let path=q.spline(authorKeys(),true,false);
    let snap=q.snapshot(path);
    return snap.options==settings &&
        q.configuredSpline(snap.rotations,snap.options).fold(fn(looped)=>
            q.matrix(looped,-0.125f64).fold(fn(t)=>
                point(t.x,0.9615110095148373f64,0.07697798097032552f64,0.26376309261814995f64) &&
                point(t.y,0.07697798097032552f64,0.846044038059349f64,-0.5275261852362999f64) &&
                point(t.z,-0.26376309261814995f64,0.5275261852362999f64,0.8075550475741862f64),fn(e)=>false),
            fn(e)=>false) &&
        q.matrix(path,f64_from_bits(9221120237041090560))==Err("Quaternion: spline coordinate must be finite") &&
        q.configuredSpline([],q.SplineOptions{..settings,method:"linear"})==Err("Quaternion: invalid spline settings");
}

// The pinned four-component Math.hypot gives a dot of -2^-55 after
// normalization in slerp. A naive sum gives zero and takes the other arc.
fn test_spline_hemisphere()->Bool {
    let keys=[xyzw(12f64,3f64,2f64,1f64),xyzw(2f64,-3f64,1f64,-17f64)];
    let path=q.spline(keys,false,false);
    return same(q.sample(path,0.5f64),xyzw(0.5938082941853756f64,0.2906298546942617f64,
        0.07188656690748303f64,0.7468321891933305f64));
}
