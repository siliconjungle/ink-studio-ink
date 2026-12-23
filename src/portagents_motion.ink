module StudioMotionSound;
import "portagents_motionmath.ink" as m;
import "portagents_contract.ink" as c;

record Range {lo:f64,hi:f64,start:f64,end:f64,}
record Settings {shape:String,exponent:f64,attack:f64,release:f64,missing:String,fallback:f64,curve:String,}
record Reading {sample:f64,raw:f64,missing:Bool,cut:Bool,}
record Point {at:f64,value:f64,}
record Evidence {target:f64,value:f64,}
record Lane {points:List<Point>,observations:List<Evidence>,missing:u32,error:String,}
record Points {values:Buffer<Point>,size:u32,last:f64,}
pub fn id(name:String)->Bool {return c.identifier(name,false);}
pub fn sampleRate(rate:f64)->Bool {return c.integer(rate,8000f64,96000f64);}
pub fn position(at:f64,rate:f64)->Bool {return c.integer(at,0f64,3600f64*rate);}
pub fn validRange(r:Range)->Bool {return r.lo<r.hi&&is_finite(r.hi-r.lo)&&is_finite(r.end-r.start);}
pub fn validSettings(s:Settings,explicit:Bool)->Bool {
    return (s.shape=="linear"||s.shape=="smoothstep"||s.shape=="power")&&(!explicit||s.shape=="power")&&
        s.exponent>=0.05f64&&s.exponent<=20f64&&s.attack>=0f64&&s.attack<=60f64&&s.release>=0f64&&s.release<=60f64&&
        is_finite(s.fallback)&&(s.missing=="fallback"||s.missing=="hold")&&(s.curve=="linear"||s.curve=="hold");
}
pub fn mapRange(value:f64,r:Range,shape:String,exponent:f64)->f64 {
    return m.mapRange(value,r.lo,r.hi,r.start,r.end,shape,exponent);
}
fn append(points:Points,at:f64,value:f64)->Points {
    let p=Point{at:at,value:value};
    if points.last==at {return Points{values:points.values.set(points.size-1,p),size:points.size,last:at};}
    return Points{values:points.values.push(p),size:points.size+1,last:at};
}
fn update(state:f64,s:Settings,r:Range,row:Reading,previous:f64,rate:f64)->Evidence {
    let fallback=if s.missing=="hold"&&!row.cut {state} else {s.fallback};
    let target=if row.missing {fallback} else {mapRange(row.raw,r,s.shape,s.exponent)};
    let tau=if target>state {s.attack} else {s.release};
    let value=if previous<0f64||row.cut {target} else {m.smooth(state,target,tau,row.sample,previous,rate)};
    return Evidence{target:target,value:value};
}
pub fn lane(s:Settings,r:Range,rows:List<Reading>,rate:f64)->Lane {
    var points:Points=Points{values:buffer_fill(1,Point{at:0f64,value:s.fallback}),size:1,last:0f64};
    var observations:Buffer<Evidence>=Buffer.empty();
    var state:f64=s.fallback;
    var previous:f64=-1f64;
    var missing:u32=0;
    var error:String="";
    for row in rows {
        if error=="" {
            if row.sample<=previous {error="duplicate";} else {
                if row.missing {missing=missing+1;}
                if (previous<0f64||row.cut)&&row.sample>0f64 {points=append(points,row.sample-1f64,state);}
                let result=update(state,s,r,row,previous,rate);
                state=result.value;
                if !is_finite(state) {error="overflow";}
                previous=row.sample;
                observations=observations.push(result);
                points=append(points,row.sample,state);
            }
        }
    }
    if error==""&&points.size>2048 {error="limit";}
    return Lane{points:points.values.freeze(),observations:observations.freeze(),missing:missing,error:error};
}
record Search {low:u32,high:u32,}
fn bisect(keys:List<f64>,at:f64,s:Search)->Search {
    let mid=wrapping_shr(s.low+s.high,1);
    if keys.at_or(mid,0f64)<=at {return Search{low:mid+1,high:s.high};}
    return Search{low:s.low,high:mid};
}
fn upper(keys:List<f64>,at:f64)->u32 {
    return repeat_until(32,Search{low:0,high:length(keys)},fn(s)=>s.low>=s.high,fn(i)=>fn(s)=>bisect(keys,at,s)).low;
}
record Sample {value:f64,next:u32,}
pub fn sample(points:List<Point>,observations:List<f64>,at:f64,hold:Bool)->Sample {
    let boundary=upper(points.map(fn(p)=>p.at),at);
    let index=if boundary==0 {0} else {boundary-1};
    let left=points.at_or(index,Point{value:0f64,at:0f64});
    let right=points.at_or(index+1,left);
    let value=if hold||index+1>=length(points) {left.value} else {m.interpolate(left.value,right.value,at,left.at,right.at)};
    return Sample{value:value,next:upper(observations,at)};
}
