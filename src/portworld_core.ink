module StudioWorldCore;
import "js_math.ink" as m;
import "rig.ink" as r;

pub fn finite(x:f64)->Bool { return is_finite(x); }
pub fn safe_key(s:String)->Bool {
    return string_byte_len(s)>0&&s!="__proto__"&&s!="prototype"&&s!="constructor";
}
fn id_char(s:String,i:u32)->Bool {
    let ch=string_byte_at(s,i).fold(fn(x)=>x,fn(unit)=>0);
    return (ch>=48&&ch<=57)||(ch>=65&&ch<=90)||(ch>=97&&ch<=122)||ch==95||(i>0&&(ch==45||ch==46));
}
pub fn identifier(s:String)->Bool {
    return safe_key(s)&&string_byte_len(s)<=96&&repeat_until(string_byte_len(s),true,fn(ok)=>!ok,fn(i)=>fn(ok)=>id_char(s,i));
}
pub fn allowed(names:List<String>,keys:List<String>)->Bool {
    var valid:Bool=true;
    for name in names {
        var found:Bool=false;
        for key in keys {found=found||key==name;}
        valid=valid&&found;
    }
    return valid;
}
pub fn junction(a:f64,b:f64,c:f64,d:f64)->f64 {
    if b<c {return (b+c)*0.5f64;}
    if d<a {return (d+a)*0.5f64;}
    return (m.max(a,c)+m.min(b,d))*0.5f64;
}
pub fn mouth(x:f64,lo:f64,hi:f64)->f64 {
    let inset=m.min(1e-5f64,(hi-lo)*0.25f64);
    return m.min(hi-inset,m.max(lo+inset,x));
}
pub fn contains(x:f64,lo:f64,hi:f64)->Bool {return x>=lo&&x<hi;}
pub fn nonnegative(x:f64)->Bool { return is_finite(x)&&x>=0f64; }
pub fn positive(x:f64)->Bool { return is_finite(x)&&x>0f64; }
pub fn inside(x:f64,lo:f64,hi:f64)->Bool { return x>=lo&&x<=hi; }
pub fn ordered(lo:f64,hi:f64)->Bool { return lo<=hi; }
pub fn interval(t:f64,dt:f64)->f64 {
    let end=t+dt;
    if nonnegative(t)&&nonnegative(dt)&&is_finite(end)&&(dt==0f64||end>t) { return end; }
    return -1f64;
}

fn tau()->f64 { return 6.283185307179586f64; }
pub fn pulse(t:f64,start:f64,duration:f64,height:f64,hann:Bool)->f64 {
    if t<start||t>=start+duration {return 0f64;}
    if !hann {return height;}
    return height*(0.5f64-0.5f64*m.cos(tau()*(t-start)/duration));
}
fn area(t:f64,start:f64,duration:f64,height:f64,hann:Bool)->f64 {
    let u=m.max(0f64,m.min(1f64,(t-start)/duration));
    let factor=if hann {0.5f64*(u-m.sin(tau()*u)/tau())} else {u};
    return height*duration*factor;
}
pub fn pulse_area(a:f64,b:f64,start:f64,duration:f64,height:f64,hann:Bool)->f64 {
    return area(b,start,duration,height,hann)-area(a,start,duration,height,hann);
}
record Key {time:f64,value:f64,}
pub fn sample(t:f64,a:Key,b:Key,linear:Bool)->f64 {
    if !linear {return a.value;}
    return a.value+(b.value-a.value)*((t-a.time)/(b.time-a.time));
}
pub fn primitive(t:f64,a:Key,b:Key,linear:Bool,total:f64)->f64 {
    let span=t-a.time;
    if !linear {return total+span*a.value;}
    return total+span*(a.value+(b.value-a.value)*(0.5f64*span/(b.time-a.time)));
}
pub fn constant_area(a:f64,b:f64,x:f64)->f64 { return (b-a)*x; }
pub fn difference(a:f64,b:f64)->f64 {return b-a;}
pub fn midpoint(a:f64,b:f64)->f64 {return a+0.5f64*(b-a);}

pub fn amplitude(db:f64)->f64 {return m.pow(10f64,-db/20f64);}

// Chamber geometry and pressure. Keep the physical void separate from the
// minimum compressible air volume used in pressure and slope calculations.
pub fn level(ceiling:f64,base:f64,area:f64,water:f64)->f64 {
    return m.min(ceiling,base+water/area);
}
pub fn empty(capacity:f64,water:f64)->f64 {return m.max(0f64,capacity-water);}
pub fn space(capacity:f64,water:f64)->f64 {return m.max(capacity*1e-6f64,empty(capacity,water));}
pub fn dry(ceiling:f64,height:f64,surface:f64)->Bool {return surface<height||height==ceiling;}
pub fn connected(opening:f64,a:f64,b:f64,inlet:f64,outlet:f64)->Bool {
    return opening>0f64&&a<inlet&&b<outlet;
}
record Air {gas:f64,ratio:f64,}
pub fn mix(vented:Bool,gas:f64,volume:f64,prior:f64,capacity:f64,water:f64)->Air {
    let physical=empty(capacity,water);
    if vented {return Air{gas:physical,ratio:1f64};}
    let contents=if volume==0f64 {prior} else {gas*(physical/volume)};
    return Air{gas:contents,ratio:contents/space(capacity,water)};
}
record Room {ceiling:f64,base:f64,area:f64,capacity:f64,}
record Port {head:f64,slope:f64,stock:f64,fraction:f64,}
pub fn hydraulic(room:Room,water:f64,ratio:f64,vented:Bool,sill:f64,crown:f64,ambient:f64,weight:f64)->Port {
    let surface=level(room.ceiling,room.base,room.area,water);
    let head=m.max(surface,sill)+(ratio-1f64)*ambient/weight;
    let slope=1f64/room.area+(if vented {0f64} else {ratio*ambient/(weight*space(room.capacity,water))});
    let stock=m.max(0f64,m.min(water,(surface-sill)*room.area));
    return Port{head:head,slope:slope,stock:stock,fraction:m.min(1f64,m.max(0f64,(surface-sill)/(crown-sill)))};
}
pub fn steps(dt:f64)->f64 {return m.min(128f64,m.max(1f64,-floor(-dt/0.04f64)));}
pub fn divide(a:f64,b:f64)->f64 {return a/b;}
pub fn add(a:f64,b:f64)->f64 {return a+b;}
record Candidate {sign:f64,strength:f64,drop:f64,stock:f64,sourceSlope:f64,targetSlope:f64,}
pub fn candidate(a:Port,b:Port,k:f64,opening:f64)->Candidate {
    let sign=m.sign(a.head-b.head);
    let donor=if sign>0f64 {a} else {b};
    return Candidate{sign:sign,strength:k*opening*donor.fraction,drop:m.abs(a.head-b.head),
        stock:donor.stock,sourceSlope:donor.slope,targetSlope:if sign>0f64 {b.slope} else {a.slope}};
}
pub fn request(c:Candidate,h:f64,source:f64,target:f64,limit:f64)->f64 {
    let relax=h*(source*c.sourceSlope+target*c.targetSlope);
    return m.min(c.stock,m.min(limit*h,c.strength*h*c.drop/(1f64+relax)));
}
pub fn share(stock:f64,used:f64,total:f64)->f64 {
    if total>0f64 {return m.min(1f64,m.max(0f64,stock-used)/total);}
    return 0f64;
}
pub fn amount(requested:f64,scale:f64)->f64 {return requested*scale;}
pub fn accepted(quantity:f64,capacity:f64,water:f64,incoming:f64)->f64 {
    return quantity*m.min(1f64,empty(capacity,water)/incoming);
}
pub fn fill(water:f64,change:f64,capacity:f64)->f64 {return m.min(capacity,m.max(0f64,water+change));}

pub fn norm(values:List<f64>)->f64 {
    var largest:f64=0f64;
    for x in values {largest=m.max(largest,m.abs(x));}
    return largest;
}
pub fn threshold(absolute:f64,relative:f64,scale:f64)->f64 {return m.max(absolute,relative*scale);}
pub fn fits(used:f64,count:f64,limit:f64)->Bool {return used+count<=limit;}
pub fn exceeds(used:f64,count:f64,limit:f64)->Bool {return used+count>limit;}

// Reversals contribute half a cycle. The host retains the track object for
// changes below the stress resolution and preserves any application metadata.
record Track {last:f64,turn:f64,direction:f64,cycles:f64,damage:f64,}
pub fn tracker()->Track {return Track{last:0f64,turn:0f64,direction:0f64,cycles:0f64,damage:0f64};}
pub fn stable(last:f64,value:f64)->Bool {
    return m.abs(value-last)<=1e-8f64*m.max(1f64,m.max(m.abs(value),m.abs(last)));
}
pub fn cycle(old:Track,value:f64,enabled:Bool,endurance:f64,exponent:f64,life:f64)->Track {
    let direction=m.sign(value-old.last);
    if old.direction==0f64||direction==old.direction {
        return Track{last:value,turn:old.turn,direction:direction,cycles:old.cycles,damage:old.damage};
    }
    let amplitude=m.abs(old.last-old.turn)*0.5f64;
    let damage=if enabled&&amplitude>=endurance {
        m.min(1f64,old.damage+0.5f64*m.pow(amplitude/endurance,exponent)/life)
    } else {old.damage};
    return Track{last:value,turn:old.last,direction:direction,cycles:old.cycles+0.5f64,damage:damage};
}
pub fn damage(channels:List<f64>)->f64 {
    var sum:f64=0f64;
    for x in channels {sum=sum+x;}
    return m.min(1f64,sum);
}
pub fn stress(travel:f64,old:f64,load:f64,modulus:f64)->f64 {
    let sign=if travel!=0f64 {m.sign(travel)} else {if old!=0f64 {m.sign(old)} else {1f64}};
    return sign*m.max(0f64,load)/modulus;
}
record Wear {wear:f64,play:f64,actual:f64,failed:Bool,}
pub fn joint(old:f64,actual:f64,rate:f64,travel:f64,stress:f64,endurance:f64,limit:f64,damage:f64,value:f64)->Wear {
    let wear=m.min(1f64,old+rate*m.abs(travel)*m.abs(stress)/endurance);
    let play=limit*m.min(1f64,damage+wear);
    return Wear{wear:wear,play:play,actual:m.min(value+play*0.5f64,m.max(value-play*0.5f64,actual)),failed:damage>=1f64};
}
fn clamp(x:f64,limit:f64)->f64 {return m.min(limit,m.max(0f64,x));}
fn coordinate(v:r.Point,axis:u32)->f64 {
    if axis==0 {return v.x;}
    return if axis==1 {v.y} else {v.z};
}
pub fn along(half:f64,u:f64)->f64 {return (2f64*u-1f64)*half;}
pub fn physical(position:r.Point,rotation:r.Matrix,local:r.Point)->r.Point {
    return r.add(position,r.apply(rotation,local));
}
pub fn offset(points:List<r.Point>,half:f64,x:f64)->r.Point {
    let count=f64_from_u32(length(points)-1);
    let t=clamp(0.5f64+x/(2f64*half),1f64)*count;
    let base=m.min(count-1f64,floor(t));
    let i=u32_from_f64(base).fold(fn(n)=>n,fn(unit)=>0);
    let a=points.at_or(i,r.zero());
    let b=points.at_or(i+1,r.zero());
    return r.add(a,r.scale(r.sub(b,a),t-base));
}
pub fn bend(v:r.Point,shift:r.Point,inverse:Bool)->r.Point {
    return if inverse {r.sub(v,shift)} else {r.add(v,shift)};
}
pub fn normal(points:List<r.Point>,half:f64,x:f64,n:r.Point,axis:u32)->f64 {
    let count=f64_from_u32(length(points)-1);
    let span=half*2f64/count;
    let base=clamp(floor((x+half)/span),count-1f64);
    let i=u32_from_f64(base).fold(fn(k)=>k,fn(unit)=>0);
    let delta=r.sub(points.at_or(i+1,r.zero()),points.at_or(i,r.zero()));
    return coordinate(n,axis)+r.dot(n,delta)/span;
}
pub fn child_offset(points:List<r.Point>,half:f64,x:f64,extent:f64,i:f64,shift:r.Point)->r.Point {
    let at=x+(2f64*i/f64_from_u32(length(points)-1)-1f64)*extent;
    return r.sub(offset(points,half,at),shift);
}
record Motion {position:r.Point,velocity:r.Point,}
pub fn fragment(rotation:r.Matrix,shift:r.Point,p:r.Point,v:r.Point,w:r.Point)->Motion {
    let world=r.apply(rotation,shift);
    return Motion{position:r.add(p,world),velocity:r.add(v,r.cross(w,world))};
}
record Load {at:f64,force:r.Point,}
pub fn local_load(rotation:r.Matrix,p:r.Point,q:r.Point,force:r.Point,axis:u32,h:f64)->Load {
    let inverse=r.transpose(rotation);
    let x=coordinate(r.apply(inverse,r.sub(q,p)),axis)+h;
    return Load{at:clamp(x,2f64*h),force:r.apply(inverse,force)};
}
fn component(moment:f64,half:r.Point,i:u32,axis:u32)->f64 {
    if i==axis {return 0f64;}
    let side=2f64*coordinate(half,i);
    let modulus=2f64*coordinate(half,3-axis-i)*(side*side)/6f64;
    return moment/modulus;
}
pub fn beam_stress(loads:List<Load>,half:r.Point,axis:u32,i:f64,sections:f64,ends:Bool)->r.Point {
    let span=2f64*coordinate(half,axis);
    let at=i/sections*span;
    var moment:r.Point=r.zero();
    for load in loads {
        let arm=if ends {m.min(at,load.at)*(span-m.max(at,load.at))/span} else {m.max(0f64,load.at-at)};
        moment=r.add(moment,r.scale(load.force,arm));
    }
    return r.point(component(moment.x,half,0,axis),component(moment.y,half,1,axis),component(moment.z,half,2,axis));
}
pub fn creep(old:r.Point,stress:r.Point,strength:f64,threshold:f64,rate:f64,limit:f64,ends:Bool,dt:f64)->r.Point {
    let speed=rate*(strength/threshold-1f64);
    let sign=if ends {-1f64} else {1f64};
    let candidate=r.add(old,r.scale(r.scale(stress,sign/strength),speed*dt));
    let size=magnitude(candidate);
    return if size>limit {r.scale(candidate,limit/size)} else {candidate};
}
pub fn offsets(curves:List<r.Point>,half:f64,ends:Bool)->List<r.Point> {
    let h=1f64/f64_from_u32(length(curves)-1);
    var points:Buffer<r.Point>=Buffer.empty();
    var slope:r.Point=r.zero();
    var p:r.Point=r.zero();
    var previous:r.Point=r.zero();
    var first:Bool=true;
    for curve in curves {
        if !first {
            let next=r.add(slope,r.scale(r.add(previous,curve),h*0.5f64));
            p=r.add(p,r.scale(r.add(slope,next),2f64*half*h*0.5f64));
            slope=next;
        }
        points=points.push(p);
        first=false;
        previous=curve;
    }
    let result=points.freeze();
    if !ends {return result;}
    let end=p;
    return result.map_indexed(fn(i)=>fn(q)=>r.add(q,r.scale(end,-f64_from_u32(i)*h)));
}

pub fn tangent(v:r.Point,n:r.Point)->r.Point {
    return r.add(v,r.scale(n,-r.dot(v,n)));
}
pub fn magnitude(v:r.Point)->f64 {return m.hypot_all([v.x,v.y,v.z]);}
pub fn convert(v:r.Point,dt:f64,inverse:Bool)->r.Point {
    return r.scale(v,if inverse {1f64/dt} else {dt});
}
pub fn consistent(impulse:f64,force:f64,dt:f64)->Bool {
    let product=force*dt;
    let scale=m.max(1e-100f64,m.max(m.abs(impulse),m.abs(product)));
    return is_finite(product)&&m.abs(impulse-product)<=1e-10f64*scale;
}
