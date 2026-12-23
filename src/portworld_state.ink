module StudioWorldState;
import "portworld_core.ink" as core;
import "portworld_transitions.ink" as raised;
import "js_number.ink" as number;
import "js_math.ink" as m;
import "rig.ink" as r;

// Shared world codecs and validation. Object keys and foreign values
// remain in the host. All numeric and textual checks use the same kernels.
pub fn identifier(s:String)->Bool {return core.identifier(s);}
pub fn safe_key(s:String)->Bool {return core.safe_key(s);}
pub fn allowed(keys:List<String>,names:List<String>)->Bool {return core.allowed(keys,names);}
pub fn path_key(s:String)->Bool {return core.path_key(s);}
pub fn child_path(p:String,key:String,array:Bool)->String {return core.child_path(p,key,array);}
pub fn comparable(a:Bool,b:Bool,same:Bool,n:u32,k:u32)->Bool {return core.comparable(a,b,same,n,k);}
pub fn pointer(parts:List<List<String>>)->List<core.Token> {return core.pointer(parts);}
pub fn selector_length(n:u32)->Bool {return core.selector_length(n);}
pub fn endpoint(parts:List<String>)->Bool {return core.endpoint(parts);}
pub fn bounded(value:f64,lo:f64,hi:f64)->Bool {return is_finite(value)&&value>=lo&&value<=hi;}
pub fn integer(value:f64,lo:f64,hi:f64)->Bool {return bounded(value,lo,hi)&&floor(value)==value;}
pub fn valid_generation(value:f64)->Bool {return integer(value,1f64,9007199254740991f64);}
pub fn transpose(a:r.Matrix)->r.Matrix {return r.transpose(a);}
fn near_row(a:r.Point,b:r.Point)->Bool {
    return m.abs(a.x-b.x)<1e-4f64&&m.abs(a.y-b.y)<1e-4f64&&m.abs(a.z-b.z)<1e-4f64;
}
pub fn orientation(a:r.Matrix)->Bool {
    let det=r.dot(a.x,r.cross(a.y,a.z));
    let gram=r.multiply(r.transpose(a),a);
    let unit=r.identity();
    return m.abs(det-1f64)<1e-4f64&&near_row(gram.x,unit.x)&&near_row(gram.y,unit.y)&&near_row(gram.z,unit.z);
}
pub fn first_collision(occupied:List<Bool>)->u32 {
    let n=length(occupied);
    return repeat_until(n,n,fn(found)=>found!=n,fn(i)=>fn(old)=>if occupied.at_or(i,false) {i} else {old});
}
// Following more links than there are members implies an attachment cycle.
pub fn disconnected(parents:List<u32>,root:u32)->u32 {
    let n=length(parents);
    var invalid:u32=n;
    var i:u32=0;
    for parent in parents {
        if invalid==n&&i!=root {
            let end=repeat_until(n,parent,fn(x)=>x==root||x>=n,fn(k)=>fn(x)=>parents.at_or(x,n));
            if end!=root {invalid=i;}
        }
        i=i+1;
    }
    return invalid;
}
pub fn capacity(groups:u32,generation:f64)->Bool {return groups<4096&&generation<9007199254740991f64;}
pub fn unique_members(count:u32,duplicates:List<Bool>)->Bool {
    return count+length(duplicates)<=10000&&first_collision(duplicates)==length(duplicates);
}
pub fn next_generation(generation:f64)->f64 {return generation+1f64;}
record Invalidations {previous:Bool,current:Bool,}
pub fn invalidate(exists:Bool,moved:Bool,prior:Bool,loaded:Bool,changed:Bool)->Invalidations {
    return Invalidations{previous:exists&&moved&&prior,current:!exists||moved||prior!=loaded||(loaded&&changed)};
}
pub fn travel_status(current:Bool,available:Bool,same:Bool,occupied:Bool)->String {
    if !current {return "stale-entity";}
    if !available {return "unavailable-entity";}
    if !same {return "entity-identity";}
    return if occupied {"occupied-entity"} else {""};
}
pub fn scene_members(placed:List<Bool>,loaded:List<Bool>,onlyLoaded:Bool)->List<u32> {
    var result:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for here in placed {
        if here&&(!onlyLoaded||loaded.at_or(i,false)) {result=result.push(i);}
        i=i+1;
    }
    return result.freeze();
}

record Meter {min:f64,max:f64,initial:f64,perTick:f64,}
record Window {start:f64,end:f64,}
record Schedule {phase:f64,open:Bool,}
pub fn meter_valid(row:Meter)->Bool {
    return bounded(row.min,-1e9f64,1e9f64)&&bounded(row.max,-1e9f64,1e9f64)&&row.min<row.max&&
        bounded(row.initial,row.min,row.max)&&bounded(row.perTick,-1e9f64,1e9f64);
}
pub fn window_valid(start:f64,end:f64,cycle:f64)->Bool {
    return integer(start,0f64,cycle-1f64)&&integer(end,0f64,cycle)&&start!=end;
}
pub fn schedule(windows:List<Window>,tick:f64,cycle:f64)->Schedule {
    let phase=number.remainder(tick,cycle);
    let open=foldl(windows,false,fn(w)=>fn(v)=>v||raised.windowOpen(w.start,w.end,phase));
    return Schedule{phase:phase,open:open};
}
pub fn score(values:List<f64>,weights:List<f64>)->f64 {
    let products=weights.map_indexed(fn(i)=>fn(weight)=>weight*values.at_or(i,m.nan()));
    return foldl(products,0f64,fn(x)=>fn(sum)=>sum+x);
}
fn cap(row:Meter,x:f64)->f64 {
    return raised.meterClamp(raised.Shape_meterClamp_0{min:row.min,max:row.max},x);
}
pub fn advance(meters:List<Meter>,values:List<f64>,rates:List<f64>,elapsed:f64)->List<f64> {
    return meters.map_indexed(fn(i)=>fn(row)=>cap(row,values.at_or(i,m.nan())+(row.perTick+rates.at_or(i,0f64))*elapsed));
}
pub fn apply_effects(meters:List<Meter>,values:List<f64>,effects:List<f64>)->List<f64> {
    return meters.map_indexed(fn(i)=>fn(row)=>cap(row,values.at_or(i,m.nan())+effects.at_or(i,0f64)));
}
pub fn compare(op:String,value:f64,target:f64)->Bool {
    if !is_finite(value)||!is_finite(target) {return false;}
    if op=="lt" {return value<target;}
    if op=="lte" {return value<=target;}
    if op=="gt" {return value>target;}
    return value>=target;
}
pub fn logical(all:Bool,values:List<Bool>)->Bool {
    if all {return foldl(values,true,fn(x)=>fn(ok)=>ok&&x);}
    return foldl(values,false,fn(x)=>fn(ok)=>ok||x);
}


// Shared per-axis state for all controller modes. The host represents
// unobserved measurements as null, distinct from a measured zero.
record Params {lo:f64,hi:f64,rise:f64,fall:f64,constant:f64,kp:f64,ki:f64,kd:f64,bias:f64,tau:f64,imin:f64,imax:f64,}
record Relay {low:f64,high:f64,on:f64,off:f64,}
record Prior {value:f64,integral:f64,derivative:f64,active:Bool,observed:Bool,measurement:f64,}
record Input {target:f64,measurement:f64,feed:f64,observed:Bool,}
record Control {raw:f64,p:f64,i:f64,d:f64,active:Bool,limited:Bool,valid:Bool,}
record Step {value:f64,raw:f64,error:f64,proportional:f64,integral:f64,derivative:f64,active:Bool,
    rateLimited:Bool,rangeLimited:Bool,integralLimited:Bool,status:u32,}
pub fn start_value(mode:String,active:Bool,relay:Relay,lo:f64,hi:f64)->f64 {
    let raw=if mode=="hysteresis" {if active {relay.on} else {relay.off}} else {0f64};
    return raised.clamp(raw,lo,hi);
}
fn simple(raw:f64,active:Bool)->Control {
    return Control{raw:raw,p:0f64,i:0f64,d:0f64,active:active,limited:false,valid:true};
}
fn control(mode:String,row:Params,relay:Relay,prior:Prior,input:Input,error:f64,dt:f64,lo:f64,hi:f64)->Control {
    if mode=="follow" {return simple(raised.mix(prior.value,input.target,raised.gain(dt,row.constant)),false);}
    if mode=="hysteresis" {
        let active=raised.hysteresis(prior.active,error,relay.low,relay.high);
        return simple(if active {relay.on} else {relay.off},active);
    }
    let proportional=row.kp*error;
    let slope=if row.kd==0f64||!prior.observed {0f64} else {-row.kd*((input.measurement-prior.measurement)/dt)};
    let derivative=raised.mix(prior.derivative,slope,raised.gain(dt,row.tau));
    let base=raised.pid_base(row.bias,input.feed,proportional,derivative);
    let candidate=raised.pid_candidate(prior.integral,row.ki,error,dt);
    let preferred=raised.clamp(candidate,row.imin,row.imax);
    let integral=raised.pidIntegral(preferred,prior.integral,hi,lo,base);
    return Control{raw:base+integral,p:proportional,i:integral,d:derivative,active:false,limited:integral!=candidate,
        valid:is_finite(base)&&is_finite(candidate)};
}
pub fn step_axis(mode:String,row:Params,relay:Relay,prior:Prior,input:Input,dt:f64)->Step {
    let error=input.target-(if input.observed {input.measurement} else {prior.value});
    let lower=raised.pid_lower(row.lo,prior.value,row.fall,dt);
    let upper=raised.pid_upper(row.hi,prior.value,row.rise,dt);
    let output=control(mode,row,relay,prior,input,error,dt,lower,upper);
    let ranged=raised.clamp(output.raw,row.lo,row.hi);
    let value=raised.clamp(ranged,lower,upper);
    let ok=is_finite(error)&&is_finite(output.raw)&&is_finite(value)&&is_finite(output.p)&&is_finite(output.i)&&is_finite(output.d);
    return Step{value:value,raw:output.raw,error:error,proportional:output.p,integral:output.i,derivative:output.d,
        active:output.active,rateLimited:value!=ranged,rangeLimited:ranged!=output.raw,integralLimited:output.limited,
        status:if !output.valid {1} else {if ok {0} else {2}}};
}
record Time {time:f64,steps:f64,valid:Bool,}
pub fn next_time(now:f64,steps:f64,dt:f64)->Time {
    let time=now+dt;
    let next=steps+1f64;
    return Time{time:time,steps:next,valid:core.positive(dt)&&is_finite(time)&&time>now&&integer(next,-9007199254740991f64,9007199254740991f64)};
}


// Arrays accept the canonical nonnegative decimal index or the append
// position. Validate as text before letting the host update a property.
pub fn edit_index(s:String,size:f64)->Bool {
    let n=string_byte_len(s);
    if n==0||n>10 {return false;}
    var valid:Bool=true;
    var value:f64=0f64;
    for i in 0..10 {
        if i<n {
            let digit=string_byte_at(s,i).fold(fn(x)=>x,fn(unit)=>0);
            valid=valid&&digit>=48&&digit<=57&&(i!=0||digit!=48||n==1);
            value=value*10f64+(f64_from_u32(digit)-48f64);
        }
    }
    return valid&&value<=size;
}
pub fn write_action(array:Bool,remove:Bool,present:Bool,equal:Bool)->String {
    if !remove {return if equal {"skip"} else {"set"};}
    if !present {return "missing";}
    return if array {"splice"} else {"delete"};
}
pub fn edit_op(op:String)->String {
    if op=="test"||op=="merge"||op=="set"||op=="remove" {return op;}
    return "invalid";
}
fn prefix_of(s:String,prefix:String)->Bool {
    return string_find(s,prefix,0).fold(fn(i)=>i==0,fn(unit)=>false);
}
pub fn local_name(owner:String,key:String)->String {
    return if key=="@root" {owner} else {string_concat(string_concat(owner,"."),key)};
}
pub fn local_port(owner:String,key:String,pin:String)->String {
    return string_concat(string_concat(local_name(owner,key),"/"),pin);
}
pub fn owned(owner:String,key:String,entity:Bool)->Bool {
    return (entity&&key==owner)||prefix_of(key,string_concat(owner,"."));
}
pub fn members(keys:List<String>,prefix:String)->List<String> {return keys.filter(fn(k)=>prefix_of(k,prefix));}
pub fn local(key:String,prefix:String)->String {
    return string_slice(key,string_byte_len(prefix),string_byte_len(key)).fold(fn(s)=>s,fn(unit)=>"");
}
pub fn attachment_ok(parent:Bool,root:Bool,member:Bool)->Bool {return !parent||root||member;}
pub fn reference_kind(root:Bool,local:Bool,port:Bool)->String {
    if root {return "root";}
    if local {return "local";}
    return if port {"port"} else {"other"};
}

// Query adapters keep opaque body identities and host calls in JavaScript.
pub fn body_query(probe:Bool,bodies:Bool,boarding:Bool,support:Bool,callback:Bool)->Bool {
    return probe&&bodies&&(!boarding||(support&&callback));
}
pub fn body_result(ok:Bool,record:Bool)->Bool {return ok&&record;}
pub fn support_height(low:f64,high:f64)->f64 {return (low+high)*0.5f64;}
pub fn padding(value:f64)->Bool {return is_finite(value)&&value>=0f64;}
pub fn response_valid(traction:f64,downhill:f64,drift:Bool)->Bool {
    return padding(traction)&&padding(downhill)&&drift;
}
pub fn launch_valid(speed:f64,bounce:f64,impact:f64,axis:r.Point)->Bool {
    return padding(speed)&&bounded(bounce,0f64,1f64)&&padding(impact)&&core.magnitude(axis)>=1e-8f64;
}
pub fn gravity_axis(axis:r.Point)->Bool {
    return m.abs(axis.x)<=1e6f64&&m.abs(axis.y)<=1e6f64&&m.abs(axis.z)<=1e6f64&&core.magnitude(axis)>1e-8f64;
}
pub fn up_axis(input:r.Point,explicit:Bool)->r.Point {
    let axis=if explicit {input} else {r.point(-input.x,-input.y,-input.z)};
    let length=core.magnitude(axis);
    if length<=1e-9f64 {return r.point(0f64,1f64,0f64);}
    return r.point(axis.x/length,axis.y/length,axis.z/length);
}
pub fn climbable(yes:Bool,enabled:Bool,value:f64)->Bool {return yes||enabled||value>0f64;}
pub fn medium_kind(y:f64,surface:f64)->String {return if y<surface {"water"} else {"air"};}

// Agent travel uses the same metric and equality checks as storage.
pub fn travel_point(p:r.Point)->Bool {
    return m.abs(p.x)<=1e6f64&&m.abs(p.y)<=1e6f64&&m.abs(p.z)<=1e6f64;
}
pub fn inside(p:r.Point,lo:r.Point,hi:r.Point)->Bool {
    return p.x>=lo.x&&p.y>=lo.y&&p.z>=lo.z&&p.x<=hi.x&&p.y<=hi.y&&p.z<=hi.z;
}
pub fn travel_distance(a:r.Point,b:r.Point)->f64 {return core.magnitude(r.sub(a,b));}
pub fn travel_points(points:List<r.Point>,closed:Bool,seats:Bool)->Bool {
    var i:u32=0;
    var valid:Bool=true;
    for p in points {
        if !travel_point(p) {valid=false;}
        if i>0 {
            let start=if seats {0} else {i-1};
            let hit=repeat_until(i-start,false,fn(done)=>done,fn(j)=>fn(old)=>travel_distance(points.at_or(start+j,r.zero()),p)<=1e-7f64);
            if hit {valid=false;}
        }
        i=i+1;
    }
    return valid&&(!closed||travel_distance(points.at_or(0,r.zero()),points.at_or(i-1,r.zero()))>1e-7f64);
}
pub fn dock_port(ride:String,dock:String)->String {return string_concat(string_concat(string_concat("dock.",ride),"."),dock);}
pub fn seat_point(origin:r.Point,offset:r.Point,rotated:Bool,rotation:r.Matrix)->r.Point {
    return if rotated {core.physical(origin,rotation,offset)} else {r.add(origin,offset)};
}
pub fn seat_velocity(position:r.Point,previous:r.Point,dt:f64)->r.Point {
    return r.scale(r.sub(position,previous),1f64/dt);
}
pub fn seat_forward(rotation:r.Matrix)->r.Point {return r.apply(rotation,r.point(0f64,0f64,1f64));}
pub fn vector_length(p:r.Point)->f64 {return core.magnitude(p);}
pub fn unchanged(a:r.Point,b:r.Point)->Bool {return core.same_vector(a,b);}
record Walking {index:f64,direction:f64,}
pub fn walking(reverse:Bool,count:f64)->Walking {
    return Walking{index:if reverse {count-1f64} else {0f64},direction:if reverse {-1f64} else {1f64}};
}
pub fn next_waypoint(index:f64,direction:f64,count:f64,closed:Bool)->f64 {
    let next=index+direction;
    if !closed {return next;}
    return if next<0f64 {count-1f64} else {if next>=count {0f64} else {next}};
}
pub fn walker_valid(index:f64,direction:f64,count:f64)->Bool {
    return integer(index,0f64,count-1f64)&&m.abs(direction)==1f64;
}
pub fn rider_valid(since:f64,approach:f64,queue:Bool,riding:Bool,seat:f64,count:f64)->Bool {
    return integer(since,0f64,10000000f64)&&padding(approach)&&(queue||(riding&&integer(seat,0f64,count-1f64)));
}
pub fn queue_order(t:f64,other:f64,d:f64,e:f64)->f64 {
    return if t==other {d-e} else {t-other};
}
pub fn dock_reachable(a:r.Point,b:r.Point,reach:f64)->Bool {return travel_distance(a,b)<=reach;}

pub fn controller_positive(x:f64)->Bool {return core.positive(x);}
pub fn checkpoint_valid(value:f64,integral:f64,lo:f64,hi:f64,imin:f64,imax:f64,steps:f64,follow:Bool,observed:Bool)->Bool {
    return bounded(value,lo,hi)&&bounded(integral,imin,imax)&&(steps==0f64||follow||observed);
}
record Limits {rateLimited:Bool,rangeLimited:Bool,integralLimited:Bool,}
pub fn limited(rows:List<Limits>)->Bool {
    return foldl(rows,false,fn(row)=>fn(found)=>found||row.rateLimited||row.rangeLimited||row.integralLimited);
}

record Axis {params:Params,previous:Prior,input:Input,}
pub fn controller_step(mode:String,relay:Relay,axes:List<Axis>,dt:f64)->List<Step> {
    return axes.map(fn(axis)=>step_axis(mode,axis.params,relay,axis.previous,axis.input,dt));
}
pub fn controller_bounds(lo:f64,hi:f64,imin:f64,imax:f64)->Bool {
    return lo<=hi&&imin<=0f64&&imax>=0f64;
}
pub fn restore_members(generation:f64,next:f64,seen:Bool,count:u32,duplicates:List<Bool>)->Bool {
    return generation<next&&!seen&&unique_members(count,duplicates);
}
pub fn loading_action(before:Bool,after:Bool)->String {
    return if before==after {"keep"} else {if after {"check"} else {"unload"}};
}
pub fn matches_handle(generation:f64,requested:f64,same:Bool)->Bool {
    return same&&generation==requested;
}
