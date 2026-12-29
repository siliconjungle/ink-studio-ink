module Studio.ShadeSweepTests;

import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as geom;
import "../src/js_math.ink" as math;
import "../src/portcolor_core.ink" as color;
import "../src/splats_strands.ink" as strand;
import "../src/shade_frames.ink" as frames;
import "../src/shade_lighting.ink" as light;
import "../src/shade_pbr.ink" as pbr;
import "shade_pbr_fixture.ink" as f;

// The hard copper wire in examples/pbr-materials/specular-sweep.cjs.
// Its packed covariance and radius round to binary32 before ray tracing.
record Wire {start:r.Point,axis:r.Point,span:f64,radius:f64,focal:f64,}
fn narrow(v:f64)->f64 {return f64_from_f32(f32_from_f64(v));}
fn wire()->Wire {
    let a=r.point(-2.28f64,-0.57f64,0f64);
    let b=r.point(2.28f64,0.63f64,0f64);
    let half=geom.dist(a,b)/2f64;
    let axis=geom.divide(r.sub(b,a),half*2f64);
    let radius=0.11f64;
    let terms=strand.roundTensor(axis,half,radius*radius).map(fn(x)=>f32_from_f64(x));
    let data=buffer_fill(4,0.0).freeze().concat(terms.take(3)).concat([0.0]).concat(terms.drop(3));
    let shape=strand.dimensions(frames.covariance(data,0),narrow(radius),narrow(half),1f64);
    let center=geom.lerp(a,b,0.5f64);
    let stored=r.point(narrow(center.x),narrow(center.y),narrow(center.z));
    let focal=27f64/(4.5f64*math.tan(0.69f64/2f64));
    return Wire{start:geom.mad(stored,shape.axis,-shape.half),axis:shape.axis,span:shape.half*2f64,
        radius:shape.radius,focal:focal};
}
fn ray(w:Wire,x:f64,y:f64)->Option<light.Tap> {
    // The legacy orthographic eye retreats by 2 * radius + 4.
    let origin=r.point((x-56f64)/w.focal,(y-27f64)/w.focal,16.5f64);
    let direction=r.point(0f64,0f64,-1f64);
    let delta=r.sub(w.start,origin);
    let t=strand.entry(delta,direction,w.axis,w.radius,w.span,false,0.675f64);
    if !is_finite(t) {return None;}
    let offset=r.sub(r.scale(direction,t),delta);
    let along=geom.clamp(r.dot(offset,w.axis),0f64,w.span);
    let normal=geom.norm(geom.mad(offset,w.axis,-along),r.zero());
    return Some(light.Tap{position:geom.mad(origin,direction,t),view:r.identity().z,normal:normal,
        shadowNormal:r.zero(),coverage:1f64});
}
fn surface(w:Wire,center:Option<light.Tap>,taps:List<Option<light.Tap>>)->Option<light.Sample> {
    let rgb=pbr.point(color.unpack(0xa96545));
    return center.map(fn(t)=>light.Sample{..light.sample(rgb,t.position,t.normal,t.view),
        tangent:Some(w.axis),highlightSamples:Some(taps)});
}
fn site(w:Wire,x:u32,y:u32)->Option<light.Sample> {
    let u=f64_from_u32(x)+0.5f64;
    let v=53.5f64-f64_from_u32(y);
    let center=ray(w,u,v);
    if center==None {return None;}
    let taps=light.footprint<Option<light.Tap>>(u,v,1f64,fn(i,k)=>ray(w,i,k));
    return surface(w,center,taps);
}
fn copper()->pbr.Plan {
    return f.load("{\"materials\":{\"copper\":{\"roughness\":0.25,\"metalness\":0.85,\"highlight\":{\"threshold\":0.075,\"color\":\"#ffebbb\"}}},\"default\":\"copper\",\"environment\":{\"sky\":\"#9e796e\",\"horizon\":\"#ad9c8e\",\"ground\":\"#614345\",\"intensity\":0.52},\"lights\":[{\"direction\":[0,0,1],\"intensity\":2.1,\"color\":\"#fff2dd\"}]}");
}
fn turn(plan:pbr.Plan,i:u32,sampled:Bool)->pbr.Plan {
    let angle=(-65f64+130f64*f64_from_u32(i)/40f64)*r.pi()/180f64;
    let direction=geom.norm(r.point(0f64,math.sin(angle),math.cos(angle)),r.zero());
    let lamps=plan.lights.map(fn(lamp)=>pbr.Light{..lamp,direction:direction});
    return pbr.Plan{..plan,lights:lamps,specularSampling:sampled};
}
fn palette()->List<f64> {
    let entries:List<u32>=[0x111723,0x382528,0x784630,0xbb7953,0xe0aa70,0xffebbb,0xe4f7e5];
    var channels:Buffer<f64>=Buffer.empty();
    for entry in entries {for x in color.unpack(entry) {channels=channels.push(x);}}
    return channels.freeze();
}
fn nearest(plan:pbr.Plan,point:light.Sample,colors:List<f64>)->u32 {
    let rgb=light.shade(plan,plan.defaultId,point,fn(i,p,n)=>1f64).color;
    return color.nearest(rgb.x,rgb.y,rgb.z,colors,7);
}
fn track(plan:pbr.Plan,point:light.Sample,sampled:Bool)->List<u32> {
    let colors=palette();
    var out:Buffer<u32>=Buffer.empty();
    for i in 0..41 {out=out.push(nearest(turn(plan,i,sampled),point,colors));}
    return out.freeze();
}

record Timeline {frames:u32,changes:List<u32>,indices:List<u32>,flicker:u32,}
fn changes(samples:List<u32>)->Timeline {
    var at:Buffer<u32>=Buffer.empty();
    var indices:Buffer<u32>=Buffer.empty();
    var older:u32=0;
    var previous:u32=0;
    var count:u32=0;
    var i:u32=0;
    for current in samples {
        if i==0 || current!=previous {
            at=at.push(i);
            indices=indices.push(current);
            // Fixed camera and owner. Every two different wire colors
            // differ by at least 18 in one of their byte channels.
            if i>1 && current==older {count=count+1;}
        }
        older=previous;
        previous=current;
        i=i+1;
    }
    return Timeline{frames:i,changes:at.freeze(),indices:indices.freeze(),flicker:count};
}
fn sweep(plan:pbr.Plan,point:Option<light.Sample>,sampled:Bool)->Timeline {
    let values=point.fold(fn(p)=>track(plan,p,sampled),fn(e)=>[]);
    return changes(values);
}
fn requireSite(q:Option<light.Sample>)->light.Sample {
    return q.fold(fn(s)=>s,fn(e)=>light.sample(r.zero(),r.zero(),r.zero(),r.zero()));
}
fn test_copper_wire_sweep_widens_the_transition_without_flicker()->Bool {
    let plan=copper();
    let point=site(wire(),82,19);
    let center=sweep(plan,point,false);
    let coverage=sweep(plan,point,true);
    let broad=light.shade(turn(plan,8,true),plan.defaultId,requireSite(point),fn(i,p,n)=>1f64);
    let narrow=light.shade(turn(plan,8,false),plan.defaultId,requireSite(point),fn(i,p,n)=>1f64);
    return coverage.flicker==0 && changes([1,5,1]).flicker==1 &&
        f.near(broad.color,r.point(0.7891280217052629f64,0.6952362129322804f64,0.5455898781797001f64)) &&
        f.near(narrow.color,r.point(0.3628460592930178f64,0.1988451245207698f64,0.11752051016539788f64)) &&
        center.frames==41 && coverage.frames==41 && center.indices==[1,2,5,2,1] &&
        center.changes==[0,8,13,29,34] && coverage.indices==[1,2,3,4,5,4,3,2,1] &&
        coverage.changes==[0,4,6,8,14,28,34,36,37];
}
fn hitCount(point:Option<light.Sample>)->u32 {
    let taps=point.fold(fn(p)=>p.highlightSamples,fn(e)=>None);
    return taps.fold(fn(rows)=>length(rows.filter(fn(q)=>q!=None)),fn(e)=>0);
}
fn test_copper_cap_and_two_tap_edge_follow_distinct_highlight_paths()->Bool {
    let plan=copper();
    let w=wire();
    let cap=site(w,17,36);
    let taps=light.footprint<Option<light.Tap>>(83.5f64,36.5f64,1f64,fn(i,k)=>ray(w,i,k));
    let edge=surface(w,ray(w,83.5f64,36.5f64),taps);
    let end=sweep(plan,cap,true);
    let side=sweep(plan,edge,true);
    let last=light.shade(turn(plan,40,true),plan.defaultId,requireSite(edge),fn(i,p,n)=>1f64);
    return site(w,0,0)==None && hitCount(cap)==4 && hitCount(edge)==2 && taps.drop(2)==[None,None] &&
        f.near(last.color,r.point(0.6265058380747756f64,0.5279394744301733f64,0.4110451636737315f64)) &&
        end.frames==41 && side.frames==41 && end.indices==[1,2,3,4,3,2,1] && side.indices==[1,2,3] &&
        end.changes==[0,5,7,14,27,35,36] && side.changes==[0,31,40] && side.flicker==0 && end.flicker==0;
}
