module StudioWorldDynamics;
import "portworld_core.ink" as core;
import "portworld_state.ink" as state;
import "portworld_contact_scalars.ink" as formula;
import "rig.ink" as r;
import "js_math.ink" as m;

pub fn positive(x:f64)->Bool {return core.positive(x);}
pub fn nonnegative(x:f64)->Bool {return core.nonnegative(x);}
pub fn integer(x:f64,lo:f64,hi:f64)->Bool {return state.integer(x,lo,hi);}
pub fn identifier(x:String)->Bool {return core.identifier(x);}
pub fn allowed(keys:List<String>,names:List<String>)->Bool {return core.allowed(keys,names);}
pub fn safe_key(s:String)->Bool {return core.safe_key(s);}
pub fn path_key(s:String)->Bool {return core.path_key(s);}
pub fn child_path(p:String,key:String,array:Bool)->String {return core.child_path(p,key,array);}
pub fn comparable(a:Bool,b:Bool,same:Bool,n:u32,k:u32)->Bool {return core.comparable(a,b,same,n,k);}
pub fn magnitude(p:r.Point)->f64 {return core.magnitude(p);}
pub fn tangent(v:r.Point,n:r.Point)->r.Point {return core.tangent(v,n);}
pub fn normalized(v:r.Point,len:f64)->r.Point {return r.scale(v,1f64/len);}
pub fn scaled(v:r.Point,amount:f64)->r.Point {return r.scale(v,amount);}
pub fn pluck_amount(k:f64,d:f64,end:f64,at:f64)->f64 {return formula.pluckAmount(k,d,end,at);}
pub fn at_sample(t:f64,rate:f64)->f64 {return t*rate;}
pub fn interval(at:f64,end:f64,rate:f64,impact:Bool)->Bool {
    return nonnegative(at)&&is_finite(end)&&end*rate<=9007199254740991f64&&(end>at||(impact&&at==end));
}
pub fn key_time(t:f64,at:f64,end:f64,previous:f64)->Bool {return state.bounded(t,at,end)&&t>previous;}
pub fn valid_block(count:f64,cursor:f64,collect:Bool,tracks:f64)->Bool {
    return integer(count,0f64,65536f64)&&cursor+count<=9007199254740991f64&&(!collect||count*tracks<=262144f64);
}
pub fn valid_buffer(name:String,rows:List<f64>)->Bool {
    return foldl(rows,true,fn(x)=>fn(ok)=>ok&&is_finite(x)&&(name!="travel"||x>=0f64)&&(name!="active"||x==0f64||x==1f64));
}
record Key {at:f64,point:r.Point,slip:r.Point,load:f64,}
record Shape {point:r.Point,slip:r.Point,load:f64,}
record Bracket {lo:u32,hi:u32,}
fn lerp(a:r.Point,b:r.Point,t:f64)->r.Point {return r.add(a,r.scale(r.sub(b,a),t));}
fn split(keys:List<Key>,at:f64,b:Bracket,empty:Key)->Bracket {
    let mid=u32_from_f64(floor(f64_from_u32(b.lo+b.hi)*0.5f64)).fold(fn(x)=>x,fn(unit)=>0);
    return if keys.at_or(mid,empty).at<=at {Bracket{lo:mid,hi:b.hi}} else {Bracket{lo:b.lo,hi:mid}};
}
pub fn geometry(keys:List<Key>,at:f64)->Shape {
    let empty=Key{at:0f64,point:r.zero(),slip:r.zero(),load:0f64};
    let range=repeat_until(12,Bracket{lo:0,hi:length(keys)},fn(b)=>b.hi<=b.lo+1,fn(i)=>fn(b)=>split(keys,at,b,empty));
    let left=keys.at_or(range.lo,empty);
    if at<=left.at||range.hi==length(keys) {return Shape{point:left.point,slip:left.slip,load:left.load};}
    let right=keys.at_or(range.hi,empty);
    let u=(at-left.at)/(right.at-left.at);
    return Shape{point:lerp(left.point,right.point,u),slip:lerp(left.slip,right.slip,u),load:left.load+u*(right.load-left.load)};
}
record Window {left:f64,right:f64,present:Bool,onset:Bool,at:f64,duration:f64,interval:f64,portion:f64,}
fn integral(impact:Bool,u:f64)->f64 {return if impact {formula.impact(u)} else {formula.pluck(u)};}
pub fn window(start:f64,stop:f64,index:f64,rate:f64,pulse:Bool,impact:Bool)->Window {
    let left=m.max(start,index);
    let right=m.min(stop,index+1f64);
    let onset=floor(start)==index;
    let instant=pulse&&start==stop&&onset;
    let present=right>left||instant;
    let span=stop-start;
    let duration=formula.duration(right,left,rate);
    let portion=if present&&pulse&&!instant {integral(impact,(right-start)/span)-integral(impact,(left-start)/span)} else {1f64};
    let interval=if pulse {if instant {1f64/rate} else {span/rate}} else {duration};
    return Window{left:left,right:right,present:present,onset:onset,at:if present {(left+right)/2f64} else {index+0.5f64},
        duration:duration,interval:interval,portion:portion};
}
record Bow {stiffness:f64,staticFriction:f64,kineticFriction:f64,slipScale:f64,}
record Shear {next:r.Point,force:r.Point,}
pub fn bow(track:Bow,previous:r.Point,slip:r.Point,normal:r.Point,duration:f64,load:f64)->Shear {
    let next=r.add(previous,r.scale(slip,duration));
    let shear=r.scale(next,track.stiffness);
    let amount=magnitude(shear);
    if amount>track.staticFriction*load {
        let coeff=formula.dynamicFriction(track.kineticFriction,track.staticFriction,magnitude(slip),track.slipScale);
        let limited=r.scale(shear,coeff*load/amount);
        return Shear{next:r.scale(limited,1f64/track.stiffness),force:r.add(limited,r.scale(normal,load))};
    }
    return Shear{next:next,force:r.add(shear,r.scale(normal,load))};
}
record Grain {at:f64,fraction:f64,travel:f64,speed:f64,}
pub fn grain(slip:r.Point,duration:f64,travel:f64,size:f64)->Grain {
    let speed=magnitude(slip);
    let step=speed*duration;
    let g=(travel+0.5f64*step)/size;
    return Grain{at:floor(g),fraction:g-floor(g),travel:travel+step,speed:speed};
}
fn texture(hash:f64)->f64 {return 2f64*hash/4294967296f64-1f64;}
pub fn scrape(slip:r.Point,normal:r.Point,load:f64,friction:f64,roughness:f64,g:Grain,a:f64,b:f64)->r.Point {
    let rough=roughness*(texture(a)+(texture(b)-texture(a))*g.fraction);
    if g.speed<=0f64 {return r.scale(normal,load);}
    return r.add(r.scale(normal,load*(1f64+0.55f64*rough)),r.scale(slip,friction*load*(1f64+rough)/g.speed));
}
record Tooth {at:f64,interval:f64,impulse:r.Point,}
record Chatter {valid:Bool,travel:f64,force:r.Point,events:List<Tooth>,}
pub fn chatter(phase:f64,slip:r.Point,normal:r.Point,load:f64,spacing:f64,duty:f64,w:Window,stop:f64,emit:Bool)->Chatter {
    let speed=magnitude(slip);
    let step=speed/spacing*w.duration;
    let end=phase+step;
    let valid=step<=16f64&&end<=9007199254740991f64;
    let area=formula.toothArea(end,duty)-formula.toothArea(phase,duty);
    let before=if phase-floor(phase)<duty {1f64} else {0f64};
    let portion=if end>phase {m.max(0f64,m.min(1f64,area/step))} else {before};
    let events=teeth(valid&&emit,step,phase,end,w,stop,spacing,speed,duty,normal,load);
    return Chatter{valid:valid,travel:end,force:r.scale(normal,load*portion/duty),events:events};
}
fn teeth(enabled:Bool,step:f64,phase:f64,end:f64,w:Window,stop:f64,spacing:f64,speed:f64,duty:f64,normal:r.Point,load:f64)->List<Tooth> {
    var events:Buffer<Tooth>=Buffer.empty();
    let first=m.max(1f64,ceil(phase));
    for i in 0..16 {
        let j=first+f64_from_u32(i);
        let at=formula.toothTime(w.left,w.right,j,phase,step);
        if enabled&&step>0f64&&j<end&&at<stop {
            let period=spacing/speed;
            events=events.push(Tooth{at:at,interval:period*duty,impulse:r.scale(normal,load*period)});
        }
    }
    return events.freeze();
}

// Polar pressure response and image-source geometry.
pub fn bounded(n:f64,lo:f64,hi:f64)->Bool {return state.bounded(n,lo,hi);}
pub fn coordinate(p:r.Point)->Bool {return state.travel_point(p);}
pub fn valid_axis(axis:r.Point)->Bool {return coordinate(axis)&&magnitude(axis)>1e-6f64;}
pub fn direction(v:r.Point)->r.Point {return state.up_axis(v,true);}
pub fn orient(rotation:r.Matrix,axis:r.Point)->r.Point {return direction(r.apply(rotation,axis));}
record Bands {low:f64,mid:f64,high:f64,}
record Level {angle:f64,db:Bands,}
pub fn valid_level(p:Level,prior:f64)->Bool {
    return is_finite(p.angle)&&p.angle>prior&&p.angle<=180f64&&bounded(p.db.low,-72f64,0f64)&&
        bounded(p.db.mid,-72f64,0f64)&&bounded(p.db.high,-72f64,0f64);
}
fn interpolate(a:f64,b:f64,t:f64)->f64 {return a+t*(b-a);}
pub fn polar(points:List<Level>,axis:r.Point,departure:r.Point)->Level {
    let delta=if magnitude(departure)>1e-8f64 {r.dot(axis,direction(departure))} else {1f64};
    let angle=formula.polarAngle(delta);
    let fallback=Level{angle:0f64,db:Bands{low:0f64,mid:0f64,high:0f64}};
    let n=length(points);
    let i=repeat_until(n,n,fn(found)=>found<n,fn(j)=>fn(old)=>if points.at_or(j,fallback).angle>=angle {j} else {old});
    let a=points.at_or(if i==0 {0} else {i-1},fallback);
    let b=points.at_or(i,fallback);
    let t=if i==0 {0f64} else {(angle-a.angle)/(b.angle-a.angle)};
    return Level{angle:angle,db:Bands{low:interpolate(a.db.low,b.db.low,t),mid:interpolate(a.db.mid,b.db.mid,t),
        high:interpolate(a.db.high,b.db.high,t)}};
}
record Panel {right:r.Point,up:r.Point,normal:r.Point,width:f64,height:f64,valid:Bool,}
pub fn panel(u:r.Point,v:r.Point)->Panel {
    let width=magnitude(u);
    let height=magnitude(v);
    let right=normalized(u,width);
    let up=normalized(v,height);
    return Panel{right:right,up:up,normal:direction(r.cross(right,up)),width:width,height:height,
        valid:width>1e-5f64&&height>1e-5f64&&m.abs(r.dot(u,v))<=width*height*1e-6f64};
}
record Wall {center:r.Point,u:r.Point,v:r.Point,}
pub fn wall(lo:r.Point,hi:r.Point,i:u32)->Wall {
    let half=r.scale(r.sub(hi,lo),0.5f64);
    let mid=lerp(lo,hi,0.5f64);
    let x=r.point(half.x,0f64,0f64);
    let y=r.point(0f64,half.y,0f64);
    let z=r.point(0f64,0f64,half.z);
    if i<2 {return Wall{center:r.point(if i==0 {lo.x} else {hi.x},mid.y,mid.z),u:y,v:z};}
    if i<4 {return Wall{center:r.point(mid.x,if i==2 {lo.y} else {hi.y},mid.z),u:z,v:x};}
    return Wall{center:r.point(mid.x,mid.y,if i==4 {lo.z} else {hi.z}),u:x,v:y};
}
record Surface {center:r.Point,right:r.Point,up:r.Point,normal:r.Point,width:f64,height:f64,gain:f64,cutoff:f64,}
record Bounce {ok:Bool,point:r.Point,}
fn signed(s:Surface,p:r.Point)->f64 {return r.dot(r.sub(p,s.center),s.normal);}
fn crossing(s:Surface,a:r.Point,b:r.Point)->Bounce {
    let from=signed(s,a);
    let to=signed(s,b);
    if m.abs(from)<1e-5f64||m.abs(to)<1e-5f64||m.sign(from)==m.sign(to) {return Bounce{ok:false,point:r.zero()};}
    let p=lerp(a,b,from/(from-to));
    let delta=r.sub(p,s.center);
    return Bounce{ok:m.abs(r.dot(delta,s.right))<=s.width+1e-5f64&&m.abs(r.dot(delta,s.up))<=s.height+1e-5f64,point:p};
}
fn mirror(p:r.Point,s:Surface)->r.Point {return r.add(p,r.scale(s.normal,-2f64*signed(s,p)));}
fn clear(surfaces:List<Surface>,a:r.Point,b:r.Point)->Bool {
    return !repeat_until(length(surfaces),false,fn(hit)=>hit,fn(i)=>fn(old)=>crossing(surfaces.at_or(i,blank()),a,b).ok);
}
fn blank()->Surface {
    return Surface{center:r.zero(),right:r.zero(),up:r.zero(),normal:r.zero(),width:0f64,height:0f64,gain:0f64,cutoff:0f64};
}
record Path {valid:Bool,first:u32,second:u32,points:List<r.Point>,delay:f64,distance:f64,pressure:f64,cutoff:f64,}
record Scene {source:r.Point,listener:r.Point,direct:f64,seconds:f64,limit:f64,gain:f64,}
fn reflector(s:Surface,scene:Scene)->Bool {
    return s.gain>0f64&&m.abs(signed(s,scene.source))>=1e-5f64&&m.abs(signed(s,scene.listener))>=1e-5f64;
}
fn path(scene:Scene,surfaces:List<Surface>,i:u32,j:u32)->Path {
    let empty=Path{valid:false,first:i,second:j,points:[],delay:0f64,distance:0f64,pressure:0f64,cutoff:0f64};
    let a=surfaces.at_or(i,blank());
    let b=surfaces.at_or(j,blank());
    let twice=i!=j;
    if !reflector(a,scene)||(twice&&!reflector(b,scene)) {return empty;}
    let first=mirror(scene.source,a);
    let image=if twice {mirror(first,b)} else {first};
    if magnitude(r.sub(image,scene.listener))>scene.limit {return empty;}
    let last=crossing(b,scene.listener,image);
    if !last.ok {return empty;}
    let next=if twice {last.point} else {scene.listener};
    let start=if twice {crossing(a,next,first)} else {last};
    if !start.ok||signed(a,scene.source)*signed(a,next)<=1e-5f64*1e-5f64 {return empty;}
    if twice&&signed(b,start.point)*signed(b,scene.listener)<=1e-5f64*1e-5f64 {return empty;}
    let d1=magnitude(r.sub(scene.source,start.point));
    let d2=magnitude(r.sub(start.point,next));
    let d3=if twice {magnitude(r.sub(next,scene.listener))} else {0f64};
    if d1<=1e-5f64||d2<=1e-5f64||(twice&&d3<=1e-5f64) {return empty;}
    if !clear(surfaces,scene.source,start.point)||!clear(surfaces,start.point,next)||(twice&&!clear(surfaces,next,scene.listener)) {return empty;}
    let distance=d1+d2+d3;
    return Path{valid:true,first:i,second:j,points:if twice {[start.point,next]} else {[start.point]},
        delay:(distance-scene.direct)*scene.seconds,distance:distance,pressure:scene.gain*a.gain*(if twice {b.gain} else {1f64}),
        cutoff:m.min(22000f64,m.min(a.cutoff,b.cutoff))};
}
pub fn paths(source:r.Point,listener:r.Point,surfaces:List<Surface>,order:u32,seconds:f64,delay:f64,gain:f64)->List<Path> {
    let direct=magnitude(r.sub(source,listener));
    let scene=Scene{source:source,listener:listener,direct:direct,seconds:seconds,limit:direct+delay/seconds,gain:gain};
    let n=length(surfaces);
    var result:Buffer<Path>=Buffer.empty();
    // At most 16 authored panels plus six room walls.
    for i in 0..22 {
        if i<n {
            let one=path(scene,surfaces,i,i);
            if one.valid {result=result.push(one);}
        }
        for j in 0..22 {
            if order==2&&i<n&&j<n&&i!=j {
                let two=path(scene,surfaces,i,j);
                if two.valid {result=result.push(two);}
            }
        }
    }
    return result.freeze();
}
record LevelCheck {keep:Bool,level:f64,}
pub fn level_check(pressure:f64,scale:f64,delay:f64,max_delay:f64,min_gain:f64)->LevelCheck {
    let level=pressure*scale;
    return LevelCheck{keep:!(delay<0.0001f64||delay>max_delay||level<=0f64||level<min_gain),level:level};
}

// Contact and committed-event projections.
fn dotted(a:String,b:String)->String {return string_concat(string_concat(a,"."),b);}
pub fn contact_id(source:String,tick:String,substep:String,serial:String)->String {
    return dotted(dotted(source,tick),dotted(substep,serial));
}
pub fn visible(rows:List<core.Effect>)->List<u32> {return core.visible(rows);}
pub fn event_point(p:r.Point)->Bool {
    return m.abs(p.x)<=1e7f64&&m.abs(p.y)<=1e7f64&&m.abs(p.z)<=1e7f64;
}
pub fn event_axis(p:r.Point)->Bool {return event_point(p)&&magnitude(p)>1e-7f64;}
pub fn offset(at:r.Point,v:r.Point)->r.Point {return r.add(at,v);}
fn clamp(x:f64)->f64 {return m.max(0f64,m.min(1f64,x));}
pub fn effect_gain(value:f64,lo:f64,hi:f64)->f64 {return clamp((value-lo)/(hi-lo));}
pub fn effect_amount(gain:f64,attack:f64,release:f64,age:f64,remaining:f64)->f64 {
    let rise=if attack==0f64 {1f64} else {age/attack};
    let fall=if release==0f64 {1f64} else {remaining/release};
    return gain*m.min(1f64,m.min(rise,fall));
}
pub fn event_budget(count:f64,bytes:f64)->Bool {return count<110000f64&&bytes<=33554432f64;}
pub fn default_bindings(kind:String)->List<String> {
    return if kind=="contact"||kind=="mark" {["point","normal","heading"]} else {["point"]};
}
pub fn event_site(points:List<Bool>)->u32 {return state.first_collision(points);}
pub fn spacing(size:f64,width:f64)->f64 {return m.max(0.028f64,m.max(size/36f64,width/28f64));}
pub fn palette_threshold(amount:f64,threshold:f64)->f64 {return 1f64-amount*(1f64-threshold);}
record Fog {lo:r.Point,hi:r.Point,density:f64,step:f64,}
pub fn fog(at:r.Point,size:r.Point,density:f64,amount:f64)->Fog {
    return Fog{lo:r.sub(at,size),hi:r.add(at,size),density:density*amount,step:m.min(size.x,m.min(size.y,size.z))*0.18f64};
}
pub fn fog_sample(p:r.Point,at:r.Point,size:r.Point)->f64 {
    let d=r.sub(p,at);
    let radius=magnitude(r.point(d.x/size.x,d.y/size.y,d.z/size.z));
    return clamp((1f64-radius)*3f64);
}
record Light {size:f64,intensity:f64,}
pub fn light(radius:f64,intensity:f64,amount:f64)->Light {return Light{size:radius*0.35f64,intensity:intensity*amount};}
record Burst {at:r.Point,normal:r.Point,tangent:r.Point,side:r.Point,radius:f64,speed:f64,
    amount:f64,count:f64,travel:f64,spread:f64,contact:Bool,}
pub fn burst(at:r.Point,normal:r.Point,heading:r.Point,radius:f64,age:f64,amount:f64,speed:f64,count:f64,gain:f64,contact:Bool)->Burst {
    let raw=tangent(heading,normal);
    let base=if m.abs(normal.y)<0.9f64 {r.point(0f64,1f64,0f64)} else {r.point(1f64,0f64,0f64)};
    let axis=if magnitude(raw)>1e-9f64 {direction(raw)} else {direction(r.cross(base,normal))};
    return Burst{at:at,normal:normal,tangent:axis,side:r.cross(normal,axis),radius:radius,speed:speed,
        amount:amount,count:ceil(count*gain),travel:m.min(age,1.25f64),spread:radius*3f64+m.min(age,0.45f64)*speed*0.58f64,contact:contact};
}
record Splat {at:r.Point,radius:f64,amount:f64,}
fn scatter(b:Burst,u:f64,v:f64,scale:f64,height:f64)->r.Point {
    let flat=r.add(r.scale(b.tangent,u),r.scale(b.side,v));
    return r.add(r.add(b.at,r.scale(flat,scale)),r.scale(b.normal,height));
}
pub fn particle(b:Burst,turn:f64,velocity:f64,slide:f64,loft:f64,size:f64)->Splat {
    let angle=turn*2f64*3.141592653589793f64;
    let speed=b.speed*(0.45f64+0.55f64*velocity);
    let u=if b.contact {-0.4f64-0.6f64*slide} else {m.cos(angle)};
    let v=if b.contact {m.sin(angle)*0.72f64} else {m.sin(angle)};
    let lift=m.max(0f64,speed*b.travel*(0.48f64+0.53f64*loft)-2.35f64*b.travel*b.travel);
    return Splat{at:scatter(b,u,v,speed*b.travel,b.radius+lift),radius:b.radius*(0.7f64+0.6f64*size),amount:b.amount*0.95f64};
}
pub fn halo(b:Burst)->List<Splat> {
    var out:Buffer<Splat>=Buffer.empty();
    for i in 0..24 {
        let angle=(f64_from_u32(i)/24f64)*2f64*3.141592653589793f64;
        let p=scatter(b,m.cos(angle),m.sin(angle),b.spread,0.014f64);
        out=out.push(Splat{at:p,radius:b.radius*1.15f64,amount:b.amount*1.9f64});
    }
    return out.freeze();
}

// Follow camera. Preserve the row-major order of Studio's rotation
// matrix so portal handoffs and frames with changing local up agree.
record Tuning {distance:f64,yaw:f64,pitch:f64,maxPitch:f64,height:f64,followRate:f64,riseRate:f64,fallRate:f64,
    jumpRoom:f64,fallRoom:f64,airInfluence:f64,snapDistance:f64,collisionRadius:f64,armRate:f64,}
pub fn camera_valid(t:Tuning)->Bool {
    return t.distance>0f64&&t.distance<=1000f64&&t.maxPitch>0f64&&t.maxPitch<1.5707963267948966f64&&
        m.abs(t.pitch)<=t.maxPitch&&bounded(t.airInfluence,0f64,1f64)&&nonnegative(t.followRate)&&nonnegative(t.riseRate)&&
        nonnegative(t.fallRate)&&nonnegative(t.jumpRoom)&&nonnegative(t.fallRoom)&&nonnegative(t.snapDistance)&&
        nonnegative(t.collisionRadius)&&nonnegative(t.armRate);
}
fn rotation(axis:r.Point,angle:f64)->r.Matrix {
    let c=m.cos(angle);
    let s=m.sin(angle);
    let t=1f64-c;
    let x=axis.x;
    let y=axis.y;
    let z=axis.z;
    return r.axes(r.point(t*x*x+c,t*x*y-s*z,t*x*z+s*y),r.point(t*x*y+s*z,t*y*y+c,t*y*z-s*x),
        r.point(t*x*z-s*y,t*y*z+s*x,t*z*z+c));
}
fn rotate(v:r.Point,axis:r.Point,angle:f64)->r.Point {
    return if angle==0f64 {v} else {r.apply(rotation(axis,angle),v)};
}
fn up()->r.Point {return r.point(0f64,1f64,0f64);}
fn turn(a:r.Point,b:r.Point)->r.Matrix {
    let cross=r.cross(a,b);
    let dot=m.max(-1f64,m.min(1f64,r.dot(a,b)));
    let len=magnitude(cross);
    if len>1e-8f64 {return rotation(normalized(cross,len),m.atan2(len,dot));}
    if dot<0f64 {
        let base=if m.abs(a.y)<0.9f64 {up()} else {r.point(1f64,0f64,0f64)};
        return rotation(direction(r.cross(base,a)),3.141592653589793f64);
    }
    return r.identity();
}
pub fn move(a:r.Point,b:r.Point,amount:f64)->r.Point {return r.add(a,r.scale(b,amount));}
pub fn next_distance(distance:f64,desired:f64,clearance:f64,radius:f64)->f64 {
    let room=clearance-radius;
    return if room<=0.001f64 {-1f64} else {m.min(desired,distance+room)};
}
pub fn camera_up(back:r.Point,right:r.Point)->r.Point {return r.cross(back,right);}
record View {focus:r.Point,level:f64,right:r.Point,back:r.Point,pitch:f64,snap:Bool,}
pub fn camera_start(t:Tuning,p:r.Point,reference:r.Point)->View {
    let matrix=turn(up(),reference);
    let c=m.cos(t.pitch);
    let back=r.apply(matrix,r.point(m.sin(t.yaw)*c,m.sin(t.pitch),m.cos(t.yaw)*c));
    let right=r.apply(matrix,r.point(m.cos(t.yaw),0f64,-m.sin(t.yaw)));
    return View{focus:p,level:r.dot(p,reference),right:right,back:back,pitch:t.pitch,snap:true};
}
fn ease(rate:f64,dt:f64)->f64 {return -m.expm1(-rate*dt);}
pub fn arm_length(t:Tuning,room:f64,snap:Bool,previous:f64,dt:f64)->f64 {
    return m.min(room,if snap {room} else {previous+(room-previous)*ease(t.armRate,dt)});
}
pub fn camera_step(t:Tuning,old:View,prior_axis:r.Point,reference:r.Point,local:Bool,p:r.Point,settled:Bool,dt:f64,yaw:f64,pitch:f64)->View {
    let snap=t.snapDistance>0f64&&magnitude(r.sub(old.focus,p))>t.snapDistance;
    let vertical=if local {reference} else {up()};
    let altitude=r.dot(p,vertical);
    let prior=old.level+(if local {r.dot(old.focus,r.sub(vertical,prior_axis))} else {0f64});
    let delta=if altitude>=prior {m.max(0f64,altitude-prior-t.jumpRoom)} else {m.min(0f64,altitude-prior+t.fallRoom)};
    let goal=if settled {altitude} else {prior+delta};
    let rate=if goal>=prior {t.riseRate} else {t.fallRate};
    let level=if snap {altitude} else {prior+(goal-prior)*ease(rate,dt)};
    let mixed=lerp(old.focus,p,if snap {1f64} else {ease(t.followRate,dt)});
    let influence=if settled {0f64} else {(altitude-level)*t.airInfluence};
    let focus=move(mixed,vertical,level+influence-r.dot(mixed,vertical));
    let matrix=turn(prior_axis,reference);
    let right=direction(rotate(r.apply(matrix,old.right),reference,yaw));
    let elevation=m.max(-t.maxPitch,m.min(t.maxPitch,old.pitch+pitch));
    let back=direction(rotate(rotate(r.apply(matrix,old.back),reference,yaw),right,old.pitch-elevation));
    return View{focus:focus,level:level,right:right,back:back,pitch:elevation,snap:snap};
}
pub fn camera_transfer(old:View,prior_axis:r.Point,reference:r.Point,local:Bool,p:r.Point)->View {
    let matrix=turn(prior_axis,reference);
    return View{focus:p,level:r.dot(p,if local {reference} else {up()}),right:r.apply(matrix,old.right),
        back:r.apply(matrix,old.back),pitch:old.pitch,snap:false};
}
pub fn altitude(p:r.Point,axis:r.Point)->f64 {return r.dot(p,axis);}
pub fn distance(a:r.Point,b:r.Point)->f64 {return magnitude(r.sub(a,b));}

pub fn surface_fields(revision:Bool,friction:Bool,temperature:Bool)->List<String> {
    var fields:Buffer<String>=Buffer.empty();
    fields=fields.push("wetness");
    if revision {fields=fields.push("revision");}
    if friction {fields=fields.push("friction");}
    if temperature {fields=fields.push("temperature");}
    return fields.freeze();
}

record EventTime {time:f64,fraction:f64,}
pub fn timing(at:f64,sample:f64,rate:f64)->EventTime {
    return EventTime{time:at/rate,fraction:clamp(at-sample)};
}
pub fn contact_seconds(sample:f64,rate:f64)->f64 {return sample/rate;}
pub fn bow_coefficients(stiffness:f64,slip:f64,kinetic:f64,stat:f64)->Bool {
    return positive(stiffness)&&positive(slip)&&nonnegative(kinetic)&&nonnegative(stat)&&kinetic<=stat;
}
pub fn scrape_coefficients(friction:f64,grain_size:f64,roughness:f64)->Bool {
    return nonnegative(friction)&&positive(grain_size)&&bounded(roughness,0f64,1f64);
}
pub fn chatter_coefficients(spacing:f64,duty:f64)->Bool {return positive(spacing)&&positive(duty)&&duty<=1f64;}
pub fn event_light_id(id:String,names:List<String>)->String {
    let start=string_concat("event-fx-",id);
    return repeat_until(length(names),start,fn(name)=>!foldl(names,false,fn(existing)=>fn(hit)=>hit||existing==name),
        fn(i)=>fn(name)=>string_concat(name,"-fx"));
}
pub fn sample_effects(started:Bool,ended:Bool,past:Bool,wrong_world:Bool,wrong_branch:Bool)->String {
    if !started {return "stop";}
    return if ended||past||wrong_world||wrong_branch {"skip"} else {"sample"};
}
