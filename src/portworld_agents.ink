module StudioWorldAgents;
import "portworld_core.ink" as core;
import "portworld_state.ink" as state;
import "rig.ink" as r;
import "js_math.ink" as m;
import "portworld_agent_math.ink" as math;
import "js_number.ink" as number;

pub fn travelStep(a:f64,b:f64)->f64 {return math.travelStep(a,b);}
pub fn queueGap(a:f64,b:f64,c:f64)->f64 {return math.queueGap(a,b,c);}
pub fn rankGap(a:f64,b:f64,c:f64)->f64 {return math.rankGap(a,b,c);}
pub fn rowOffset(a:f64,b:f64,c:f64)->f64 {return math.rowOffset(a,b,c);}
pub fn slotOffset(a:f64,b:f64,c:f64)->f64 {return math.slotOffset(a,b,c);}
pub fn sections(a:f64,b:f64)->f64 {return math.sections(a,b);}
pub fn stride(a:f64)->f64 {return math.stride(a);}
pub fn clampTime(a:f64,b:f64,c:f64)->f64 {return math.clampTime(a,b,c);}

pub fn integer(n:f64,a:f64,b:f64)->Bool {return state.integer(n,a,b);}
pub fn bounded(n:f64,a:f64,b:f64)->Bool {return state.bounded(n,a,b);}
pub fn allowed(keys:List<String>,names:List<String>)->Bool {return core.allowed(keys,names);}
pub fn is_array(array:Bool,view:Bool,numeric_length:Bool)->Bool {return array||view&&numeric_length;}
pub fn is_record(object:Bool,empty:Bool,array:Bool)->Bool {return object&&!empty&&!array;}

// Truthiness never invokes valueOf on the supplied object.
pub fn truth(kind:String,value:f64)->Bool {
    if kind=="object"||kind=="function"||kind=="symbol" {return true;}
    if kind=="undefined"||kind=="null" {return false;}
    return number.truthy(value);
}
// A primitive string only owns length and its in-range UTF-16 indices.
// Ordinary objects, callable objects and keys with conversion hooks need
// the host's [[GetOwnProperty]] and ToPropertyKey operations.
pub fn probe(kind:String,size:u32,length_key:Bool,index:f64,coerce:Bool)->String {
    if kind=="null"||kind=="undefined" {return "absent";}
    if kind=="object"||kind=="function"||coerce {return "host";}
    if kind=="string"&&(length_key||index>=0f64&&index<f64_from_u32(size)&&floor(index)==index) {return "own";}
    return "absent";
}
pub fn same_number(a:f64,b:f64)->Bool {return number.strict_equal(a,b);}
pub fn same(a:List<f64>,b:List<f64>)->Bool {
    var result:Bool=length(a)==length(b);
    var i:u32=0;
    for value in a {
        result=result&&value==b.at_or(i,0f64);
        i=i+1;
    }
    return result;
}
pub fn dot(a:r.Point,b:r.Point)->f64 {return r.dot(a,b);}
pub fn add(a:r.Point,b:r.Point)->r.Point {return r.add(a,b);}
pub fn sub(a:r.Point,b:r.Point)->r.Point {return r.sub(a,b);}
pub fn cross(a:r.Point,b:r.Point)->r.Point {return r.cross(a,b);}
pub fn mul(a:r.Point,k:f64)->r.Point {return r.scale(a,k);}
pub fn mad(a:r.Point,b:r.Point,k:f64)->r.Point {return add(a,mul(b,k));}
pub fn len(a:r.Point)->f64 {return core.magnitude(a);}
pub fn dist(a:r.Point,b:r.Point)->f64 {return len(sub(a,b));}

record Steer {reached:Bool,value:r.Point,}
pub fn steer(a:r.Point,b:r.Point,amount:f64)->Steer {
    let delta=sub(b,a);
    let size=len(delta);
    if size<=amount {return Steer{reached:true,value:b};}
    return Steer{reached:false,value:mad(a,delta,amount/size)};
}
pub fn separation(a:r.Point,b:r.Point,p:r.Point,radius:f64,height:f64,other_radius:f64,other_height:f64)->Bool {
    let eps=1e-7f64;
    if m.min(a.y,b.y)>=p.y+other_height-eps||m.max(a.y,b.y)+height<=p.y+eps {return true;}
    let d=sub(b,a);
    let x=sub(a,p);
    let span=d.x*d.x+d.z*d.z;
    let projection=d.x*x.x+d.z*x.z;
    if span<=eps*eps {return true;}
    let t=m.max(0f64,m.min(1f64,-projection/span));
    let required=radius+other_radius;
    let limit=required*required-eps;
    if x.x*x.x+x.z*x.z<limit&&projection>=0f64 {return true;}
    let at=mad(x,d,t);
    return at.x*at.x+at.z*at.z>=limit;
}
pub fn hit(x:List<f64>,y:List<f64>,radius:f64,half:f64,size:f64,low_y:f64,high_y:f64)->f64 {
    let low=[-radius,-half-radius,low_y];
    let high=[size+radius,half+radius,high_y];
    var start:f64=0f64;
    var stop:f64=1f64;
    var i:u32=0;
    var missed:Bool=false;
    for v in x {
        let delta=y.at_or(i,0f64)-v;
        let a=low.at_or(i,0f64);
        let b=high.at_or(i,0f64);
        if m.abs(delta)<1e-7f64 {
            if v<a||v>b {missed=true;}
        } else {
            let l=(a-v)/delta;
            let h=(b-v)/delta;
            start=m.max(start,m.min(l,h));
            stop=m.min(stop,m.max(l,h));
            if start>stop {missed=true;}
        }
        i=i+1;
    }
    return if missed {-1f64} else {start};
}
record Issue {sequence:f64,waiting:u32,append:Bool,interrupt:Bool,}
pub fn issue(serial:f64,active:Bool,paused:u32,queued:u32,mode:String)->Issue {
    let append=mode=="append"&&(active||paused>0||queued>0);
    let waiting=paused+queued;
    return Issue{sequence:serial+1f64,waiting:if active||append {waiting+1} else {waiting},append:append,interrupt:active&&mode=="interrupt"};
}
record OrderRow {exists:Bool,named:Bool,numbered:Bool,}
record Cancellation {clear_active:Bool,paused:List<u32>,queued:List<u32>,removed:List<u32>,}
pub fn cancel(rows:List<OrderRow>,suspended:u32,all:Bool)->Cancellation {
    var removed:Buffer<u32>=Buffer.empty();
    var paused:Buffer<u32>=Buffer.empty();
    var queued:Buffer<u32>=Buffer.empty();
    var active:Bool=false;
    var i:u32=0;
    for row in rows {
        if row.exists&&(all||row.named||row.numbered) {
            removed=removed.push(i);
            active=active||i==0;
        } else {
            if i>0&&i<=suspended {paused=paused.push(i);}
            if i>suspended {queued=queued.push(i);}
        }
        i=i+1;
    }
    return Cancellation{clear_active:active,paused:paused.freeze(),queued:queued.freeze(),removed:removed.freeze()};
}
record TimeRow {entered:f64,duration:f64,}
pub fn deadlines(rows:List<TimeRow>,cursor:f64)->List<u32> {
    var result:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for row in rows {
        if row.duration>0f64&&row.entered+row.duration<=cursor+1e-8f64 {result=result.push(i);}
        i=i+1;
    }
    return result.freeze();
}
pub fn schedule(rows:List<TimeRow>,finish:f64,operation:f64)->f64 {
    var next:f64=m.min(finish,operation);
    for row in rows {
        if row.duration>0f64 {next=m.min(next,row.entered+row.duration);}
    }
    return next;
}
record Phase {finished:Bool,index:u32,retain:List<u32>,}
pub fn advance(index:u32,size:u32,action_keys:List<Bool>)->Phase {
    var result:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for key in action_keys {
        if key {result=result.push(i);}
        i=i+1;
    }
    return Phase{finished:index+1==size,index:index+1,retain:result.freeze()};
}
pub fn ranked(scores:List<f64>)->List<u32> {
    var slots:Buffer<u32>=buffer_fill(length(scores),0);
    var i:u32=0;
    for score in scores {
        var rank:u32=0;
        var j:u32=0;
        for other in scores {
            if other>score||other==score&&j<i {rank=rank+1;}
            j=j+1;
        }
        slots=slots.set(rank,i);
        i=i+1;
    }
    return slots.freeze();
}
record Polygon {area:f64,center:r.Point,normal:r.Point,}
pub fn polygon(points:List<r.Point>)->Polygon {
    let zero=r.point(0f64,0f64,0f64);
    let a=points.at_or(0,zero);
    var area:f64=0f64;
    var weight:r.Point=zero;
    var vector:r.Point=zero;
    var i:u32=1;
    for point in points {
      if i+1<length(points) {
        let b=sub(points.at_or(i,zero),a);
        let c=sub(points.at_or(i+1,zero),a);
        let normal=cross(b,c);
        let measure=len(normal)*0.5f64;
        area=area+measure;
        vector=add(vector,normal);
        weight=mad(weight,add(b,c),measure/3f64);
        i=i+1;
      }
    }
    let norm=len(vector);
    if !core.positive(area)||!core.positive(norm) {return Polygon{area:0f64,center:zero,normal:zero};}
    return Polygon{area:area,center:mad(a,weight,1f64/area),normal:mul(vector,1f64/norm)};
}
