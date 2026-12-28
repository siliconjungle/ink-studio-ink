module StudioPhysicsXpbd;

import "rig.ink" as r;
import "geometry_math.ink" as g;
import "js_number.ink" as num;

// The shared motion buffers are binary32. Round every write before a
// later constraint reads it, including drag, external forces and friction.
fn single(x:f64)->f64 { return f64_from_f32(f32_from_f64(x)); }
fn stored(p:r.Point)->r.Point { return r.point(single(p.x),single(p.y),single(p.z)); }
fn divide(p:r.Point,d:f64)->r.Point { return r.point(p.x/d,p.y/d,p.z/d); }
fn nz(x:f64,fallback:f64)->f64 { return if x==0f64 {fallback} else {x}; }

fn gust_noise(x:f64,y:f64,z:f64)->f64 {
    let a=g.sin(x*1.7f64+y*0.3f64)*g.sin(z*1.3f64+0.7f64*x);
    return (a+g.sin(x*0.61f64+z*0.93f64+y*0.2f64)*0.6f64)/1.6f64;
}
// KIT.xpbd.gust
pub fn gust(base:r.Point,strength:f64,turn:f64,freq:f64,scale:f64,x:f64,y:f64,z:f64,t:f64)->r.Point {
    let phase=t*freq*6.283f64-(x*base.x+z*base.z)*0.15f64;
    let a=turn*gust_noise(x*scale*0.5f64+t*0.4f64,3.1f64,z*scale*0.5f64-t*0.3f64);
    let noise=gust_noise(x*scale+t*0.7f64,y*scale,z*scale);
    let k=1f64+strength*(0.5f64+0.5f64*g.sin(phase))*(0.6f64+0.4f64*noise);
    let speed=nz(g.len(base),1f64);
    let c=g.cos(a);
    let s=g.sin(a);
    return r.point((base.x*c-base.z*s)*k,base.y*k+speed*0.12f64*gust_noise(t*1.3f64+x,y,z),(base.x*s+base.z*c)*k);
}

// Grid coordinates are in row order. This ordering also defines saved
// broken-link IDs when a caller supplies a different tear ratio per UV.
record Node { p:r.Point, x:f64, y:f64, a:u32, b:u32, c:u32, d:u32, right:Bool, down:Bool, bend_x:Bool, bend_y:Bool, }
pub fn cloth_node(s:u32,t:u32,nu:u32,nv:u32,at:r.Point,u:r.Point,v:r.Point)->Node {
    let x=f64_from_u32(s)/f64_from_u32(nu-1);
    let y=f64_from_u32(t)/f64_from_u32(nv-1);
    let a=t*nu+s;
    return Node { p:g.mad(g.mad(at,u,x),v,y),x:x,y:y,a:a,b:a+1,c:a+nu,d:a+nu+1,
        right:s+1<nu,down:t+1<nv,bend_x:s+2<nu,bend_y:t+2<nv };
}
record Span { a:u32, b:u32, bend:Bool, g1:u32, g2:u32, }
pub fn rope_span(a:u32,count:u32,bend:Bool)->Span {
    return Span { a:a,b:a+1,bend:bend && a+2<count,g1:2*a,g2:2*a+2 };
}

// ku-motion.js. The interleaved stretch IDs, including the last one,
// determine both the saved tear mask and which bends survive a cut.
record RopeLink {a:u32,b:u32,compliance:f64,ratio:f64,kind:String,guards:List<u32>,}
// KIT.xpbd.ropeLinks
pub fn ropeLinks(count:u32,compliance:f64,tear:f64,bend:f64,guardBends:Bool)->List<RopeLink> {
    if count<2 {return [];}
    var result:Buffer<RopeLink>=Buffer.empty();
    let slots:Buffer<u32>=buffer_fill(count-1,0);
    for i in slots.freeze().map_indexed(fn(k)=>fn(unused)=>k) {
        let p=rope_span(i,count,bend!=0f64);
        result=result.push(RopeLink{a:p.a,b:p.b,compliance:compliance,ratio:tear,kind:"stretch",guards:[]});
        if p.bend {
            let guards:List<u32>=if guardBends {[p.g1,p.g2]} else {[]};
            result=result.push(RopeLink{a:p.a,b:p.b+1,compliance:bend,ratio:0f64,kind:"bend",guards:guards});
        }
    }
    return result.freeze();
}

record Step { dt:f64, h:f64, h2:f64, damp:f64, }
pub fn timestep(seconds:f64,steps:u32,fixed:Bool,damp:f64)->Step {
    let dt=if fixed { seconds } else { r.min(seconds,1f64/30f64) };
    let h=dt/f64_from_u32(steps);
    return Step { dt:dt,h:h,h2:h*h,damp:r.exp_negative(-damp*h) };
}
pub fn pace(p:r.Point,old:r.Point,h:f64)->r.Point { return divide(r.sub(p,old),h); }
pub fn distance(a:r.Point,b:r.Point)->f64 { return g.dist(a,b); }
pub fn mean(a:r.Point,b:r.Point,c:r.Point)->r.Point { return divide(r.add(r.add(a,b),c),3f64); }
pub fn air(a:r.Point,b:r.Point,c:r.Point,va:r.Point,vb:r.Point,vc:r.Point,wind:r.Point,k:f64,h:f64)->r.Point {
    let cross=r.cross(r.sub(b,a),r.sub(c,a));
    let area=nz(g.len(cross),0.000000001f64);
    let normal=divide(cross,area);
    let relative=r.sub(wind,mean(va,vb,vc));
    let along=r.dot(relative,normal);
    let tangent=r.sub(relative,r.scale(normal,along));
    let q=(0.5f64*1.2f64*g.len(relative)*area*0.5f64*k*h)/3f64;
    return r.scale(r.add(r.scale(normal,1.4f64*along),r.scale(tangent,0.12f64)),q);
}
pub fn push(v:r.Point,f:r.Point,w:f64)->r.Point { return g.mad(v,f,w); }
pub fn integrate(x:r.Point,v:r.Point,gravity:r.Point,wind:r.Point,force:r.Point,drag:f64,step:Step)->r.Point {
    let h=step.h;
    let current=stored(g.lerp(v,wind,r.min(1f64,drag*h)));
    let accelerated=stored(r.scale(g.mad(current,gravity,h),step.damp));
    return g.mad(x,stored(g.mad(accelerated,force,h)),h);
}
record Correction { a:r.Point,b:r.Point,torn:Bool,stretch:f64, }
pub fn link(a:r.Point,b:r.Point,wi:f64,wj:f64,rest:f64,tear:f64,compliance:f64,h2:f64)->Correction {
    let d=r.sub(a,b);
    let distance=nz(r.magnitude(d),0.000000001f64);
    let sum=wi+wj;
    if tear!=0f64 && distance>rest*tear {
        return Correction { a:a,b:b,torn:true,stretch:if rest==0f64 {f64_from_bits(9218868437227405312)} else {distance/rest} };
    }
    if sum==0f64 { return Correction { a:a,b:b,torn:false,stretch:0f64 }; }
    let coeff=(rest-distance)/(sum+compliance/h2);
    let normal=divide(d,distance);
    return Correction { a:g.mad(a,normal,wi*coeff),b:g.mad(b,normal,-wj*coeff),torn:false,stretch:0f64 };
}
pub fn tie(x:r.Point,q:r.Point,w:f64,compliance:f64,h2:f64)->r.Point {
    return g.lerp(x,q,w/(w+compliance/h2));
}
pub fn sphere(p:r.Point,old:r.Point,c:r.Point,radius:f64,friction:f64)->r.Point {
    let delta=r.sub(p,c);
    let d2=r.dot(delta,delta);
    if d2>=radius*radius { return p; }
    let d=nz(sqrt(d2),0.000001f64);
    let q=stored(g.mad(p,divide(delta,d),radius-d));
    return r.sub(q,r.scale(r.scale(r.sub(q,old),friction),0.5f64));
}
pub fn field(p:r.Point,old:r.Point,gradient:r.Point,d:f64,friction:f64)->r.Point {
    let q=stored(g.mad(p,divide(gradient,nz(g.len(gradient),1f64)),-d));
    return r.point(q.x-(q.x-old.x)*friction,q.y,q.z-(q.z-old.z)*friction);
}
record Contact { point:r.Point,normal:r.Point,distance:f64, }
pub fn hit(p:r.Point,d:f64,gradient:r.Point,fallback:r.Point)->Contact {
    let len=g.len(gradient);
    let normal=if len>0.00000001f64 && is_finite(len) { r.scale(gradient,1f64/len) } else { fallback };
    return Contact { distance:d,normal:normal,point:g.mad(p,normal,-d) };
}
pub fn project(p:r.Point,old:r.Point,normal:r.Point,push:f64,friction:f64)->r.Point {
    let movement=r.sub(p,old);
    let tangent=g.mad(movement,normal,-r.dot(movement,normal));
    return g.mad(g.mad(p,normal,push),tangent,-friction);
}

// The same attachment rules draw a moving panel and a restored pose.
// Tear visibility is the connected component of the owner's corner.
record Weights { a:f64,b:f64,c:f64,d:f64, }
fn across(bits:u32,pair:u32,broken:Bool)->u32 {
    return if broken || (bits&pair)==0 {bits} else {bits|pair};
}
fn reachable(start:u32,top:Bool,bottom:Bool,left:Bool,right:Bool)->u32 {
    let h=across(across(start,3,top),12,bottom);
    return across(across(h,5,left),10,right);
}
fn keep(bits:u32,k:u32,v:f64)->f64 {return if (bits&k)==0 {0f64} else {v};}
pub fn tear(w:Weights,owner:u32,top:Bool,bottom:Bool,left:Bool,right:Bool)->Weights {
    if !top && !bottom && !left && !right {return w;}
    let start:u32=wrapping_shl(1,owner);
    let bits=repeat(3,start,fn(i)=>fn(seen)=>reachable(seen,top,bottom,left,right));
    let a=keep(bits,1,w.a);
    let b=keep(bits,2,w.b);
    let c=keep(bits,4,w.c);
    let d=keep(bits,8,w.d);
    let total=nz(a+b+c+d,1f64);
    return Weights{a:a/total,b:b/total,c:c/total,d:d/total};
}
pub fn norm(p:r.Point)->r.Point {return divide(p,nz(g.len(p),1f64));}
pub fn grid_normal(a:r.Point,b:r.Point,c:r.Point,d:r.Point)->r.Point {
    return norm(r.cross(r.sub(b,a),r.sub(d,c)));
}
pub fn interpolate(a:r.Point,b:r.Point,c:r.Point,d:r.Point,w:Weights)->r.Point {
    return g.mad(g.mad(g.mad(r.scale(a,w.a),b,w.b),c,w.c),d,w.d);
}
record Shade {normal:r.Point,slot:f64,}
pub fn shade(normal:r.Point,sun:r.Point,ambient:f64,gain:f64,colors:u32)->Shade {
    let n=norm(normal);
    let cosine=r.dot(n,sun);
    let light=ambient+gain*(if cosine>0f64 {cosine} else {-cosine*0.75f64});
    let count=f64_from_u32(colors);
    return Shade{normal:n,slot:r.max(0f64,r.min(count-1f64,floor(light*count)))};
}
pub fn covariance(n:r.Point,radius:f64,thickness:f64)->r.Matrix {
    let v=radius*radius;
    let d=thickness*thickness-v;
    let x=r.point(v+d*n.x*n.x,d*n.x*n.y,d*n.x*n.z);
    let y=r.point(x.y,v+d*n.y*n.y,d*n.y*n.z);
    let z=r.point(x.z,y.z,v+d*n.z*n.z);
    return r.axes(x,y,z);
}
pub fn hanging(a:r.Point,b:r.Point,s:f64,len:f64,gap:f64,free:Bool)->r.Point {
    if free {return r.point(a.x,a.y-len*s,a.z);}
    let dip=sqrt(r.max(0f64,len*len-gap*gap))*0.5f64;
    let p=g.lerp(a,b,s);
    return r.point(p.x,p.y-dip*4f64*s*(1f64-s),p.z);
}
pub fn blade_seed(seed:f64)->f64 { return g.mod(floor(g.abs(seed)*7919f64),2147483646f64)+1f64; }
pub fn blade_next(seed:f64)->f64 { return g.mod(seed*16807f64,2147483647f64); }

// Portable pose review uses the solved Float32 lattice, with protected points
// kept lossless. The host streams the binary clip and owns compression.
pub fn review_sample(a:List<f64>,b:List<f64>,f:f64)->List<f64> {
    return a.map_indexed(fn(i)=>fn(v)=>single(r.mix(v,b.at_or(i,v),f)));
}
fn triple(v:List<f64>,i:u32)->r.Point {
    return r.point(v.at_or(i,0f64),v.at_or(i+1,0f64),v.at_or(i+2,0f64));
}
pub fn review_speed(a:List<f64>,b:List<f64>,fps:f64)->f64 {
    let speeds=buffer_fill(quot_or(length(a),3,0),0).freeze().map_indexed(fn(i)=>fn(x)=>g.dist(triple(b,3*i),triple(a,3*i))*fps);
    return foldl(speeds,0f64,fn(v)=>fn(h)=>r.max(v,h));
}
record PreviewStep { quiet:f64, settled:Bool, expired:Bool, }
pub fn review_step(tick:f64,fps:f64,minimum:f64,speed:f64,threshold:f64,
    quiet:f64,quiet_for:f64,limit:f64)->PreviewStep {
    let q=if tick/fps>=minimum && speed<=threshold {quiet+1f64} else {0f64};
    return PreviewStep{quiet:q,settled:q>=quiet_for*fps,expired:tick==limit};
}
pub fn review_quantize(value:f64,rest:f64,step:f64)->f64 {
    return num.round((value-rest)/step);
}
pub fn review_restore(rest:f64,value:f64,step:f64)->f64 {
    return single(rest+value*step);
}
fn lane_width(v:f64,rest:f64,step:f64,free:Bool,old:u32)->u32 {
    if old==4 || num.same_value(v,rest) {return old;}
    if !free {return 4;}
    let q=review_quantize(v,rest,step);
    if !is_finite(q) || q< -32768f64 || q>32767f64 {return 4;}
    return if g.abs(review_restore(rest,q,step)-v)>step/2f64 {4} else {2};
}
pub fn review_lanes(values:List<f64>,rest:List<f64>,free:List<Bool>,old:List<u32>,step:f64)->List<u32> {
    return values.map_indexed(fn(i)=>fn(v)=>lane_width(v,rest.at_or(i,0f64),step,free.at_or(quot_or(i,3,0),false),old.at_or(i,0)));
}
