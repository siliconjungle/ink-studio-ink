module StudioAnimationReview;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "animation_raised.ink" as raised;
import "animation_events.ink" as events;
import "js_number.ink" as number;
import "js_math.ink" as math;

record Schedule {valid:Bool,times:List<f64>,band:u32,seam:u32,}
record Finding {kind:u32,first:u32,last:u32,frame:u32,distance:f64,angle:f64,}
record Track {gap:f64,seam:Bool,issues:List<Finding>,}
record Motion {delta:r.Point,size:f64,}
record Fix {valid:Bool,values:List<r.Point>,}
record Endpoint {present:Bool,vector:Bool,values:List<f64>,}
record Correction {active:Bool,vector:Bool,neutral:List<f64>,delta:List<f64>,}
record Section {start:f64,end:f64,duration:f64,wraps:Bool,}
fn min(a:u32,b:u32)->u32 {return if a<b {a} else {b};}
fn before(i:u32,n:u32)->u32 {return if i<n {0} else {i-n};}
fn get(points:List<r.Point>,i:u32)->r.Point {return points.at_or(i,r.zero());}
fn missing()->Motion {return Motion{delta:r.zero(),size:0f64};}
fn horizontal(a:r.Point,b:r.Point)->f64 {return raised.review_horizontal([a.x,a.y,a.z],[b.x,b.y,b.z]);}
fn ceiling(value:f64)->f64 {
    let negative=0f64-value;
    let rounded:f64=floor(negative);
    return 0f64-rounded;
}
pub fn schedule(duration:f64,fps:f64)->Schedule {
    let count=ceiling(duration*fps);
    if count>3600f64||duration<=0f64||fps<6f64||fps>120f64 {return Schedule{valid:false,times:[],band:0,seam:0};}
    let n=number.uint32(count);
    let times=buffer_fill(n+1,0f64).freeze().map_indexed(fn(i)=>fn(x)=>f64_from_u32(i)*duration/count);
    let band=math.max(2f64,number.round(count/duration*0.14f64));
    let first=math.max(0f64,count-math.max(band,ceiling(fps*0.24f64)));
    return Schedule{valid:true,times:times,band:number.uint32(math.min(count,band)),seam:number.uint32(first)};
}
fn planted(p:r.Point,ground:f64,height:f64)->Bool {
    return is_finite(ground)&&math.abs(p.y-ground)<=height*0.018f64;
}
fn drift(times:List<f64>,first:u32,last:u32,distance:f64,height:f64)->Bool {
    return times.at_or(last,0f64)-times.at_or(first,0f64)>=0.16f64&&
        distance>=height*0.014f64&&distance<=height*0.18f64;
}
fn footprint(points:List<r.Point>,times:List<f64>,ground:List<f64>,height:f64)->List<Finding> {
    let on=points.map_indexed(fn(i)=>fn(p)=>planted(p,ground.at_or(i,0f64),height));
    var out:Buffer<Finding>=Buffer.empty();
    var first:u32=0;
    var distance:f64=0f64;
    var i:u32=0;
    for p in points {
        let next=get(points,i+1);
        let dt=times.at_or(i+1,0f64)-times.at_or(i,0f64);
        let connected=on.at_or(i,false)&&on.at_or(i+1,false)&&
            horizontal(next,p)<=height*dt*0.65f64&&math.abs(next.y-p.y)<=height*dt*0.15f64;
        if connected {
            distance=math.max(distance,horizontal(next,get(points,first)));
        } else {
            if on.at_or(i,false)&&drift(times,first,i,distance,height) {
                out=out.push(Finding{kind:0,first:first,last:i,frame:quot_or(first+i,2,0),distance:distance,angle:0f64});
            }
            first=i+1;
            distance=0f64;
        }
        i=i+1;
    }
    return out.freeze();
}
fn motion(a:r.Point,b:r.Point)->Motion {
    let d=r.sub(b,a);
    return Motion{delta:d,size:m.len(d)};
}
fn spacing(items:List<Motion>,i:u32,size:f64,height:f64)->Bool {
    if i<2||i+2>=length(items)||size<height*0.025f64 {return false;}
    let left=math.max(items.at_or(i-2,missing()).size,items.at_or(i-1,missing()).size);
    let right=math.max(items.at_or(i+1,missing()).size,items.at_or(i+2,missing()).size);
    let peak=math.max(left,right);
    return peak>=height*0.002f64&&size>=3.2f64*peak;
}
fn bend(items:List<Motion>,i:u32,height:f64)->f64 {
    if i==0||i>=length(items) {return 0f64;}
    let a=items.at_or(i-1,missing());
    let b=items.at_or(i,missing());
    if a.size==0f64||b.size==0f64||math.min(a.size,b.size)<height*0.0025f64 {return 0f64;}
    let cosine=r.dot(a.delta,b.delta)/(a.size*b.size);
    return math.acos(m.clamp(cosine,-1f64,1f64))*180f64/r.pi();
}
fn kink(angles:List<f64>,spikes:List<Bool>,i:u32)->Bool {
    if i<2||i+2>=length(angles) {return false;}
    let angle=angles.at_or(i,0f64);
    let neighbors=math.max(angles.at_or(i-1,0f64),angles.at_or(i+1,0f64));
    return angle>=52f64&&angle<=145f64&&angle-neighbors>=18f64&&!spikes.at_or(i-1,false)&&!spikes.at_or(i,false);
}
fn deviation(points:List<r.Point>,i:u32)->f64 {
    let from=get(points,i-1);
    let point=get(points,i);
    let chord=r.sub(get(points,i+1),from);
    let u=m.clamp(r.dot(r.sub(point,from),chord)/r.dot(chord,chord),0f64,1f64);
    return m.dist(point,m.mad(from,chord,u));
}
fn trajectory(points:List<r.Point>,height:f64)->List<Finding> {
    let items=points.drop(1).map_indexed(fn(i)=>fn(p)=>motion(get(points,i),p));
    let spikes=items.map_indexed(fn(i)=>fn(item)=>spacing(items,i,item.size,height));
    let angles=points.map_indexed(fn(i)=>fn(p)=>bend(items,i,height));
    var out:Buffer<Finding>=Buffer.empty();
    var i:u32=0;
    for item in items {
        if spikes.at_or(i,false) {
            out=out.push(Finding{kind:1,first:i-2,last:i+3,frame:i+1,distance:item.size,angle:0f64});
        }
        if kink(angles,spikes,i) {
            let distance=deviation(points,i);
            if distance>=height*0.0025f64 {
                out=out.push(Finding{kind:2,first:before(i,3),last:min(length(points)-1,i+3),frame:i,
                    distance:distance,angle:angles.at_or(i,0f64)});
            }
        }
        i=i+1;
    }
    return out.freeze();
}
pub fn inspect(points:List<r.Point>,times:List<f64>,ground:List<f64>,height:f64,foot:Bool,loop:Bool,prior:f64)->Track {
    let gap=m.dist(get(points,length(points)-1),get(points,0));
    let issues=if foot {footprint(points,times,ground,height)} else {trajectory(points,height)};
    return Track{gap:gap,seam:loop&&gap>=height*0.025f64&&gap>prior,issues:issues};
}
pub fn order(times:List<f64>,distances:List<f64>)->List<u32> {
    let severity=events.order(distances.map(fn(v)=>-v));
    let indexes=events.order(severity.map(fn(i)=>times.at_or(i,0f64)));
    return indexes.map(fn(i)=>severity.at_or(i,0));
}
pub fn focus(times:List<f64>,band:u32,first:u32,last:u32,loop:Bool,duration:f64)->Section {
    let count=length(times)-1;
    let half=quot_or(count,2,0);
    let seam=min(band,if half==0 {1} else {half});
    let start=times.at_or(if loop {count-seam} else {before(first,band)},0f64);
    let end=times.at_or(if loop {seam} else {min(count,last+band)},0f64);
    let width=if loop {duration-start+end} else {end-start};
    return Section{start:start,end:end,duration:width,wraps:loop};
}
pub fn time_at(s:Section,elapsed:f64,duration:f64)->f64 {
    let t=s.start+number.remainder(number.remainder(elapsed,s.duration)+s.duration,s.duration);
    return if s.wraps&&t>=duration {t-duration} else {t};
}
pub fn sample_time(t:f64,duration:f64)->f64 {return m.clamp(t,0f64,duration);}
pub fn last_key(last:u32,count:u32,release:u32,foot:Bool)->u32 {
    return if foot {min(count,last+release)} else {last};
}
fn cumulative(points:List<r.Point>)->List<f64> {
    var out:Buffer<f64>=buffer([0f64]);
    var previous:r.Point=get(points,0);
    var total:f64=0f64;
    for p in points.drop(1) {
        total=total+m.dist(previous,p);
        out=out.push(total);
        previous=p;
    }
    return out.freeze();
}
fn evenly(points:List<r.Point>,sizes:List<f64>,i:u32)->r.Point {
    let end=length(points)-1;
    if i==0||i==end {return get(points,i);}
    let distance=sizes.at_or(end,0f64)*f64_from_u32(i)/f64_from_u32(end);
    let first:u32=1;
    let k=repeat_until(end,first,fn(id)=>sizes.at_or(id,0f64)>=distance,fn(j)=>fn(id)=>id+1);
    let start=sizes.at_or(k-1,0f64);
    let span=sizes.at_or(k,0f64)-start;
    let t=if span==0f64 {0f64} else {(distance-start)/span};
    return m.lerp(get(points,k-1),get(points,k),t);
}
fn target(points:List<r.Point>,sizes:List<f64>,i:u32,last:u32,kind:u32)->r.Point {
    if kind==1 {return evenly(points,sizes,i);}
    let p=get(points,i);
    let first=get(points,0);
    let end=length(points)-1;
    if kind==2 {
        let u=f64_from_u32(i)/f64_from_u32(end);
        let wave=math.sin(r.pi()*u);
        return m.lerp(p,m.lerp(first,get(points,end),u),0.85f64*(wave*wave));
    }
    let hold=if i<=last {1f64} else {1f64-raised.review_smooth(f64_from_u32(i-last)/f64_from_u32(end-last))};
    return m.lerp(p,r.point(first.x,p.y,first.z),hold);
}
pub fn position_fix(points:List<r.Point>,parents:List<r.Matrix>,last:u32,kind:u32)->Fix {
    var valid:Bool=true;
    for parent in parents {
        if math.abs(m.det(parent))<1e-10f64 {valid=false;}
    }
    if !valid {return Fix{valid:false,values:[]};}
    let sizes=if kind==1 {cumulative(points)} else {[]};
    let values=points.map_indexed(fn(i)=>fn(p)=>
        r.apply(m.inv(parents.at_or(i,r.identity())),r.sub(target(points,sizes,i,last,kind),p)));
    return Fix{valid:true,values:values};
}
fn difference(from:f64,to:f64,multiply:Bool,angle:Bool)->f64 {
    if multiply {return if from>0f64&&to>0f64 {math.max(0.01f64,to/from)} else {1f64};}
    return if angle {raised.short_angle(from,to)} else {to-from};
}
pub fn loop_fix(channel:String,start:Endpoint,end:Endpoint)->Correction {
    let missing=!start.present||!end.present;
    let shape=if end.present {end} else {start};
    let multiply=raised.multiplies(channel);
    let neutral=if multiply {1f64} else {0f64};
    let defaults=shape.values.map(fn(x)=>neutral);
    let from=if end.present {end.values} else {defaults};
    let to=if start.present {start.values} else {defaults};
    if channel=="show"||(channel=="turn"&&missing)||(!missing&&start.vector!=end.vector)||length(from)!=length(to) {
        return Correction{active:false,vector:false,neutral:[],delta:[]};
    }
    let delta=from.map_indexed(fn(i)=>fn(v)=>difference(v,to.at_or(i,neutral),multiply,channel=="rot"));
    var changed:Bool=false;
    for x in delta {if x!=neutral {changed=true;}}
    return Correction{active:changed,vector:shape.vector,neutral:defaults,delta:delta};
}
