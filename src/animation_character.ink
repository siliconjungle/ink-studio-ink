module StudioAnimationCharacter;
import "animation_events.ink" as eventsByTime;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "js_math.ink" as js;
import "js_number.ink" as number;

record Mood {open:f64,tilt:f64,}
record Moods {neutral:Mood,focused:Mood,surprised:Mood,sleepy:Mood,worried:Mood,happy:Mood,}
record Blink {duration:f64,close:f64,holdEnd:f64,open:f64,cycle:f64,at:List<f64>,}
record Gaze {mode:String,response:f64,amplitude:List<f64>,frequency:List<f64>,}
record Definition {expression:String,expressions:Moods,automatic:Bool,response:f64,blink:Blink,gaze:Gaze,}
pub fn defaults()->Definition {
    let moods=Moods{neutral:Mood{open:1f64,tilt:0f64},focused:Mood{open:0.62f64,tilt:-0.08f64},
        surprised:Mood{open:1.08f64,tilt:0f64},sleepy:Mood{open:0.3f64,tilt:0f64},
        worried:Mood{open:0.77f64,tilt:0.11f64},happy:Mood{open:0.42f64,tilt:0f64}};
    let b=Blink{duration:0.25f64,close:0.07f64,holdEnd:0.12f64,open:0.13f64,cycle:14f64,
        at:[2.8f64,6.9f64,10.7f64,10.96f64]};
    let g=Gaze{mode:"curious",response:9f64,amplitude:[0.24f64,0.08f64],frequency:[0.72f64,0.51f64]};
    return Definition{expression:"neutral",expressions:moods,automatic:true,response:12f64,blink:b,gaze:g};
}
pub fn pulse(t:f64,d:Blink)->f64 {
    if t<0f64||t>d.duration {return 0f64;}
    if t<d.close {return r.smooth(t/d.close);}
    if t<d.holdEnd {return 1f64;}
    return 1f64-r.smooth((t-d.holdEnd)/d.open);
}
pub fn blink(time:f64,forced:f64,d:Blink)->f64 {
    let cycle=number.remainder(number.remainder(time,d.cycle)+d.cycle,d.cycle);
    var value:f64=pulse(time-forced,d);
    for start in d.at {value=r.max(value,pulse(cycle-start,d));}
    return value;
}
record Eye {open:f64,tilt:f64,gaze:List<f64>,}
record Face {expressionOpen:f64,open:f64,tilt:f64,gaze:List<f64>,blink:f64,}
fn target(time:f64,g:Gaze,pointer:List<f64>,i:u32)->f64 {
    if g.mode=="pointer" {return pointer.at_or(i,0f64);}
    if g.mode!="curious" {return 0f64;}
    return js.sin(time*g.frequency.at_or(i,0f64))*g.amplitude.at_or(i,0f64);
}
pub fn face(start:Eye,mood:Mood,time:f64,dt:f64,forced:f64,response:f64,g:Gaze,
            pointer:List<f64>,b:Blink)->Face {
    let k=if response==0f64 {1f64} else {1f64-js.exp(-dt*response)};
    let follow=1f64-js.exp(-dt*g.response);
    let open=r.mix(start.open,mood.open,k);
    let tilt=r.mix(start.tilt,mood.tilt,k);
    let gaze=start.gaze.map_indexed(fn(i)=>fn(x)=>r.mix(x,target(time,g,pointer,i),follow));
    let closed=blink(time,forced,b);
    return Face{expressionOpen:open,open:open*(1f64-closed),tilt:tilt,gaze:gaze,blink:closed};
}
record Override {change:Bool,value:f64,}
record Event {start:f64,end:f64,release:f64,open:Override,tilt:Override,blink:Override,gaze:List<f64>,}
fn apply(x:f64,c:Override,w:f64)->f64 {
    return if c.change {r.mix(x,c.value,w)} else {x};
}
pub fn hold(eye:Eye,f:Face,events:List<Event>,time:f64)->Eye {
    var open:f64=eye.open*f.expressionOpen;
    var tilt:f64=eye.tilt+f.tilt;
    var gaze:List<f64>=eye.gaze.map_indexed(fn(i)=>fn(x)=>x+f.gaze.at_or(i,0f64));
    var closed:f64=f.blink;
    for event in events {
        if time>=event.start&&time<event.end {
            let w=if event.release==0f64 {1f64} else {r.smooth((event.end-time)/event.release)};
            open=apply(open,event.open,w);
            tilt=apply(tilt,event.tilt,w);
            closed=apply(closed,event.blink,w);
            if length(event.gaze)>0 {
                gaze=gaze.map_indexed(fn(i)=>fn(x)=>r.mix(x,event.gaze.at_or(i,0f64),w));
            }
        }
    }
    return Eye{open:open*(1f64-closed),tilt:tilt,gaze:gaze};
}
record Pair {x:f64,y:f64,}
pub fn talk(time:f64,spans:List<Pair>,rate:f64)->f64 {
    var found:Bool=false;
    var value:f64=0f64;
    for span in spans {
        if !found&&time>=span.x&&time<=span.y {
            let age=time-span.x;
            let speed=if rate==0f64 {5.5f64} else {rate};
            let edge=r.min(r.smooth(age/0.06f64),r.smooth((span.y-time)/0.08f64));
            let beat=0.5f64+0.5f64*js.sin(age*speed*r.pi()*2f64-r.pi()/2f64);
            let difference=0.65f64+0.35f64*js.sin(age*speed*2.31f64+1.7f64);
            found=true;
            value=edge*beat*difference;
        }
    }
    return value;
}

record Field {enabled:Bool,start:f64,duration:f64,pulse:Bool,center:List<f64>,velocity:List<f64>,direction:List<f64>,
    radius:f64,strength:f64,radial:Bool,frequency:f64,speed:f64,decay:f64,}
fn gain(f:Field,age:f64,distance:f64)->f64 {
    let q=1f64-distance/f.radius;
    let value=q*q*f.strength;
    if f.pulse {
        let elapsed=age-distance/(if f.speed==0f64 {200f64} else {f.speed});
        return if elapsed<0f64 {0f64} else {value*js.exp(-elapsed*f.decay)};
    }
    let wave=age*f.frequency*r.pi()*2f64-distance/r.max(1f64,f.radius)*2f64;
    return value*(0.65f64+0.35f64*js.sin(wave));
}
fn axis(f:Field,d:List<f64>,distance:f64,i:u32)->f64 {
    if !f.radial {return f.direction.at_or(i,0f64);}
    return if distance==0f64 {0f64} else {d.at_or(i,0f64)/distance};
}
pub fn force(fields:List<Field>,p:List<f64>,time:f64)->List<f64> {
    var out:List<f64>=p.map(fn(x)=>0f64);
    for f in fields {
        let age=time-f.start;
        if f.enabled&&age>=0f64&&age<=f.duration {
            let d=p.map_indexed(fn(i)=>fn(v)=>v-(f.center.at_or(i,0f64)+f.velocity.at_or(i,0f64)*age));
            let distance=js.hypot_all(d);
            if distance<f.radius {
                let amount=gain(f,age,distance);
                out=out.map_indexed(fn(i)=>fn(v)=>v+amount*axis(f,d,distance,i));
            }
        }
    }
    return out;
}
pub fn response(fields:List<Field>,p:List<f64>,time:f64,delay:f64,strength:f64)->List<f64> {
    let lag=r.max(0.01f64,delay);
    var total:f64=0f64;
    var out:List<f64>=p.map(fn(x)=>0f64);
    for i in 0..12 {
        let age=f64_from_u32(i)*lag*4f64/11f64;
        let w=js.exp(-age/lag);
        total=total+w;
        if time>=age {
            let f=force(fields,p,time-age);
            out=out.map_indexed(fn(index)=>fn(v)=>v+f.at_or(index,0f64)*w);
        }
    }
    let sum=total;
    return out.map(fn(v)=>v/sum*strength);
}

record Drive {turnResponse:f64,turnSpeed:f64,turnTolerance:f64,moveResponse:f64,moveSpeed:f64,
    moveAngle:f64,minDistance:f64,maxDistance:f64,}
record Body {offset:Pair,angle:f64,velocity:Pair,angularVelocity:f64,}
record Report {position:List<f64>,distance:f64,angle:f64,turn:f64,}
record Movement {body:Body,report:Report,}
fn limit(error:f64,speed:f64,response:f64)->f64 {
    return js.sign(error)*r.min(speed,m.abs(error)*response);
}
pub fn steer(motor:Drive,s:Body,at:Pair,forward:Pair,target:Pair,dt:f64)->Movement {
    let c=js.cos(s.angle);
    let v=js.sin(s.angle);
    let fx=forward.x*c+forward.y*v;
    let fz=-forward.x*v+forward.y*c;
    let tx=target.x-(at.x+s.offset.x);
    let tz=target.y-(at.y+s.offset.y);
    let distance=js.hypot(tx,tz);
    let dx=if distance>1e-8f64 {tx/distance} else {fx};
    let dz=if distance>1e-8f64 {tz/distance} else {fz};
    let angle=js.atan2(fz*dx-fx*dz,m.clamp(fx*dx+fz*dz,-1f64,1f64));
    let err=r.max(0f64,m.abs(angle)-motor.turnTolerance);
    let want=js.sign(angle)*r.min(motor.turnSpeed,err*motor.turnResponse);
    let rate=r.mix(s.angularVelocity,want,1f64-js.exp(-motor.turnResponse*dt));
    let overshoot=m.abs(rate*dt)>m.abs(angle);
    let turn=s.angle+(if overshoot {angle} else {rate*dt});
    let delta=if distance>motor.maxDistance {distance-motor.maxDistance}
        else {if distance<motor.minDistance {distance-motor.minDistance} else {0f64}};
    let speed=if m.abs(angle)<motor.moveAngle {limit(delta,motor.moveSpeed,motor.moveResponse)} else {0f64};
    let k=1f64-js.exp(-motor.moveResponse*dt);
    let vel=Pair{x:r.mix(s.velocity.x,dx*speed,k),y:r.mix(s.velocity.y,dz*speed,k)};
    let offset=Pair{x:s.offset.x+vel.x*dt,y:s.offset.y+vel.y*dt};
    let body=Body{offset:offset,angle:turn,velocity:vel,angularVelocity:if overshoot {0f64} else {rate}};
    let report=Report{position:[at.x+offset.x,at.y+offset.y],distance:distance,angle:angle,turn:turn};
    return Movement{body:body,report:report};
}
record Head {yaw:f64,pitch:f64,}
record Tracking {head:Head,turn:r.Matrix,}
pub fn track(head:Head,yaw:Pair,pitch:Pair,dir:r.Point,dt:f64,response:f64,cone:f64)->Tracking {
    let k=1f64-js.exp(-response*dt);
    let y=m.clamp(js.atan2(dir.x,dir.z),yaw.x,yaw.y);
    let p=m.clamp(js.atan2(dir.y,js.hypot(dir.x,dir.z)),pitch.x,pitch.y);
    let next=if m.len(dir)>1e-6f64 {Head{yaw:r.mix(head.yaw,y,k),pitch:r.mix(head.pitch,p,k)}} else {head};
    let c=js.cos(next.pitch);
    let aim=r.point(js.sin(next.yaw)*c,js.sin(next.pitch),js.cos(next.yaw)*c);
    let angle=js.acos(m.clamp(aim.z,-1f64,1f64));
    var target:r.Point=aim;
    if angle>cone&&angle>1e-6f64 {
        let s=js.sin(cone)/js.sin(angle);
        target=m.unit(r.point(aim.x*s,aim.y*s,js.cos(cone)));
    }
    return Tracking{head:next,turn:m.aim(r.point(0f64,0f64,1f64),target)};
}
record Support {offset:f64,angle:f64,}
record Ground {at:f64,height:f64,y:f64,maxOffset:f64,maxTilt:f64,tilt:f64,response:f64,}
pub fn support(contacts:List<Pair>,o:Ground,prior:Support,first:Bool,dt:f64)->Support {
    if length(contacts)==0 {return prior;}
    var x:f64=0f64;
    var y:f64=0f64;
    for p in contacts {x=x+p.x;y=y+p.y;}
    let count=f64_from_u32(length(contacts));
    let mx=x/count;
    let my=y/count;
    var variance:f64=0f64;
    var covariance:f64=0f64;
    for p in contacts {
        variance=variance+(p.x-mx)*(p.x-mx);
        covariance=covariance+(p.x-mx)*(p.y-my);
    }
    let slope=if variance>1e-6f64 {covariance/variance} else {0f64};
    let ground=my+slope*(o.at-mx);
    let offset=m.clamp(ground+o.height-o.y,-o.maxOffset,o.maxOffset);
    let angle=m.clamp(js.atan(slope),-o.maxTilt,o.maxTilt)*o.tilt;
    if first {return Support{offset:offset,angle:angle};}
    let k=1f64-js.exp(-o.response*dt);
    return Support{offset:r.mix(prior.offset,offset,k),angle:r.mix(prior.angle,angle,k)};
}

record Expression {id:String,value:Mood,}
record Actor {definition:Definition,expressions:List<Expression>,mood:Mood,time:f64,forced:f64,current:Face,}
pub fn expressions(v:Moods)->List<Expression> {
    return [Expression{id:"neutral",value:v.neutral},Expression{id:"focused",value:v.focused},Expression{id:"surprised",value:v.surprised},
        Expression{id:"sleepy",value:v.sleepy},Expression{id:"worried",value:v.worried},Expression{id:"happy",value:v.happy}];
}
fn moodOf(list:List<Expression>,id:String)->Result<Mood,String> {
    let found=list.filter(fn(v)=>v.id==id);
    if length(found)!=1 {return Err("Unknown or duplicate facial expression");}
    return Ok(found.at_or(0,Expression{id:"",value:Mood{open:1f64,tilt:0f64}}).value);
}
pub fn actor(d:Definition,library:List<Expression>)->Result<Actor,String> {
    let list=if length(library)==0 {expressions(d.expressions)} else {library};
    let mood=moodOf(list,d.expression)?;
    let current=Face{expressionOpen:mood.open,open:mood.open,tilt:mood.tilt,gaze:[0f64,0f64],blink:0f64};
    return Ok(Actor{definition:d,expressions:list,mood:mood,time:0f64,forced:-js.infinity(),current:current});
}
pub fn set(a:Actor,id:String)->Result<Actor,String> {
    let mood=moodOf(a.expressions,id)?;
    return Ok(Actor{..a,mood:mood,definition:Definition{..a.definition,expression:id}});
}
pub fn trigger(a:Actor)->Actor {return Actor{..a,forced:a.time};}
pub fn step(a:Actor,dt:f64,pointer:List<f64>)->Actor {
    let d=a.definition;
    let b=if d.automatic {d.blink} else {Blink{..d.blink,at:[]}};
    let eye=Eye{open:a.current.expressionOpen,tilt:a.current.tilt,gaze:a.current.gaze};
    let next=face(eye,a.mood,a.time+dt,dt,a.forced,d.response,d.gaze,pointer,b);
    return Actor{..a,time:a.time+dt,current:next};
}
pub fn field(center:List<f64>,radius:f64,strength:f64)->Field {
    return Field{enabled:true,start:0f64,duration:1e9f64,pulse:false,center:center,velocity:[],direction:[],radius:radius,
        strength:strength,radial:false,frequency:0.8f64,speed:200f64,decay:4f64};
}

// IDs are interned in the project's collation order. Stable sorts retain
// that order when two controls share both a start time and a priority.
record Control {part:u32,idRank:u32,priority:f64,event:Event,clipOpen:Bool,clipTilt:Bool,clipGaze:Bool,}
fn overrideValue(x:f64)->Override {return Override{change:true,value:x};}
pub fn lockFace(part:u32,idRank:u32,start:f64,duration:f64)->Control {
    let zero=overrideValue(0f64);
    let e=Event{start:start,end:start+duration,release:0f64,open:zero,tilt:zero,blink:zero,gaze:[0f64,0f64]};
    return Control{part:part,idRank:idRank,priority:0f64,event:e,clipOpen:true,clipTilt:true,clipGaze:false};
}
fn resolved(c:Control,eye:Eye,f:Face)->Event {
    let e=c.event;
    let blinkValue=if e.blink.value==0f64 {0f64} else {f.blink};
    return Event{..e,open:if c.clipOpen {overrideValue(eye.open)} else {e.open},
        tilt:if c.clipTilt {overrideValue(eye.tilt)} else {e.tilt},gaze:if c.clipGaze {eye.gaze} else {e.gaze},
        blink:Override{..e.blink,value:blinkValue}};
}
fn sortedControls(rows:List<Control>,key:fn(Control)->f64)->List<Control> {
    let fallback=lockFace(0,0,0f64,0f64);
    return eventsByTime.order(rows.map(key)).map(fn(i)=>rows.at_or(i,fallback));
}
pub fn faceControl(eye:Eye,f:Face,controls:List<Control>,part:u32,time:f64)->Eye {
    let active=controls.filter(fn(c)=>c.part==part&&time>=c.event.start&&time<c.event.end);
    let ids=sortedControls(active,fn(c)=>f64_from_u32(c.idRank));
    let starts=sortedControls(ids,fn(c)=>c.event.start);
    let order=sortedControls(starts,fn(c)=>c.priority);
    return hold(eye,f,order.map(fn(c)=>resolved(c,eye,f)),time);
}
