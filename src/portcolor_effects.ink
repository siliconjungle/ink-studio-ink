module StudioArtEffects;
import "portcolor_artraised.ink" as k;
import "js_math.ink" as m;
import "js_number.ink" as n;

pub fn bounded(x:f64,lo:f64,hi:f64,integer:Bool)->Bool {
    return is_finite(x)&&x>=lo&&x<=hi&&(!integer||floor(x)==x);
}
pub fn timing(rate:f64,phase:f64)->k.Shape_phase_0 {return k.Shape_phase_0{rate:rate,phase:phase};}
pub fn tick(rate:f64,phase:f64,time:f64)->f64 {return k.phase(timing(rate,phase),time);}
pub fn shifted(i:f64,offset:f64,count:f64)->f64 {return k.modulo(i+offset,count);}
pub fn rank(value:f64,time:f64,rate:f64,phase:f64,count:f64)->f64 {
    let index=m.min(count-1f64,m.max(0f64,floor(value*count)));
    return shifted(index,tick(rate,phase,time),count);
}
pub fn strength(r:f64,g:f64,b:f64)->f64 {return m.max(m.max(r,g),b);}
pub fn pack(r:u32,g:u32,b:u32)->u32 {return wrapping_shl(r,16)|wrapping_shl(g,8)|b;}
pub fn rgb(color:u32)->List<u32> {return [wrapping_shr(color,16)&255,wrapping_shr(color,8)&255,color&255];}
pub fn push_range(size:u32,capacity:u32,same:Bool,last:f64,time:f64)->List<u32> {
    if size==0||!same||time<last {return [0,0];}
    let end=if last==time {size-1} else {size};
    return if end>=capacity {[1,end]} else {[0,end]};
}
pub fn previous(times:List<f64>,matching:List<Bool>,time:f64)->List<u32> {
    var indices:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for t in times {
        if t<time&&matching.at_or(i,false) {indices=indices.push(i);}
        i=i+1;
    }
    return indices.freeze();
}
pub fn count_slots(slots:List<u32>,prior:List<u32>)->List<u32> {
    var counts:Buffer<u32>=buffer(prior);
    for index in slots {let old=counts.at_or(index,0);counts=counts.set(index,old+1);}
    return counts.freeze();
}
pub fn reflect_index(p:f64,w:f64,h:f64)->f64 {return (h-1f64-floor(p/w))*w+n.remainder(p,w);}
pub fn tint(color:u32,coverage:f64)->List<f64> {
    return [f64_from_u32(wrapping_shr(color,16))/255f64*coverage,
            f64_from_u32(wrapping_shr(color,8)&255)/255f64*coverage,
            f64_from_u32(color&255)/255f64*coverage];
}
pub fn active(amount:f64,threshold:f64,depth:f64)->Bool {return amount>threshold&&is_finite(depth);}
pub fn age(now:f64,then:f64,duration:f64)->f64 {return (now-then)/duration;}
pub fn alpha(old:f64,weight:f64)->f64 {return m.max(old,n.round(m.max(0f64,m.min(1f64,weight))*255f64));}
pub fn feedback(intensity:f64,depth:f64,bias:f64,z:f64,value:f64,age:f64,prior:f64)->f64 {
    let weight=value*(1f64-age);
    return if intensity>0.16f64||depth+bias<z||weight<=prior {0f64} else {weight};
}
pub fn smear(x:f64,y:f64,dx:f64,dy:f64,reach:f64,steps:f64,age:f64)->List<f64> {
    let distance=m.hypot(dx,dy);
    var points:Buffer<f64>=Buffer.empty();
    if distance>=1f64&&distance<=reach {
        for i in 0..12 {
            if f64_from_u32(i)<steps {
                let t=f64_from_u32(i+1)/steps;
                points=points.push(n.round(x-dx*t));
                points=points.push(n.round(y-dy*t));
                points=points.push(age+(1f64-age)*t*0.65f64);
            }
        }
    }
    return points.freeze();
}
// Emit a clipped footprint in scan order. Depth and previous winning scores
// live in shared typed arrays and must be compared after each source.
pub fn spread(x:f64,y:f64,w:f64,h:f64,radius:f64,up:f64,intensity:f64)->List<f64> {
    var values:Buffer<f64>=Buffer.empty();
    for j in 0..25 {
        let v=f64_from_u32(j)-radius;
        let row=y+(v-up);
        if v<=radius&&row>=0f64&&row<h {
            for i in 0..25 {
                let u=f64_from_u32(i)-radius;
                let col=x+u;
                if u<=radius&&col>=0f64&&col<w {
                    let d=m.max(m.abs(u),m.abs(v));
                    values=values.push(row*w+col);
                    values=values.push(intensity/(1f64+d));
                    values=values.push(d);
                }
            }
        }
    }
    return values.freeze();
}
pub fn closer(depth:f64,bias:f64,z:f64,score:f64,best:f64)->Bool {
    return !(depth+bias<z||score<=best);
}
pub fn haze(p:f64,w:f64,tick:f64,pixels:f64)->f64 {
    let y=floor(p/w);let x=n.remainder(p,w);
    let shift=n.round(m.sin(y*0.71f64+x*0.39f64+tick*1.27f64)*pixels);
    return y*w+m.max(0f64,m.min(w-1f64,x+shift));
}
pub fn halo(ring:f64,bands:f64,radius:f64)->f64 {
    let band=m.min(bands-1f64,floor((ring-1f64)*bands/radius));
    return (bands-m.max(0f64,band)-0.5f64)/bands;
}
pub fn glow(old:f64,level:f64)->f64 {return m.max(old,n.round((0.2f64+level*0.46f64)*255f64));}

// Plan ordered effect passes independently of frame storage and history handles.
// Stage 0 is history capture. Other stage numbers are Studio's effect mask IDs.
// A smear uses the same mask ID as a trail but samples the current frame.
record Stage {kind:String,index:u32,age:f64,mask:u32,}
fn stage(kind:String,index:u32,age:f64,mask:u32)->Stage {
    return Stage{kind:kind,index:index,age:age,mask:mask};
}
record Options {
    trail:u32,trailDuration:f64,smear:u32,smearDuration:f64,
    haze:Bool,halo:Bool,emitter:Bool,cycles:List<f64>,
}
pub fn schedule(o:Options,prior:List<f64>,time:f64)->List<Stage> {
    var actions:Buffer<Stage>=Buffer.empty();
    let count=length(prior);
    var i:u32=0;
    for then in prior {
        if i+o.trail>=count {
            let elapsed=age(time,then,o.trailDuration);
            if elapsed<1f64 {actions=actions.push(stage("trail",i,elapsed,3));}
        }
        i=i+1;
    }
    if o.smear>0&&count>0 {
        let j=if count>o.smear {count-o.smear} else {0};
        let elapsed=age(time,prior.at_or(j,0f64),o.smearDuration);
        if elapsed<1f64 {actions=actions.push(stage("smear",j,elapsed,3));}
    }
    if o.trail>0||o.smear>0 {actions=actions.push(stage("capture",0,0f64,0));}
    if o.haze {actions=actions.push(stage("haze",0,0f64,2));}
    if o.halo {actions=actions.push(stage("halo",0,0f64,1));}
    if o.emitter {actions=actions.push(stage("emitter",0,0f64,4));}
    var j:u32=0;
    for shift in o.cycles {
        if n.truthy(shift) {actions=actions.push(stage("cycle",j,0f64,5));}
        j=j+1;
    }
    return actions.freeze();
}
pub fn pixel(x:f64,y:f64,w:f64,h:f64)->f64 {
    return if x<0f64||x>=w||y<0f64||y>=h {-1f64} else {y*w+x};
}
pub fn haze_source(p:f64,w:f64,score:f64,emission:f64,threshold:f64,tick:f64,pixels:f64)->f64 {
    if !n.truthy(score)||emission>=threshold {return -1f64;}
    let q=haze(p,w,tick,pixels);
    return if q==p {-1f64} else {q};
}
pub fn halo_level(score:f64,emission:f64,threshold:f64,ring:f64,bands:f64,radius:f64)->f64 {
    return if !n.truthy(score)||emission>=threshold {-1f64} else {halo(ring,bands,radius)};
}
pub fn cycle_index(mask:u32,filtered:Bool,required:String,actual:String,color:u32,colors:List<u32>,shift:f64)->f64 {
    if mask!=0||(filtered&&required!=actual) {return -1f64;}
    var index:f64= -1f64;var i:f64=0f64;
    for swatch in colors {
        if swatch==color {index=i;}
        i=i+1f64;
    }
    return if index<0f64 {-1f64} else {shifted(index,shift,i)};
}
