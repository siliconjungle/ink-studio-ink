module StudioSky;
import "portsky_raised.ink" as sky;
import "portsky_order.ink" as stable;
import "rig.ink" as r;
import "js_math.ink" as m;
import "js_number.ink" as n;

fn pi()->f64 { return 3.141592653589793f64; }
fn clamp(x:f64)->f64 { return m.max(0f64,m.min(1f64,x)); }
fn signed(x:f64)->f64 { return m.max(-1f64,m.min(1f64,x)); }
pub fn bounded(x:f64,lo:f64,hi:f64)->Bool { return is_finite(x)&&x>=lo&&x<=hi; }
pub fn aerialActive(density:f64,contrast:f64)->Bool {return density>0f64&&contrast<1f64;}
pub fn transmission(contrast:f64,density:f64,distance:f64)->f64 {
    return sky.airTransmission(sky.Shape_airTransmission_0{contrast:contrast,density:density},distance);
}
pub fn mix(a:f64,b:f64,w:f64)->f64 {return sky.mix(a,b,w);}
pub fn multiply(power:f64,gain:f64)->f64 {return power*gain;}
pub fn dot(a:r.Point,b:r.Point)->f64 {return r.dot(a,b);}
pub fn horizon(x:f64,z:f64)->r.Point {
    let span=m.hypot(x,z);
    if span>0f64 {return r.point(x/span,0f64,z/span);}
    return r.zero();
}
pub fn gradient(h:f64)->f64 {
    return if h>0f64 {sqrt(h)} else {clamp(-h*3f64)};
}
pub fn sunlight(h:f64,angle:f64,visible:Bool,edge:f64,core:f64,power:f64)->f64 {
    let disk=if visible&&h>=0f64 {0.92f64*clamp((angle-edge)/(core-edge))} else {0f64};
    let glow=if angle>0f64&&h>=0f64 {0.22f64*m.exp(-19f64*(1f64-angle))} else {0f64};
    return clamp((disk+glow)*power);
}
pub fn ramp(ray:r.Point,elevation:Bool,start:f64,span:f64)->f64 {
    let distance=if elevation {m.asin(clamp(ray.y))-start} else {sky.mod(m.atan2(ray.x,ray.z)-start,2f64*pi())};
    return distance/span;
}
pub fn field(ray:r.Point,elevation:Bool,low:f64)->f64 {
    if elevation {return m.asin(signed(ray.y));}
    return low+sky.mod(m.atan2(ray.x,ray.z)-low,2f64*pi());
}
pub fn splat(ray:r.Point,axis:r.Point,right:r.Point,up:r.Point,width:f64,height:f64,opacity:f64)->f64 {
    let forward=r.dot(ray,axis);
    if forward<=0f64 {return -1f64;}
    let x=r.dot(ray,right)/(width*forward);
    if m.abs(x)>3f64 {return -1f64;}
    let y=r.dot(ray,up)/(height*forward);
    let radius=x*x+y*y;
    if radius>=9f64 {return -1f64;}
    return opacity*m.exp(-radius/2f64);
}

// Seekable lightning and its directional halo.
pub fn channel(value:f64)->f64 {return value/255f64;}
pub fn add(start:f64,duration:f64)->f64 {return start+duration;}
pub fn inRange(time:f64,lo:f64,hi:f64)->Bool {return time>lo&&time<=hi;}
pub fn flash(time:f64,start:f64,duration:f64,attack:f64)->f64 {
    let phase=(time-start)/duration;
    if phase<attack {return sky.smooth(phase/attack);}
    let decay=(1f64-phase)/(1f64-attack);
    return decay*decay;
}
pub fn stepSize(radius:f64)->f64 {return radius/6f64;}
pub fn delta(site:r.Point,origin:r.Point)->r.Point {return r.sub(site,origin);}
pub fn facing(d:r.Point,normal:r.Point,length:f64)->f64 {
    return 0.12f64+0.88f64*m.max(0f64,r.dot(d,normal)/length);
}
pub fn gain(energy:f64,length:f64,radius:f64,falloff:f64,face:f64)->f64 {
    return energy*m.pow(1f64-length/radius,falloff)*face;
}
pub fn perpendicular(d:r.Point,ray:r.Point,along:f64)->r.Point {return r.sub(d,r.scale(ray,along));}
pub fn halo(energy:f64,radius:f64,along:f64,length:f64,falloff:f64)->f64 {
    return 0.38f64*energy*radius/(radius+along)*m.pow(1f64-length/radius,falloff);
}
pub fn illuminate(value:f64,tint:f64,power:f64,cap:Bool)->f64 {
    let v=value+tint*power;
    return if cap {m.min(1f64,v)} else {v};
}

// Camera-space depth bands with optional advected texture.
pub fn feather(span:f64)->f64 {return m.min(2f64,span*0.16f64);}
pub fn validFeather(a:f64,b:f64,span:f64)->Bool {return a>=0f64&&b>=0f64&&a+b<=span;}
pub fn march(step:f64,scale:f64)->f64 {return m.max(0.015f64,m.min(step,scale*0.44f64));}
pub fn divide(a:f64,b:f64)->f64 {return a/b;}
pub fn depth(p:r.Point,axis:r.Point,offset:f64)->f64 {return r.dot(p,axis)-offset;}
pub fn envelope(at:f64,bounds:List<f64>,sides:List<f64>)->f64 {return sky.envelope(at,bounds,sides);}
pub fn advect(x:f64,velocity:f64,time:f64,wind:f64,drift:f64)->f64 {return x-velocity*time-wind*drift;}
pub fn texture(weight:f64,noise:f64,amount:f64)->f64 {
    let t=sky.smooth(clamp((0.52f64+0.92f64*noise-0.18f64)/0.67f64));
    return weight*(1f64-amount+t*amount);
}

// Celestial tracks wrap twice, including positive remainders.
fn wrap(v:f64,period:f64)->f64 {return n.remainder(n.remainder(v,period)+period,period);}
pub fn trackTime(t:f64,start:f64,period:f64)->f64 {return start+wrap(t-start,period);}
pub fn progress(t:f64,a:f64,b:f64)->f64 {return (t-a)/(b-a);}
pub fn ease(t:f64)->f64 {return sky.smooth(t);}
pub fn azimuth(a:f64,b:f64,w:f64,unwrapped:Bool)->f64 {
    let span=if unwrapped {b-a} else {wrap(b-a+pi(),2f64*pi())-pi()};
    return a+span*w;
}
pub fn direction(az:f64,el:f64)->List<f64> {return sky.direction(az,el);}
record Disk {
    edge:f64,core:f64,haloEdge:f64,right:r.Point,up:List<f64>,sinRadius:f64,light:r.Point,
}
pub fn disk(az:f64,el:f64,radius:f64,phase:f64,softness:f64,glowRadius:f64,roll:f64)->Disk {
    let haloRadius=if glowRadius>0f64 {glowRadius} else {m.min(radius*2.8f64,pi()/2f64)};
    let angle=(1f64-m.abs(phase))*pi();
    let light=r.point(m.cos(roll)*m.sin(angle)*m.sign(phase),m.sin(roll)*m.sin(angle)*m.sign(phase),m.cos(angle));
    return Disk{edge:m.cos(radius),core:m.cos(radius*(1f64-softness)),haloEdge:m.cos(haloRadius),
        right:r.point(m.cos(az),0f64,-m.sin(az)),up:sky.direction(az,el+pi()/2f64),sinRadius:m.sin(radius),light:light};
}
pub fn area(angle:f64,edge:f64,core:f64)->f64 {
    if angle<edge {return 0f64;}
    if core==edge {return 1f64;}
    return sky.smooth(clamp((angle-edge)/(core-edge)));
}
pub fn glow(angle:f64,edge:f64,opacity:f64,power:f64)->f64 {
    if power!=0f64&&angle>edge {return opacity*power*sky.smooth((angle-edge)/(1f64-edge));}
    return 0f64;
}
pub fn moon(ray:r.Point,right:r.Point,up:r.Point,sinRadius:f64,light:r.Point,phase:f64)->f64 {
    if phase==0f64 {return 0f64;}
    if m.abs(phase)==1f64 {return 1f64;}
    let x=r.dot(ray,right)/sinRadius;
    let y=r.dot(ray,up)/sinRadius;
    let z=sqrt(m.max(0f64,1f64-x*x-y*y));
    return sky.smooth(clamp(r.dot(light,r.point(x,y,z))*40f64+0.5f64));
}
pub fn above(y:f64,radius:f64)->f64 {
    let h=signed(m.asin(signed(y))/radius);
    return 0.5f64+(m.asin(h)+h*sqrt(1f64-h*h))/pi();
}
pub fn coverage(a:f64,b:f64,angle:f64)->f64 {
    let d=m.acos(signed(angle));
    if d>=a+b {return 0f64;}
    if d<=m.abs(a-b) {
        let ratio=m.min(a,b)/a;
        return ratio*ratio;
    }
    let x=(d*d+a*a-b*b)/(2f64*d);
    let y=d-x;
    let overlap=a*a*m.acos(signed(x/a))+b*b*m.acos(signed(y/b))-d*sqrt(m.max(0f64,a*a-x*x));
    return clamp(overlap/(pi()*a*a));
}
pub fn eclipse(gain:f64,opacity:f64,overlap:f64)->f64 {return gain*(1f64-opacity*overlap);}

// Weather uses a Park-Miller generator. Advance only for accepted samples.
pub fn seed(value:f64)->f64 {return n.remainder(floor(m.abs(value)*7919f64),2147483646f64)+1f64;}
pub fn advance(state:f64)->f64 {return n.remainder(state*16807f64,2147483647f64);}
pub fn randomValue(state:f64)->f64 {return (state-1f64)/2147483646f64;}
pub fn index(u:f64,length:f64)->f64 {return floor(u*length);}
pub fn speed(base:f64,rain:Bool,u:f64)->f64 {
    return if rain {base*(0.9f64+0.2f64*u)} else {base*(0.7f64+0.6f64*u)};
}
pub fn sway(base:f64,u:f64)->f64 {return base*(0.6f64+0.8f64*u);}
pub fn leaf(u:f64,v:f64)->r.Point {
    let angle=u*6.28f64;
    return r.point(m.cos(angle),0.6f64+v,m.sin(angle));
}
pub fn rain(x:f64,z:f64,speed:f64)->r.Point {return r.point(x/speed,-1f64,z/speed);}
pub fn subtract(top:f64,bottom:f64)->f64 {return top-bottom;}

// World exposure, clipped rays and fog quadrature.
record Span {lo:f64,hi:f64,valid:Bool,}
pub fn clip(lo:f64,hi:f64,x:f64,d:f64,minimum:f64,maximum:f64,inset:f64)->Span {
    let low=minimum+inset;
    let high=maximum-inset;
    if !(low<high) {return Span{lo:lo,hi:hi,valid:false};}
    if m.abs(d)<1e-10f64 {return Span{lo:lo,hi:hi,valid:x>=low&&x<=high};}
    let a=(low-x)/d;
    let b=(high-x)/d;
    let left=m.max(lo,m.min(a,b));
    let right=m.min(hi,m.max(a,b));
    return Span{lo:left,hi:right,valid:right>left};
}
fn smallest(v:r.Point)->f64 {return m.min(v.x,m.min(v.y,v.z));}
pub fn zone(p:r.Point,lo:r.Point,hi:r.Point,fade:f64,channel:f64)->f64 {
    let edge=m.min(smallest(r.sub(p,lo)),smallest(r.sub(hi,p)));
    if edge<0f64 {return -1f64;}
    let u=if fade==0f64 {1f64} else {m.min(1f64,edge/fade)};
    return 1f64-(1f64-channel)*sky.smooth(u);
}
pub fn rayAt(p:r.Point,d:r.Point,t:f64)->r.Point {return r.add(p,r.scale(d,t));}
pub fn quadrature(start:f64,length:f64,j:f64)->f64 {return start+length*(j+0.5f64)/4f64;}
pub fn fogTotal(total:f64,length:f64,gain:f64)->f64 {return total+length/4f64*gain;}
pub fn stepRay(distance:f64,step:f64,safety:f64,sample:f64)->f64 {
    return distance+m.max(step,sample*safety);
}
pub fn validLit(step:f64,anisotropy:f64)->Bool {
    return is_finite(step)&&step>0f64&&m.abs(anisotropy)<1f64;
}
pub fn validDepth(a:f64,b:f64)->Bool {return is_finite(a)&&is_finite(b)&&a<b;}
pub fn historyAccept(d:f64,last:f64,alpha:f64,prior:f64,tolerance:f64,aged:Bool)->Bool {
    let dz=if d==last {0f64} else {m.abs(d-last)};
    let maxDepth=if aged {0f64} else {tolerance};
    let maxAlpha=if aged {1e-6f64} else {0.18f64};
    return !(dz>maxDepth||m.abs(alpha-prior)>maxAlpha);
}
pub fn age(frames:f64,previous:f64)->f64 {return m.min(frames,previous+1f64);}
pub fn blend(age:f64)->f64 {return 1f64-1f64/age;}
pub fn rotate(matrix:r.Matrix,d:r.Point)->r.Point {return r.apply(matrix,d);}
pub fn vectorMix(a:r.Point,b:r.Point,w:f64)->r.Point {
    return r.point(sky.mix(a.x,b.x,w),sky.mix(a.y,b.y,w),sky.mix(a.z,b.z,w));
}
pub fn normalized(value:f64,low:f64,span:f64)->f64 {return clamp((value-low)/span);}

pub fn unitColor(value:f64)->f64 {return clamp(value);}
pub fn extinction(absorption:f64,scattering:f64,bounce:f64)->f64 {return absorption+scattering+bounce;}
pub fn medium(value:f64,scattering:f64,reflected:f64,bounce:f64,total:f64)->f64 {
    if total==0f64 {return 0f64;}
    return (value*scattering+reflected*bounce)/total;
}
pub fn validMarch(step:f64,anisotropy:f64,gain:f64)->Bool {
    return step>0f64&&step<=100f64&&m.abs(anisotropy)<=0.85f64&&bounded(gain,0f64,64f64);
}

// Profile clocks and angular blends for SkyEnvironment.
pub fn clockTime(seconds:f64,speed:f64,offset:f64)->f64 {return seconds*speed-offset;}
pub fn sequenceTime(time:f64,duration:f64,loop:Bool)->f64 {
    if loop {return sky.mod(time,duration);}
    return m.max(0f64,m.min(duration,time));
}
pub fn skyAngle(a:f64,b:f64,t:f64)->f64 {
    let target=a+sky.mod(b-a+pi(),2f64*pi())-pi();
    return sky.mix(a,target,t);
}
pub fn sunDirection(az:f64,el:f64)->List<f64> {return sky.direction(sky.mod(az,2f64*pi()),el);}
pub fn right(az:f64)->r.Point {return r.point(m.cos(az),0f64,-m.sin(az));}
pub fn up(az:f64,el:f64)->List<f64> {return sky.direction(az,el+pi()/2f64);}
pub fn layerGain(opacity:f64,gain:f64,cover:f64)->f64 {return clamp(opacity*gain*(1f64-cover));}
pub fn solarGain(power:f64,cover:f64)->f64 {return power*(1f64-cover);}
pub fn veil(value:f64,tint:f64,cover:f64,weight:f64)->f64 {return sky.mix(value,tint,cover*weight);}
pub fn radians(degrees:f64)->f64 {return degrees*pi()/180f64;}
pub fn sunEdge(size:f64,scale:f64)->f64 {return m.cos(scale*size);}

// Constant-density integration and cutout geometry.
pub fn range(start:f64,stop:f64,near:f64,far:f64)->Span {
    let a=m.max(start,near);
    let b=m.min(stop,far);
    return Span{lo:a,hi:b,valid:b>a};
}
pub fn slab(lo:f64,hi:f64,x:f64,d:f64,low:f64,high:f64)->Span {
    if m.abs(d)<1e-10f64 {return Span{lo:lo,hi:hi,valid:x>low&&x<high};}
    return clip(lo,hi,x,d,low,high,0f64);
}
fn radial(lo:f64,hi:f64,a:f64,b:f64,c:f64)->Span {
    let d=b*b-a*c;
    if !(d>0f64) {return Span{lo:lo,hi:hi,valid:false};}
    let width=sqrt(d);
    return range(lo,hi,(-b-width)/a,(-b+width)/a);
}
pub fn sphere(lo:f64,hi:f64,p:r.Point,d:r.Point,center:r.Point,radius:f64,unit:Bool)->Span {
    let v=r.sub(p,center);
    let a=if unit {1f64} else {r.dot(d,d)};
    return radial(lo,hi,a,r.dot(v,d),r.dot(v,v)-radius*radius);
}
pub fn shaft(lo:f64,hi:f64,origin:r.Point,dir:r.Point,base:r.Point,axis:r.Point,height:f64,radius:f64)->Span {
    let v=r.sub(origin,base);
    let p=r.dot(v,axis);
    let d=r.dot(dir,axis);
    let bounds=slab(lo,hi,p,d,0f64,height);
    if !bounds.valid {return bounds;}
    let a=1f64-d*d;
    let c=r.dot(v,v)-p*p-radius*radius;
    if a<1e-10f64 {return Span{lo:bounds.lo,hi:bounds.hi,valid:c<0f64};}
    return radial(bounds.lo,bounds.hi,a,r.dot(v,dir)-p*d,c);
}
pub fn alpha(density:f64,t:f64,last:f64,scale:f64)->f64 {
    return -m.expm1(-density*(t-last)*scale);
}
pub fn scatter(value:f64,transmission:f64,opacity:f64,rgb:f64,density:f64)->f64 {
    return value+transmission*opacity*rgb/density;
}
pub fn transmit(value:f64,opacity:f64)->f64 {return value*(1f64-opacity);}
pub fn accumulate(value:f64,channel:f64,density:f64,sign:f64)->f64 {return value+channel*density*sign;}
pub fn cutout(distance:f64,retain:f64,feather:f64)->f64 {
    if distance<=0f64 {return retain;}
    if feather==0f64 {return 1f64;}
    return sky.mix(retain,1f64,sky.smooth(clamp(distance/feather)));
}
pub fn axisDistance(x:f64,lo:f64,hi:f64)->f64 {return m.max(m.max(lo-x,0f64),x-hi);}
pub fn outside(p:r.Point,lo:r.Point,hi:r.Point)->Bool {
    return p.x<lo.x||p.x>hi.x||p.y<lo.y||p.y>hi.y||p.z<lo.z||p.z>hi.z;
}
pub fn offset(start:f64,i:f64,size:f64)->f64 {return start+i*size;}

// Preserve the backdrop identity unless an explicitly excluded palette is bound.
pub fn reflectPalette(hasField:Bool,excluded:Bool)->Bool {return hasField&&excluded;}
pub fn unpackVolumeColor(value:f64)->r.Point {
    let bits=n.uint32(value);
    return r.point(channel(f64_from_u32(wrapping_shr(bits,16)&255)),
        channel(f64_from_u32(wrapping_shr(bits,8)&255)),channel(f64_from_u32(bits&255)));
}
pub fn lengthOf(v:r.Point)->f64 {return m.hypot_all([v.x,v.y,v.z]);}

// Only the two coordinate draws are committed before the ground callback.
// A rejected particle consumes no palette, animation, or orientation draws.
record Candidate {state:f64,x:f64,z:f64,outside:Bool,}
pub fn candidate(state:f64,box:List<f64>,radial:Bool,radius:f64)->Candidate {
    let a=advance(state);
    let b=advance(a);
    let x=mix(box.at_or(0,0f64),box.at_or(1,0f64),randomValue(a));
    let z=mix(box.at_or(2,0f64),box.at_or(3,0f64),randomValue(b));
    return Candidate{state:b,x:x,z:z,outside:radial&&m.hypot_all([x,z])>radius};
}
fn weatherAxis(v:r.Point)->List<f64> {
    let components=[v.x,v.y,v.z];
    let magnitude=m.hypot_all(components);
    let scale=if magnitude>0f64 {magnitude} else {1f64};
    return components.map(fn(x)=>x/scale);
}
record Drop {state:f64,color:f64,phase:f64,velocity:f64,extent:f64,axis:List<f64>,}
pub fn drop(state:f64,colors:f64,kind:String,base:f64,drift:f64,windX:f64,windZ:f64,upright:Bool)->Drop {
    let c=advance(state);
    let p=advance(c);
    let v=advance(p);
    let streak=kind=="rain";
    let e=if streak {v} else {advance(v)};
    let tilt=advance(e);
    let roll=advance(tilt);
    let foliage=kind=="leaf";
    let axis=if foliage {weatherAxis(leaf(randomValue(tilt),randomValue(roll)))} else {
        if streak {
            if upright {[0f64,-1f64,0f64]} else {weatherAxis(rain(windX,windZ,base))}
        } else {[0f64,0f64,1f64]}
    };
    return Drop{state:if foliage {roll} else {e},color:index(randomValue(c),colors),phase:randomValue(p),
        velocity:speed(base,streak,randomValue(v)),extent:if streak {0f64} else {sway(drift,randomValue(e))},axis:axis};
}

pub fn hitOrder(times:List<f64>)->List<u32> {
    return stable.sortedIndices(times,times.map_indexed(fn(i)=>fn(v)=>i));
}
pub fn clipBox(low:f64,high:f64,o:r.Point,d:r.Point,a:r.Point,b:r.Point)->Span {
    let x=slab(low,high,o.x,d.x,a.x,b.x);
    if !x.valid {return x;}
    let y=slab(x.lo,x.hi,o.y,d.y,a.y,b.y);
    if !y.valid {return y;}
    return slab(y.lo,y.hi,o.z,d.z,a.z,b.z);
}
record Hit {time:f64,density:f64,sign:f64,rgb:r.Point,}
record Medium {last:f64,density:f64,rgb:r.Point,color:r.Point,through:f64,segments:u32,}
pub fn segment(s:Medium,h:Hit,scale:f64,extinction:Bool)->Medium {
    let active=s.density>1e-10f64&&h.time>s.last;
    let a=if active {alpha(s.density,h.time,s.last,scale)} else {0f64};
    let color=if active&&!extinction {
        r.point(scatter(s.color.x,s.through,a,s.rgb.x,s.density),
                scatter(s.color.y,s.through,a,s.rgb.y,s.density),
                scatter(s.color.z,s.through,a,s.rgb.z,s.density))
    } else {s.color};
    let rgb=if extinction {s.rgb} else {
        r.point(accumulate(s.rgb.x,h.rgb.x,h.density,h.sign),
                accumulate(s.rgb.y,h.rgb.y,h.density,h.sign),
                accumulate(s.rgb.z,h.rgb.z,h.density,h.sign))
    };
    return Medium{last:h.time,density:accumulate(s.density,1f64,h.density,h.sign),rgb:rgb,color:color,
        through:transmit(s.through,a),segments:if active {s.segments+1} else {s.segments}};
}
pub fn integrate(hits:List<Hit>,scale:f64,extinction:Bool)->Medium {
    let zero=r.point(0f64,0f64,0f64);
    var s:Medium=Medium{last:0f64,density:0f64,rgb:zero,color:zero,through:1f64,segments:0};
    for h in hits {s=segment(s,h,scale,extinction);}
    return s;
}
