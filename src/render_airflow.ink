module Studio.RenderAirflow;
import "portsky_weather.ink" as weather;
import "rig.ink" as r;
import "studio_linked.ink" as linked;
import "js_math.ink" as math;
import "js_number.ink" as number;

// Open-air portion of WindField. Callers supply their local gust
// profile at all four corners and apply shelter at the point of use.
graphics {
    record AirCell {
        x:Vec4<f32>,z:Vec4<f32>,
    }
    record AirInterval {
        first:AirCell,second:AirCell,
    }
    fn airWave(time:f32,amplitude:f32,period:f32,phase:f32)->f32 {
        return 1.0+amplitude*sin(time*(6.283185307179586/period)+phase);
    }
    fn airBend(time:f32,phase:f32,frequency:f32,reach:f32)->f32 {
        let wave=time*frequency+phase;
        return reach*(0.5+0.34*sin(wave)+0.16*sin(wave*1.81+0.85));
    }
    fn airFlex(velocity:Vec2<f32>)->Vec2<f32> {
        return velocity*(1.0/(1.0+length(velocity)));
    }
    // Match the RGBA8 velocity field. Round and saturate the nodes before
    // either interpolation. Keep the bytes as exact integer-valued floats.
    fn airCell(gust:Vec4<f32>,velocity:Vec2<f32>,limit:f32)->AirCell {
        let zero=Vec4<f32>(0.0);
        let high=Vec4<f32>(255.0);
        let center=Vec4<f32>(128.0);
        let x=floor(clamp(center+gust*(velocity.x*255.0/(2.0*limit)),zero,high));
        let z=floor(clamp(center+gust*(velocity.y*255.0/(2.0*limit)),zero,high));
        return AirCell(x,z);
    }
    fn airWeights(uv:Vec2<f32>)->Vec4<f32> {
        let f=fract(uv);
        return Vec4<f32>((1.0-f.x)*(1.0-f.y),f.x*(1.0-f.y),(1.0-f.x)*f.y,f.x*f.y);
    }
    fn airVelocity(cell:AirCell,weights:Vec4<f32>,limit:f32)->Vec2<f32> {
        return Vec2<f32>(dot(cell.x,weights),dot(cell.z,weights))*((2.0*limit)/255.0)-Vec2<f32>(limit);
    }
    fn sampleAir(interval:AirInterval,uv:Vec2<f32>,fraction:f32,limit:f32)->Vec2<f32> {
        let weights=airWeights(uv);
        let a=airVelocity(interval.first,weights,limit);
        let b=airVelocity(interval.second,weights,limit);
        return mix(a,b,fraction);
    }
}

// KIT.procedural.airflow.field. Keep physical velocity distinct from
// response of flexible surfaces. Horizontal components are X and Z.
record Velocity {x:f64,z:f64,}
record Motion {velocity:Velocity,flex:Velocity,}
record Gust {amplitude:f64,period:f64,phase:f64,}
record Cover {reach:f64,strength:f64,spread:f64,spacing:f64,}
record Field {fallback:Velocity,gust:Gust,cover:Option<Cover>,clouds:f64,}
record Source {ambient:Option<Velocity>,regional:Option<Velocity>,gust:f64,localGust:Option<f64>,exposure:f64,}
record Site {point:r.Point,time:f64,}
record Trace {ambient:Velocity,regional:Velocity,gust:f64,wave:f64,shelterGain:f64,exposureGain:f64,velocity:Velocity,}
pub fn velocity(x:f64,z:f64)->Velocity {return Velocity{x:x,z:z};}
fn pair(v:List<f64>)->Velocity {return velocity(v.at_or(0,0f64),v.at_or(1,0f64));}
fn scale(v:Velocity,k:f64)->Velocity {return velocity(v.x*k,v.z*k);}
fn valid(v:Velocity)->Bool {return math.abs(v.x)<=20f64 && math.abs(v.z)<=20f64;}
fn finite(p:r.Point)->Bool {return is_finite(p.x) && is_finite(p.y) && is_finite(p.z);}
fn invalidWind()->String {return "Wind needs two finite horizontal components in [-20, 20]";}
pub fn motion(v:Velocity)->Result<Motion,String> {
    if !valid(v) {return Err(invalidWind());}
    return Ok(Motion{velocity:v,flex:pair(weather.flex([v.x,v.z]).flex)});
}
pub fn defaults()->Field {
    return Field{fallback:velocity(0f64,0f64),gust:Gust{amplitude:0f64,period:3f64,phase:0f64},cover:None,clouds:1f64};
}
pub fn shelter()->Cover {return Cover{reach:7f64,strength:0.85f64,spread:0.18f64,spacing:0.28f64};}
pub fn source()->Source {return Source{ambient:None,regional:None,gust:1f64,localGust:None,exposure:1f64};}
fn within(x:f64,lo:f64,hi:f64)->Bool {return x>=lo && x<=hi;}
pub fn field(settings:Field)->Result<Field,String> {
    let g=settings.gust;
    if !valid(settings.fallback) {return Err(invalidWind());}
    if !within(settings.clouds,0f64,20f64) {return Err("Cloud wind scale is out of range");}
    if !within(g.amplitude,0f64,1f64) {return Err("Gust amplitude is out of range");}
    if !within(g.period,0.01f64,1e6f64) {return Err("Gust period is out of range");}
    if !within(g.phase,-1e6f64,1e6f64) {return Err("Gust phase is out of range");}
    let c=settings.cover.fold(fn(v)=>v,fn(u)=>shelter());
    if !within(c.reach,0.01f64,1000f64) {return Err("Shelter reach is out of range");}
    if !within(c.strength,0f64,1f64) {return Err("Shelter strength is out of range");}
    if !within(c.spread,0f64,100f64) {return Err("Shelter spread is out of range");}
    if !within(c.spacing,0.01f64,100f64) {return Err("Shelter spacing is out of range");}
    if c.strength==0f64 {return Ok(Field{..settings,cover:None});}
    return Ok(settings);
}

// The distance form uses one geometry query per probe. The predicate
// form bisects the first hit three times, as in wind-field.js.
record Ray {origin:r.Point,direction:r.Point,reach:f64,}
record Hit {distance:Option<f64>,}
pub fn distance(value:f64)->Hit {return Hit{distance:Some(value)};}
pub fn clear()->Hit {return Hit{distance:None};}
record Search {lo:f64,hi:f64,}
fn refine(s:Search,hit:Bool)->Search {
    let mid=weather.midpoint(s.lo,s.hi);
    return if hit {Search{..s,hi:mid}} else {Search{..s,lo:mid}};
}
pub fn hitTest(ray:Ray,predicate:fn(Ray)->Bool)->Hit {
    if !predicate(ray) {return clear();}
    let result=repeat_until(3,Search{lo:0f64,hi:ray.reach},fn(s)=>false,
        fn(i)=>fn(s)=>refine(s,predicate(Ray{..ray,reach:weather.midpoint(s.lo,s.hi)})));
    return distance(weather.midpoint(result.lo,result.hi));
}
fn blockage(hit:Hit,reach:f64)->f64 {
    return hit.distance.fold(fn(v)=>if is_finite(v) {weather.loss(v,reach)} else {0f64},fn(u)=>0f64);
}
fn average(values:List<f64>,c:Cover)->f64 {
    return weather.shelter(c.strength,values.at_or(0,0f64),values.at_or(1,0f64),values.at_or(2,0f64),c.spread!=0f64);
}
record ShelterCell {cell:r.Point,sector:f64,direction:r.Point,calm:Bool,}
pub fn shelterCell(p:r.Point,v:Velocity,c:Cover)->ShelterCell {
    let a=weather.sector(v.x,v.z);
    return ShelterCell{cell:weather.cell(p.x,p.y,p.z,c.spacing),sector:a.index,direction:a.direction,calm:a.calm};
}
fn rayAt(key:ShelterCell,c:Cover,d:f64)->Ray {
    return Ray{origin:weather.probe(key.cell,key.direction,c.spacing,d),direction:key.direction,reach:c.reach};
}
fn rays(key:ShelterCell,c:Cover)->List<Ray> {
    let center=rayAt(key,c,0f64);
    if c.spread==0f64 {return [center];}
    return [center,rayAt(key,c,-c.spread),rayAt(key,c,c.spread)];
}
pub fn shelterGain(key:ShelterCell,c:Cover,occlude:fn(Ray)->Hit)->f64 {
    if key.calm || c.strength==0f64 {return 1f64;}
    let values=rays(key,c).map(fn(ray)=>blockage(occlude(ray),c.reach));
    return average(values,c);
}
fn ambient(f:Field,s:Source)->Velocity {return s.ambient.fold(fn(v)=>v,fn(u)=>f.fallback);}
fn wave(f:Field,time:f64)->f64 {return weather.wave(time,f.gust.period,f.gust.phase,f.gust.amplitude);}
fn check(f:Field,time:f64,s:Source)->Result<Velocity,String> {
    if !is_finite(time) {return Err("Wind time must be finite");}
    let v=ambient(f,s);
    if !valid(v) {return Err(invalidWind());}
    if !within(s.gust,0f64,3f64) {return Err("Profile wind gust is out of range");}
    return Ok(v);
}
pub fn open(f:Field,time:f64,s:Source)->Result<Velocity,String> {
    let v=check(f,time,s)?;
    return Ok(pair(weather.open(v.x,v.z,s.gust,wave(f,time),false)));
}
fn regional(f:Field,site:Site,s:Source)->Result<Trace,String> {
    if !finite(site.point) {return Err("Wind position must be finite XYZ");}
    let raw=check(f,site.time,s)?;
    let v=s.regional.fold(fn(a)=>a,fn(u)=>raw);
    if !valid(v) {return Err(invalidWind());}
    let gust=s.localGust.fold(fn(a)=>a,fn(u)=>s.gust);
    if !within(gust,0f64,3f64) {return Err("Local wind gust is out of range");}
    let w=wave(f,site.time);
    return Ok(Trace{ambient:raw,regional:v,gust:gust,wave:w,shelterGain:1f64,exposureGain:s.exposure,
        velocity:pair(weather.open(v.x,v.z,gust,w,true))});
}
pub fn inspect(f:Field,site:Site,s:Source,occlude:fn(Ray)->Hit)->Result<Trace,String> {
    let t=regional(f,site,s)?;
    let c=f.cover.fold(fn(v)=>v,fn(u)=>Cover{..shelter(),strength:0f64});
    let gain=if c.strength==0f64 {1f64} else {shelterGain(shelterCell(site.point,t.velocity,c),c,occlude)};
    return Ok(Trace{..t,shelterGain:gain,velocity:scale(scale(t.velocity,gain),s.exposure)});
}
pub fn sample(f:Field,site:Site,s:Source,occlude:fn(Ray)->Hit)->Result<Velocity,String> {
    return inspect(f,site,s,occlude).fold(fn(t)=>Ok(t.velocity),fn(e)=>Err(e));
}
pub fn xyz(v:Velocity)->r.Point {return r.point(v.x,0f64,v.z);}

// A velocity callback can compose sample with position/time-dependent
// sources. Integrate using midpoint quadrature, including reversed time.
record Sum {x:f64,z:f64,error:String,}
fn add(acc:Sum,v:Result<Velocity,String>,dt:f64)->Sum {
    return v.fold(fn(q)=>Sum{x:acc.x+q.x*dt,z:acc.z+q.z*dt,error:""},fn(e)=>Sum{..acc,error:e});
}
fn segment(from:f64,to:f64)->Result<weather.Travel,String> {
    if !is_finite(from) || !is_finite(to) || !is_finite(to-from) {return Err("Wind travel needs finite times");}
    if from==to {return Ok(weather.Travel{times:[],dt:0f64});}
    return Ok(weather.travel(from,to));
}
fn totalVelocity(acc:Sum)->Result<Velocity,String> {
    if acc.error!="" {return Err(acc.error);}
    return Ok(velocity(acc.x,acc.z));
}
pub fn travel(point:r.Point,from:f64,to:f64,read:fn(Site)->Result<Velocity,String>)->Result<Velocity,String> {
    let run=segment(from,to)?;
    let start=Sum{x:0f64,z:0f64,error:""};
    return totalVelocity(fold_until(run.times,start,fn(t)=>fn(s)=>s.error!="",
        fn(t)=>fn(s)=>add(s,read(Site{point:point,time:t}),run.dt)));
}
// WindField.cloudTravel is open-air travel, independent of local exposure.
// The cloud scale belongs to the consumer and is not applied here.
pub fn cloudTravel(f:Field,from:f64,to:f64,read:fn(f64)->Source)->Result<Velocity,String> {
    return travel(r.zero(),from,to,fn(site)=>open(f,site.time,read(site.time)));
}
record Frame {time:f64,spacing:f64,local:Bool,}
pub fn frame(f:Field,time:f64,hasLocal:Bool)->Frame {
    let spacing=f.cover.fold(fn(c)=>c.spacing,fn(u)=>0.35f64);
    return Frame{time:time,spacing:spacing,local:hasLocal || f.cover.fold(fn(c)=>true,fn(u)=>false)};
}
// The offset cache key is the snapped cell. Only apply exposure after
// integration, at the original query point. Use open for uniform fields.
pub fn framePoint(f:Frame,p:r.Point)->r.Point {
    if !f.local {return r.zero();}
    return r.scale(weather.cell(p.x,p.y,p.z,f.spacing),f.spacing);
}
pub fn windOffset(f:Frame,p:r.Point,exposure:f64,unmasked:fn(Site)->Result<Velocity,String>)->Result<Velocity,String> {
    return travel(framePoint(f,p),0f64,f.time,unmasked).fold(fn(v)=>Ok(scale(v,exposure)),fn(e)=>Err(e));
}

// Rotate both the sample position and the velocity for an authored
// compass bearing. This keeps the travelling front aligned with the wind.
record Bearing {cs:f64,sn:f64,}
pub fn bearing(base:Velocity,degrees:f64)->Bearing {
    let angle=(degrees-90f64)*r.pi()/180f64-math.atan2(base.z,base.x);
    return Bearing{cs:math.cos(angle),sn:math.sin(angle)};
}
pub fn localSite(b:Bearing,s:Site)->Site {
    let p=s.point;
    return Site{..s,point:r.point(b.cs*p.x+b.sn*p.z,p.y,b.cs*p.z-b.sn*p.x)};
}
pub fn rotate(b:Bearing,v:Velocity)->Velocity {
    return velocity(b.cs*v.x-b.sn*v.z,b.cs*v.z+b.sn*v.x);
}
fn code(x:f64,limit:f64)->u32 {
    let q=number.round(r.max(0f64,r.min(255f64,(x+limit)*(255f64/(2f64*limit)))));
    return number.uint32(q);
}
record Pin {k:u32,wind:Bool,cloth:Bool,ph:f64,sp:f64,rg:f64,}
record PinOptions {reach:f64,phase:f64,frequency:f64,phaseTravel:f64,channel:String,}
pub fn foliage(reach:f64)->PinOptions {
    return PinOptions{reach:reach,phase:0f64,frequency:2.25f64,phaseTravel:4f64,channel:"foliage"};
}
pub fn pinned(o:PinOptions,station:f64,freedom:Option<f64>)->Result<Pin,String> {
    if !is_finite(o.reach) || o.reach<0f64 || !is_finite(o.phase) || !is_finite(o.frequency) ||
        o.frequency<=0f64 || !is_finite(o.phaseTravel) || (o.channel!="foliage" && o.channel!="cloth") {
        return Err("Pinned airflow needs finite motion and nonnegative reach");
    }
    let free=r.sat(freedom.fold(fn(v)=>v,fn(u)=>station));
    return Ok(Pin{k:11,wind:true,cloth:o.channel=="cloth",ph:o.phase-r.sat(station)*o.phaseTravel,
        sp:o.frequency,rg:o.reach*free*free});
}
pub fn deflection(frame:Motion,pin:Pin,time:f64)->Velocity {
    return scale(frame.flex,linked.airflowBend(time,pin.ph,pin.sp,pin.rg));
}

// Plan an adjacent-sample velocity texture, retaining the last encoded
// upper pair only across consecutive ticks with the same bearing.
// Start a new clock after changing the domain, step or source field.
record Clock {tick:f64,degrees:Option<f64>,uploads:u32,}
record Update {
    clock:Clock,turn:Bearing,upload:Bool,reuse:Bool,time:f64,step:f64,fraction:f64,strength:f64,
}
pub fn clock()->Clock {return Clock{tick:-1f64,degrees:None,uploads:0};}
pub fn update(previous:Clock,base:Velocity,time:f64,step:f64,strength:f64,degrees:Option<f64>)->Result<Update,String> {
    if !is_finite(time) || !is_finite(step) || step<=0f64 || !is_finite(time/step) {return Err("Invalid wind interval");}
    if !is_finite(strength) || !degrees.fold(fn(v)=>is_finite(v),fn(u)=>true) {return Err("Invalid wind controls");}
    let old=if degrees==previous.degrees {previous.tick} else {-1f64};
    let next=r.max(0f64,floor(time/step));
    let upload=strength>0f64 && next!=old;
    let turn=degrees.fold(fn(d)=>bearing(base,d),fn(u)=>Bearing{cs:1f64,sn:0f64});
    let current=Clock{tick:choose(upload,next,old),degrees:degrees,uploads:previous.uploads+choose(upload,1,0)};
    return Ok(Update{clock:current,turn:turn,upload:upload,reuse:upload && old>=0f64 && next==old+1f64,
        time:time,step:step,fraction:time/step-next,strength:strength});
}
pub fn nodePoint(origin:Velocity,span:Velocity,columns:u32,rows:u32,i:u32,j:u32)->r.Point {
    let dx=if columns<=1 {0f64} else {f64_from_u32(i)*span.x/f64_from_u32(columns-1)};
    let dz=if rows<=1 {0f64} else {f64_from_u32(j)*span.z/f64_from_u32(rows-1)};
    return r.point(origin.x+dx,0f64,origin.z+dz);
}
fn packVelocity(v:Velocity,limit:f64)->u32 {return code(v.x,limit) | wrapping_shl(code(v.z,limit),8);}
fn packed(result:Result<Velocity,String>,b:Bearing,limit:f64)->Result<u32,String> {
    return result.fold(fn(v)=>Ok(packVelocity(rotate(b,v),limit)),fn(e)=>Err(e));
}
pub fn updateNode(u:Update,p:r.Point,old:u32,limit:f64,read:fn(Site)->Result<Velocity,String>)->Result<u32,String> {
    if !u.upload {return Ok(old);}
    if !is_finite(limit) || limit<=0f64 {return Err("Invalid wind encoding limit");}
    let s=localSite(u.turn,Site{point:p,time:u.clock.tick*u.step});
    let low:Result<u32,String>=if u.reuse {Ok(wrapping_shr(old,16))} else {packed(read(s),u.turn,limit)};
    let first=low?;
    let second=packed(read(Site{..s,time:s.time+u.step}),u.turn,limit)?;
    return Ok(first | wrapping_shl(second,16));
}
// Roots and other point attachments use full-rate samples independently
// of whether the grid was updated. Narrow only at Float32 uniform upload.
pub fn root(u:Update,p:r.Point,read:fn(Site)->Result<Velocity,String>)->Result<Velocity,String> {
    let value=read(localSite(u.turn,Site{point:p,time:u.time}))?;
    let v=scale(rotate(u.turn,value),u.strength);
    return Ok(velocity(math.fround(v.x),math.fround(v.z)));
}
