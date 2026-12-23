module StudioSkyParticles;
import "splats_fields.ink" as s;
import "rig.ink" as r;
import "js_math.ink" as m;
import "js_number.ink" as n;

pub fn hash(label:List<f64>)->f64 {
    var h:u32=2166136261;
    for code in label {h=word_narrow_u64_to_u32(word_widen_u32_to_u64(h^n.uint32(code))*16777619);}
    return f64_from_u32(h);
}
pub fn capacity(rate:f64,life:f64)->f64 {return ceil(rate*life)+1f64;}
pub fn step(size:f64,growth:f64)->f64 {return m.max(0.012f64,m.min(size,size*growth)*0.44f64);}
pub fn packed(red:f64,green:f64,blue:f64)->f64 {return blue*65536f64+green*256f64+red;}
pub fn window(start:f64,end:f64,rate:f64,life:f64,time:f64)->s.Window {
    return s.window(start,m.min(end,time),rate,life,time);
}
record Spawn {seed:u32,serial:f64,birth:f64,age:f64,phase:f64,alpha:f64,}
record Clock {start:f64,rate:f64,short:f64,long:f64,seed:f64,fadeIn:f64,fadeOut:f64,}
fn spawn(clock:Clock,serial:f64,time:f64)->Spawn {
    let seed=seedFor(clock.seed,serial);
    let b=s.particle(clock.start,clock.rate,serial,time,clock.short,clock.long,s.draw(seed,0));
    let a=if b.active {s.alpha(1f64,b.phase,clock.fadeIn,clock.fadeOut)} else {0f64};
    return Spawn{seed:seed,serial:serial,birth:b.birth,age:b.age,phase:b.phase,alpha:a};
}
fn length3(v:r.Point)->f64 {return m.hypot_all([v.x,v.y,v.z]);}
fn unit(v:r.Point)->r.Point {
    let len=length3(v);
    return r.point(v.x/len,v.y/len,v.z/len);
}
fn angle(u:f64)->f64 {return u*3.141592653589793f64*2f64;}
pub fn origin(seed:u32,p:r.Point,axis:r.Point,radius:f64)->r.Point {
    if radius==0f64 {return p;}
    let up=if m.abs(axis.y)>0.9f64 {r.point(1f64,0f64,0f64)} else {r.point(0f64,1f64,0f64)};
    let u=unit(r.cross(axis,up));
    let v=r.cross(axis,u);
    let a=angle(s.draw(seed,1));
    let distance=sqrt(s.draw(seed,2))*radius;
    return r.add(p,r.scale(r.add(r.scale(u,m.cos(a)),r.scale(v,m.sin(a))),distance));
}
record Motion {speed:f64,spread:f64,sourceRadius:f64,wind:f64,drift:r.Point,gravity:r.Point,size:f64,growth:f64,}
record Puff {p:r.Point,radius:f64,alpha:f64,direction:r.Point,serial:f64,noise:f64,}
fn position(x:f64,v:f64,g:f64,t:f64)->f64 {return x+v*t+0.5f64*g*t*t;}
pub fn puff(b:Spawn,o:r.Point,axis:r.Point,motion:Motion,dx:f64,dz:f64)->Puff {
    let i:u32=if motion.sourceRadius>0f64 {3} else {1};
    let u=r.point(s.draw(b.seed,i),s.draw(b.seed,i+1),s.draw(b.seed,i+2));
    let k=motion.spread;
    let v=s.scatter(r.add(r.scale(axis,motion.speed),motion.drift),r.point(k,k,k),u);
    let g=motion.gravity;
    let p=r.point(position(o.x,v.x,g.x,b.age)+motion.wind*dx,position(o.y,v.y,g.y,b.age),position(o.z,v.z,g.z,b.age)+motion.wind*dz);
    let size=motion.size*(0.73f64+0.54f64*s.draw(b.seed,i+3))*(1f64+(motion.growth-1f64)*b.phase);
    return Puff{p:p,radius:size,alpha:b.alpha,direction:r.add(v,r.scale(g,b.age)),serial:b.serial,noise:angle(s.draw(b.seed,i+4))};
}
record Bounds {lo:r.Point,hi:r.Point,}
fn min3(a:r.Point,b:r.Point)->r.Point {return r.point(m.min(a.x,b.x),m.min(a.y,b.y),m.min(a.z,b.z));}
fn max3(a:r.Point,b:r.Point)->r.Point {return r.point(m.max(a.x,b.x),m.max(a.y,b.y),m.max(a.z,b.z));}
pub fn bounds(puffs:List<Puff>)->Bounds {
    let inf=f64_from_bits(9218868437227405312);
    var lo:r.Point=r.point(inf,inf,inf);
    var hi:r.Point=r.point(-inf,-inf,-inf);
    for puff in puffs {
        let size=r.point(puff.radius,puff.radius,puff.radius);
        lo=min3(lo,r.sub(puff.p,size));
        hi=max3(hi,r.add(puff.p,size));
    }
    return Bounds{lo:lo,hi:hi};
}
pub fn density(puffs:List<Puff>,p:r.Point,breakup:f64)->f64 {
    var sum:f64=0f64;
    for puff in puffs {
        let delta=r.sub(p,puff.p);
        let u=delta.x/puff.radius;
        let v=delta.y/puff.radius;
        let w=delta.z/puff.radius;
        let q=u*u+v*v+w*w;
        if q<1f64 {
            let detail=if breakup>0f64 {1f64-breakup*0.52f64*(0.5f64+0.5f64*m.sin(8f64*u+5f64*w+puff.noise)*m.cos(9f64*v-4f64*w+puff.noise))} else {1f64};
            sum=sum+puff.alpha*((1f64-q)*(1f64-q))*detail;
        }
    }
    return sum;
}
record Row {index:f64,serial:f64,data:List<f64>,}
pub fn rows(particles:List<Puff>,first:f64,count:f64,stretch:f64,opacity:f64,color:f64,emissive:Bool)->List<Row> {
    var out:Buffer<Row>=Buffer.empty();
    for puff in particles {
        let d=if length3(puff.direction)>1e-8f64 {unit(puff.direction)} else {r.point(0f64,1f64,0f64)};
        let variance=puff.radius*puff.radius;
        let along=variance*(stretch*stretch-1f64);
        let flag=if emissive {48f64} else {16f64};
        let data=[puff.p.x,puff.p.y,puff.p.z,puff.alpha*opacity,variance+along*d.x*d.x,along*d.x*d.y,along*d.x*d.z,color,
            variance+along*d.y*d.y,along*d.y*d.z,variance+along*d.z*d.z,flag];
        out=out.push(Row{index:first+n.remainder(puff.serial,count),serial:puff.serial,data:data});
    }
    return out.freeze();
}

pub fn progress(time:f64,a:f64,b:f64)->f64 {return (time-a)/(b-a);}
pub fn vectorMix(a:r.Point,b:r.Point,t:f64)->r.Point {return r.add(a,r.scale(r.sub(b,a),t));}
pub fn divide(x:f64,d:f64)->f64 {return x/d;}
pub fn lengthOf(p:r.Point)->f64 {return length3(p);}

// Serial numbers are nonnegative, at most (1e9 - -1e9)*4096. Hash their
// decimal digits in order so seeking needs no string allocation per birth.
fn seedFor(seed:f64,serial:f64)->u32 {
    let prefix="splat-emitter:";
    let base=repeat_until(string_byte_len(prefix),n.uint32(seed),fn(v)=>false,
        fn(i)=>fn(h)=>s.hashStep(h,prefix,i));
    var hash:u32=base;
    var place:f64=10000000000000f64;
    for i in 0..14 {
        if serial>=place||place==1f64 {
            let q=floor(serial/place);
            let code=48+n.uint32(q-floor(q/10f64)*10f64);
            hash=word_narrow_u64_to_u32(word_widen_u32_to_u64(hash^code)*16777619);
        }
        place=place/10f64;
    }
    return if hash==0 {1} else {hash};
}
pub fn births(clock:Clock,end:f64,time:f64,amount:f64)->List<Spawn> {
    let range=window(clock.start,end,clock.rate,clock.long,time);
    if range.last<range.first||amount==0f64 {return [];}
    let serials=buffer_fill(n.uint32(range.last-range.first+1f64),0f64).freeze();
    return serials.map_indexed(fn(i)=>fn(v)=>spawn(clock,range.first+f64_from_u32(i),time)).filter(fn(b)=>b.alpha>0f64);
}
record Entry {volume:Bool,capacity:f64,lifetime:f64,target:String,}
record Plan {count:f64,lifetime:f64,allowed:Bool,media:List<u32>,splats:List<u32>,offsets:List<f64>,targets:List<u32>,}
fn targetOrder(entries:List<Entry>)->List<u32> {
    var targets:Buffer<u32>=Buffer.empty();
    var index:u32=0;
    for e in entries {
        if e.target!="" {
            let slot=repeat_until(index,n.uint32(0f64),fn(i)=>entries.at_or(i,e).target==e.target,fn(j)=>fn(i)=>i+1);
            if slot==index {
                targets=targets.push(index);
            }
        }
        index=index+1;
    }
    return targets.freeze().map(fn(i)=>lastTarget(entries,i));
}
fn lastTarget(entries:List<Entry>,i:u32)->u32 {
    let empty=Entry{target:"",volume:false,lifetime:0f64,capacity:0f64};
    let name=entries.at_or(i,empty).target;
    return repeat_until(length(entries),length(entries)-1,fn(j)=>entries.at_or(j,empty).target==name,fn(k)=>fn(j)=>j-1);
}
pub fn plan(entries:List<Entry>)->Plan {
    var media:Buffer<u32>=Buffer.empty();
    var splats:Buffer<u32>=Buffer.empty();
    var offsets:Buffer<f64>=Buffer.empty();
    var index:u32=0;
    var lifetime:f64=0f64;
    var drops:f64=0f64;
    var volumes:f64=0f64;
    for entry in entries {
        lifetime=m.max(lifetime,entry.lifetime);
        if entry.volume {
            media=media.push(index);
            volumes=volumes+entry.capacity;
        } else {
            offsets=offsets.push(drops);
            splats=splats.push(index);
            drops=drops+entry.capacity;
        }
        index=index+1;
    }
    return Plan{count:drops,lifetime:lifetime,allowed:drops<=8192f64&&volumes<=768f64,media:media.freeze(),splats:splats.freeze(),offsets:offsets.freeze(),targets:targetOrder(entries)};
}
record Pose {p:r.Point,dir:r.Point,}
record Key {time:f64,pose:Pose,}
pub fn interpolate(keys:List<Key>,time:f64)->Pose {
    let empty=Pose{p:r.zero(),dir:r.point(0f64,1f64,0f64)};
    let first=keys.at_or(0,Key{time:0f64,pose:empty});
    let last=keys.at_or(length(keys)-1,first);
    if time<=first.time {return first.pose;}
    if time>=last.time {return last.pose;}
    var lo:u32=0;
    var hi:u32=length(keys)-1;
    for i in 0..11 {
        if hi-lo>1 {
            let mid=wrapping_shr(lo+hi,1);
            if keys.at_or(mid,first).time>time {hi=mid;} else {lo=mid;}
        }
    }
    let a=keys.at_or(lo,first);
    let b=keys.at_or(hi,last);
    let t=progress(time,a.time,b.time);
    let dir=vectorMix(a.pose.dir,b.pose.dir,t);
    return Pose{p:vectorMix(a.pose.p,b.pose.p,t),dir:if length3(dir)<1e-8f64 {a.pose.dir} else {unit(dir)}};
}
