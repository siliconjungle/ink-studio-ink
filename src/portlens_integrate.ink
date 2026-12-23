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

// Preserve insertion order and identity when coincident boundaries enter
// or leave a volume. Re-sum each interval in that order to avoid drift.
record Event {at:f64,id:u32,enter:Bool,density:f64,rgb:r.Point,}
record Ray {rgb:r.Point,trans:f64,segments:f64,}
fn update(active:List<Event>,event:Event)->List<Event> {
    var found:Bool=false;
    var next:Buffer<Event>=Buffer.empty();
    for v in active {
        if v.id==event.id {found=true;}
        if event.enter || v.id!=event.id {next=next.push(v);}
    }
    if event.enter && !found {next=next.push(event);}
    return next.freeze();
}
fn segment(state:Blend,active:List<Event>,distance:f64,scale:f64,only:Bool)->Blend {
    var density:f64=0f64;
    var color:r.Point=r.zero();
    for v in active {
        density=density+v.density;
        if !only {color=add(color,v.density,v.rgb);}
    }
    if density<=0f64 {return state;}
    return integrate(state.rgb,state.trans,color,density,distance,scale,1f64,only);
}
pub fn analyticRay(events:List<Event>,scale:f64,only:Bool)->Ray {
    var active:List<Event>=[];
    var last:f64=0f64;
    var state:Blend=Blend{rgb:r.zero(),trans:1f64};
    var count:f64=0f64;
    for event in events {
        if event.at>last && length(active)>0 {
            count=count+1f64;
            state=segment(state,active,event.at-last,scale,only);
        }
        active=update(active,event);
        last=event.at;
    }
    return Ray{rgb:state.rgb,trans:state.trans,segments:count};
}
record Range {exit:f64,rate:f64,zero:f64,}
pub fn bounds(entry:f64,stop:f64,end:f64,steps:f64,offset:f64,axial:f64)->Range {
    let exit=m.min(stop,end);
    return Range{exit:exit,rate:(exit-entry)/steps,zero:offset/axial};
}
pub fn paletteDepth(depth:f64,zero:f64)->f64 {return m.max(0f64,depth-zero);}
pub fn mist(fog:f64,cut:Bool,length:f64,distance:f64)->f64 {
    return fog*(if cut {length/distance} else {1f64});
}
record Slice {start:f64,end:f64,mid:f64,step:f64,}
pub fn shadows(start:f64,end:f64)->List<Slice> {
    let step=(end-start)/4f64;
    var out:Buffer<Slice>=Buffer.empty();
    for i in 0..4 {
        let x=f64_from_u32(i);
        out=out.push(Slice{start:start+x*step,end:start+(x+1f64)*step,mid:start+(x+0.5f64)*step,step:step});
    }
    return out.freeze();
}
