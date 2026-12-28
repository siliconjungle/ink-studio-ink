module StudioPhysicsEnvironment;

import "rig.ink" as r;
import "geometry_math.ink" as g;
import "js_math.ink" as calc;
import "js_number.ink" as num;

record Clock { sun:r.Point,daylight:f64,twilight:f64,ambient:f64,tint:r.Point, }
record Medium { density:f64,height:f64,floor:f64,cling:f64, }
fn ease(a:f64,b:f64,x:f64)->f64 {return r.smooth((x-a)/(b-a));}
pub fn light(hour:f64,latitude:f64,declination:f64,heading:f64)->Clock {
    let a=(hour-12f64)*r.tau()/24f64;
    let lat=latitude*r.tau()/360f64;
    let dec=declination*r.tau()/360f64;
    let north=heading*r.tau()/360f64;
    let east= -g.sin(a)*g.cos(dec);
    let up=g.sin(lat)*g.sin(dec)+g.cos(lat)*g.cos(dec)*g.cos(a);
    let south=g.sin(lat)*g.cos(dec)*g.cos(a)-g.cos(lat)*g.sin(dec);
    let sun=r.point(east*g.cos(north)+south*g.sin(north),up,-east*g.sin(north)+south*g.cos(north));
    let day=ease(-0.18f64,0.31f64,up);
    let twilight=(1f64-ease(0.02f64,0.52f64,g.abs(up)))*ease(-0.24f64,-0.05f64,up);
    let tint=r.point(0.67f64+day*0.33f64+twilight*0.2f64,
        0.78f64+day*0.22f64+twilight*0.02f64,1.08f64-day*0.08f64-twilight*0.16f64);
    return Clock{sun:sun,daylight:day,twilight:twilight,ambient:0.36f64+0.64f64*day,tint:tint};
}
// Exponential extinction along a segment clipped by the fog floor.
fn extinction(x:f64)->f64 {
    if x<=0f64 {return 1f64;}
    if x>=745f64 {return 0f64;}
    let k=floor(x/0.6931471805599453f64+0.5f64);
    let t=(k*0.6931471803691238f64-x)+k*1.9082149292705877e-10f64;
    let exp=repeat(14,1f64,fn(i)=>fn(s)=>1f64+t*s/f64_from_u32(14-i));
    let m=g.unsigned(k);
    var factor:f64=0.5f64;
    var result:f64=exp;
    for i in 0..11 {
        if (wrapping_shr(m,i)&1)==1 {result=result*factor;}
        factor=factor*factor;
    }
    return result;
}
pub fn optical_depth(from:r.Point,to:r.Point,f:Medium)->f64 {
    let low=(r.min(from.y,to.y)-f.floor)/f.height;
    let high=(r.max(from.y,to.y)-f.floor)/f.height;
    let span=high-low;
    let below=r.max(0f64,-low)-r.max(0f64,-high);
    let mean=if span<0.00001f64 {extinction(low)} else {(below+extinction(low)-extinction(high))/span};
    return g.dist(from,to)*f.density*(1f64-f.cling+f.cling*r.sat(mean));
}
pub fn scatter(from:r.Point,to:r.Point,p:r.Point,radius:f64,intensity:f64,f:Medium)->f64 {
    let size=g.dist(from,to);
    if size==0f64 || f.density==0f64 || intensity==0f64 {return 0f64;}
    let ray=r.scale(r.sub(to,from),1f64/size);
    let d=r.sub(p,from);
    let near=r.dot(d,ray);
    let perp=r.max(0f64,r.dot(d,d)-near*near);
    let rr=radius*radius;
    if perp>=rr {return 0f64;}
    let chord=sqrt(rr-perp);
    let enter=r.max(0f64,near-chord);
    let end=r.min(size,near+chord);
    if end<=enter {return 0f64;}
    let y=from.y+ray.y*(enter+end)*0.5f64;
    let density=f.density*(1f64-f.cling+f.cling*extinction((y-f.floor)/f.height));
    let amount=(end-enter)*density*(1f64-perp/rr)*intensity;
    return -calc.expm1(-amount*0.72f64)*extinction(optical_depth(from,to,f)*0.38f64*enter/r.max(1f64,size));
}
pub fn deposition(normal:r.Point,load:f64,exposure:f64,shelter:f64,texture:f64,low:f64,high:f64)->f64 {
    let angle=ease(low,high,normal.y/g.len(normal));
    return r.sat(load*angle*exposure*(0.65f64+0.5f64*texture+0.26f64*shelter));
}
pub fn coating(normal:r.Point,load:f64,exposure:f64,texture:f64,keep:f64,variation:f64,low:f64,high:f64,bias:f64)->f64 {
    let vertical=normal.y/g.len(normal);
    let up=r.sat(vertical);
    return r.sat(load*exposure*keep*(0.9f64+variation*(texture-0.5f64))*
        ease(low,high,vertical+bias*4f64*up*(1f64-up)));
}
pub fn tint(color:r.Point,amount:f64,shadow:r.Point,highlight:r.Point,low:f64,high:f64)->r.Point {
    let light=0.32f64+0.68f64*r.dot(color,r.point(0.26f64,0.64f64,0.10f64));
    return g.lerp(color,g.lerp(shadow,highlight,light),ease(low,high,amount));
}
pub fn thickness(depth:f64,amount:f64,low:f64,high:f64)->f64 {return depth*ease(low,high,amount);}
record Shape {p:r.Point,cov:r.Matrix,}
pub fn shape(p:r.Point,normal:r.Point,cov:r.Matrix,depth:f64)->Shape {
    let n=g.norm(normal,r.zero());
    let sigma=sqrt(r.max(0f64,r.dot(n,r.apply(cov,n))));
    let pad=depth/6f64;
    let increase=pad*(2f64*sigma+pad);
    let next=r.axes(g.mad(cov.x,n,increase*n.x),g.mad(cov.y,n,increase*n.y),g.mad(cov.z,n,increase*n.z));
    return Shape{p:g.mad(p,n,depth*0.5f64),cov:next};
}

// p63-environment-fields.js. A medium has a normalized display color
// in addition to the four coefficients needed by the extinction kernels.
record Fog {medium:Medium,color:r.Point,}
record Pair {low:f64,high:f64,}
record Retention {role:String,amount:f64,}
record Profile {
    slope:Pair,blend:Pair,bias:f64,variation:f64,depth:f64,shadow:r.Point,highlight:r.Point,retention:List<Retention>,
}
record Wind {x:f64,z:f64,}
record Settings {
    hour:f64,rate:f64,latitude:f64,declination:f64,north:f64,autumn:f64,snow:f64,
    fog:Fog,wind:Wind,profile:Option<Profile>,
}
record Environment {hour:f64,clock:Clock,fog:Fog,autumn:f64,snow:f64,wind:Wind,profile:Option<Profile>,}
pub fn defaults()->Settings {
    let fog=Medium{density:0.038f64,height:2.2f64,floor:0f64,cling:0.65f64};
    return Settings{hour:12f64,rate:0f64,latitude:39f64,declination:18f64,north:0f64,autumn:0f64,snow:0f64,
        fog:Fog{medium:fog,color:r.point(0.67f64,0.74f64,0.73f64)},wind:Wind{x:0.18f64,z:0.1f64},profile:None};
}
fn within(x:f64,low:f64,high:f64)->Bool {return is_finite(x) && x>=low && x<=high;}
fn normalized(x:f64)->Bool {return within(x,0f64,1f64);}
fn rgb(p:r.Point)->Bool {return normalized(p.x) && normalized(p.y) && normalized(p.z);}
fn vector(p:r.Point)->Bool {return is_finite(p.x) && is_finite(p.y) && is_finite(p.z);}
fn normal(n:r.Point)->Bool {return vector(n) && g.len(n)>=0.00000001f64;}
fn ordered(pair:Pair,lo:f64,hi:f64)->Bool {
    return within(pair.low,lo,hi) && within(pair.high,lo,hi) && pair.low<pair.high;
}
// KIT.procedural.environmentFields.medium
pub fn medium(f:Fog)->Result<Fog,String> {
    let q=f.medium;
    if !within(q.density,0f64,2f64) || !within(q.height,0.03f64,128f64) ||
        !within(q.floor,-256f64,256f64) || !normalized(q.cling) || !rgb(f.color) {
        return Err("Invalid height-fog medium");
    }
    return Ok(f);
}
pub fn retain(role:String,amount:f64)->Retention {return Retention{role:role,amount:amount};}
pub fn coatingDefaults()->Profile {
    return Profile{slope:Pair{low:0.28f64,high:0.88f64},blend:Pair{low:0.12f64,high:0.92f64},
        bias:0f64,variation:0.5f64,depth:0f64,shadow:r.point(0.5f64,0.6f64,0.66f64),
        highlight:r.point(0.95f64,0.96f64,0.9f64),retention:[
            retain("other",1f64),retain("foliage",0.84f64),retain("wood",0.8f64),retain("roof",1f64),
            retain("stone",1f64),retain("soil",0.94f64),retain("metal",0.58f64),retain("plaster",0.9f64)]};
}
fn roleCode(s:String,i:u32)->Bool {
    let c=string_byte_at(s,i).fold(fn(byte)=>byte,fn(unit)=>0);
    return (c>=65 && c<=90) || (c>=97 && c<=122) || (i>0 && ((c>=48 && c<=57) || c==45 || c==95));
}
fn validRole(row:Retention)->Bool {
    let n=string_byte_len(row.role);
    let name=row.role;
    return normalized(row.amount) && n>0 && n<=48 && repeat_until(n,true,fn(ok)=>!ok,fn(i)=>fn(ok)=>roleCode(name,i));
}
fn replace(rows:List<Retention>,row:Retention)->List<Retention> {
    var i:u32=0;
    var slot:u32=length(rows);
    for old in rows {if old.role==row.role {slot=i;}i=i+1;}
    if slot==i {return rows.concat([row]);}
    return buffer(rows).set(slot,row).freeze();
}
fn parameters(p:Profile)->Bool {
    return ordered(p.slope,-1f64,1f64) && ordered(p.blend,0f64,1f64) &&
        within(p.bias,-0.5f64,0.5f64) && normalized(p.variation) && within(p.depth,0f64,16f64) &&
        rgb(p.shadow) && rgb(p.highlight);
}
// KIT.procedural.environmentFields.coating.profile
pub fn coatingProfile(raw:Profile)->Result<Profile,String> {
    let rows=foldl(raw.retention,coatingDefaults().retention,fn(row)=>fn(old)=>replace(old,row));
    if !parameters(raw) || length(rows)>64 || length(rows.filter(fn(row)=>!validRole(row)))>0 {
        return Err("Invalid coating bounds, colors or material retention");
    }
    return Ok(Profile{..raw,retention:rows});
}
fn validClock(s:Settings,elapsed:f64)->Bool {
    return within(s.hour,0f64,24f64) && within(s.rate,-24f64,24f64) &&
        within(s.latitude,-90f64,90f64) && within(s.declination,-90f64,90f64) &&
        is_finite(s.north) && is_finite(elapsed) && normalized(s.autumn) && normalized(s.snow) &&
        within(s.wind.x,-20f64,20f64) && within(s.wind.z,-20f64,20f64);
}
fn wrap(x:f64,span:f64)->f64 {return num.remainder(num.remainder(x,span)+span,span);}
fn hourAt(s:Settings,t:f64)->f64 {
    let period=if s.rate==0f64 {0f64} else {24f64/g.abs(s.rate)};
    let scaled=if period>0f64 && is_finite(period) {num.remainder(t,period)} else {t};
    return wrap(s.hour+scaled*s.rate,24f64);
}
// KIT.procedural.environmentFields.evaluate
pub fn evaluate(s:Settings,elapsed:f64)->Result<Environment,String> {
    if !validClock(s,elapsed) {return Err("Invalid environment clock or surface settings");}
    let fog=medium(s.fog)?;
    let hour=hourAt(s,elapsed);
    let clock=light(hour,s.latitude,s.declination,wrap(s.north,360f64));
    let raw=s.profile.fold(fn(p)=>p,fn(unit)=>coatingDefaults());
    let profile=coatingProfile(raw)?;
    return Ok(Environment{hour:hour,clock:clock,fog:fog,autumn:s.autumn,snow:s.snow,wind:s.wind,
        profile:if s.profile==None {None} else {Some(profile)}});
}

record Beam {p:r.Point,radius:f64,intensity:f64,}
// KIT.procedural.environmentFields.opticalDepth
pub fn opticalDepth(from:r.Point,to:r.Point,fog:Fog)->Result<f64,String> {
    if !vector(from) || !vector(to) {return Err("Fog segment needs finite XYZ endpoints");}
    let checked=medium(fog)?;
    return Ok(optical_depth(from,to,checked.medium));
}
// KIT.procedural.environmentFields.scatter
pub fn scatterLight(from:r.Point,to:r.Point,beam:Beam,fog:Fog)->Result<f64,String> {
    if !vector(from) || !vector(to) || !vector(beam.p) || !within(beam.radius,0.001f64,1024f64) ||
        !within(beam.intensity,0f64,64f64) {
        return Err("Invalid fog light or ray");
    }
    let checked=medium(fog)?;
    return Ok(scatter(from,to,beam.p,beam.radius,beam.intensity,checked.medium));
}
record Exposure {normal:r.Point,load:f64,texture:f64,exposure:f64,material:String,}
pub fn sample(n:r.Point,load:f64)->Exposure {
    return Exposure{normal:n,load:load,texture:0.5f64,exposure:1f64,material:"other"};
}
fn validSample(s:Exposure)->Bool {
    return normal(s.normal) && normalized(s.load) && normalized(s.texture) && normalized(s.exposure);
}
// KIT.procedural.environmentFields.deposition
pub fn deposit(s:Exposure,shelter:f64,slope:Pair)->Result<f64,String> {
    if !validSample(s) || !normalized(shelter) || !ordered(slope,-1f64,1f64) {
        return Err("Deposition needs a surface normal and bounded coverage inputs");
    }
    return Ok(deposition(s.normal,s.load,s.exposure,shelter,s.texture,slope.low,slope.high));
}
fn retention(p:Profile,material:String)->f64 {
    var fallback:f64=1f64;
    var found:f64= -1f64;
    for row in p.retention {
        if row.role=="other" {fallback=row.amount;}
        if row.role==material {found=row.amount;}
    }
    return if found>=0f64 {found} else {fallback};
}
fn coverage(s:Exposure,p:Profile)->f64 {
    return coating(s.normal,s.load,s.exposure,s.texture,retention(p,s.material),p.variation,p.slope.low,p.slope.high,p.bias);
}
// KIT.procedural.environmentFields.coating.amount
pub fn coatingAmount(s:Exposure,raw:Profile)->Result<f64,String> {
    if !validSample(s) {return Err("Invalid coating sample");}
    let p=coatingProfile(raw)?;
    return Ok(coverage(s,p));
}
record Coated {amount:f64,depth:f64,color:r.Point,shape:Shape,}
// Apply the same prepared profile to color, coverage and shape. The
// normal displacement and covariance growth preserve the lower 3σ bound.
pub fn coated(s:Exposure,point:r.Point,cov:r.Matrix,color:r.Point,raw:Profile)->Result<Coated,String> {
    if !validSample(s) || !vector(point) || !vector(cov.x) || !vector(cov.y) || !vector(cov.z) || !rgb(color) {
        return Err("Invalid coating sample, color or geometry");
    }
    let p=coatingProfile(raw)?;
    let amount=coverage(s,p);
    let depth=thickness(p.depth,amount,p.blend.low,p.blend.high);
    let result=tint(color,amount,p.shadow,p.highlight,p.blend.low,p.blend.high);
    return Ok(Coated{amount:amount,depth:depth,color:result,shape:shape(point,s.normal,cov,depth)});
}
