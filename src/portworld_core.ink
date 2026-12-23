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

record Tape {keys:List<Key>,sums:List<f64>,linear:Bool,hold:Bool,}
pub fn prefix(keys:List<Key>,linear:Bool)->List<f64> {
    var sums:Buffer<f64>=Buffer.empty();
    var last:Key=Key{time:0f64,value:0f64};
    var sum:f64=0f64;
    var first:Bool=true;
    for key in keys {
        if !first {sum=primitive(key.time,last,key,linear,sum);}
        sums=sums.push(sum);
        first=false;
        last=key;
    }
    return sums.freeze();
}
fn key_at(tape:Tape,i:u32)->Key {return tape.keys.at_or(i,Key{time:0f64,value:0f64});}
fn key_index(tape:Tape,t:f64)->u32 {
    var a:u32=0;
    var b:u32=length(tape.keys);
    // At most 4096 keys.
    for k in 0..12 {
        if b-a>1 {
            let mid=wrapping_shr(a+b,1);
            if key_at(tape,mid).time<=t {a=mid;} else {b=mid;}
        }
    }
    return a;
}
pub fn value_at(tape:Tape,t:f64)->f64 {
    let first=key_at(tape,0);
    let n=length(tape.keys);
    let last=key_at(tape,n-1);
    if t<first.time {return if tape.hold {first.value} else {0f64};}
    if t>last.time {return if tape.hold {last.value} else {0f64};}
    let i=key_index(tape,t);
    return sample(t,key_at(tape,i),key_at(tape,i+1),tape.linear&&i+1<n);
}
fn integral_to(tape:Tape,t:f64)->f64 {
    let first=key_at(tape,0);
    let n=length(tape.keys);
    let last=key_at(tape,n-1);
    if t<first.time {return if tape.hold {constant_area(first.time,t,first.value)} else {0f64};}
    if t>last.time {
        return tape.sums.at_or(n-1,0f64)+(if tape.hold {constant_area(last.time,t,last.value)} else {0f64});
    }
    let i=key_index(tape,t);
    return primitive(t,key_at(tape,i),key_at(tape,i+1),tape.linear&&i+1<n,tape.sums.at_or(i,0f64));
}
pub fn integral(tape:Tape,a:f64,b:f64)->f64 {
    let first=key_at(tape,0);
    let n=length(tape.keys);
    let last=key_at(tape,n-1);
    if b<=first.time {return if tape.hold {constant_area(a,b,first.value)} else {0f64};}
    if a>=last.time {return if tape.hold {constant_area(a,b,last.value)} else {0f64};}
    let i=key_index(tape,a);
    if a>=first.time&&i+1<n&&b<=key_at(tape,i+1).time {
        let height=if tape.linear {value_at(tape,midpoint(a,b))} else {key_at(tape,i).value};
        return constant_area(a,b,height);
    }
    return integral_to(tape,b)-integral_to(tape,a);
}
pub fn last_region(matches:List<Bool>)->u32 {
    var index:u32=length(matches);
    var i:u32=0;
    for hit in matches {
        if hit {index=i;}
        i=i+1;
    }
    return index;
}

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

// The two direct methods share work accounting and solution verification.
// Dense input is packed by row. Banded input only stores the three diagonals.
record System {a:List<f64>,lower:List<f64>,upper:List<f64>,b:List<f64>,band:Bool,}
record Options {limit:u32,pivot:f64,absolute:f64,relative:f64,}
record Solve {status:String,x:List<f64>,used:u32,steps:u32,swaps:u32,absolute:f64,signed:f64,row:u32,relative:f64,threshold:f64,}
fn stop(status:String,x:List<f64>,used:u32,steps:u32,swaps:u32)->Solve {
    return Solve{status:status,x:x,used:used,steps:steps,swaps:swaps,absolute:0f64,signed:0f64,row:0,relative:0f64,threshold:0f64};
}
fn product(s:System,x:List<f64>,i:u32)->f64 {
    let n=length(x);
    if s.band {
        let left=if i>0 {s.lower.at_or(i-1,0f64)*x.at_or(i-1,0f64)} else {0f64};
        let right=if i+1<n {s.upper.at_or(i,0f64)*x.at_or(i+1,0f64)} else {0f64};
        return s.a.at_or(i,0f64)*x.at_or(i,0f64)+left+right;
    }
    var sum:f64=0f64;
    var j:u32=0;
    for value in x {
        sum=sum+s.a.at_or(i*n+j,0f64)*value;
        j=j+1;
    }
    return sum;
}

fn verify(s:System,opt:Options,x:List<f64>,used:u32,steps:u32,swaps:u32)->Solve {
    let n=length(x);
    let entries=if s.band {3*n-2} else {n*n};
    let work=used+entries+n;
    if work>opt.limit {return stop("work-limit",x,used,steps,swaps);}
    var absolute:f64=0f64;
    var signed:f64=0f64;
    var row:u32=0;
    var i:u32=0;
    for value in s.b {
        if is_finite(absolute) {
            let delta=value-product(s,x,i);
            let error=m.abs(delta);
            if !is_finite(error)||error>absolute {
                absolute=error;
                row=i;
                signed=delta;
            }
        }
        i=i+1;
    }
    if !is_finite(absolute) {return stop("non-finite",x,work,steps,swaps);}
    let scale=norm(s.b);
    let bound=threshold(opt.absolute,opt.relative,scale);
    let status=if absolute<=bound {"converged"} else {"residual"};
    let ratio=if scale>0f64 {absolute/scale} else {-1f64};
    return Solve{status:status,x:x,used:work,steps:steps,swaps:swaps,absolute:absolute,signed:signed,row:row,
        relative:if is_finite(ratio) {ratio} else {-1f64},threshold:bound};
}
fn indices(b:List<f64>)->List<u32> {return b.map_indexed(fn(i)=>fn(x)=>i);}
fn divisor(scale:f64)->f64 {return if scale==0f64 {1f64} else {scale};}
record Band {d:Buffer<f64>,l:Buffer<f64>,u:Buffer<f64>,rhs:Buffer<f64>,second:Buffer<f64>,bad:Bool,swaps:u32,}
fn scale_band(s:System,rows:List<u32>)->Band {
    let n=length(rows);
    var d:Buffer<f64>=buffer_fill(n,0f64);
    var l:Buffer<f64>=buffer_fill(n,0f64);
    var u:Buffer<f64>=buffer_fill(n,0f64);
    var rhs:Buffer<f64>=buffer_fill(n,0f64);
    var bad:Bool=false;
    for i in rows {
        let diagonal=s.a.at_or(i,0f64);
        let lower=if i>0 {s.lower.at_or(i-1,0f64)} else {0f64};
        let upper=s.upper.at_or(i,0f64);
        let scale=divisor(m.max(m.abs(diagonal),m.max(m.abs(lower),m.abs(upper))));
        let value=s.b.at_or(i,0f64)/scale;
        d=d.set(i,diagonal/scale);
        rhs=rhs.set(i,value);
        l=l.set(i,lower/scale);
        u=u.set(i,upper/scale);
        bad=bad||!is_finite(value);
    }
    return Band{d:d,l:l,u:u,rhs:rhs,second:buffer_fill(n,0f64),bad:bad,swaps:0};
}
fn band_step(v:Band,i:u32,n:u32)->Band {
    let a=v.d.at_or(i,0f64);
    let b=v.l.at_or(i+1,0f64);
    let right=v.u.at_or(i,0f64);
    let next=v.d.at_or(i+1,0f64);
    let current=v.rhs.at_or(i,0f64);
    let following=v.rhs.at_or(i+1,0f64);
    let swap=m.abs(a)<m.abs(b);
    let ratio=if swap {a/b} else {b/a};
    let fill=v.u.at_or(i+1,0f64);
    let diagonal=if swap {v.d.set(i,b).set(i+1,right-ratio*next)} else {v.d.set(i+1,next-ratio*right)};
    let rhs=if swap {v.rhs.set(i+1,current-ratio*following).set(i,following)} else {v.rhs.set(i+1,following-ratio*current)};
    let upper=if swap {v.u.set(i,next)} else {v.u};
    return Band{d:diagonal,l:v.l,rhs:rhs,u:if swap&&i+2<n {upper.set(i+1,-ratio*fill)} else {upper},
        second:if swap&&i+2<n {v.second.set(i,fill)} else {v.second},bad:false,swaps:if swap {v.swaps+1} else {v.swaps}};
}
fn back_band(s:System,opt:Options,rows:List<u32>,v:Band,used:u32)->Solve {
    let n=length(rows);
    var x:Buffer<f64>=buffer_fill(n,0f64);
    var bad:Bool=false;
    for k in rows {
        let i=n-1-k;
        let first=if i+1<n {v.u.at_or(i,0f64)*x.at_or(i+1,0f64)} else {0f64};
        let other=if i+2<n {v.second.at_or(i,0f64)*x.at_or(i+2,0f64)} else {0f64};
        let value=(v.rhs.at_or(i,0f64)-first-other)/v.d.at_or(i,0f64);
        x=x.set(i,value);
        bad=bad||!is_finite(value);
    }
    if bad {return stop("non-finite",[],used,n,v.swaps);}
    return verify(s,opt,x.freeze(),used,n,v.swaps);
}
pub fn banded(s:System,opt:Options)->Solve {
    let n=length(s.b);
    var used:u32=4*n;
    if used>opt.limit {return stop("work-limit",[],0,0,0);}
    let rows=indices(s.b);
    var v:Band=scale_band(s,rows);
    if v.bad {return stop("non-finite",[],used,0,0);}
    var status:String="";
    var steps:u32=0;
    for i in rows {
        if status==""&&i+1<n {
            if used+8>opt.limit {status="work-limit";} else {
                used=used+8;
                if m.max(m.abs(v.d.at_or(i,0f64)),m.abs(v.l.at_or(i+1,0f64)))<=opt.pivot {status="singular";} else {
                    v=band_step(v,i,n);
                    steps=steps+1;
                }
            }
        }
    }
    if status!="" {return stop(status,[],used,steps,v.swaps);}
    if used+3*n>opt.limit {return stop("work-limit",[],used,steps,v.swaps);}
    if m.abs(v.d.at_or(n-1,0f64))<=opt.pivot {return stop("singular",[],used+3*n,steps,v.swaps);}
    return back_band(s,opt,rows,v,used+3*n);
}

// Keep physical rows in place. Partial pivoting changes only their order.
record Dense {a:Buffer<f64>,rhs:Buffer<f64>,order:Buffer<u32>,bad:Bool,swaps:u32,}
fn scale_dense(s:System,rows:List<u32>)->Dense {
    let n=length(rows);
    var a:Buffer<f64>=buffer_fill(n*n,0f64);
    var rhs:Buffer<f64>=buffer_fill(n,0f64);
    var bad:Bool=false;
    for i in rows {
        var peak:f64=0f64;
        for j in rows {peak=m.max(peak,m.abs(s.a.at_or(i*n+j,0f64)));}
        let scale=divisor(peak);
        let value=s.b.at_or(i,0f64)/scale;
        rhs=rhs.set(i,value);
        bad=bad||!is_finite(value);
        for j in rows {a=a.set(i*n+j,s.a.at_or(i*n+j,0f64)/scale);}
    }
    return Dense{a:a,rhs:rhs,order:buffer(rows),bad:bad,swaps:0};
}
fn eliminate(v:Dense,rows:List<u32>,k:u32,tolerance:f64)->Dense {
    let n=length(rows);
    var p:u32=k;
    for i in rows {
        if i>k&&m.abs(v.a.at_or(v.order.at_or(i,0)*n+k,0f64))>m.abs(v.a.at_or(v.order.at_or(p,0)*n+k,0f64)) {p=i;}
    }
    if m.abs(v.a.at_or(v.order.at_or(p,0)*n+k,0f64))<=tolerance {
        return Dense{a:v.a,rhs:v.rhs,order:v.order,bad:true,swaps:v.swaps};
    }
    return update_dense(v,rows,k,p);
}
fn update_dense(v:Dense,rows:List<u32>,k:u32,p:u32)->Dense {
    let n=length(rows);
    let top=v.order.at_or(p,0);
    let old=v.order.at_or(k,0);
    let order=if p==k {v.order} else {v.order.set(k,top).set(p,old)};
    var a:Buffer<f64>=v.a;
    var rhs:Buffer<f64>=v.rhs;
    let pivot=a.at_or(top*n+k,0f64);
    let value=rhs.at_or(top,0f64);
    for i in rows {
        if i>k {
            let row=order.at_or(i,0);
            let ratio=a.at_or(row*n+k,0f64)/pivot;
            for j in rows {
                if j>k {
                    let next=a.at_or(row*n+j,0f64)-ratio*a.at_or(top*n+j,0f64);
                    a=a.set(row*n+j,next);
                }
            }
            let next_rhs=rhs.at_or(row,0f64)-ratio*value;
            rhs=rhs.set(row,next_rhs);
        }
    }
    return Dense{a:a,rhs:rhs,order:order,bad:false,swaps:if k==p {v.swaps} else {v.swaps+1}};
}
fn back_dense(s:System,opt:Options,rows:List<u32>,v:Dense,used:u32)->Solve {
    let n=length(rows);
    var x:Buffer<f64>=buffer_fill(n,0f64);
    var bad:Bool=false;
    for k in rows {
        let i=n-1-k;
        let row=v.order.at_or(i,0);
        var next:f64=v.rhs.at_or(row,0f64);
        for j in rows {
            if j>i {next=next-v.a.at_or(row*n+j,0f64)*x.at_or(j,0f64);}
        }
        let value=next/v.a.at_or(row*n+i,0f64);
        x=x.set(i,value);
        bad=bad||!is_finite(value);
    }
    if bad {return stop("non-finite",[],used,n,v.swaps);}
    return verify(s,opt,x.freeze(),used,n,v.swaps);
}
pub fn dense(s:System,opt:Options)->Solve {
    let n=length(s.b);
    var used:u32=n*(n+1);
    if used>opt.limit {return stop("work-limit",[],0,0,0);}
    let rows=indices(s.b);
    var v:Dense=scale_dense(s,rows);
    if v.bad {return stop("non-finite",[],used,0,0);}
    var status:String="";
    var steps:u32=0;
    for k in rows {
        if status=="" {
            let cost=(n-k)*(n-k);
            if used+cost>opt.limit {status="work-limit";} else {
                used=used+cost;
                v=eliminate(v,rows,k,opt.pivot);
                if v.bad {status="singular";} else {
                    steps=steps+1;
                }
            }
        }
    }
    if status!="" {return stop(status,[],used,steps,v.swaps);}
    let work=used+wrapping_shr(n*(n+1),1);
    if work>opt.limit {return stop("work-limit",[],used,steps,v.swaps);}
    return back_dense(s,opt,rows,v,work);
}

pub fn structural(fatigue:Bool,a:f64,b:f64,c:f64)->Bool {
    if fatigue {return inside(a,1e-6f64,1e12f64)&&inside(b,1e-4f64,1e12f64)&&inside(c,1f64,12f64);}
    return inside(a,1e-6f64,1e12f64)&&inside(b,0f64,1e4f64)&&inside(c,0f64,4f64);
}
pub fn stamp(time:f64,delivery:f64,sample:f64,fraction:f64)->Bool {
    return nonnegative(time)&&is_finite(delivery)&&delivery>=time&&inside(sample,0f64,9007199254740991f64)
        &&sample==floor(sample)&&inside(fraction,0f64,1f64);
}

// Intersect the sound ray with liquid volumes, then sample each nonempty
// interval once. Half-open boxes assign shared boundaries deterministically.
record Liquid {lo:r.Point,hi:r.Point,}
record Span {start:f64,end:f64,}
record Part {meters:f64,medium:String,}
record Piece {meters:f64,at:r.Point,water:Bool,}
fn crossing(box:Liquid,a:r.Point,b:r.Point)->Span {
    var enter:f64=0f64;
    var exit:f64=1f64;
    for k in 0..3 {
        let x=coordinate(a,k);
        let span=coordinate(b,k)-x;
        let lo=coordinate(box.lo,k);
        let hi=coordinate(box.hi,k);
        if span==0f64 {
            if x<lo||x>=hi {exit=0f64;}
        } else {
            let p=(lo-x)/span;
            let q=(hi-x)/span;
            enter=m.max(enter,m.min(p,q));
            exit=m.min(exit,m.max(p,q));
        }
    }
    return Span{start:enter,end:exit};
}
pub fn submerged(at:r.Point,height:f64,liquids:List<Liquid>)->Bool {
    var wet:Bool=at.y<height;
    for box in liquids {
        wet=wet||(contains(at.x,box.lo.x,box.hi.x)&&contains(at.y,box.lo.y,box.hi.y)&&contains(at.z,box.lo.z,box.hi.z));
    }
    return wet;
}
pub fn distance(a:r.Point,b:r.Point,scale:f64)->f64 {return magnitude(r.sub(a,b))*scale;}
fn split(a:r.Point,b:r.Point,height:f64)->f64 {return clamp((height-a.y)/(b.y-a.y),1f64);}
fn medium(wet:Bool)->String {return if wet {"water"} else {"air"};}
pub fn direct_parts(a:r.Point,b:r.Point,height:f64,scale:f64)->List<Part> {
    let meters=distance(a,b,scale);
    let left=a.y<height;
    let right=b.y<height;
    if left==right {return [Part{meters:meters,medium:medium(left)}];}
    let t=split(a,b,height);
    return [Part{meters:meters*t,medium:medium(left)},Part{meters:meters*(1f64-t),medium:medium(right)}];
}
fn ray_cuts(a:r.Point,b:r.Point,height:f64,liquids:List<Liquid>,steps:f64)->List<f64> {
    var cuts:Buffer<u64>=Buffer.empty();
    cuts=cuts.push(f64_bits(0f64)).push(f64_bits(1f64));
    if (a.y<height)!=(b.y<height) {cuts=cuts.push(f64_bits(split(a,b,height)));}
    for box in liquids {
        let hit=crossing(box,a,b);
        if hit.start<hit.end {cuts=cuts.push(f64_bits(hit.start)).push(f64_bits(hit.end));}
    }
    for i in 1..24 {
        let index=f64_from_u32(i);
        if index<steps {cuts=cuts.push(f64_bits(index/steps));}
    }
    return cuts.freeze().sort().map(fn(bits)=>f64_from_bits(bits));
}
pub fn pieces(a:r.Point,b:r.Point,height:f64,scale:f64,liquids:List<Liquid>,sample:Bool,step:f64)->List<Piece> {
    let meters=distance(a,b,scale);
    let steps=if sample {m.min(24f64,m.max(1f64,-floor(-meters/step)))} else {1f64};
    let cuts=ray_cuts(a,b,height,liquids,steps);
    var result:Buffer<Piece>=Buffer.empty();
    var last:f64=0f64;
    for t in cuts {
        let width=t-last;
        if width>0f64 {
            let at=r.add(a,r.scale(r.sub(b,a),(t+last)*0.5f64));
            result=result.push(Piece{meters:width*meters,at:at,water:submerged(at,height,liquids)});
        }
        last=t;
    }
    return result.freeze();
}
pub fn combine(parts:List<Part>)->List<Part> {
    var result:Buffer<Part>=Buffer.empty();
    var last:String="";
    var meters:f64=0f64;
    var first:Bool=true;
    for p in parts {
        if !first&&p.medium!=last {
            result=result.push(Part{meters:meters,medium:last});
            meters=0f64;
        }
        first=false;
        meters=meters+p.meters;
        last=p.medium;
    }
    if !first {result=result.push(Part{meters:meters,medium:last});}
    return result.freeze();
}
record Profile {meters:f64,speed:f64,loss:r.Point,boundary:r.Point,change:Bool,}
record Transfer {meters:f64,seconds:f64,loss:r.Point,}
pub fn transfer(parts:List<Profile>)->Transfer {
    var meters:f64=0f64;
    var seconds:f64=0f64;
    var loss:r.Point=r.zero();
    var before:r.Point=r.zero();
    for p in parts {
        meters=meters+p.meters;
        seconds=seconds+p.meters/p.speed;
        let boundary=if p.change {r.add(before,p.boundary)} else {r.zero()};
        loss=r.add(loss,r.add(r.scale(p.loss,p.meters),boundary));
        before=p.boundary;
    }
    return Transfer{meters:meters,seconds:seconds,loss:loss};
}
pub fn portal_parts(first:String,second:String,meters:f64)->List<Part> {
    if first==second {return [Part{medium:first,meters:meters}];}
    return [Part{medium:first,meters:meters*0.5f64},Part{medium:second,meters:meters*0.5f64}];
}
pub fn aperture(open:f64,closed:f64,openDb:f64,closedDb:f64,fraction:f64)->f64 {
    if fraction==1f64 {return openDb;}
    if fraction==0f64 {return closedDb;}
    return -20f64*m.log10(closed+(open-closed)*fraction);
}
pub fn losses(base:r.Point,extra:r.Point)->r.Point {return r.add(base,extra);}
pub fn score(total:f64,loss:f64,meters:f64,penalty:f64)->f64 {return total+(loss+meters*penalty);}
pub fn dry_score(total:f64,a:r.Point,b:r.Point,scale:f64,loss:f64,penalty:f64)->f64 {
    return total+distance(a,b,scale)*(loss+penalty);
}
pub fn nearest(scores:List<f64>,done:List<Bool>)->u32 {
    var index:u32=length(scores);
    var best:f64=f64_from_bits(9218868437227405312);
    var i:u32=0;
    for value in scores {
        if !done.at_or(i,true)&&value<best {index=i;best=value;}
        i=i+1;
    }
    return index;
}
pub fn totals(meters:f64,seconds:f64,loss:r.Point,index:f64,next:List<f64>)->List<f64> {
    return [meters+next.at_or(0,0f64),seconds+next.at_or(1,0f64),loss.x+next.at_or(2,0f64),
        loss.y+next.at_or(3,0f64),loss.z+next.at_or(4,0f64),next.at_or(5,index)];
}

// Committed event IDs are decimal tick.sequence pairs. Leading zeroes are
// significant for identity, while causal ordering compares numeric values.
record EventId {valid:Bool,tick:f64,sequence:f64,}
pub fn parse_event(key:String)->EventId {
    let n=string_byte_len(key);
    var tick:f64=0f64;
    var sequence:f64=0f64;
    var dot:u32=0;
    var valid:Bool=n>=3&&n<=13;
    for i in 0..13 {
        if i<n {
            let ch=string_byte_at(key,i).fold(fn(x)=>x,fn(unit)=>0);
            if ch==46 {
                valid=valid&&dot==0&&i>0&&i<=8;
                dot=i;
            } else {
                valid=valid&&ch>=48&&ch<=57;
                let value=f64_from_u32(ch)-48f64;
                if dot==0 {tick=tick*10f64+value;} else {sequence=sequence*10f64+value;}
            }
        }
    }
    return EventId{valid:valid&&dot>0&&n>dot+1&&n<=dot+5,tick:tick,sequence:sequence};
}
pub fn branch(starts:List<f64>,tick:f64)->u32 {
    var index:u32=length(starts);
    var i:u32=0;
    for start in starts {
        if start<=tick {index=i;}
        i=i+1;
    }
    return index;
}
record Lineage {valid:Bool,replace:Bool,next:f64,}
pub fn lineage(starts:List<f64>,tick:f64)->Lineage {
    let next=tick+1f64;
    var valid:Bool=length(starts)>0;
    var previous:f64=-1f64;
    for start in starts {
        valid=valid&&start<=next&&(if previous<0f64 {start==0f64} else {start>previous});
        previous=start;
    }
    return Lineage{valid:valid,replace:previous==next,next:next};
}
pub fn causes(keys:List<String>,local:String)->List<String> {
    let target=parse_event(local);
    var out:Buffer<String>=Buffer.empty();
    for key in keys {
        let source=parse_event(key);
        if target.valid&&source.valid&&(source.tick<target.tick||(source.tick==target.tick&&source.sequence<target.sequence)) {
            out=out.push(key);
        }
    }
    return out.freeze();
}

record Subject {role:String,kind:String,id:String,}
pub fn subjects(rows:List<Subject>)->List<Subject> {
    var out:Buffer<Subject>=Buffer.empty();
    var i:u32=0;
    for row in rows {
        var duplicate:Bool=false;
        var j:u32=0;
        for other in rows {
            if j<i&&row.role==other.role&&row.kind==other.kind&&row.id==other.id {duplicate=true;}
            j=j+1;
        }
        if !duplicate {out=out.push(row);}
        i=i+1;
    }
    return out.freeze();
}

// Agent component pages. Packed vector columns use a stride of three.
record Slot {p:u32,i:u32,}
record NamedSlot {id:String,p:u32,i:u32,}
pub fn population(pages:u32,last:u32)->u32 {
    if pages==0 {return 0;}
    return (pages-1)*128+last;
}
pub fn slot(n:u32)->Slot {return Slot{p:wrapping_shr(n,7),i:n & 127};}
pub fn column_at(i:u32)->u32 {return i*3;}
pub fn task_index(code:f64)->f64 {return code-1f64;}
pub fn agent_rest(goal:List<f64>,position:List<f64>,velocity:List<f64>)->Bool {
    var matches:Bool=true;
    var i:u32=0;
    for x in goal {
        matches=matches&&i<length(position)&&x==position.at_or(i,0f64)&&velocity.at_or(i,1f64)==0f64;
        i=i+1;
    }
    return matches;
}
pub fn agent_header(serial:f64,pages:u32,capacity:f64)->Bool {
    return nonnegative(serial)&&serial<=9007199254740991f64&&serial==floor(serial)&&f64_from_u32(pages)<=-floor(-capacity/128f64);
}
pub fn agent_page(n:u32,last:Bool,sizes:List<u32>)->Bool {
    return n>0&&n<=128&&(last||n==128)&&sizes.at_or(0,0)==n&&sizes.at_or(1,0)==3*n&&
        sizes.at_or(2,0)==3*n&&sizes.at_or(3,0)==n&&sizes.at_or(4,0)==n;
}
pub fn agent_identity(generation:f64,serial:f64,task:f64,tasks:f64)->Bool {
    return generation>0f64&&generation<=serial&&generation==floor(generation)&&task>=0f64&&task<=tasks&&task==floor(task);
}
pub fn generation(serial:f64)->f64 {return serial+1f64;}
pub fn next_serial(serial:f64,value:f64)->f64 {return m.max(serial,value);}
pub fn index_page(ids:List<String>)->List<NamedSlot> {
    return ids.map_indexed(fn(i)=>fn(name)=>NamedSlot{id:name,i:i,p:0});
}
pub fn lookup_page(hits:List<u32>)->Slot {
    var p:u32=length(hits);
    var i:u32=0;
    var k:u32=0;
    for hit in hits {
        if p==length(hits)&&hit>0 {p=k;i=hit-1;}
        k=k+1;
    }
    return Slot{p:p,i:i};
}
fn byte_at(s:String,i:u32)->u32 {return string_byte_at(s,i).fold(fn(x)=>x,fn(unit)=>0);}
fn first_diff(a:String,b:String,i:u32)->Bool {
    return i>=string_byte_len(a)||i>=string_byte_len(b)||byte_at(a,i)!=byte_at(b,i);
}
fn before_name(a:String,b:String)->Bool {
    let start:u32=0;
    let i=repeat_until(string_byte_len(a),start,fn(k)=>first_diff(a,b,k),fn(k)=>fn(v)=>v+1);
    if i==string_byte_len(a) {return true;}
    return i<string_byte_len(b)&&byte_at(a,i)<byte_at(b,i);
}
// Stable bottom-up merge, preserving page/slot identity on equal names.
fn merge_pass(rows:List<NamedSlot>,span:u32)->List<NamedSlot> {
    let n=length(rows);
    let blank=NamedSlot{id:"",p:0,i:0};
    var out:Buffer<NamedSlot>=Buffer.empty();
    var start:u32=0;
    var left:u32=0;
    var right:u32=span;
    var cursor:u32=0;
    for unused in rows {
        let a=rows.at_or(left,blank);
        let b=rows.at_or(right,blank);
        if left<start+span&&(right>=n||right>=start+span*2||before_name(a.id,b.id)) {
            out=out.push(a);
            left=left+1;
        } else {
            out=out.push(b);
            right=right+1;
        }
        cursor=cursor+1;
        if cursor==start+span*2 {
            start=cursor;
            left=start;
            right=start+span;
        }
    }
    return out.freeze();
}
pub fn agent_order(pages:List<List<String>>)->List<NamedSlot> {
    var items:Buffer<NamedSlot>=Buffer.empty();
    var p:u32=0;
    for ids in pages {
        var i:u32=0;
        for id in ids {
            items=items.push(NamedSlot{id:id,p:p,i:i});
            i=i+1;
        }
        p=p+1;
    }
    var rows:List<NamedSlot>=items.freeze();
    var span:u32=1;
    for step in 0..31 {
        if span<length(rows) {
            rows=merge_pass(rows,span);
            span=span*2;
        }
    }
    return rows;
}
pub fn same_vector(a:r.Point,b:r.Point)->Bool {return a.x==b.x&&a.y==b.y&&a.z==b.z;}
pub fn runnable(active:Bool,paused:f64,queued:f64)->Bool {return active||paused>0f64||queued>0f64;}

// Normalized JSON pointer components. Only the two RFC 6901 escapes
// are legal and decoding is single-pass (e.g. ~01 means the text ~1).
record Token {valid:Bool,value:String,}
fn decode_token(parts:List<String>)->Token {
    var value:String="";
    var valid:Bool=true;
    var first:Bool=true;
    for part in parts {
        if first {value=part;} else {
            let code=byte_at(part,0);
            valid=valid&&(code==48||code==49);
            let suffix=string_slice(part,1,string_byte_len(part)).fold(fn(s)=>s,fn(unit)=>"");
            let decoded=if code==49 {"/"} else {"~"};
            value=string_concat(value,string_concat(decoded,suffix));
        }
        first=false;
    }
    return Token{valid:valid,value:value};
}
pub fn pointer(parts:List<List<String>>)->List<Token> {return parts.map(fn(row)=>decode_token(row));}
pub fn selector_length(size:u32)->Bool {return size>0&&size<=64;}
pub fn endpoint(parts:List<String>)->Bool {
    return length(parts)==2&&identifier(parts.at_or(0,""))&&identifier(parts.at_or(1,""));
}
pub fn path_key(key:String)->Bool {return key!="__proto__"&&key!="prototype"&&key!="constructor";}
pub fn child_path(path:String,key:String,array:Bool)->String {
    if array {return string_concat(path,string_concat("[",string_concat(key,"]")));}
    return string_concat(path,string_concat(".",key));
}
pub fn comparable(left:Bool,right:Bool,same_shape:Bool,keys:u32,other:u32)->Bool {
    return left&&right&&same_shape&&keys==other;
}

// Causal checkpoints use canonical decimal IDs without leading zeroes.
record Ref {tick:f64,ordinal:f64,valid:Bool,}
fn reference(s:String)->Ref {
    let n=string_byte_len(s);
    var valid:Bool=n>=5&&n<=18&&byte_at(s,0)==99&&byte_at(s,1)==46;
    var dot:u32=0;
    var tick:f64=0f64;
    var ordinal:f64=0f64;
    for i in 2..18 {
        if i<n {
            let ch=byte_at(s,i);
            if ch==46 {
                valid=valid&&dot==0&&i>=3&&i<=10;
                dot=i;
            } else {
                valid=valid&&ch>=48&&ch<=57;
                let value=f64_from_u32(ch)-48f64;
                if dot==0 {tick=tick*10f64+value;} else {ordinal=ordinal*10f64+value;}
            }
        }
    }
    let canonical=(dot==3||byte_at(s,2)!=48)&&(n==dot+2||byte_at(s,dot+1)!=48);
    return Ref{tick:tick,ordinal:ordinal,valid:valid&&canonical&&dot>0&&n>dot+1&&n<=dot+8};
}
pub fn valid_reference(s:String)->Bool {return s=="omitted"||reference(s).valid;}
pub fn saved(s:String,tick:f64)->Bool {
    if s=="omitted" {return true;}
    let ref=reference(s);
    return ref.valid&&ref.tick<tick+1f64;
}
fn prior(s:String,b:Ref)->Bool {
    if s=="omitted" {return true;}
    let a=reference(s);
    return a.valid&&(a.tick<b.tick||(a.tick==b.tick&&a.ordinal<b.ordinal));
}
pub fn valid_node(key:String,tick:f64,now:f64,previous:String,parents:List<String>)->Bool {
    let ref=reference(key);
    var valid:Bool=ref.valid&&ref.tick==tick&&tick<now+1f64&&(previous==""||prior(previous,ref))&&length(parents)<=64;
    for p in parents {valid=valid&&prior(p,ref);}
    return valid;
}
pub fn retention_limit(n:f64)->Bool {return inside(n,1f64,20000f64)&&floor(n)==n;}
pub fn refs(keys:List<String>)->List<String> {
    if length(keys)<=64 {return keys;}
    var count:u32=0;
    var out:Buffer<String>=Buffer.empty();
    for key in keys {
        if key!="omitted"&&count<63 {
            out=out.push(key);
            count=count+1;
        }
    }
    return out.push("omitted").freeze();
}
pub fn earlier_refs(tick:f64,ordinal:f64,parents:List<String>)->Bool {
    let current=Ref{valid:true,tick:tick,ordinal:ordinal};
    var valid:Bool=true;
    for p in parents {valid=valid&&prior(p,current);}
    return valid;
}
record Retention {start:u32,dropped:f64,}
pub fn retention(limit:u32,old:u32,added:u32,dropped:f64)->Retention {
    let start=if added>limit {rem_or(added,limit,0)} else {0};
    let count=f64_from_u32(old+added);
    return Retention{start:start,dropped:dropped+f64_from_u32(old)+f64_from_u32(added)-m.min(f64_from_u32(limit),count)};
}
pub fn ring_index(index:u32,limit:u32)->u32 {return rem_or(index,limit,0);}
pub fn trace_limits(at:f64,tick:f64,depth:f64,budget:f64)->Bool {
    return inside(at,0f64,tick)&&inside(depth,0f64,256f64)&&inside(budget,1f64,2000f64);
}
record CauseNode {present:Bool,omitted:Bool,parents:List<u32>,}
record Visit {key:u32,depth:u32,child:u32,}
record Edge {effect:u32,cause:u32,}
record Gap {key:u32,reason:String,}
record Walk {nodes:List<u32>,edges:List<Edge>,gaps:List<Gap>,}
record Search {queue:Buffer<Visit>,size:u32,cursor:u32,seen:Buffer<Bool>,count:u32,
    nodes:Buffer<u32>,edges:Buffer<Edge>,gaps:Buffer<Gap>,}
fn reason(node:CauseNode,depth:u32,count:u32,maxDepth:f64,limit:f64)->String {
    if node.omitted {return "fan-in";}
    if !node.present {return "retention";}
    if f64_from_u32(depth)>maxDepth {return "depth";}
    if f64_from_u32(count)>=limit {return "node-budget";}
    return "";
}
fn expand(s:Search,graph:List<CauseNode>,depth:f64,limit:f64)->Search {
    let item=s.queue.at_or(s.cursor,Visit{key:0,depth:0,child:0});
    let node=graph.at_or(item.key,CauseNode{present:false,omitted:false,parents:[]});
    var edges:Buffer<Edge>=s.edges;
    if item.child<length(graph) {edges=edges.push(Edge{effect:item.child,cause:item.key});}
    var seen:Buffer<Bool>=s.seen;
    var queue:Buffer<Visit>=s.queue;
    var gaps:Buffer<Gap>=s.gaps;
    var nodes:Buffer<u32>=s.nodes;
    var count:u32=s.count;
    var size:u32=s.size;
    if !seen.at_or(item.key,false) {
        let gap=reason(node,item.depth,count,depth,limit);
        if gap!="" {gaps=gaps.push(Gap{key:item.key,reason:gap});} else {
            seen=seen.set(item.key,true);
            nodes=nodes.push(item.key);
            count=count+1;
            for parent in node.parents {
                queue=queue.push(Visit{key:parent,depth:item.depth+1,child:item.key});
                size=size+1;
            }
        }
    }
    return Search{queue:queue,size:size,cursor:s.cursor+1,seen:seen,count:count,nodes:nodes,edges:edges,gaps:gaps};
}
pub fn walk(graph:List<CauseNode>,roots:List<u32>,depth:f64,limit:f64)->Walk {
    let initial=roots.map(fn(key)=>Visit{key:key,depth:0,child:length(graph)});
    let start=Search{queue:buffer(initial),size:length(roots),cursor:0,seen:buffer_fill(length(graph),false),count:0,
        nodes:Buffer.empty(),edges:Buffer.empty(),gaps:Buffer.empty()};
    var bound:u32=length(roots);
    for node in graph {bound=bound+length(node.parents);}
    let end=repeat_until(bound,start,fn(s)=>s.cursor==s.size,fn(i)=>fn(s)=>expand(s,graph,depth,limit));
    return Walk{nodes:end.nodes.freeze(),edges:end.edges.freeze(),gaps:end.gaps.freeze()};
}

pub fn output_basis(previous:Bool,attached:Bool,event:Bool,sum:Bool,carries:Bool,same:Bool,retained:Bool)->String {
    if attached {return "decision";}
    if previous&&!((event||sum)&&carries)&&same {return if retained {"reuse"} else {"held"};}
    return "observed-inputs";
}
pub fn buffered(mode:String)->Bool {return mode=="events"||mode=="sum";}
pub fn trace_match(time:f64,at:f64,system:Bool,entity:Bool,selector:Bool)->Bool {
    return time<=at&&system&&entity&&selector;
}
pub fn trace_root(matches:List<Bool>)->u32 {return last_region(matches);}
pub fn delay_refs(buffered:Bool,equal:Bool)->String {
    if buffered {return "buffered";}
    return if equal {"output"} else {"default"};
}

// Forecast drawing commands are emitted in track-major order. Path ends
// reference the original sample objects, while diamonds own their vertices.
record TrackPoint {present:Bool,at:r.Point,}
record Ghost {line:Bool,index:u32,points:List<r.Point>,color:String,}
record Window {last:u32,start:u32,}
pub fn forecast_window(ticks:List<f64>,tick:f64,ghosts:u32)->Window {
    let last=branch(ticks,tick);
    return Window{last:last,start:if ghosts<last {last-ghosts} else {0}};
}
fn diamond(at:r.Point,radius:f64)->List<r.Point> {
    return [r.point(at.x-radius,at.y,at.z),r.point(at.x,at.y,at.z+radius),
        r.point(at.x+radius,at.y,at.z),r.point(at.x,at.y,at.z-radius)];
}
pub fn arrow_color(hex:String)->String {return string_concat(hex,"d6");}
pub fn ghosts(track:List<TrackPoint>,radius:f64,color:String)->List<Ghost> {
    var out:Buffer<Ghost>=Buffer.empty();
    var i:u32=0;
    var prior:TrackPoint=TrackPoint{present:false,at:r.zero()};
    for row in track {
        if i>0&&row.present {
            let moved=prior.present&&magnitude(r.sub(prior.at,row.at))>0.001f64;
            let last=i+1==length(track);
            if moved {
                out=out.push(Ghost{line:true,index:i,points:[],color:string_concat(color,"80")});
            }
            if !prior.present||moved||last {
                let size=if last {radius*1.18f64} else {radius};
                let alpha=if last {"ff"} else {"a6"};
                out=out.push(Ghost{line:false,index:i,points:diamond(row.at,size),color:string_concat(color,alpha)});
            }
        }
        prior=row;
        i=i+1;
    }
    return out.freeze();
}
pub fn world_marker(p:r.Point,radius:f64)->List<List<r.Point>> {
    let size=radius*1.55f64;
    let offset=size*0.38f64;
    return [diamond(p,size),[r.point(p.x-offset,p.y,p.z),r.point(p.x+offset,p.y,p.z)],
        [r.point(p.x,p.y,p.z-offset),r.point(p.x,p.y,p.z+offset)]];
}
pub fn pixel_marker(x:f64,y:f64)->List<List<f64>> {
    var out:Buffer<List<f64>>=Buffer.empty();
    for i in 0..2 {
        for j in 0..2 {
            let a=x+(if i==0 {-4f64} else {2f64});
            let b=y+(if j==0 {-4f64} else {2f64});
            out=out.push([a,b,3f64,1f64]);
            out=out.push([a+(if i==1 {2f64} else {0f64}),y+(if j==0 {-4f64} else {0f64}),1f64,3f64]);
        }
    }
    return out.freeze();
}

record Marker {animation:Bool,time:f64,}
record MarkerResult {index:u32,at:f64,}
pub fn markers(rows:List<Marker>,offset:f64)->List<MarkerResult> {
    var out:Buffer<MarkerResult>=Buffer.empty();
    var index:u32=0;
    for row in rows {
        if row.animation {out=out.push(MarkerResult{index:index,at:row.time+offset});}
        index=index+1;
    }
    return out.freeze();
}
record Effect {matches:Bool,amount:f64,}
pub fn visible(rows:List<Effect>)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    var index:u32=0;
    for row in rows {
        if row.matches&&row.amount>0f64 {out=out.push(index);}
        index=index+1;
    }
    return out.freeze();
}
pub fn species_counts(keys:u32,slots:List<u32>)->List<f64> {
    var counts:Buffer<f64>=buffer_fill(keys,0f64);
    for key in slots {
        let current=counts.at_or(key,0f64);
        counts=counts.set(key,current+1f64);
    }
    return counts.freeze();
}

// The plan stores indices for arrows and trails so callers retain the
// source point identities when the adapter materializes drawing commands.
record BranchFrame {arrows:u32,tracks:List<List<TrackPoint>>,color:String,}
record Draw {kind:String,branch:u32,row:u32,index:u32,points:List<r.Point>,rect:List<f64>,color:String,width:f64,}
record First {enabled:Bool,tick:f64,located:Bool,at:r.Point,pixel:Bool,x:f64,y:f64,color:String,}
fn append_branch(out:Buffer<Draw>,frame:BranchFrame,branch:u32,radius:f64)->Buffer<Draw> {
    let tint=arrow_color(frame.color);
    var plan:Buffer<Draw>=repeat_until(frame.arrows,out,fn(v)=>false,fn(i)=>fn(v)=>v.push(
        Draw{kind:"arrow",branch:branch,row:i,index:0,points:[],rect:[],color:tint,width:1f64}));
    var row:u32=0;
    for track in frame.tracks {
        for item in ghosts(track,radius,frame.color) {
            let kind=if item.line {"trail"} else {"diamond"};
            plan=plan.push(Draw{kind:kind,branch:branch,row:row,index:item.index,points:item.points,
                rect:[],color:item.color,width:1f64});
        }
        row=row+1;
    }
    return plan;
}
pub fn commands(frames:List<BranchFrame>,first:First,tick:f64,radius:f64)->List<Draw> {
    var out:Buffer<Draw>=Buffer.empty();
    var branch:u32=0;
    for frame in frames {
        out=append_branch(out,frame,branch,radius);
        branch=branch+1;
    }
    if first.enabled&&first.tick<=tick {
        if first.located {
            var closed:Bool=true;
            for points in world_marker(first.at,radius) {
                out=out.push(Draw{kind:if closed {"diamond"} else {"path"},branch:0,row:0,index:0,
                    points:points,rect:[],color:first.color,width:if closed {1.35f64} else {1f64}});
                closed=false;
            }
        } else {
            if first.pixel {
                for rect in pixel_marker(first.x,first.y) {
                    out=out.push(Draw{kind:"rect",branch:0,row:0,index:0,points:[],rect:rect,color:first.color,width:1f64});
                }
            }
        }
    }
    return out.freeze();
}
