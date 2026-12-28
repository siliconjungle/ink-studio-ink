module Studio.SceneCameraTrack;
import "js_math.ink" as math;
import "portlens_motion.ink" as angles;
import "rig.ink" as r;
import "geometry_curve.ink" as curve;
import "geometry_profile.ink" as p;
import "geometry_math.ink" as g;
import "geometry_spatial.ink" as spatial;
import "portlens_director.ink" as director;
import "portlens_frames.ink" as frames;
import "portlens_core.ink" as lens;
import "animation_timing.ink" as anim;

// p89-camera-rig. Shot poses carry resolved base lens/target values.
// frames.View.incoming stores the orthographic projection flag on a shot
// and on the final camera. During a blend it switches at projectionAt.
// Eye tracks represent a static eye or a crane. Rails are compiled once.
record Shot {
    id:String,pose:frames.View,rail:Option<curve.Path>,progress:List<anim.Key>,
    eye:List<anim.Key>,yaw:List<anim.Key>,pitch:List<anim.Key>,distance:List<anim.Key>,
    dolly:Bool,frameHeight:Option<f64>,framing:Option<Framing>,breathing:Option<Breathing>,
}
record Framing {height:f64,coverage:f64,lens:Bool,}
record Breathing {amount:f64,reference:f64,focus:List<anim.Key>,}
record Cut {time:f64,shot:String,blend:f64,projectionAt:f64,ease:String,}
record Definition {shots:List<Shot>,sequence:List<Cut>,}
record Blend {from:String,to:String,phase:f64,weight:f64,}
record Sample {time:f64,shot:String,camera:frames.View,blend:Option<Blend>,technique:String,}
pub fn shot(id:String)->Shot {
    let base=frames.View{target:r.zero(),dist:12f64,yaw:0f64,pitch:0f64,fov:38f64*r.pi()/180f64,
        sensorHeight:24f64,focusDistance:12f64,cx:0.5f64,cy:0.5f64,incoming:false};
    return Shot{id:id,pose:base,rail:None,progress:[],eye:[],yaw:[],pitch:[],distance:[],dolly:false,
        frameHeight:None,framing:None,breathing:None};
}
pub fn cut(time:f64,id:String)->Cut {
    return Cut{time:time,shot:id,blend:0f64,projectionAt:0.5f64,ease:"smooth"};
}
fn point(a:List<f64>)->r.Point {return r.point(a.at_or(0,0f64),a.at_or(1,0f64),a.at_or(2,0f64));}
fn xyz(a:r.Point)->List<f64> {return [a.x,a.y,a.z];}
fn span(pts:List<r.Point>,i:u32,closed:Bool,k:f64)->List<r.Point> {
    let n=length(pts);
    let first=if i>0 {i-1} else {if closed {n-1} else {0}};
    let last=if closed {rem_or(i+2,n,0)} else {if i+2<n {i+2} else {n-1}};
    let a=xyz(pts.at_or(first,r.zero()));
    let b=xyz(pts.at_or(i,r.zero()));
    let c=xyz(pts.at_or(rem_or(i+1,n,0),r.zero()));
    let d=xyz(pts.at_or(last,r.zero()));
    return p.indices(24).map(fn(j)=>point(anim.cardinal(a,b,c,d,f64_from_u32(j)/24f64,k)));
}
pub fn rail(pts:List<r.Point>,closed:Bool,k:f64)->Result<curve.Path,String> {
    let n=length(pts);
    if n<2||n>128||(closed&&n<3)||!lens.normalized(k) {return Err("Invalid camera rail");}
    let count=if closed {n} else {n-1};
    var rows:Buffer<r.Point>=Buffer.empty();
    var valid:Bool=true;
    for i in p.indices(count) {
        let a=pts.at_or(i,r.zero());
        let b=pts.at_or(rem_or(i+1,n,0),r.zero());
        let d=g.dist(a,b);
        valid=valid&&is_finite(d)&&d>1e-6f64;
        if k==0f64 {rows=rows.push(a);} else {for q in span(pts,i,closed,k) {rows=rows.push(q);}}
    }
    if !valid {return Err("Expected distinct adjacent camera rail points");}
    return Ok(curve.path(rows.push(pts.at_or(rem_or(count,n,0),r.zero())).freeze()));
}
fn ease(name:String)->Bool {
    return name=="smooth"||name=="linear"||name=="step"||name=="step-start"||name=="in-sine"||name=="out-sine"||name=="in-out-sine";
}
fn keys(rows:List<anim.Key>,kind:String)->Result<List<anim.Key>,String> {
    if length(rows)>1024 {return Err("Camera key budget exceeded");}
    let sorted=spatial.order(rows.map_indexed(fn(i)=>fn(v)=>spatial.SortKey{value:v.at,rank:0f64,slot:i}));
    let ordered=sorted.map(fn(i)=>rows.at_or(i,anim.key(0f64,[])));
    var last:f64= -1f64;
    var ok:Bool=true;
    for v in ordered {
        let x=v.value.at_or(0,0f64);
        ok=ok&&v.at>last&&v.at>=0f64&&is_finite(v.at)&&ease(v.curve);
        ok=ok&&length(v.value)==(if kind=="eye" {3} else {1})&&foldl(v.value,true,fn(a)=>fn(b)=>b&&is_finite(a));
        if kind=="progress" {ok=ok&&lens.normalized(x);}
        if kind=="dist" {ok=ok&&x>=0.41f64;}
        if kind=="pitch" {ok=ok&&g.abs(x)<=r.pi()/2f64;}
        if kind=="focus" {ok=ok&&x>=0.05f64;}
        last=v.at;
    }
    if !ok {return Err("Invalid camera motion keys");}
    return Ok(ordered);
}
fn validPose(v:frames.View)->Bool {
    if !is_finite(v.yaw+v.pitch+v.dist+v.sensorHeight)||v.sensorHeight<=0f64||v.dist<=0f64 {return false;}
    if !lens.normalized(v.cx)||!lens.normalized(v.cy)||!is_finite(g.len(v.target)) {return false;}
    return v.fov>0f64&&v.fov<r.pi()&&is_finite(director.height(v.dist,v.fov));
}
fn optics(s:Shot)->Bool {
    if s.dolly&&(s.pose.incoming||length(s.distance)==0) {return false;}
    if !s.frameHeight.fold(fn(v)=>s.dolly&&v>0f64&&is_finite(v),fn(u)=>true) {return false;}
    return s.framing.fold(fn(f)=>f.height>0f64&&is_finite(f.height)&&f.coverage>=0.01f64&&f.coverage<=1f64&&
        (!s.dolly||(f.lens&&s.frameHeight==None)),fn(u)=>true);
}
fn breathe(b:Breathing)->Result<Breathing,String> {
    if !(g.abs(b.amount)<=0.25f64&&b.reference>0f64&&is_finite(b.reference))||length(b.focus)==0 {return Err("Invalid lens breathing");}
    let focus=keys(b.focus,"focus")?;
    return Ok(Breathing{..b,focus:focus});
}
fn prepare(s:Shot)->Result<Shot,String> {
    if s.id==""||!validPose(s.pose)||s.pose.dist<0.41f64||g.abs(s.pose.pitch)>r.pi()/2f64||!optics(s) {return Err("Invalid camera shot");}
    let turns=length(s.yaw)+length(s.pitch);
    if s.rail!=None&&length(s.eye)>0||s.rail==None&&length(s.progress)>0 {return Err("Invalid rail selection");}
    if (s.rail!=None||length(s.eye)>0)&&(turns+length(s.distance)>0)||s.dolly&&turns>0 {return Err("Conflicting camera motion");}
    let eye=keys(s.eye,"eye")?;
    let yaw=keys(s.yaw,"yaw")?;
    let pitch=keys(s.pitch,"pitch")?;
    let distance=keys(s.distance,"dist")?;
    let progress=keys(s.progress,"progress")?;
    let b:Result<Option<Breathing>,String>=s.breathing.fold(fn(v)=>breathe(v).map(fn(x)=>Some(x)),fn(u)=>Ok(None));
    let breathing=b?;
    return Ok(Shot{..s,eye:eye,yaw:yaw,pitch:pitch,distance:distance,progress:progress,breathing:breathing});
}
fn find(shots:List<Shot>,id:String)->Shot {
    return foldl(shots,shot(""),fn(s)=>fn(old)=>if s.id==id {s} else {old});
}
pub fn compile(d:Definition)->Result<Definition,String> {
    if length(d.shots)==0||length(d.shots)>128||length(d.sequence)>1024 {return Err("Expected camera shots and bounded sequence");}
    var rows:List<Shot>=[];
    var issue:String="";
    for v in d.shots {
        if find(rows,v.id).id!="" {issue="Duplicate camera shot";}
        let next=prepare(v);
        issue=next.fold(fn(s)=>issue,fn(e)=>e);
        rows=next.fold(fn(s)=>rows.concat([s]),fn(e)=>rows);
    }
    if issue!="" {return Err(issue);}
    let seq=if length(d.sequence)>0 {d.sequence} else {[cut(0f64,rows.at_or(0,shot("")).id)]};
    var last:f64= -1f64;
    var end:f64=0f64;
    for entry in seq {
        if entry.time<=last||entry.time<end||entry.blend<0f64||!is_finite(entry.time+entry.blend) {issue="Overlapping shot transition";}
        if !lens.normalized(entry.projectionAt)||!ease(entry.ease)||find(rows,entry.shot).id=="" {issue="Invalid shot sequence";}
        if last<0f64&&(entry.time!=0f64||entry.blend!=0f64) {issue="First shot must start at zero";}
        last=entry.time;
        end=last+entry.blend;
    }
    if issue!="" {return Err(issue);}
    return Ok(Definition{shots:rows,sequence:seq});
}
fn value(keys:List<anim.Key>,t:f64,base:f64)->f64 {return anim.keys(keys,t,[base]).at_or(0,base);}
record Channels {
    target:Option<r.Point>,composition:Option<r.Point>,ortho:Option<Bool>,yaw:Option<f64>,pitch:Option<f64>,dist:Option<f64>,
    progress:Option<f64>,focus:Option<f64>,sensor:Option<f64>,fov:Option<f64>,focal:Option<f64>,
    yawRange:Option<lens.Pair>,pitchRange:Option<lens.Pair>,distanceRange:Option<lens.Pair>,
}
pub fn channels()->Channels {
    return Channels{target:None,composition:None,ortho:None,yaw:None,pitch:None,dist:None,progress:None,
        focus:None,sensor:None,fov:None,focal:None,yawRange:None,pitchRange:None,distanceRange:None};
}
fn orElse(a:Option<f64>,v:f64)->f64 {return a.fold(fn(n)=>n,fn(u)=>v);}
fn motion(s:Shot,t:f64,ch:Channels)->Result<frames.View,String> {
    let v=frames.View{..s.pose,target:ch.target.fold(fn(q)=>q,fn(u)=>s.pose.target)};
    let rail=s.rail.map(fn(path)=>curve.sample(path,orElse(ch.progress,value(s.progress,t,0f64))));
    let eye:Option<r.Point>=if length(s.eye)>0 {Some(point(anim.keys(s.eye,t,[])))} else {rail};
    let a=eye.fold(fn(q)=>director.relative(q,v.target),fn(u)=>director.Relative{distance:0f64,level:0f64,yaw:0f64,pitch:0f64});
    if eye!=None&&a.distance<=1e-8f64 {return Err("Camera eye must differ from its target");}
    let yaw=if a.level>1e-8f64 {a.yaw} else {value(s.yaw,t,v.yaw)};
    let pitch=if eye!=None {a.pitch} else {value(s.pitch,t,v.pitch)};
    let dist=if eye!=None {a.distance} else {value(s.distance,t,v.dist)};
    return Ok(frames.View{..v,yaw:orElse(ch.yaw,yaw),pitch:orElse(ch.pitch,pitch),dist:dist,focusDistance:dist});
}
fn overrideLens(v:frames.View,ch:Channels)->Result<frames.View,String> {
    let sensor=orElse(ch.sensor,v.sensorHeight);
    let focal=orElse(ch.focal,v.sensorHeight/2f64/math.tan(v.fov/2f64));
    if !(sensor>0f64&&focal>0f64&&v.focusDistance>0f64)||!is_finite(sensor+focal+v.focusDistance) {return Err("Invalid lens channels");}
    let angle=director.focal(sensor,focal);
    if ch.focal!=None&&g.abs(orElse(ch.fov,angle)-angle)>=1e-10f64 {return Err("Conflicting camera lens channels");}
    let fov=if ch.focal!=None||(ch.sensor!=None&&ch.fov==None) {angle} else {orElse(ch.fov,v.fov)};
    let aim=ch.composition.fold(fn(q)=>q,fn(u)=>r.point(v.cx,v.cy,0f64));
    let ortho=ch.ortho.fold(fn(b)=>b,fn(u)=>v.incoming);
    return Ok(frames.View{..v,fov:fov,sensorHeight:sensor,dist:orElse(ch.dist,v.dist),incoming:ortho,cx:aim.x,cy:aim.y});
}
fn pose(s:Shot,t:f64,ch:Channels)->Result<frames.View,String> {
    let v=motion(s,t,ch)?;
    let initial=2f64*director.height(value(s.distance,0f64,v.dist),v.fov);
    let height=s.frameHeight.fold(fn(h)=>h,fn(u)=>initial);
    let angle=if s.dolly {director.focal(height,v.dist)} else {v.fov};
    let view=s.framing.fold(fn(f)=>if f.lens {frames.View{..v,fov:director.focal(f.height/f.coverage,v.dist)}}
        else {frames.View{..v,dist:director.distance(f.height/f.coverage,angle)}},fn(u)=>frames.View{..v,fov:angle});
    let focus=if length(s.eye)>0||s.rail!=None {v.dist} else {view.dist};
    let d=orElse(ch.focus,s.breathing.fold(fn(b)=>value(b.focus,t,focus),fn(u)=>focus));
    let result=s.breathing.fold(fn(b)=>breathing(view,b,d),fn(u)=>frames.View{..view,focusDistance:d});
    return overrideLens(result,ch);
}
fn breathing(v:frames.View,b:Breathing,d:f64)->frames.View {
    return frames.View{..v,focusDistance:d,fov:director.breathe(v.fov,b.amount,b.reference,d)};
}
fn technique(s:Shot)->String {
    if s.dolly {return "dollyZoom";}
    if length(s.eye)>1 {return "crane";}
    return if length(s.yaw)+length(s.pitch)+length(s.distance)>0 {"orbit"} else {""};
}
fn yawBound(yaw:f64,q:lens.Pair)->f64 {
    if q.y-q.x>=r.tau() {return yaw;}
    let middle=(q.x+q.y)/2f64;
    return lens.wrap(yaw,middle+angles.angle(yaw-middle),q.x,q.y);
}
fn checked(s:Sample,ch:Channels)->Result<Sample,String> {
    if !validPose(s.camera)||s.technique=="dollyZoom"&&s.camera.incoming {return Err("Invalid sampled camera or dolly projection");}
    let v=s.camera;
    let yaw=ch.yawRange.fold(fn(q)=>yawBound(v.yaw,q),fn(u)=>v.yaw);
    let pitch=ch.pitchRange.fold(fn(q)=>lens.bound(v.pitch,q.x,q.y),fn(u)=>v.pitch);
    let dist=ch.distanceRange.fold(fn(q)=>lens.bound(v.dist,q.x,q.y),fn(u)=>v.dist);
    return Ok(Sample{..s,camera:frames.View{..v,yaw:yaw,pitch:pitch,dist:dist}});
}
fn limits(ch:Channels)->Bool {
    if !ch.yawRange.fold(fn(q)=>lens.interval(q.x,q.y,-1e6f64,1e6f64)&&q.y-q.x<=r.tau(),fn(u)=>true) {return false;}
    if !ch.pitchRange.fold(fn(q)=>lens.interval(q.x,q.y,-r.pi()/2f64,r.pi()/2f64),fn(u)=>true) {return false;}
    return ch.distanceRange.fold(fn(q)=>q.x>=0.41f64&&q.x<=q.y&&is_finite(q.y),fn(u)=>true);
}
pub fn sample(d:Definition,time:f64,selected:String)->Result<Sample,String> {
    return sampleWith(d,time,selected,channels());
}
pub fn sampleWith(d:Definition,time:f64,selected:String,ch:Channels)->Result<Sample,String> {
    if !limits(ch) {return Err("Invalid orbit constraints");}
    if !(time>=0f64&&is_finite(time))||length(d.sequence)==0 {return Err("Expected a compiled camera and finite nonnegative time");}
    let stamps=d.sequence.map(fn(c)=>director.Shot{time:c.time,blend:c.blend,projectionAt:c.projectionAt,rail:0f64,motion:0f64,focus:0f64});
    let at=director.timing(stamps,time,selected!="");
    let entry=d.sequence.at_or(at.index,cut(0f64,""));
    let s=find(d.shots,if selected=="" {entry.shot} else {selected});
    if s.id=="" {return Err("Unknown camera shot");}
    let v=pose(s,at.dest,ch)?;
    let out=Sample{time:time,shot:s.id,camera:v,blend:None,technique:technique(s)};
    if !at.blend {return checked(out,ch);}
    let prior=d.sequence.at_or(at.index-1,entry);
    let a=pose(find(d.shots,prior.shot),at.prior,ch)?;
    let w=anim.ease(at.phase,entry.ease,[]);
    let blended=if w==0f64 {a} else {if w==1f64 {v} else {frames.blend(a,v,w)}};
    let camera=frames.View{..blended,incoming:if at.incoming {v.incoming} else {a.incoming}};
    let blend=Blend{from:prior.shot,to:s.id,phase:at.phase,weight:w};
    return checked(Sample{..out,camera:camera,blend:Some(blend)},ch);
}
