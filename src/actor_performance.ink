module Studio.ActorPerformance;

import "rig.ink" as r;
import "geometry_math.ink" as m;
import "animation_timing.ink" as timing;

// KIT.performanceMotion. A performance owns its tuning and each spring's
// state. Time is in seconds, angles in radians and phase in full strides.
record Limit {name:String,value:f64,}
record Style {
    exaggeration:f64,weight:f64,elasticity:f64,anticipation:f64,followThrough:f64,
    limits:List<Limit>,
}
// Keep authored multipliers intact, including values above one. Each
// performer names the channels that it limits (roll, knee, bank, ...).
// KIT.performanceMotion.style
pub fn style(exaggeration:f64,weight:f64,elasticity:f64,anticipation:f64,followThrough:f64,
    limits:List<Limit>)->Style {
    return Style{exaggeration:exaggeration,weight:weight,elasticity:elasticity,
        anticipation:anticipation,followThrough:followThrough,limits:limits};
}
pub fn limitFor(s:Style,name:String)->Option<f64> {
    var found:Option<f64>=None;
    for entry in s.limits {
        if entry.name==name {found=Some(entry.value);}
    }
    return found;
}

pub fn pulse(t:f64,start:f64,peak:f64,end:f64)->f64 {
    return r.smooth((t-start)/(peak-start))*r.smooth((end-t)/(end-peak));
}
pub fn accent(t:f64,amount:f64,keys:f64)->f64 {
    return t-m.clamp(amount,-0.92f64,0.92f64)*m.sin(t*keys*2f64*r.pi())/(keys*2f64*r.pi());
}

// Scalar adapter for the Studio oscillator. Reset by constructing a fresh
// spring. Hold both channels while paused, including on a repeated pose read.
record Spring {at:f64,v:f64,}
pub fn spring(initial:f64)->Spring {return Spring{at:initial,v:0f64};}
pub fn step(s:Spring,target:f64,dt:f64,hz:f64,damping:f64,limit:f64)->Spring {
    if dt<=0f64 {return s;}
    let pair=timing.spring(s.at,s.v,target,dt,r.tau()*hz,damping);
    let value=pair.at_or(0,s.at);
    let velocity=pair.at_or(1,s.v);
    if m.abs(value)>limit {
        let at=m.clamp(value,-limit,limit);
        return Spring{at:at,v:if at*velocity>0f64 {0f64} else {velocity}};
    }
    return Spring{at:value,v:velocity};
}

// Ease belongs to the outgoing interval. Build and validate a curve once,
// then sample it freely (including backwards and across the loop boundary).
record Key {at:f64,value:f64,ease:String,bezier:List<f64>,}
record Curve {keys:List<Key>,loop:Bool,}
pub fn key(at:f64,value:f64,ease:String)->Key {
    return Key{at:at,value:value,ease:ease,bezier:[]};
}
pub fn curve(keys:List<Key>,loop:Bool)->Result<Curve,String> {
    let first=keys.at_or(0,key(0f64,0f64,""));
    var previous:f64=first.at;
    var last:f64=first.value;
    var count:u32=0;
    var valid:Bool=true;
    for k in keys {
        valid=valid && is_finite(k.at) && is_finite(k.value) && (count==0 || k.at>previous);
        previous=k.at;
        last=k.value;
        count=count+1;
    }
    if count<2 || !valid {return Err("Expected increasing [phase, value, easing?] keys");}
    if loop && first.value!=last {return Err("Loop endpoints must match");}
    return Ok(Curve{keys:keys,loop:loop});
}
fn localTime(a:Key,b:Key,time:f64,loop:Bool)->f64 {
    let span=b.at-a.at;
    return if loop {a.at+m.frac((time-a.at)/span)*span} else {time};
}
fn between(left:Key,right:Key,t:f64)->f64 {
    if t<=left.at {return left.value;}
    if t>=right.at {return right.value;}
    let ease=if left.ease=="" {"smooth"} else {left.ease};
    let weight=timing.ease((t-left.at)/(right.at-left.at),ease,left.bezier);
    return r.mix(left.value,right.value,weight);
}
pub fn sample(c:Curve,time:f64)->f64 {
    let a=c.keys.at_or(0,key(0f64,0f64,""));
    let b=c.keys.at_or(length(c.keys)-1,a);
    let t=localTime(a,b,time,c.loop);
    if t<=a.at {return a.value;}
    if t>=b.at {return b.value;}
    var left:Key=a;
    var right:Key=a;
    for k in c.keys {
        if right.at<=t {
            left=right;
            right=k;
        }
    }
    return between(left,right,t);
}

// A delayed part can cross the loop seam independently of its parent.
// Evaluate both clocks in one traversal, even for a reverse scrub.
record Samples {current:f64,delayed:f64,}
pub fn samplePair(c:Curve,time:f64,delay:f64)->Samples {
    let first=c.keys.at_or(0,key(0f64,0f64,""));
    let last=c.keys.at_or(length(c.keys)-1,first);
    let t=localTime(first,last,time,c.loop);
    let u=localTime(first,last,time-delay,c.loop);
    var now:f64=first.value;
    var lag:f64=first.value;
    var left:Key=first;
    for right in c.keys {
        if left.at<=t && t<right.at {now=between(left,right,t);}
        if left.at<=u && u<right.at {lag=between(left,right,u);}
        left=right;
    }
    return Samples{current:choose(t>=last.at,last.value,now),delayed:choose(u>=last.at,last.value,lag)};
}

// Secondary deformation after the primary motion has been overridden by
// an action. Keep the delayed track untouched. The angular spring runs on
// wall time while the authored track may be paused or retimed.
record Follow {hz:f64,damping:f64,limit:f64,turn:f64,rebound:f64,base:f64,tip:f64,}
record Bands {bend:f64,baseDelta:f64,tipDelta:f64,}
pub fn follow(s:Spring,target:f64,dt:f64,tune:Follow)->Spring {
    return step(s,target,dt,tune.hz,tune.damping,tune.limit);
}
pub fn bands(tune:Follow,s:Spring,angle:f64,stretch:Samples)->Bands {
    return Bands{bend:tune.turn*(s.at-angle)+tune.rebound*(stretch.current-stretch.delayed),
        baseDelta:tune.base*(stretch.current-1f64),tipDelta:tune.tip*(stretch.delayed-1f64)};
}

// A negative swing is the planted interval. The foot travels backwards
// at ground speed there and at both ends of the airborne arc.
record Stride {z:f64,height:f64,swing:f64,roll:f64,}
pub fn stride(phase:f64,distance:f64,duty:f64,lift:f64,curl:f64)->Stride {
    let t=m.frac(phase);
    if t<duty {
        return Stride{z:distance*(duty*0.5f64-t),height:0f64,swing:-1f64,roll:0f64};
    }
    let u=(t-duty)/(1f64-duty);
    let s=m.sin(r.pi()*u);
    let c=m.cos(r.pi()*u);
    let arch=s*s;
    let z=distance*(r.smooth(u)-0.5f64*duty-u*(1f64-duty))-curl*pulse(u,0f64,0.3f64,0.71f64);
    return Stride{z:z,height:lift*arch*(1f64+0.38f64*c),swing:u,roll:arch*(0.21f64+0.56f64*c)};
}

// Lower the hip before animation_motion.ik2, reserving its outer epsilon.
pub fn reach(a:f64,b:f64,minFlex:f64)->f64 {
    return r.min(a+b-0.001f64,sqrt(a*a+b*b+2f64*a*b*m.cos(minFlex)));
}
pub fn drop(hip:r.Point,ankle:r.Point,span:f64,maxDrop:f64)->f64 {
    let d=r.sub(hip,ankle);
    return m.clamp(d.y-sqrt(r.max(0f64,span*span-d.x*d.x-d.z*d.z)),0f64,maxDrop);
}

// Ask each supporting ankle for a correction before shifting either
// hip. Taking the maximum avoids double-lowering during double support.
pub fn supportDrop(previous:f64,hip:r.Point,ankle:r.Point,upper:f64,lower:f64,
    minFlex:f64,limit:f64,contact:f64)->f64 {
    if contact<=0f64 {return previous;}
    let span=reach(upper,lower,minFlex);
    return r.max(previous,drop(hip,ankle,span,limit)*contact);
}

// Roll about the heel on arrival. During takeoff the ball and flexible
// toe each sweep their own arc. Grade rotates both segments together.
fn soleArc(depth:f64,lengthAlong:f64,grade:f64,angle:f64)->r.Point {
    let dc=m.cos(grade+angle)-m.cos(grade);
    let ds=m.sin(grade+angle)-m.sin(grade);
    return r.point(0f64,depth*dc+lengthAlong*ds,depth*ds-lengthAlong*dc);
}
pub fn rolledAnkle(ankle:r.Point,depth:f64,heel:f64,toe:f64,ball:f64,share:f64,flex:f64,
    grade:f64,turn:f64,roll:f64)->r.Point {
    if roll==0f64 {return ankle;}
    let move=if roll<0f64 {soleArc(depth,-heel,grade,roll)} else {
        r.add(soleArc(depth*share,ball,grade,roll),
            soleArc(depth*(1f64-share),toe-ball,grade,roll*(1f64-flex)))
    };
    return r.add(ankle,r.point(move.z*m.sin(turn),move.y,move.z*m.cos(turn)));
}

// Ease the unloaded end of a stride into the knee instead of dragging
// the pelvis all the way to a horizontally extended ankle.
pub fn softenDrop(pressure:f64,limit:f64,compliance:f64)->f64 {
    if pressure<=limit {return pressure;}
    if compliance<=0f64 {return limit;}
    return limit+compliance*(1f64-r.exp_negative((limit-pressure)/compliance));
}

// Keep the local deformation and the parent rotation independent. Each
// fits one word, so an impact never has to replace a spring channel.
fn lane(x:f64,scale:f64,half:f64)->u32 {
    let q=m.clamp(floor(x*scale+0.5f64),-half,half-1f64);
    return u32_from_f64(choose(q<0f64,q+2f64*half,q)).fold(fn(v)=>v,fn(unit)=>0);
}
pub fn packBands(b:Bands)->u32 {
    return lane(b.bend,2048f64,2048f64) | wrapping_shl(lane(b.tipDelta,2048f64,128f64),12) |
        wrapping_shl(lane(b.baseDelta,4096f64,2048f64),20);
}
pub fn readBands(word:u32)->Bands {
    let q=word^0x80080800;
    return Bands{bend:(f64_from_u32(q&4095)-2048f64)/2048f64,
        tipDelta:(f64_from_u32(wrapping_shr(q,12)&255)-128f64)/2048f64,
        baseDelta:(f64_from_u32(wrapping_shr(q,20))-2048f64)/4096f64};
}

// Project the local horizontal rotation axis onto a diamond. One turn
// has 4096 addresses, with the four cardinal axes represented exactly.
// The remaining lanes hold 0..4 radians and a pivot in 0..127 cm.
record Tilt {axis:r.Point,angle:f64,height:f64,}
pub fn packTilt(dx:f64,dz:f64,heading:f64,angle:f64,height:f64)->u32 {
    if angle==0f64 || (dx==0f64 && dz==0f64) {return 0;}
    let c=m.cos(heading);
    let s=m.sin(heading);
    let x=dz*c-dx*s;
    let z=-dx*c-dz*s;
    let u=x/(m.abs(x)+m.abs(z));
    let arc=choose(z>=0f64,1f64-u,3f64+u);
    let address=lane(arc,1024f64,8192f64)&4095;
    let turn=lane(m.abs(angle),2048f64,8192f64);
    if turn==0 {return 0;}
    let pivot=lane(r.max(0f64,height),100f64,128f64);
    return (address^choose(angle<0f64,2048,0)) | wrapping_shl(turn,12) | wrapping_shl(pivot,25);
}
pub fn readTilt(word:u32)->Tilt {
    let code=f64_from_u32(word&4095);
    let x=m.abs(code-2048f64)-1024f64;
    let z=(1024f64-m.abs(x))*choose(code<2048f64,1f64,-1f64);
    return Tilt{axis:r.unit(r.point(x,0f64,z)),angle:f64_from_u32(wrapping_shr(word,12)&8191)/2048f64,
        height:f64_from_u32(wrapping_shr(word,25))/100f64};
}

// A travelling wave on equally spaced hinges. Each axis is the sum
// of waves with one common joint delay. Store sine and cosine components
// so an additional gait or gesture need not add work at every joint.
record Wave {sine:f64,cosine:f64,}
pub fn wave(amplitude:f64,phase:f64)->Wave {
    return Wave{sine:amplitude*m.sin(phase),cosine:amplitude*m.cos(phase)};
}
pub fn overlay(a:Wave,b:Wave)->Wave {
    return Wave{sine:a.sine+b.sine,cosine:a.cosine+b.cosine};
}
pub fn wavePoint(p:r.Point,first:r.Point,stepBy:r.Point,count:u32,link:f64,delay:f64,
    pitch:Wave,roll:Wave,bias:f64)->r.Point {
    var point:r.Point=p;
    var remaining:u32=count;
    while remaining>0 limit 256 {
        remaining=remaining-1;
        let i=f64_from_u32(remaining);
        if link+1f64>i {
            let pin=m.mad(first,stepBy,i);
            let c=m.cos(i*delay);
            let s=m.sin(i*delay);
            let z=roll.sine*c-roll.cosine*s;
            let x=bias+pitch.sine*c-pitch.cosine*s;
            let local=r.apply(m.rot(r.point(0f64,0f64,1f64),z),m.sub(point,pin));
            let bent=r.apply(m.rot(r.point(1f64,0f64,0f64),x),local);
            point=m.lerp(point,m.add(pin,bent),r.sat(link+1f64-i));
        }
    }
    return point;
}

graphics {
    // Child to parent order. A fractional tip blends two neighbouring
    // bones before their shared ancestors turn the result.
    fn performanceWavePoint(p:Vec3<f32>,first:Vec3<f32>,stepBy:Vec3<f32>,count:u32,link:f32,
        delay:f32,pitch:Vec2<f32>,roll:Vec2<f32>,bias:f32)->Vec3<f32> {
        var point=p;
        for (var n=0u;n<count;n=n+1u) {
            let i=f32(count-1u-n);
            if link+1.0>i {
                let pin=first+stepBy*i;
                let lag=Vec2<f32>(cos(i*delay),-sin(i*delay));
                let z=dot(roll,lag);
                let x=bias+dot(pitch,lag);
                let q=point-pin;
                let y=sin(z)*q.x+cos(z)*q.y;
                let bent=Vec3<f32>(cos(z)*q.x-sin(z)*q.y,cos(x)*y-sin(x)*q.z,sin(x)*y+cos(x)*q.z);
                point=mix(point,pin+bent,min(1.0,link+1.0-i));
            }
        }
        return point;
    }
    fn performanceBands(word:u32)->Vec3<f32> {
        let q=word^0x80080800u;
        let v=Vec3<f32>(f32(q&4095u),f32((q>>12u)&255u),f32(q>>20u));
        return (v-Vec3<f32>(2048.0,128.0,2048.0))/Vec3<f32>(2048.0,2048.0,4096.0);
    }
    fn performancePivot(word:u32)->f32 {return f32(word>>25u)*0.01;}
    // Directions (and inverse cavity rays) have no pivot translation.
    fn performanceTurn(q:Vec3<f32>,word:u32,direction:f32)->Vec3<f32> {
        if word==0u {return q;}
        let code=f32(word&4095u);
        let x=abs(code-2048.0)-1024.0;
        let z=(1024.0-abs(x))*select(-1.0,1.0,code<2048.0);
        let axis=normalize(Vec3<f32>(x,0.0,z));
        let angle=f32((word>>12u)&8191u)*direction/2048.0;
        let cs=cos(angle);
        return q*cs+cross(axis,q)*sin(angle)+axis*dot(axis,q)*(1.0-cs);
    }
}
