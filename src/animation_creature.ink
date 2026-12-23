module Studio.AnimationCreature;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "js_number.ink" as number;
import "js_math.ink" as math;

// A joint retains both pivots. The script-facing position query and the
// packed matrix use different operation orders in the reference rig.
pub fn at(rotation:r.Matrix,origin:r.Point,destination:r.Point,p:r.Point)->r.Point {
    return r.add(r.apply(rotation,r.sub(p,origin)),destination);
}
pub fn palette(rotation:r.Matrix,origin:r.Point,destination:r.Point)->List<f64> {
    let offset=r.pivot(rotation,origin,destination).offset;
    return [rotation.x.x,rotation.x.y,rotation.x.z,rotation.y.x,rotation.y.y,rotation.y.z,
        rotation.z.x,rotation.z.y,rotation.z.z,offset.x,offset.y,offset.z];
}
pub fn beat(p:f64,keys:List<f64>)->f64 {
    let missing=f64_from_bits(9221120237041090560);
    var value:f64=keys.at_or(length(keys)-1,missing);
    var found:Bool=false;
    var i:u32=0;
    for key in keys {
        if !found && i>=2 && (i&1)==0 && p<=key {
            let from=keys.at_or(i-2,0f64);
            let t=r.smooth((p-from)/(key-from));
            value=r.mix(keys.at_or(i-1,missing),keys.at_or(i+1,missing),t);
            found=true;
        }
        i=i+1;
    }
    return value;
}

pub fn tail(head:r.Point,tangent:r.Point,chord:r.Point)->r.Point {
    return m.mad(head,tangent,math.max(0.05f64,m.len(chord)*0.5f64));
}
record Influence {primary:u32,secondary:u32,weight:f64,}
fn influence(centers:List<r.Point>,point:r.Point)->Influence {
    var best:f64=1e9f64;
    var link:u32=0;
    var along:f64=0f64;
    var i:u32=0;
    for a in centers {
        if i+1<length(centers) {
            let axis=r.sub(centers.at_or(i+1,a),a);
            let delta=r.sub(point,a);
            let squared=r.dot(axis,axis);
            let t=r.sat(r.dot(delta,axis)/(if number.truthy(squared) {squared} else {1f64}));
            let offset=r.sub(delta,r.scale(axis,t));
            let d=r.dot(offset,offset);
            if d<best {best=d;link=i;along=t;}
        }
        i=i+1;
    }
    if along>0.5f64 {return Influence{primary:link+1,secondary:link,weight:1f64-along};}
    return Influence{primary:link,secondary:link+1,weight:along};
}
pub fn influences(centers:List<r.Point>,points:List<r.Point>)->List<Influence> {
    return points.map(fn(p)=>influence(centers,p));
}
record Blend {primary:f64,secondary:f64,active:Bool,}
pub fn blend(weight:f64)->Blend {
    if weight>0.001f64 {return Blend{primary:1f64-weight,secondary:weight,active:true};}
    return Blend{primary:1f64,secondary:0f64,active:false};
}
pub fn blends(weights:List<f64>)->List<Blend> {
    return weights.map(fn(w)=>blend(w));
}

// Split the two-bone solve at the caller's normalization hook. Keep the
// small bend allowance and the reference's second subtraction after clamping.
record Leg {foot:r.Point,base:r.Point,offset:r.Point,height:f64,upper:r.Point,}
pub fn leg(h:r.Point,k:r.Point,f:r.Point,hip:r.Point,target:r.Point)->Leg {
    let upper=r.sub(k,h);
    let a=m.len(upper);
    let b=m.len(r.sub(f,k));
    let limit=a+b-0.02f64;
    let axis=r.sub(target,hip);
    let distance=m.len(axis);
    let foot=if distance>limit {m.mad(hip,axis,limit/distance)} else {target};
    let d=if distance>limit {limit} else {distance};
    let direction=m.divide(r.sub(foot,hip),d);
    let x=(a*a-b*b+d*d)/(2f64*d);
    let y=sqrt(math.max(0f64,a*a-x*x));
    let offset=r.sub(upper,r.scale(direction,r.dot(upper,direction)));
    return Leg{foot:foot,base:m.mad(hip,direction,x),offset:offset,height:y,upper:upper};
}
pub fn knee(leg:Leg,normal:r.Point)->r.Point {return m.mad(leg.base,normal,leg.height);}

record Opening {center:r.Point,radius:r.Point,}
record Cut {distance:f64,sample:r.Point,}
record Material {value:f64,remove:Bool,rim:Bool,near:Bool,}
pub fn cut(openings:List<Opening>,p:r.Point)->Cut {
    var best:f64=-9f64;
    for w in openings {
        let delta=r.sub(p,w.center);
        let x=delta.x/w.radius.x;
        let y=delta.y/w.radius.y;
        let z=delta.z/w.radius.z;
        let d=1f64-x*x-y*y-z*z;
        if d>best {best=d;}
    }
    return Cut{distance:best,sample:r.point(p.x*0.8f64+3f64,p.y*0.8f64,p.z*0.8f64)};
}
pub fn material(distance:f64,noise:f64,inside:Bool,reach:f64)->Material {
    let w=distance+0.5f64*(noise-0.5f64);
    let cut=if inside {w< -reach} else {w>0f64};
    return Material{value:w,remove:cut,rim:!inside && !cut && w> -0.17f64,near:w> -reach};
}
