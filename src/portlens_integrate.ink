module StudioLensIntegrate;
import "rig.ink" as r;
import "js_math.ink" as m;
import "js_number.ink" as n;

pub fn dim(visibility:f64)->f64 {return 0.35f64+0.65f64*visibility;}
pub fn position(origin:r.Point,direction:r.Point,t:f64)->r.Point {return r.add(origin,r.scale(direction,t));}
pub fn sun(power:f64,visibility:f64,g:f64,d:r.Point,axis:r.Point)->f64 {
    let phase=(1f64-g*g)/m.pow(1f64+g*g-2f64*g*r.dot(d,axis),1.5f64);
    return power*visibility*phase;
}
pub fn color(base:r.Point,light:r.Point,emit:r.Point,gain:f64,strike:r.Point,lit:Bool)->r.Point {
    let a=r.point(base.x*light.x,base.y*light.y,base.z*light.z);
    let flash=if lit {r.scale(strike,0.45f64)} else {r.zero()};
    return r.add(r.add(a,r.scale(emit,gain)),flash);
}
pub fn add(rgb:r.Point,weight:f64,c:r.Point)->r.Point {return r.add(rgb,r.scale(c,weight));}
pub fn local(density:f64,field:f64,band:f64,mist:f64)->f64 {return density*field*band*mist;}
pub fn ramp(value:f64,size:f64)->f64 {return m.min(size-1f64,floor(value*size));}
pub fn jump(empty:f64,distance:f64,left:f64,step:f64)->f64 {
    if empty<=distance {return distance;}
    return m.min(left,m.max(1f64,floor(empty/step))*step);
}
record Controls {step:f64,density:f64,band:f64,field:Bool,skip:Bool,}
record Plan {analytic:Bool,step:f64,stochastic:Bool,gaps:Bool,}
pub fn schedule(rows:List<Controls>,flash:f64,scale:f64,rate:f64,stride:f64,clear:Bool,skip:Bool)->Plan {
    let infinity=f64_from_bits(9218868437227405312);
    var step:f64=flash;
    var gaps:Bool=false;
    var hasField:Bool=false;
    for row in rows {
        if row.step!=infinity {step=m.min(step,row.step*scale);}
        if row.density!=infinity {step=m.min(step,row.density*scale);}
        if row.band!=infinity {step=m.min(step,row.band*scale);}
        if row.field {hasField=true;}
        if row.field && row.skip {gaps=true;}
    }
    return Plan{analytic:step==infinity,step:m.max(step,rate),gaps:gaps && skip,
        stochastic:stride>1f64 && length(rows)==1 && hasField && clear};
}
record Constant {density:f64,rgb:r.Point,}
pub fn constant(rows:List<Constant>)->Constant {
    var density:f64=0f64;
    var rgb:r.Point=r.zero();
    for row in rows {
        density=density+row.density;
        rgb=add(rgb,row.density,row.rgb);
    }
    return Constant{density:density,rgb:rgb};
}
record Gaps {mask:List<Bool>,jump:f64,count:f64,}
pub fn occupancy(values:List<f64>,distance:f64,left:f64,step:f64)->Gaps {
    var empty:f64=f64_from_bits(9218868437227405312);
    var mask:Buffer<Bool>=Buffer.empty();
    for value in values {
        let gap=value>=distance;
        empty=m.min(empty,if gap {value} else {0f64});
        mask=mask.push(gap);
    }
    let amount=if empty>=distance {jump(empty,distance,left,step)} else {0f64};
    return Gaps{mask:mask.freeze(),jump:amount,count:ceil(amount/step-1e-9f64)};
}
record Step {distance:f64,depth:f64,stop:Bool,}
pub fn interval(t:f64,end:f64,step:f64,jitter:f64)->Step {
    let distance=m.min(end-t,step);
    return Step{distance:distance,depth:t+distance*jitter,stop:t+distance==t};
}
record Blend {rgb:r.Point,trans:f64,}
fn opacity(density:f64,distance:f64,scale:f64)->f64 {return -m.expm1(-density*distance*scale);}
pub fn integrate(rgb:r.Point,trans:f64,medium:r.Point,density:f64,distance:f64,scale:f64,gain:f64,only:Bool)->Blend {
    let alpha=opacity(density,distance,scale);
    let amount=trans*alpha/density;
    let c=if only {rgb} else {r.add(rgb,r.scale(r.scale(medium,amount),gain))};
    return Blend{rgb:c,trans:trans*(1f64-alpha)};
}
record Draw {weight:f64,trans:f64,seed:f64,pick:Bool,}
pub fn draw(seed:f64,weight:f64,trans:f64,extinction:f64,distance:f64,scale:f64)->Draw {
    let alpha=opacity(extinction,distance,scale);
    let visible=trans*alpha;
    let sum=weight+visible;
    let x=n.uint32(seed);
    let a=x ^ wrapping_shl(x,13);
    let b=a ^ wrapping_shr(a,17);
    let random=f64_from_u32(b ^ wrapping_shl(b,5));
    return Draw{weight:sum,trans:trans*(1f64-alpha),seed:random,pick:random*(sum/4294967296f64)<visible};
}
