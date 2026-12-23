module StudioWorldReview;
import "portworld_core.ink" as core;
import "rig.ink" as r;
import "portworld_state.ink" as state;
import "portworld_review_math.ink" as formula;
import "js_math.ink" as m;
import "js_number.ink" as number;

pub fn identifier(s:String)->Bool {return core.identifier(s);}
pub fn safe_key(s:String)->Bool {return core.safe_key(s);}
pub fn allowed(keys:List<String>,names:List<String>)->Bool {return core.allowed(keys,names);}
pub fn path_key(s:String)->Bool {return core.path_key(s);}
pub fn child_path(p:String,key:String,array:Bool)->String {return core.child_path(p,key,array);}
pub fn comparable(a:Bool,b:Bool,same:Bool,x:u32,y:u32)->Bool {return core.comparable(a,b,same,x,y);}
pub fn endpoint(parts:List<String>)->Bool {return core.endpoint(parts);}
pub fn integer(x:f64,lo:f64,hi:f64)->Bool {return state.integer(x,lo,hi);}
pub fn min_value(a:f64,b:f64)->f64 {return m.min(a,b);}
pub fn peak(a:f64,b:f64)->f64 {return m.max(a,b);}
pub fn capture_budget(samples:f64,buffers:f64,cases:f64)->Bool {return samples*buffers*cases<=2000000f64;}
pub fn required(samples:f64,capacity:f64,pattern:List<f64>)->f64 {
    return m.min(samples,m.min(capacity,foldl(pattern,0f64,fn(x)=>fn(y)=>m.max(x,y))));
}
fn index_of(x:f64)->u32 {return u32_from_f64(x).fold(fn(i)=>i,fn(unit)=>0);}
pub fn request(pattern:List<f64>,requested:f64,samples:f64,cursor:f64)->f64 {
    let index=index_of(number.remainder(requested,f64_from_u32(length(pattern))));
    return m.min(pattern.at_or(index,0f64),samples-cursor);
}
pub fn sample_index(tick:f64)->f64 {return tick-1f64;}
record Block {next:u32,end:f64,count:f64,}
pub fn partition(commands:List<f64>,next:u32,cursor:f64,target:f64,capacity:f64,restore:Bool)->Block {
    let total=length(commands);
    let stop=repeat_until(total-next,next,fn(i)=>commands.at_or(i,m.infinity())>cursor||
        (restore&&commands.at_or(i,m.infinity())==cursor),fn(j)=>fn(i)=>i+1);
    let end=m.min(target,m.min(cursor+capacity,commands.at_or(stop,m.infinity())));
    return Block{next:stop,end:end,count:end-cursor};
}
record Queue {attemptedPeak:f64,overflows:f64,full:Bool,}
pub fn proposed(pending:f64,added:f64,capacity:f64,attempted:f64,overflows:f64)->Queue {
    let total=pending+added;
    let full=total>capacity;
    return Queue{attemptedPeak:m.max(attempted,total),overflows:overflows+(if full {1f64} else {0f64}),full:full};
}
pub fn tolerances(a:f64,b:f64,block:Bool)->Bool {
    return core.nonnegative(a)&&core.nonnegative(b)&&(!block||b<=1f64);
}
record Difference {same:Bool,changed:Bool,maximum:f64,allowed:Bool,}
pub fn compare(a:f64,b:f64,absolute:f64,relative:f64,allow:Bool,signed:Bool,previous:f64)->Difference {
    if !is_finite(a)||!is_finite(b) {return Difference{same:false,changed:false,maximum:previous,allowed:false};}
    let same=if signed {f64_bits(a)==f64_bits(b)} else {a==b};
    if same {return Difference{same:true,changed:false,maximum:previous,allowed:true};}
    let delta=formula.blockDelta(a,b);
    let scale=formula.blockScale(a,b);
    let limit=formula.blockLimit(absolute,relative,scale);
    let within=formula.blockWithin(delta,limit,scale,a,b,absolute,relative);
    return Difference{same:false,changed:true,maximum:m.max(previous,delta),allowed:allow&&within&&(absolute!=0f64||relative!=0f64)};
}
pub fn status(failed:Bool,incomplete:Bool,changed:Bool)->String {
    if failed {return "diverged";}
    if incomplete {return "incomplete";}
    return if changed {"within-tolerance"} else {"exact"};
}
pub fn summary(rows:List<String>)->String {
    let failed=foldl(rows,false,fn(s)=>fn(v)=>v||s=="diverged");
    let changed=foldl(rows,false,fn(s)=>fn(v)=>v||s=="within-tolerance");
    return status(failed,false,changed);
}
record Crop {start:f64,end:f64,empty:f64,}
pub fn crop(from:f64,to:f64,start:f64,frames:f64)->Crop {
    return Crop{start:m.max(from,start),end:m.min(to,start+frames),empty:m.min(to,m.max(from,start))};
}
pub fn frame_index(slots:List<f64>,sample:f64)->u32 {
    let end=length(slots)-1;
    return repeat_until(end,0,fn(i)=>i+1>=end||slots.at_or(i+1,0f64)>sample,fn(j)=>fn(i)=>i+1);
}
record Stats {compared:f64,changed:f64,outside:f64,gaps:f64,maximum:f64,first:f64,coverage:Bool,error:f64,tolerance:f64,}
// Native traces are finite. The adapter encodes an uncovered sample as NaN.
fn observe(s:Stats,at:f64,a:f64,b:f64,absolute:f64,relative:f64)->Stats {
    if is_nan(a)||is_nan(b) {
        let first=s.first<0f64&&is_nan(a)!=is_nan(b);
        return Stats{compared:s.compared,changed:s.changed,outside:s.outside,gaps:s.gaps+1f64,maximum:s.maximum,
            first:if first {at} else {s.first},coverage:s.coverage||first,error:s.error,tolerance:s.tolerance};
    }
    let delta=formula.blockDelta(b,a);
    let scale=formula.blockScale(a,b);
    let allowance=formula.alignedLimit(absolute,relative,scale);
    let failed=a!=b&&!formula.alignedWithin(delta,allowance,b,a,scale,relative);
    let first=failed&&s.first<0f64;
    return Stats{compared:s.compared+1f64,changed:s.changed+(if a==b {0f64} else {1f64}),
        outside:s.outside+(if failed {1f64} else {0f64}),gaps:s.gaps,maximum:m.max(s.maximum,delta),
        first:if first {at} else {s.first},coverage:s.coverage,error:if first {delta} else {s.error},
        tolerance:if first {allowance} else {s.tolerance}};
}
pub fn analyze(previous:Stats,from:f64,left:List<f64>,right:List<f64>,absolute:f64,relative:f64)->Stats {
    var s:Stats=previous;
    var i:u32=0;
    for a in left {
        s=observe(s,from+f64_from_u32(i),a,right.at_or(i,m.nan()),absolute,relative);
        i=i+1;
    }
    return s;
}
pub fn event_difference(missing:Bool,ordered:Bool)->String {
    if missing {return "event-coverage";}
    return if ordered {"event-time"} else {"event-payload"};
}

// The host retains rational cue clocks and opaque scene graph nodes.
// Clock comparisons stay exact even when adjacent times round to one float.
pub fn actor_kind(kind:String)->Bool {
    return kind=="cast"||kind=="prop"||kind=="gesture"||kind=="expression"||kind=="dialogue";
}
pub fn actor_duration(value:f64)->Bool {return core.positive(value)&&value<=3600f64;}
pub fn actor_key(value:f64,duration:f64)->Bool {return state.bounded(value,0f64,duration);}
pub fn actor_budget(count:f64,size:f64)->Bool {return count<110000f64&&size<=33554432f64;}
pub fn valid_names(names:List<String>,limit:u32)->Bool {
    return length(names)<=limit&&foldl(names,true,fn(key)=>fn(ok)=>ok&&core.identifier(key));
}
pub fn role(parts:List<String>)->Bool {return length(parts)==2&&valid_names(parts,2);}
pub fn filter_kinds(kinds:List<String>,dialogue:Bool)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for kind in kinds {
        if (dialogue&&kind=="dialogue")||(!dialogue&&actor_kind(kind)) {out=out.push(i);}
        i=i+1;
    }
    return out.freeze();
}
record Cue {kind:String,started:Bool,finished:Bool,}
record Action {index:u32,kind:String,active:Bool,}
pub fn actions(cues:List<Cue>)->List<Action> {
    var out:Buffer<Action>=Buffer.empty();
    var i:u32=0;
    for cue in cues {
        let active=cue.kind!="cast"&&cue.kind!="prop";
        if cue.started&&(!active||!cue.finished) {out=out.push(Action{index:i,kind:cue.kind,active:active});}
        i=i+1;
    }
    return out.freeze();
}
pub fn pose_time(ratio:f64,duration:f64)->f64 {return ratio*duration;}
record Caption {speaker:String,text:String,}
pub fn caption(rows:List<Caption>)->String {
    var text:String="";
    for row in rows {
        let prefix=if text=="" {""} else {string_concat(text,"\n")};
        text=string_concat(prefix,string_concat(row.speaker,string_concat(": ",row.text)));
    }
    return text;
}
record Edit {prop:Bool,index:u32,operation:String,}
pub fn scene_edits(actors:List<Bool>,transforms:List<Bool>)->List<Edit> {
    var out:Buffer<Edit>=Buffer.empty();
    var i:u32=0;
    for actor in actors {
        out=out.push(Edit{prop:false,index:i,operation:"visible"});
        i=i+1;
    }
    var j:u32=0;
    for local in transforms {
        out=out.push(Edit{prop:true,index:j,operation:"parent"});
        if local {out=out.push(Edit{prop:true,index:j,operation:"local"});}
        out=out.push(Edit{prop:true,index:j,operation:"visible"});
        j=j+1;
    }
    return out.freeze();
}

// Connected components of a bounded authored domain. Keep the first
// encountered node as the component ID, independently of tube ordering.
record Tube {a:u32,b:u32,}
record Group {nodes:List<u32>,tubes:List<u32>,}
fn labels(nodes:List<u32>,tubes:List<Tube>)->List<u32> {
    var owner:Buffer<u32>=buffer(nodes);
    for tube in tubes {
        let a=owner.at_or(tube.a,0);
        let b=owner.at_or(tube.b,0);
        let first=if a<b {a} else {b};
        let other=if a<b {b} else {a};
        if first!=other {
            for i in nodes {
                if owner.at_or(i,0)==other {owner=owner.set(i,first);}
            }
        }
    }
    return owner.freeze();
}
fn group(owner:List<u32>,tubes:List<Tube>,root:u32,names:List<u32>,edges:List<u32>)->Group {
    var members:Buffer<u32>=Buffer.empty();
    var lines:Buffer<u32>=Buffer.empty();
    for i in names {
        if owner.at_or(i,0)==root {members=members.push(i);}
    }
    for j in edges {
        let tube=tubes.at_or(j,Tube{a:0,b:0});
        if owner.at_or(tube.a,0)==root {lines=lines.push(j);}
    }
    return Group{nodes:members.freeze(),tubes:lines.freeze()};
}
pub fn components(names:List<u32>,tubes:List<Tube>,edges:List<u32>)->List<Group> {
    let nodes=names.map_indexed(fn(i)=>fn(value)=>i);
    let owner=labels(nodes,tubes);
    var out:Buffer<Group>=Buffer.empty();
    for i in nodes {
        if owner.at_or(i,0)==i {out=out.push(group(owner,tubes,i,names,edges));}
    }
    return out.freeze();
}
pub fn domain_point(p:r.Point)->Bool {
    return state.bounded(p.x,-1e8f64,1e8f64)&&state.bounded(p.y,-1e8f64,1e8f64)&&state.bounded(p.z,-1e8f64,1e8f64);
}
pub fn socket_point(p:r.Point,offset:r.Point,rotated:Bool,rotation:r.Matrix)->r.Point {
    return state.seat_point(p,offset,rotated,rotation);
}
pub fn domain_endpoints(a:r.Point,b:r.Point,from:r.Point,to:r.Point,tolerance:f64)->Bool {
    return state.travel_distance(a,from)<=tolerance&&state.travel_distance(b,to)<=tolerance;
}
pub fn domain_axis(p:r.Point)->Bool {return core.magnitude(p)>1e-8f64;}
record Section {area:f64,size:f64,present:Bool,}
pub fn volume(rows:List<Section>)->f64 {
    return foldl(rows,0f64,fn(row)=>fn(total)=>if row.present {total+row.area*row.size} else {total});
}
record Station {valid:Bool,index:u32,t:f64,distance:f64,}
pub fn station(ends:List<f64>,normalized:Bool,value:f64,size:f64)->Station {
    let distance=if normalized {value*size} else {value};
    let n=length(ends);
    let hit=repeat_until(n,n,fn(found)=>found<n,fn(i)=>fn(old)=>if distance<ends.at_or(i,0f64) {i} else {old});
    return Station{valid:state.bounded(distance,0f64,size),index:if hit==n {n-1} else {hit},t:distance/size,distance:distance};
}
pub fn station_name(text:String)->Bool {
    let n=string_byte_len(text);
    let first=string_byte_at(text,0).fold(fn(x)=>x,fn(unit)=>0);
    let valid=repeat_until(n,true,fn(ok)=>!ok,fn(i)=>fn(ok)=>decimal(string_byte_at(text,i).fold(fn(x)=>x,fn(unit)=>0)));
    return valid&&n>0&&(n==1||first!=48);
}
fn decimal(x:u32)->Bool {return x>=48&&x<=57;}

// Cohort motion retains an immutable roster. Fitting and collision
// callbacks receive the proposed and member-specific positions.
pub fn cell_width(value:f64)->Bool {return state.bounded(value,0.01f64,1e6f64);}
pub fn cohort_coordinates(p:r.Point,goal:r.Point,size:f64,goal_size:f64)->List<f64> {
    return [floor(p.x/size),floor(p.y/size),floor(p.z/size),floor(goal.x/goal_size),floor(goal.y/goal_size),floor(goal.z/goal_size)];
}
pub fn mean(points:List<r.Point>)->r.Point {
    let sum=foldl(points,r.zero(),fn(p)=>fn(total)=>r.add(total,p));
    return r.scale(sum,1f64/f64_from_u32(length(points)));
}
fn bound(x:f64,lo:f64,hi:f64)->f64 {return m.min(hi,m.max(lo,x));}
pub fn member(p:r.Point,position:r.Point,origin:r.Point,lo:r.Point,hi:r.Point)->r.Point {
    let next=r.sub(r.add(p,position),origin);
    return r.point(bound(next.x,lo.x,hi.x),bound(next.y,lo.y,hi.y),bound(next.z,lo.z,hi.z));
}
pub fn heading(position:r.Point,origin:r.Point,fallback:r.Point)->r.Point {
    let delta=r.sub(position,origin);
    return if core.magnitude(delta)>1e-9f64 {state.up_axis(delta,true)} else {fallback};
}
record Proposal {moving:Bool,point:r.Point,}
pub fn advance(position:r.Point,goal:r.Point,speed:f64,dt:f64)->Proposal {
    let direction=r.sub(goal,position);
    let len=core.magnitude(direction);
    if len<=1e-8f64||speed==0f64||is_nan(speed) {return Proposal{moving:false,point:position};}
    return Proposal{moving:true,point:r.add(position,r.scale(direction,m.min(1f64,dt*speed/len)))};
}
record Motion {moved:Bool,distance:f64,velocity:r.Point,}
pub fn movement(position:r.Point,fitted:r.Point,distance:f64,dt:f64)->Motion {
    let delta=r.sub(fitted,position);
    let len=core.magnitude(delta);
    return Motion{moved:len>1e-8f64,distance:distance+len,velocity:r.scale(delta,1f64/dt)};
}
pub fn moving(velocity:r.Point)->Bool {return !core.same_vector(velocity,r.zero());}
record Count {index:u32,size:f64,}
record Counts {counts:List<f64>,total:f64,}
pub fn totals(n:u32,groups:List<Count>)->Counts {
    var counts:Buffer<f64>=buffer_fill(n,0f64);
    var total:f64=0f64;
    for row in groups {
        let prior=counts.at_or(row.index,0f64);
        if row.index<n {counts=counts.set(row.index,prior+row.size);}
        total=total+row.size;
    }
    return Counts{counts:counts.freeze(),total:total};
}

// Clock adapters provide comparisons of exact rational media addresses.
pub fn clock_time(seconds:f64)->Bool {return state.bounded(seconds,0f64,1e9f64);}
pub fn clip_valid(source:Bool,edited:Bool,end:f64)->Bool {return source&&edited&&end<=1e9f64;}
pub fn clock_budget(events:u32,words:u32,cues:u32)->Bool {return events+words+cues<100000;}
pub fn in_clip(before_start:Bool,before_end:Bool)->Bool {return !before_start&&before_end;}
record Trim {include:Bool,from_word:Bool,to_word:Bool,}
pub fn trim_word(start_before_clip:Bool,end_after_clip:Bool,starts_before_end:Bool,ends_after_start:Bool)->Trim {
    return Trim{include:starts_before_end&&ends_after_start,from_word:!start_before_clip,to_word:!end_after_clip};
}
record Match {beat:Bool,id:Bool,branch:Bool,}
pub fn matching_events(rows:List<Match>,by_beat:Bool,any_branch:Bool)->List<u32> {
    var result:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for row in rows {
        if (by_beat&&row.beat)||(!by_beat&&row.id&&(any_branch||row.branch)) {result=result.push(i);}
        i=i+1;
    }
    return result.freeze();
}
pub fn event_issue(count:u32)->String {
    if count==0 {return "unknown-event";}
    return if count>1 {"ambiguous-event"} else {""};
}
pub fn accepted_beat(present:Bool,same:Bool)->Bool {return !present||same;}
pub fn cue_ids(indices:List<String>)->List<String> {
    return indices.map(fn(index)=>string_concat("clock-cue-",index));
}
