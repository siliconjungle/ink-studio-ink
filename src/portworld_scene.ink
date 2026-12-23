module StudioWorldScene;
import "rig.ink" as r;
import "portworld_core.ink" as core;
import "portworld_state.ink" as state;
import "portworld_dynamics.ink" as dynamics;
import "js_math.ink" as m;

pub fn identifier(s:String)->Bool {return core.identifier(s);}
pub fn safe_key(s:String)->Bool {return core.safe_key(s);}
pub fn allowed(keys:List<String>,names:List<String>)->Bool {return core.allowed(keys,names);}
pub fn path_key(s:String)->Bool {return core.path_key(s);}
pub fn child_path(p:String,key:String,array:Bool)->String {return core.child_path(p,key,array);}
pub fn comparable(a:Bool,b:Bool,same:Bool,x:u32,y:u32)->Bool {return core.comparable(a,b,same,x,y);}
pub fn bounded(x:f64,lo:f64,hi:f64)->Bool {return state.bounded(x,lo,hi);}
pub fn integer(x:f64,lo:f64,hi:f64)->Bool {return state.integer(x,lo,hi);}
pub fn positive(x:f64)->Bool {return core.positive(x);}
pub fn add(a:r.Point,b:r.Point)->r.Point {return r.add(a,b);}
pub fn sub(a:r.Point,b:r.Point)->r.Point {return r.sub(a,b);}
pub fn transpose(matrix:r.Matrix)->r.Matrix {return r.transpose(matrix);}
pub fn apply(matrix:r.Matrix,p:r.Point)->r.Point {return r.apply(matrix,p);}
pub fn physical(p:r.Point,matrix:r.Matrix,v:r.Point)->r.Point {return core.physical(p,matrix,v);}
pub fn distance(a:r.Point,b:r.Point)->f64 {return state.travel_distance(a,b);}
pub fn length_of(p:r.Point)->f64 {return core.magnitude(p);}
pub fn combine(a:r.Transform,b:r.Transform)->r.Transform {
    return r.Transform{offset:physical(a.offset,a.axes,b.offset),axes:r.multiply(a.axes,b.axes)};
}
fn unit_axis(p:r.Point)->Bool {return m.abs(length_of(p)-1f64)<1e-6f64;}
pub fn rigid(matrix:r.Matrix)->Bool {
    let axes=r.transpose(matrix);
    return unit_axis(axes.x)&&unit_axis(axes.y)&&unit_axis(axes.z)&&distance(r.cross(axes.x,axes.y),axes.z)<1e-6f64;
}
pub fn basis(up:r.Point,heading:r.Point)->r.Matrix {
    let axis=dynamics.direction(up);
    let projected=core.tangent(heading,axis);
    let base=if m.abs(axis.y)<0.9f64 {r.point(0f64,1f64,0f64)} else {r.point(1f64,0f64,0f64)};
    let facing=if length_of(projected)>1e-9f64 {dynamics.direction(projected)} else {dynamics.direction(r.cross(base,axis))};
    let back=r.scale(facing,-1f64);
    return r.transpose(r.axes(dynamics.direction(r.cross(axis,back)),axis,back));
}
pub fn yaw(angle:f64)->r.Matrix {return dynamics.rotation(r.point(0f64,1f64,0f64),angle);}
pub fn yaw_change(start:f64,end:f64)->f64 {
    let angle=end-start;
    let turn=m.atan2(m.sin(angle),m.cos(angle));
    return if m.abs(turn)<1e-7f64 {0f64} else {turn};
}
pub fn blocked(time:f64,limited:Bool)->Bool {return limited||time<1f64-1e-7f64;}
pub fn penetrating(gap:f64)->Bool {return gap< -1e-7f64;}
record Projection {x:r.Point,y:r.Point,}
pub fn projection(right:r.Point,up:r.Point,normal:r.Point,travel:r.Point)->Projection {
    let den=r.dot(travel,normal);
    return Projection{x:dynamics.move(right,normal,-r.dot(right,travel)/den),y:dynamics.move(up,normal,-r.dot(up,travel)/den)};
}
pub fn fits(points:List<r.Point>,radius:f64,origin:r.Point,axes:Projection,width:f64,height:f64,ellipse:Bool)->Bool {
    let rx=radius*length_of(axes.x);
    let ry=radius*length_of(axes.y);
    var valid:Bool=true;
    for p in points {
        let delta=r.sub(p,origin);
        let u=(m.abs(r.dot(delta,axes.x))+rx)/width;
        let v=(m.abs(r.dot(delta,axes.y))+ry)/height;
        let edge=if ellipse {m.hypot(u,v)} else {m.max(u,v)};
        valid=valid&&edge<=1f64+1e-7f64;
    }
    return valid;
}

// Opaque item and rider records stay on the host. Ink owns the ordered
// slot list and computes edits against its current revision.
record Ownership {revision:f64,slots:List<u32>,}
pub fn initial(keys:List<String>)->Ownership {
    return Ownership{revision:0f64,slots:keys.map_indexed(fn(i)=>fn(key)=>i)};
}
pub fn changes(current:Ownership,replace:List<u32>,expected:f64)->Ownership {
    if current.revision!=expected {return current;}
    let size=length(current.slots);
    var slots:Buffer<u32>=buffer(current.slots);
    var next:u32=size;
    for key in replace {
        slots=slots.set(key,next);
        next=next+1;
    }
    return Ownership{revision:current.revision+1f64,slots:slots.freeze()};
}
pub fn boarding_slots(keys:List<String>,remove:String,insert:Bool)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for key in keys {
        if key!=remove {out=out.push(i);}
        i=i+1;
    }
    if insert {out=out.push(i);}
    return out.freeze();
}
pub fn pickup_status(available:Bool,elsewhere:Bool,taken:Bool,count:u32)->String {
    if !available {return "unavailable-item";}
    if elsewhere {return "carrier-place";}
    if taken||count>=32 {return "occupied-socket";}
    return "";
}
pub fn claim(count:u32,occupied:Bool,same_place:Bool)->Bool {return count<=32&&!occupied&&same_place;}
pub fn solid(excluded:Bool,known:Bool,held:Bool,here:Bool)->Bool {return !excluded&&(!known||(held&&here));}
pub fn rider_status(carrier:Bool,riding:Bool)->String {
    if carrier {return "rider-is-carrier";}
    return if riding {"already-boarded"} else {""};
}
pub fn seat_status(known:Bool,occupied:Bool,fits:Bool)->String {
    if !known {return "unknown-seat";}
    if occupied {return "occupied";}
    return if fits {""} else {"body-size"};
}
pub fn body_size(radius:f64,height:f64)->Bool {return bounded(radius,0.03f64,4f64)&&bounded(height,2f64*radius+0.05f64,12f64);}
pub fn accepts(radius:f64,height:f64,max_radius:f64,max_height:f64)->Bool {return radius<=max_radius&&height<=max_height;}
record Pair {a:r.Point,b:r.Point,}
pub fn capsule(center:r.Point,height:f64,radius:f64)->Pair {
    let shaft=height*0.5f64-radius;
    let axis=r.point(0f64,1f64,0f64);
    return Pair{a:dynamics.move(center,axis,-shaft),b:dynamics.move(center,axis,shaft)};
}
pub fn raised(a:r.Point,b:r.Point)->Pair {
    let y=m.max(a.y,b.y);
    return Pair{a:r.point(a.x,y,a.z),b:r.point(b.x,y,b.z)};
}
pub fn center(foot:r.Point,height:f64)->r.Point {return dynamics.move(foot,r.point(0f64,1f64,0f64),height*0.5f64);}
pub fn walk_length(points:List<r.Point>)->f64 {
    var previous:r.Point=points.at_or(0,r.zero());
    var total:f64=0f64;
    for p in points {
        total=total+distance(p,previous);
        previous=p;
    }
    return total;
}
pub fn seconds(size:f64,speed:f64)->f64 {return size/speed;}
pub fn ride_duration(approach:f64,wait:f64,board:f64,ride:f64,leave:f64,onward:f64)->f64 {
    return approach+wait+board+ride+leave+onward;
}
pub fn savings(walk:f64,ride:f64)->f64 {return walk-ride;}
pub fn choose_ride(direct:Bool,best:f64,walk:f64,minimum:f64)->Bool {return !direct||(best<walk&&walk-best>=minimum);}

// Promotion selections refer to stable entity slots and are merged in
// capture order. Bound ancestry walks by the number of distinct nodes.
record Selection {indices:List<u32>,hits:u32,}
fn descendant(parents:List<u32>,slot:u32,root:u32)->Bool {
    let n=length(parents);
    let last=repeat_until(n,slot,fn(i)=>i==root||i>=n,fn(k)=>fn(i)=>parents.at_or(i,n));
    return last==root;
}
pub fn entities(parents:List<u32>,slots:List<u32>,root:u32,children:Bool)->List<Bool> {
    return slots.map(fn(i)=>if children {descendant(parents,i,root)} else {i==root});
}
pub fn bodies(matches:List<Bool>,fields:List<Bool>,keys:List<Bool>)->List<Bool> {
    return matches.map_indexed(fn(i)=>fn(body)=>body&&fields.at_or(i,false)&&keys.at_or(i,false));
}
pub fn within(points:List<r.Point>,at:r.Point,radius:f64)->List<Bool> {
    return points.map(fn(p)=>distance(p,at)<=radius);
}
pub fn selected(prior:List<u32>,matches:List<Bool>)->Selection {
    var out:Buffer<u32>=Buffer.empty();
    var index:u32=0;
    var cursor:u32=0;
    var hits:u32=0;
    for hit in matches {
        let retained=prior.at_or(cursor,length(matches))==index;
        if retained||hit {out=out.push(index);}
        if hit {hits=hits+1;}
        if retained {cursor=cursor+1;}
        index=index+1;
    }
    return Selection{indices:out.freeze(),hits:hits};
}
pub fn occupied(mesh:Bool,present:Bool,equal:Bool)->String {
    if mesh||(present&&!equal) {return "conflict";}
    return if present {"retained"} else {"added"};
}
pub fn swatch(index:u32,base:Bool,matches:List<Bool>)->u32 {
    return if !base&&matches.at_or(index,false) {index} else {state.first_collision(matches)};
}
pub fn resolution(value:f64)->f64 {return m.max(0.02f64,value);}
pub fn shape(half:r.Point,collider:Bool)->Bool {
    let smallest=m.min(half.x,m.min(half.y,half.z));
    return if collider {smallest>=0f64} else {smallest>0f64};
}
record Lifetime {slot:u32,group:u32,}
pub fn lifetimes(count:u32,missing:u32,members:List<Lifetime>,slots:List<u32>)->List<u32> {
    var owners:Buffer<u32>=buffer_fill(count,missing);
    for member in members {owners=owners.set(member.slot,member.group);}
    let values=owners.freeze();
    return slots.map(fn(slot)=>values.at_or(slot,missing));
}

// Fixed tick branch session. Recorder objects and callbacks stay in
// the adapter, but a single reducer owns selection and playback.
record Playback {active:String,playing:Bool,remainder:f64,}
record Transition {playback:Playback,changed:Bool,target:f64,}
fn transition(active:String,playing:Bool,remainder:f64,changed:Bool,target:f64)->Transition {
    return Transition{playback:Playback{active:active,playing:playing,remainder:remainder},changed:changed,target:target};
}
pub fn session(action:String,prior:Playback,branch:String,tick:f64,maximum:f64)->Transition {
    if action=="play" {
        let change=!prior.playing&&tick!=maximum;
        return transition(prior.active,prior.playing||change,prior.remainder,change,tick);
    }
    if action=="select" {return transition(branch,false,0f64,prior.playing||prior.active!=branch,tick);}
    return transition(prior.active,false,0f64,prior.playing,tick);
}
pub fn advance(prior:Playback,tick:f64,seconds:f64,dt:f64,budget:f64,maximum:f64)->Transition {
    let available=m.min(budget,prior.remainder+seconds/dt);
    let steps=floor(available+2.220446049250313e-16f64*m.max(1f64,available));
    return transition(prior.active,prior.playing,m.max(0f64,available-steps),steps!=0f64,m.min(maximum,tick+steps));
}
pub fn branch_slot(valid:Bool,taken:Bool,count:u32)->Bool {return valid&&!taken&&count<128;}
pub fn active_tick(tick:f64)->f64 {return tick+1f64;}
pub fn nonnegative(x:f64)->Bool {return core.nonnegative(x);}
pub fn pointer(parts:List<List<String>>)->List<core.Token> {return core.pointer(parts);}
pub fn selector_length(n:u32)->Bool {return core.selector_length(n);}
pub fn forecast_point(p:r.Point)->Bool {
    return m.abs(p.x)<=1e9f64&&m.abs(p.y)<=1e9f64&&m.abs(p.z)<=1e9f64;
}
record Flow {at:r.Point,vector:r.Point,to:r.Point,speed:f64,valid:Bool,}
pub fn flow(position:r.Point,velocity:List<f64>,lift:f64,minimum:f64,seconds:f64,limit:f64)->Flow {
    let at=r.point(position.x,position.y+lift,position.z);
    let short=length(velocity)==2;
    let vector=r.point(velocity.at_or(0,0f64),if short {0f64} else {velocity.at_or(1,0f64)},velocity.at_or(if short {1} else {2},0f64));
    let speed=length_of(vector);
    let amount=m.min(speed*seconds,limit);
    let end=r.point(at.x+vector.x/speed*amount,at.y+vector.y/speed*amount,at.z+vector.z/speed*amount);
    return Flow{at:at,vector:vector,to:end,speed:speed,valid:is_finite(speed)&&speed>minimum&&seconds!=0f64&&limit!=0f64&&forecast_point(at)&&forecast_point(end)};
}
pub fn difference(a:List<f64>,b:List<f64>)->f64 {
    let delta=a.map_indexed(fn(i)=>fn(v)=>v-b.at_or(i,0f64));
    return if length(delta)==1 {m.abs(delta.at_or(0,0f64))} else {m.hypot_all(delta)};
}
pub fn observed(delta:f64,tolerance:f64,left:Bool,right:Bool)->Bool {return delta>tolerance||left!=right;}
record Tick {tick:f64,advance:Bool,retain:Bool,}
pub fn forecast_ticks(start:f64,steps:u32,every:u32)->List<Tick> {
    var out:Buffer<Tick>=Buffer.empty();
    var next:u32=0;
    for i in 0..601 {
        if i<=steps {
            out=out.push(Tick{tick:start+f64_from_u32(i),advance:i>0,retain:i==steps||i==next});
            if i==next {next=next+every;}
        }
    }
    return out.freeze();
}
record Pixels {minX:f64,minY:f64,maxX:f64,maxY:f64,x:f64,y:f64,peak:f64,changed:f64,}
fn pixel(old:Pixels,index:f64,width:f64,delta:f64,threshold:f64)->Pixels {
    if delta<=threshold {return old;}
    let y=floor(index/width);
    let x=index-y*width;
    return Pixels{minX:m.min(old.minX,x),minY:m.min(old.minY,y),maxX:m.max(old.maxX,x),maxY:m.max(old.maxY,y),
        x:if delta>old.peak {x} else {old.x},y:if delta>old.peak {y} else {old.y},peak:m.max(old.peak,delta),changed:old.changed+1f64};
}
pub fn scan_pixels(old:Pixels,start:f64,width:f64,threshold:f64,left:List<f64>,right:List<f64>)->Pixels {
    var current:Pixels=old;
    var delta:f64=0f64;
    var i:u32=0;
    var channel:u32=0;
    var index:f64=start;
    for value in left {
        delta=m.max(delta,m.abs(value-right.at_or(i,0f64)));
        if channel==3 {
            current=pixel(current,index,width,delta,threshold);
            index=index+1f64;
            delta=0f64;
            channel=0;
        } else {channel=channel+1;}
        i=i+1;
    }
    return current;
}
pub fn bounds(p:Pixels)->List<f64> {return [p.minX,p.minY,p.maxX-p.minX+1f64,p.maxY-p.minY+1f64];}

fn shade(value:f64,alpha:f64)->f64 {return floor(value*alpha/255f64+0.5f64);}
pub fn premultiply(colors:List<f64>,alpha:List<f64>,rgba:Bool)->List<f64> {
    var result:Buffer<f64>=Buffer.empty();
    var channel:u32=0;
    var pixel_index:u32=0;
    var offset:u32=0;
    for value in colors {
        if channel==0 {
            let a=if rgba {colors.at_or(offset+3,255f64)} else {alpha.at_or(pixel_index,255f64)};
            result=result.push(shade(value,a)).push(shade(colors.at_or(offset+1,0f64),a)).push(shade(colors.at_or(offset+2,0f64),a)).push(a);
            pixel_index=pixel_index+1;
        }
        offset=offset+1;
        channel=if channel==(if rgba {3} else {2}) {0} else {channel+1};
    }
    return result.freeze();
}

// HRIR direction, ear validation and PCM limits.
pub fn binaural_budget(frames:f64,directions:f64)->Bool {
    return integer(frames,1f64,512f64)&&frames*directions<=196608f64;
}
pub fn ear(samples:List<f64>)->Bool {
    return foldl(samples,true,fn(x)=>fn(ok)=>ok&&bounded(x,-4f64,4f64));
}
pub fn audible(left:List<f64>,right:List<f64>)->Bool {
    return foldl(left,false,fn(x)=>fn(on)=>on||x!=0f64)||foldl(right,false,fn(x)=>fn(on)=>on||x!=0f64);
}
pub fn binaural_axis(azimuth:f64,elevation:f64)->r.Point {
    let radians=3.141592653589793f64/180f64;
    let a=azimuth*radians;
    let e=elevation*radians;
    let c=m.cos(e);
    return r.point(m.sin(a)*c,m.sin(e),m.cos(a)*c);
}
pub fn coincident(axes:List<r.Point>,v:r.Point)->Bool {
    return foldl(axes,false,fn(axis)=>fn(hit)=>hit||r.dot(axis,v)>1f64-1e-10f64);
}
pub fn description(sha:Bool,credit:Bool)->List<String> {
    var keys:Buffer<String>=Buffer.empty();
    keys=keys.push("id").push("sampleRate").push("directions").push("frames").push("transition");
    if sha {keys=keys.push("sha256");}
    if credit {keys=keys.push("credit");}
    return keys.freeze();
}

// Spatial causality selection projects only common dimensions.
pub fn ordered(lo:List<f64>,hi:List<f64>)->Bool {
    let valid=lo.map_indexed(fn(i)=>fn(x)=>x<=hi.at_or(i,0f64));
    return foldl(valid,true,fn(v)=>fn(ok)=>ok&&v);
}
pub fn around(at:r.Point,radius:f64)->Pair {
    let arm=r.point(radius,radius,radius);
    return Pair{a:r.sub(at,arm),b:r.add(at,arm)};
}
pub fn midpoint(axes:List<u32>,lo:List<f64>,hi:List<f64>)->List<f64> {
    var out:Buffer<f64>=buffer_fill(3,0f64);
    var i:u32=0;
    for axis in axes {
        out=out.set(axis,lo.at_or(i,0f64)/2f64+hi.at_or(i,0f64)/2f64);
        i=i+1;
    }
    return out.freeze();
}
pub fn overlap(axes:List<u32>,lo:List<f64>,hi:List<f64>,lower:List<f64>,upper:List<f64>)->Bool {
    var ok:Bool=true;
    var i:u32=0;
    for j in axes {
        if j<3 {
            ok=ok&&lo.at_or(i,0f64)<=upper.at_or(j,0f64)&&hi.at_or(i,0f64)>=lower.at_or(j,0f64);
        }
        i=i+1;
    }
    return ok;
}
pub fn root_available(ref:Bool,count:u32,limit:u32,seen:Bool,ids:List<String>,value:String)->Bool {
    return ref&&count<limit&&!seen&&!foldl(ids,false,fn(id)=>fn(used)=>used||id==value);
}
pub fn evidence(kind:String,balance:Bool)->Bool {
    return (kind=="state"&&balance)||kind=="event"||kind=="command"||kind=="decision"||kind=="reading";
}
pub fn omitted(count:f64)->f64 {return m.max(0f64,count-64f64);}
pub fn time(tick:f64,dt:f64)->f64 {return tick*dt;}
pub fn total(values:List<f64>)->f64 {return foldl(values,0f64,fn(x)=>fn(sum)=>sum+x);}
pub fn peak(values:List<f64>)->f64 {return foldl(values,-m.infinity(),fn(x)=>fn(result)=>m.max(x,result));}
pub fn publication(early:Bool,crossing:Bool,immediate:Bool,delay:Bool,average:Bool,combinational:Bool)->String {
    if early {return "same-phase-event";}
    if crossing {return if immediate {"same-phase-if-due"} else {"source-history"};}
    if delay {return "delayed-tick";}
    if average {return "elapsed-interval";}
    return if combinational {"same-phase-if-due"} else {"after-source-phase"};
}
record Cadence {visitsPerTick:f64,hz:f64,}
pub fn frequency(hz:f64,steps:f64,every:f64)->Cadence {
    return Cadence{visitsPerTick:steps/every,hz:hz*steps/every};
}

// Kosaraju traversal uses explicit stacks. At most one visit per
// vertex and one edge advance per arc is needed in each pass.
fn traversal_budget(graph:List<List<u32>>)->List<u32> {
    var budget:Buffer<u32>=Buffer.empty();
    for row in graph {
        budget=budget.push(0).push(0);
        for edge in row {budget=budget.push(0);}
    }
    return budget.freeze();
}
fn finishing_order(graph:List<List<u32>>)->List<u32> {
    let n=length(graph);
    var seen:Buffer<Bool>=buffer_fill(n,false);
    var stack:Buffer<u32>=buffer_fill(n,0);
    var offsets:Buffer<u32>=buffer_fill(n,0);
    var done:Buffer<u32>=Buffer.empty();
    var top:u32=0;
    var root:u32=0;
    for step in traversal_budget(graph) {
        if top==0 {
            if root<n&&!seen.at_or(root,false) {
                seen=seen.set(root,true);
                stack=stack.set(0,root);
                top=1;
            }
            root=root+1;
        } else {
            let node=stack.at_or(top-1,0);
            let row=graph.at_or(node,[]);
            let offset=offsets.at_or(node,0);
            if offset==length(row) {
                top=top-1;
                done=done.push(node);
            } else {
                let target=row.at_or(offset,0);
                offsets=offsets.set(node,offset+1);
                if !seen.at_or(target,false) {
                    seen=seen.set(target,true);
                    stack=stack.set(top,target);
                    top=top+1;
                }
            }
        }
    }
    return done.freeze();
}
pub fn feedback(graph:List<List<u32>>,reverse:List<List<u32>>)->List<u32> {
    let order=finishing_order(graph);
    let n=length(graph);
    var owner:Buffer<u32>=buffer_fill(n,n);
    var stack:Buffer<u32>=buffer_fill(n,0);
    var top:u32=0;
    var next:u32=n;
    for step in traversal_budget(reverse) {
        if top==0 {
            if next>0 {
                next=next-1;
                let root=order.at_or(next,0);
                if owner.at_or(root,n)==n {
                    owner=owner.set(root,root);
                    stack=stack.set(0,root);
                    top=1;
                }
            }
        } else {
            top=top-1;
            let node=stack.at_or(top,0);
            let root=owner.at_or(node,n);
            for target in reverse.at_or(node,[]) {
                if owner.at_or(target,n)==n {
                    owner=owner.set(target,root);
                    stack=stack.set(top,target);
                    top=top+1;
                }
            }
        }
    }
    return owner.freeze();
}

pub fn endpoint(parts:List<String>)->Bool {return core.endpoint(parts);}
