module Studio.WeatherLightning;
import "rig.ink" as r;
import "portsky_core.ink" as k;
import "sky_environment.ink" as environment;
import "js_math.ink" as m;

record Cue {id:String,time:f64,enabled:Bool,}
record Event {
    id:String,at:r.Point,time:Option<f64>,cue:Option<String>,duration:f64,
    radius:f64,falloff:f64,intensity:f64,attack:f64,color:u32,
}
record Marker {id:String,typeName:String,time:f64,duration:f64,at:r.Point,cue:Option<String>,}
record Flash {marker:Marker,radius:f64,falloff:f64,intensity:f64,attack:f64,tint:r.Point,}
record Track {markers:List<Marker>,flashes:List<Flash>,}
record Active {flash:Flash,energy:f64,}
record Frame {active:List<Active>,step:f64,}

pub fn event(id:String,at:r.Point,time:f64)->Event {
    return Event{id:id,at:at,time:Some(time),cue:None,duration:0.35f64,radius:18f64,
        falloff:2f64,intensity:2.5f64,attack:0.08f64,color:0xcfe6ff};
}
fn onset(e:Event,cues:List<Cue>)->Option<f64> {
    if e.cue==None {return e.time;}
    if e.time!=None || e.cue==Some("") {return None;}
    let found=cues.filter(fn(a)=>a.enabled && is_finite(a.time) && e.cue==Some(a.id));
    if length(found)!=1 {return None;}
    return Some(found.at_or(0,Cue{id:"",time:0f64,enabled:false}).time);
}
fn valid(e:Event,t:f64)->Bool {
    return e.id!="" && is_finite(e.at.x)&&is_finite(e.at.y)&&is_finite(e.at.z)&&
        is_finite(t)&&is_finite(t+e.duration)&&t+e.duration>t &&
        is_finite(e.radius)&&e.radius>0f64 && is_finite(e.falloff)&&e.falloff>0f64 &&
        is_finite(e.intensity)&&e.intensity>=0f64 && e.attack>=0f64 && e.attack<1f64 && e.color<=0xffffff;
}
fn resolve(e:Event,t:f64)->Flash {
    let mark=Marker{id:e.id,typeName:"lightning",time:t,duration:e.duration,at:e.at,cue:e.cue};
    return Flash{marker:mark,radius:e.radius,falloff:e.falloff,intensity:e.intensity,attack:e.attack,tint:environment.rgb(e.color)};
}
pub fn compile(events:List<Event>,cues:List<Cue>)->Result<Track,String> {
    var rows:Buffer<Flash>=Buffer.empty();
    var ok:Bool=true;
    for e in events {
        let time=onset(e,cues);
        let t=time.fold(fn(a)=>a,fn(unit)=>0f64);
        if time==None||!valid(e,t)||length(events.filter(fn(a)=>a.id==e.id))!=1 {ok=false;}
        rows=rows.push(resolve(e,t));
    }
    if !ok {return Err("Invalid lightning event, duplicate id or unresolved cue");}
    let all=rows.freeze();
    let order=k.hitOrder(all.map(fn(a)=>a.marker.time));
    let fallback=resolve(event("",r.zero(),0f64),0f64);
    let sorted=order.map(fn(i)=>all.at_or(i,fallback));
    return Ok(Track{markers:sorted.map(fn(a)=>a.marker),flashes:sorted});
}
pub fn eventsBetween(track:Track,from:f64,to:f64)->List<Marker> {
    return track.markers.filter(fn(a)=>k.inRange(a.time,from,to));
}
pub fn frame(track:Track,time:f64)->Option<Frame> {
    var active:Buffer<Active>=Buffer.empty();
    var step:f64=0f64;
    for a in track.flashes {
        let q=a.marker;
        if q.time<=time && time<q.time+q.duration && a.intensity>0f64 {
            let pulse=k.flash(time,q.time,q.duration,a.attack);
            if pulse>0f64 {
                let size=k.stepSize(a.radius);
                step=choose(step==0f64,size,m.min(step,size));
                active=active.push(Active{flash:a,energy:pulse*a.intensity});
            }
        }
    }
    let items=active.freeze();
    if length(items)==0 {return None;}
    return Some(Frame{active:items,step:step});
}
fn distance(d:r.Point)->f64 {return m.hypot_all([d.x,d.y,d.z]);}
// Diffuse energy is not capped. A sample outside every flash has no light.
pub fn light(f:Frame,at:r.Point,normal:Option<r.Point>)->Option<r.Point> {
    var paint:r.Point=r.zero();
    var lit:Bool=false;
    for a in f.active {
        let q=a.flash;
        let d=k.delta(q.marker.at,at);
        let lengthToSite=distance(d);
        if lengthToSite<q.radius {
            let face=if lengthToSite>0f64 {normal.fold(fn(v)=>k.facing(d,v,lengthToSite),fn(unit)=>1f64)} else {1f64};
            paint=r.add(paint,r.scale(q.tint,k.gain(a.energy,lengthToSite,q.radius,q.falloff,face)));
            lit=true;
        }
    }
    if !lit {return None;}
    return Some(paint);
}
pub fn sky(f:Frame,origin:r.Point,ray:r.Point,background:r.Point)->r.Point {
    var paint:r.Point=background;
    for a in f.active {
        let q=a.flash;
        let d=k.delta(q.marker.at,origin);
        let along=r.dot(d,ray);
        if along>0f64 {
            let span=distance(k.perpendicular(d,ray,along));
            if span<q.radius {
                let power=k.halo(a.energy,q.radius,along,span,q.falloff);
                paint=r.point(k.illuminate(paint.x,q.tint.x,power,true),k.illuminate(paint.y,q.tint.y,power,true),
                    k.illuminate(paint.z,q.tint.z,power,true));
            }
        }
    }
    return paint;
}
