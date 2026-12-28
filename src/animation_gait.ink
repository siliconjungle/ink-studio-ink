module Studio.AnimationGait;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "js_math.ink" as math;
import "animation_motion.ink" as motion;
import "animation_matching.ink" as mm;

// K.gait and K.motionMatching.bind. A frame returns contact callbacks in
// dispatch order, including both edges when a long frame completes a step.
record Home {x:f64,z:f64,group:u32,}
record Options {feet:List<Home>,time:f64,reach:f64,lift:f64,lead:f64,}
record Settings {speeds:List<f64>,headings:List<f64>,samples:u32,intentAngle:f64,intentSpeed:f64,}
record Body {p:r.Point,yaw:f64,v:mm.V,goal:mm.V,heading:f64,}
record Foot {home:Home,index:u32,p:r.Point,from:r.Point,to:r.Point,u:f64,lift:f64,}
record Contact {planted:Bool,foot:Foot,}
record Selection {reason:String,match:mm.Match,heading:f64,entry:r.Point,landing:r.Point,velocity:r.Point,}
record State {feet:List<Foot>,height:f64,steps:u32,heading:f64,goal:mm.V,previous:f64,
    active:u32,flight:mm.Flight,velocity:r.Point,elapsed:f64,selection:Option<Selection>,events:List<Contact>,}
record Plan {options:Options,rig:mm.Rig,index:mm.Index,angle:f64,speed:f64,}

pub fn body(p:r.Point,yaw:f64,vx:f64,vz:f64)->Body {
    let v=mm.V{x:vx,z:vz};
    return intent(Body{p:p,yaw:yaw,v:v,goal:v,heading:yaw},v,None);
}
// Supplying only a desired velocity derives the steering heading from
// that velocity, independently of the live body's travel direction.
pub fn intent(b:Body,v:mm.V,yaw:Option<f64>)->Body {
    let inferred=if math.hypot(v.x,v.z)>0.03f64 {m.atan2(v.x,v.z)} else {b.yaw};
    return Body{..b,goal:v,heading:yaw.fold(fn(a)=>a,fn(unit)=>inferred)};
}
pub fn classic(feet:List<Home>)->Options {
    return Options{feet:feet,time:0.22f64,reach:0.5f64,lift:0.3f64,lead:0.6f64};
}
pub fn matched(feet:List<Home>)->Options {
    return Options{feet:feet,time:0.24f64,reach:0.34f64,lift:0.26f64,lead:0.58f64};
}
pub fn settings()->Settings {
    return Settings{speeds:[0f64,0.9f64,1.8f64,2.7f64],headings:[0f64,30f64,60f64,90f64,120f64,150f64,
        180f64,-150f64,-120f64,-90f64,-60f64,-30f64],samples:9,intentAngle:24f64,intentSpeed:0.45f64};
}
pub fn reset()->State {
    return State{feet:[],height:0f64,steps:0,heading:0f64,goal:mm.v(0f64,0f64),previous:-1f64,active:0,
        flight:mm.flight(r.zero(),1f64,0f64,0f64),velocity:r.zero(),elapsed:0f64,selection:None,events:[]};
}
fn positive(v:f64,limitValue:f64)->Bool {return v>0f64 && v<=limitValue;}
fn speeds(values:List<f64>)->Bool {
    var last:f64= -1f64;
    var valid:Bool=length(values)>=2 && length(values)<=8 && values.at_or(0,1f64)==0f64;
    for v in values {valid=valid && v>last && v<=20f64;last=v;}
    return valid;
}
fn headings(values:List<f64>)->Bool {
    var valid:Bool=length(values)>=3 && length(values)<=24;
    var keys:List<f64>=[];
    var zero:Bool=false;
    for v in values {
        let radians=v*r.pi()/180f64;
        let key=floor((if radians<0f64 {radians+2f64*r.pi()} else {radians})*1e10f64+0.5f64);
        valid=valid && m.abs(v)<=180f64 && length(keys.filter(fn(x)=>x==key))==0;
        zero=zero || v==0f64;
        keys=keys.concat([key]);
    }
    return valid && zero;
}
pub fn bind(o:Options,c:Settings)->Result<Plan,String> {
    if !positive(c.intentAngle,180f64) || !positive(c.intentSpeed,20f64) {return Err("Invalid steering thresholds");}
    if length(o.feet)<2 || length(o.feet)>8 || length(o.feet.filter(fn(f)=>!is_finite(f.x)||!is_finite(f.z)))>0 {
        return Err("Expected 2 to 8 finite homes");
    }
    if !positive(o.time,2f64) || !positive(o.reach,10f64) || !positive(o.lift,5f64) || !(o.lead>=0f64 && o.lead<=2f64) {
        return Err("Invalid stride");
    }
    if !speeds(c.speeds) {return Err("Invalid speed bands");}
    if !headings(c.headings) || c.samples<3 || c.samples>16 {return Err("Invalid heading or phase samples");}
    let homes=o.feet.map(fn(h)=>mm.v(h.x,h.z));
    let a=mm.rig(homes,o.time,o.reach,o.lift,o.lead,c.speeds.at_or(length(c.speeds)-1,1f64));
    let index=mm.bake(c.speeds,c.headings.map(fn(v)=>v*r.pi()/180f64),c.samples);
    return Ok(Plan{options:o,rig:a,index:mm.Index{..index,size:index.size*length(homes)},
        angle:c.intentAngle*r.pi()/180f64,speed:c.intentSpeed});
}
fn blank()->Foot {
    return Foot{home:Home{x:0f64,z:0f64,group:0},index:0,p:r.zero(),from:r.zero(),to:r.zero(),u:1f64,lift:0f64};
}
fn point(v:mm.V,ground:fn(mm.V)->f64)->r.Point {return r.point(v.x,ground(v),v.z);}
fn xz(p:r.Point)->mm.V {return mm.v(p.x,p.z);}
fn home(h:Home,b:Body)->motion.Target {return motion.home(h.x,h.z,b.p,b.yaw);}
fn average(feet:List<Foot>,lift:f64)->f64 {
    var y:f64=0f64;
    for f in feet {y=y+(f.p.y-lift*f.lift);}
    return f64_div(y,f64_from_u32(length(feet)));
}
// Group occupancy is sampled before motion. Even a foot that lands on
// this tick blocks an ordinary step until the next update.
record Step {foot:Foot,motion:motion.Stride,}
fn prepare(old:State,o:Options,b:Body,targets:List<r.Point>)->List<Step> {
    let occupied=length(old.feet.filter(fn(f)=>f.u<1f64))>0;
    var air:List<u32>=[];
    var out:Buffer<Step>=Buffer.empty();
    var i:u32=0;
    let velocity=r.point(b.v.x,0f64,b.v.z);
    for h in o.feet {
        let site=targets.at_or(i,r.zero());
        let f=old.feet.at_or(i,Foot{..blank(),index:i,home:h,p:site});
        let busy=occupied || length(air.filter(fn(id)=>id==h.group))>0;
        let step=motion.stride(f.p,motion.Target{x:site.x,z:site.z},velocity,o.reach,o.time,o.lead,busy);
        let go=f.u>=1f64 && step.step;
        if go {air=air.concat([h.group]);}
        out=out.push(Step{foot:f,motion:motion.Stride{..step,step:go}});
        i=i+1;
    }
    return out.freeze();
}
fn plant(old:State,o:Options,steps:List<Step>,goals:List<r.Point>,dt:f64)->State {
    var feet:Buffer<Foot>=Buffer.empty();
    var events:Buffer<Contact>=Buffer.empty();
    var count:u32=old.steps;
    for step in steps {
        var f:Foot=step.foot;
        if step.motion.step {
            f=Foot{..f,from:f.p,to:goals.at_or(f.index,r.zero()),u:0f64};
            count=count+1;
            events=events.push(Contact{planted:false,foot:f});
        }
        if f.u<1f64 {
            let q=motion.swing(f.from,f.to,f.u,dt,o.time,o.lift);
            f=Foot{..f,p:q.p,lift:q.lift,u:q.u};
            if q.land {events=events.push(Contact{planted:true,foot:f});}
        }
        feet=feet.push(f);
    }
    let next=feet.freeze();
    return State{..old,feet:next,height:average(next,o.lift),steps:count,events:events.freeze()};
}
fn normalize(o:Options)->Options {
    return Options{..o,time:if o.time==0f64 {0.22f64} else {o.time},reach:if o.reach==0f64 {0.5f64} else {o.reach},
        lift:if o.lift==0f64 {0.3f64} else {o.lift}};
}
pub fn update(old:State,o:Options,b:Body,dt:f64,ground:fn(mm.V)->f64)->State {
    let options=normalize(o);
    let targets=o.feet.map(fn(h)=>target(h,b,ground));
    let steps=prepare(old,options,b,targets);
    let goals=steps.map(fn(q)=>if q.motion.step {point(mm.v(q.motion.goal.x,q.motion.goal.z),ground)} else {r.zero()});
    return plant(old,options,steps,goals,dt);
}
fn distance(p:r.Point,q:r.Point)->f64 {return math.hypot(p.x-q.x,p.z-q.z);}
fn offset(p:r.Point,b:Body,ground:fn(mm.V)->f64)->r.Point {
    let d=mm.rotate(mm.sub(xz(p),xz(b.p)),-b.yaw);
    return r.point(d.x,p.y-ground(xz(p)),d.z);
}
record Choice {ids:List<u32>,phase:f64,}
fn search(a:Plan,b:Body,c:Choice,feet:List<r.Point>)->mm.Match {
    let query=mm.Query{phase:c.phase,feet:feet,eligible:c.ids,velocity:mm.rotate(b.v,-b.yaw),
        goal:mm.rotate(b.goal,-b.yaw),heading:mm.signed(b.heading-b.yaw)};
    return mm.search(a.rig,a.index,query);
}
fn begin(a:Plan,s:State,b:Body,phase:f64,found:mm.Match,landing:r.Point)->State {
    let foot=s.feet.at_or(found.foot,blank());
    let entry=Foot{..foot,from:foot.p,to:landing,u:phase};
    let next=buffer(s.feet).set(found.foot,entry).freeze();
    let start=s.active==0;
    let v=if start {r.zero()} else {s.velocity};
    let selection=Selection{reason:if start {"step"} else {"steer"},match:found,heading:b.heading,
        entry:foot.p,landing:landing,velocity:v};
    let flight=mm.flight(v,a.options.time,phase,a.options.lift);
    let active=State{..s,feet:next,selection:Some(selection),flight:flight,elapsed:0f64,velocity:v,active:found.foot+1};
    return if start {State{..active,steps:s.steps+1,previous:f64_from_u32(found.foot),events:[Contact{planted:false,foot:entry}]}} else {active};
}
fn sample(s:State,dt:f64)->mm.Sample {
    let f=s.feet.at_or(s.active-1,blank());
    return mm.advance(s.flight,f.from,f.to,s.elapsed,dt);
}
fn advance(a:Plan,s:State,q:mm.Sample,floorY:f64)->State {
    let i=s.active-1;
    let f=s.feet.at_or(i,blank());
    let p=r.point(q.p.x,r.max(q.p.y,floorY),q.p.z);
    let v=if q.p.y<floorY && q.velocity.y<0f64 {r.point(q.velocity.x,0f64,q.velocity.z)} else {q.velocity};
    let foot=Foot{..f,p:p,u:q.u,lift:(p.y-floorY)/a.options.lift};
    let feet=buffer(s.feet).set(i,foot).freeze();
    let after=State{..s,feet:feet,elapsed:q.elapsed,velocity:v};
    return if q.done {State{..after,active:0,events:s.events.concat([Contact{planted:true,foot:foot}])}} else {after};
}
fn chooseStep(a:Plan,s:State,targets:List<r.Point>,changed:Bool)->Choice {
    if s.active!=0 {
        let f=s.feet.at_or(s.active-1,blank());
        return Choice{ids:if changed && f.u<0.76f64 {[f.index]} else {[]},phase:f.u};
    }
    let distances=s.feet.map_indexed(fn(i)=>fn(f)=>distance(f.p,targets.at_or(i,r.zero())));
    return Choice{ids:mm.eligible(distances,a.options.reach,changed,s.previous),phase:0f64};
}
fn finite(p:r.Point)->Bool {return is_finite(p.x)&&is_finite(p.y)&&is_finite(p.z);}
fn target(h:Home,b:Body,ground:fn(mm.V)->f64)->r.Point {
    let v=home(h,b);
    return point(mm.v(v.x,v.z),ground);
}
fn invalid(a:Plan,s:State,b:Body,dt:f64)->Bool {
    return !(dt>=0f64 && dt<=1f64) || !finite(b.p) || !is_finite(b.yaw) || !is_finite(b.v.x) || !is_finite(b.v.z) ||
        !is_finite(b.goal.x) || !is_finite(b.goal.z) || !is_finite(b.heading) ||
        (length(s.feet)!=0 && length(s.feet)!=length(a.options.feet));
}
fn init(a:Plan,old:State,b:Body,targets:List<r.Point>,changed:Bool)->State {
    let fresh=length(old.feet)==0;
    let initial=if fresh {a.options.feet.map_indexed(fn(i)=>fn(h)=>Foot{..blank(),home:h,index:i,p:targets.at_or(i,r.zero())})} else {old.feet};
    let next=State{..old,feet:initial,events:[]};
    return if fresh || changed {State{..next,heading:b.heading,goal:b.goal}} else {next};
}
fn settle(a:Plan,s:State)->Result<State,String> {
    if length(s.feet.filter(fn(f)=>!finite(f.p)||!finite(f.to)||!is_finite(f.lift)))>0 {return Err("Invalid ground");}
    return Ok(State{..s,height:average(s.feet,a.options.lift)});
}
pub fn steer(a:Plan,old:State,b:Body,dt:f64,ground:fn(mm.V)->f64)->Result<State,String> {
    if invalid(a,old,b,dt) {return Err("Invalid body or intent");}
    let targets=a.options.feet.map(fn(h)=>target(h,b,ground));
    if length(targets.filter(fn(p)=>!finite(p)))>0 {return Err("Invalid ground");}
    let changed=length(old.feet)!=0 && mm.changed(b.heading,old.heading,b.goal,old.goal,a.angle,a.speed);
    let intent=init(a,old,b,targets,changed);
    let c=chooseStep(a,intent,targets,changed);
    var moving:State=intent;
    if length(c.ids)>0 {
        let feet=intent.feet.map(fn(f)=>offset(f.p,b,ground));
        if length(feet.filter(fn(p)=>!finite(p)))>0 {return Err("Invalid ground");}
        let found=search(a,b,c,feet);
        let dest=mm.landing(xz(b.p),found.landing,b.goal,b.yaw,a.options.time,found.phase,c.phase);
        moving=begin(a,intent,b,c.phase,found,point(dest,ground));
    }
    if moving.active!=0 && dt>0f64 {
        let q=sample(moving,dt);
        let height=if q.done {q.p.y} else {ground(xz(q.p))};
        moving=advance(a,moving,q,height);
    }
    return settle(a,moving);
}
