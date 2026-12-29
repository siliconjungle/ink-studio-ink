module Studio.ShadeStrandHits;

import "rig.ink" as r;
import "geometry_math.ink" as geom;
import "js_math.ink" as math;
import "splats_strands.ink" as kernel;
import "splats_curve.ink" as integration;
import "shade_strands.ink" as curves;
import "shade_dash.ink" as pattern;

record Hit {alpha:f64,distance:f64,exit:f64,density:f64,}
record Ray {origin:r.Point,direction:r.Point,}
record Section {
    start:r.Point,ray:r.Point,along:r.Point,scale:f64,axialStart:f64,axialSlope:f64,
}
record Clip {low:f64,high:f64,valid:Bool,}
fn miss()->Hit {return Hit{alpha:0f64,distance:0f64,exit:0f64,density:0f64};}
fn section(s:curves.Strand,q:Ray)->Section {
    let delta=r.sub(s.start,q.origin);
    let slope=r.dot(s.axis,q.direction);
    let depth=r.dot(delta,q.direction);
    if !s.profiled {
        return Section{start:delta,ray:q.direction,along:s.axis,scale:1f64,axialStart:depth,axialSlope:slope};
    }
    // Whiten the local section. Distance stays in the original ray's
    // units so an oval and a round strand can share the same depth map.
    let blur=if s.flat {0.25f64} else {1f64};
    let start=r.point(r.dot(s.axis,delta),r.dot(s.major,delta)/blur,r.dot(s.minor,delta));
    let ray=r.point(slope,r.dot(s.major,q.direction)/blur,r.dot(s.minor,q.direction));
    let scale=geom.len(ray);
    return Section{start:start,ray:geom.divide(ray,scale),along:r.identity().x,scale:scale,axialStart:depth,axialSlope:slope};
}
fn clipped(q:Ray,planes:List<curves.Clip>)->Clip {
    var lo:f64=0f64;
    var hi:f64=math.infinity();
    var valid:Bool=true;
    for plane in planes {
        let offset=r.dot(plane.normal,q.origin)-r.dot(plane.normal,plane.point);
        let slope=r.dot(plane.normal,q.direction);
        if math.abs(slope)<1e-10f64 {
            if offset< -1e-8f64 {valid=false;}
        } else {
            if slope>0f64 {lo=r.max(lo,-offset/slope);} else {hi=r.min(hi,-offset/slope);}
        }
        if lo>hi+1e-9f64 {valid=false;}
    }
    return Clip{low:lo,high:hi,valid:valid};
}
fn projected(q:Ray,planes:List<curves.Clip>)->Bool {
    var valid:Bool=true;
    for plane in planes {
        let facing=r.dot(plane.normal,q.direction);
        if math.abs(facing)<1f64-1e-10f64 {
            let offset=r.sub(q.origin,plane.point);
            if r.dot(plane.normal,offset)-facing*r.dot(q.direction,offset)< -1e-8f64 {valid=false;}
        }
    }
    return valid;
}
fn hard(s:curves.Strand,q:Ray,b:Section)->Hit {
    let clip=clipped(q,s.clips);
    if !clip.valid || s.opacity<1e-5f64 {return miss();}
    let t=kernel.entry(b.start,b.ray,b.along,s.radius,s.length,s.flat,clip.low*b.scale);
    if !is_finite(t) || t>clip.high*b.scale+1e-9f64 {return miss();}
    let distance=t/b.scale;
    let partial=s.opacity<1f64 || s.dash.fold(fn(p)=>p.dash.offOpacity>0f64,fn(e)=>false);
    if !partial {return Hit{alpha:s.opacity,distance:distance,exit:distance,density:0f64};}
    let reverse=r.scale(b.ray,-1f64);
    let far= -kernel.entry(b.start,reverse,b.along,s.radius,s.length,s.flat,-math.infinity());
    let stop=r.max(t,r.min(far,clip.high*b.scale))/b.scale;
    return Hit{alpha:s.opacity,distance:distance,exit:stop,density:0f64};
}

record Integral {at:f64,amount:f64,}
fn integrate(s:curves.Strand,transverse:f64,d:r.Point,p:r.Point)->Integral {
    if s.beta {
        let hit=integration.curveBeta(s.length,s.radius,transverse,d.x,d.y,d.z,p.x,p.y,p.z);
        return Integral{at:hit.at,amount:hit.amount};
    }
    let hit=integration.curveGaussian(s.length,s.radius,transverse,d.x,d.y,d.z,p.x,p.y,p.z);
    return Integral{at:hit.at,amount:hit.amount};
}
record Strip {offset:f64,weight:f64,}
fn strips()->List<Strip> {
    return [Strip{offset:-0.949107912342759f64,weight:0.129484966168870f64},
        Strip{offset:-0.741531185599394f64,weight:0.279705391489277f64},
        Strip{offset:-0.405845151377397f64,weight:0.381830050505119f64},
        Strip{offset:0f64,weight:0.417959183673469f64},
        Strip{offset:0.405845151377397f64,weight:0.381830050505119f64},
        Strip{offset:0.741531185599394f64,weight:0.279705391489277f64},
        Strip{offset:0.949107912342759f64,weight:0.129484966168870f64}];
}
fn softHit(density:f64,at:f64)->Hit {
    let alpha=kernel.alpha(density);
    if !(alpha>=1e-5f64) {return miss();}
    let z=r.max(0f64,at);
    return Hit{alpha:alpha,distance:z,exit:z,density:density};
}
fn displaced(p:r.Point,ray:r.Point,offset:f64)->r.Point {
    let along=offset*ray.y;
    return r.point(p.x-along*ray.x,p.y+offset-along*ray.y,p.z-along*ray.z);
}
fn ribbon(s:curves.Strand,q:Ray,b:Section,p:r.Point,d:r.Point,transverse:f64)->Hit {
    let lateral=r.dot(s.major,q.direction);
    var amount:f64=0f64;
    var weighted:f64=0f64;
    // Integrate the seven strips before converting optical density to
    // coverage. The weights are the original Gauss-Legendre quadrature.
    for strip in strips() {
        let shift=strip.offset*s.radius;
        let point=displaced(p,b.ray,shift/0.25f64);
        let hit=integrate(s,transverse,d,point);
        if hit.at>=0f64 {
            let mass=strip.weight*hit.amount;
            amount=amount+mass;
            weighted=weighted+mass*(b.axialStart+shift*lateral+hit.at*b.axialSlope);
        }
    }
    if !(amount>0f64) {return miss();}
    let normalization=if s.beta {35f64/(32f64*sqrt(6f64)*0.25f64)} else {1f64/(sqrt(2f64*r.pi())*0.25f64)};
    return softHit(s.tau/b.scale*normalization*amount,weighted/amount);
}
fn soft(s:curves.Strand,q:Ray,b:Section)->Hit {
    let along=if s.profiled {r.dot(b.start,b.ray)} else {b.axialStart};
    let parallel=if s.profiled {b.ray.x} else {b.axialSlope};
    let p=r.sub(b.start,r.scale(b.ray,along));
    let d=r.sub(b.along,r.scale(b.ray,parallel));
    let transverse=geom.len(d);
    if s.flat {return ribbon(s,q,b,p,d,transverse);}
    let hit=integrate(s,transverse,d,p);
    if hit.at<0f64 {return miss();}
    return softHit(s.tau/b.scale*hit.amount,b.axialStart+hit.at*b.axialSlope);
}
fn dashed(s:curves.Strand,q:Ray,hit:Hit,dash:pattern.Pattern)->Hit {
    let gain=pattern.gain(dash,q.origin,q.direction,hit.distance);
    if gain==0f64 {return miss();}
    if gain>=1f64 {return hit;}
    let alpha=if s.group>0f64 {hit.alpha*gain} else {kernel.alpha(hit.density*gain)};
    return if alpha>=1e-5f64 {Hit{..hit,alpha:alpha}} else {miss()};
}
fn sample(s:curves.Strand,q:Ray)->Hit {
    if s.group==0f64 && !projected(q,s.clips) {return miss();}
    let basis=section(s,q);
    let hit=if s.group>0f64 {hard(s,q,basis)} else {soft(s,q,basis)};
    if hit.alpha==0f64 {return hit;}
    return s.dash.fold(fn(d)=>dashed(s,q,hit,d),fn(e)=>hit);
}
