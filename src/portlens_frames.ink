module StudioLensFrames;
import "portlens_motion.ink" as k;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "rig.ink" as r;

record View {target:r.Point,dist:f64,yaw:f64,pitch:f64,fov:f64,sensorHeight:f64,focusDistance:f64,cx:f64,cy:f64,incoming:Bool,}
fn logMix(a:f64,b:f64,u:f64)->f64 {return m.exp(k.mix(m.log(a),m.log(b),u));}
fn height(v:View)->f64 {return k.height(k.Shape_height_0{dist:v.dist,fov:v.fov});}
pub fn blend(a:View,b:View,u:f64)->View {
    let dist=logMix(a.dist,b.dist,u);
    return View{
        target:r.add(r.scale(a.target,1f64-u),r.scale(b.target,u)),
        dist:dist,yaw:a.yaw+k.angle(b.yaw-a.yaw)*u,pitch:k.mix(a.pitch,b.pitch,u),
        fov:2f64*m.atan(logMix(height(a),height(b),u)/dist),
        sensorHeight:k.mix(a.sensorHeight,b.sensorHeight,u),
        focusDistance:logMix(a.focusDistance,b.focusDistance,u),
        cx:k.mix(a.cx,b.cx,u),cy:k.mix(a.cy,b.cy,u),incoming:u>=0.5f64,
    };
}
pub fn product(a:f64,b:f64)->f64 {return a*b;}
pub fn scale(values:List<f64>,elapsed:f64)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    for v in values {out=out.push(v*elapsed);}
    return out.freeze();
}
pub fn tick(start:f64,index:f64,fps:f64)->f64 {return start+index/fps;}
pub fn coordinate(t:f64,size:f64,surface:Bool)->f64 {
    return if surface {0.5f64+(size-1f64)*t} else {m.min(size-1f64,floor(size*t))};
}
record Pixel {px:f64,py:f64,index:f64,}
pub fn pixel(x:f64,y:f64,width:f64)->Pixel {
    return Pixel{px:floor(x),py:floor(y),index:floor(y)*width+floor(x)};
}
record Camera {origin:r.Point,forward:r.Point,right:r.Point,up:r.Point,cx:f64,cy:f64,sx:f64,sy:f64,perspective:Bool,}
pub fn position(c:Camera,x:f64,y:f64,z:f64)->r.Point {
    let xy=k.surface(x,y,z,c.cx,c.cy,c.sx,c.sy,c.perspective);
    return r.add(r.add(r.add(c.origin,r.scale(c.forward,z)),r.scale(c.right,xy.across)),r.scale(c.up,xy.vertical));
}
record Layout {w:f64,h:f64,channels:u32,mode:u32,size:f64,}
pub fn layout(width:f64,height:f64,name:String)->Layout {
    var mode:u32=5;
    var channels:u32=1;
    if name=="depth" {mode=0;}
    if name=="uv" {mode=1;channels=3;}
    if name=="position" {mode=2;channels=3;}
    if name=="color" {mode=3;channels=4;}
    if name=="ids" {mode=4;}
    return Layout{w:width,h:height,channels:channels,mode:mode,size:width*height*f64_from_u32(channels)};
}
pub fn ownerId(names:List<String>,owner:String)->f64 {
    var index:f64=0f64;
    var found:f64= -1f64;
    for name in names {
        if name==owner {found=index;}
        index=index+1f64;
    }
    return found;
}
record Sample {id:f64,z:f64,u:f64,v:f64,}
// A single row of the depth, UV or position output. Apply this directly to
// aligned planes when constructing an intermediate Sample list is costly.
pub fn rasterValue(item:Sample,index:f64,width:f64,mode:u32,c:Camera,miss:f64)->r.Point {
    let hit=item.id!=0f64;
    if mode==0 {return r.point(if hit {item.z} else {miss},0f64,0f64);}
    if mode==1 {return r.point(item.u,item.v,if hit {1f64} else {0f64});}
    if !hit {return r.point(miss,miss,miss);}
    let y=floor(index/width);
    return position(c,index-width*y,y,item.z);
}
fn writeValue(out:Buffer<f64>,p:r.Point,mode:u32)->Buffer<f64> {
    if mode==0 {return out.push(p.x);}
    return out.push(p.x).push(p.y).push(p.z);
}
pub fn raster(items:List<Sample>,start:f64,width:f64,mode:u32,c:Camera,miss:f64)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    var index:f64=start;
    for item in items {
        out=writeValue(out,rasterValue(item,index,width,mode,c,miss),mode);
        index=index+1f64;
    }
    return out.freeze();
}
pub fn maskValue(id:f64,owner:f64)->u32 {
    return if (owner==0f64 && id!=0f64) || (owner!=0f64 && id==owner) {255} else {0};
}
pub fn mask(ids:List<f64>,owner:f64)->List<f64> {
    return ids.map(fn(id)=>f64_from_u32(maskValue(id,owner)));
}

record Pose {target:r.Point,yaw:f64,pitch:f64,dist:f64,fov:f64,}
pub fn channel(name:String,shots:Bool)->u32 {
    if name=="shot" {return 1;}
    if name=="railProgress" && !shots {return 2;}
    return 0;
}
pub fn follow(mode:String)->Bool {return mode=="free" || mode=="toFree";}
pub fn mode(free:Bool,duration:f64)->String {
    if duration==0f64 {return if free {"free"} else {"rig"};}
    return if free {"toFree"} else {"toRig"};
}
pub fn damping(rate:f64,dt:f64)->f64 {return if rate==0f64 {1f64} else {-m.expm1(-rate*dt)};}
record Step {elapsed:f64,weight:f64,w:f64,done:Bool,}
pub fn advance(duration:f64,elapsed:f64,dt:f64,free:Bool)->Step {
    let t=m.min(duration,elapsed+dt);
    let u=if duration==0f64 {1f64} else {t/duration};
    let w=m.max(0f64,m.min(1f64,u*u*u*(u*(u*6f64-15f64)+10f64)));
    return Step{elapsed:t,weight:if free {w} else {1f64-w},w:w,done:u==1f64};
}
fn tangent(v:Pose)->f64 {return m.tan(v.fov/2f64);}
pub fn velocity(a:Pose,b:Pose,dt:f64)->Pose {
    let delta=r.sub(b.target,a.target);
    return Pose{target:r.point(delta.x/dt,delta.y/dt,delta.z/dt),yaw:k.angle(b.yaw-a.yaw)/dt,
        pitch:(b.pitch-a.pitch)/dt,dist:m.log(b.dist/a.dist)/dt,fov:m.log(tangent(b)/tangent(a))/dt};
}
fn factor(x:f64)->f64 {return m.exp(m.max(-20f64,m.min(20f64,x)));}
pub fn extrapolate(c:Pose,v:Pose,t:f64)->Pose {
    return Pose{target:r.add(c.target,r.scale(v.target,t)),yaw:c.yaw+v.yaw*t,pitch:c.pitch+v.pitch*t,
        dist:c.dist*factor(v.dist*t),fov:2f64*m.atan(tangent(c)*factor(v.fov*t))};
}
pub fn edit(c:Pose,yaw:f64,pitch:f64,dolly:f64,x:f64,y:f64)->Pose {
    let right=r.point(m.cos(c.yaw),0f64,-m.sin(c.yaw));
    let up=r.point(-m.sin(c.pitch)*m.sin(c.yaw),m.cos(c.pitch),-m.sin(c.pitch)*m.cos(c.yaw));
    return Pose{target:r.add(r.add(c.target,r.scale(right,x)),r.scale(up,y)),yaw:c.yaw+yaw,pitch:c.pitch+pitch,
        dist:c.dist*m.exp(dolly),fov:c.fov};
}
pub fn constrain(pitch:f64,dist:f64)->r.Point {
    let limit=1.5707963267948966f64;
    return r.point(m.max(-limit,m.min(limit,pitch)),m.max(0.41f64,m.min(1000000f64,dist)),0f64);
}

fn normalized(v:r.Point)->r.Point {
    let size=m.hypot_all([v.x,v.y,v.z]);
    return if size>1e-9f64 {r.point(v.x/size,v.y/size,v.z/size)} else {r.point(0f64,1f64,0f64)};
}
pub fn offsets(origin:r.Point,direction:r.Point,radius:f64)->List<r.Point> {
    let axis=if m.abs(direction.y)<0.9f64 {r.point(0f64,1f64,0f64)} else {r.point(1f64,0f64,0f64)};
    let right=normalized(r.cross(axis,direction));
    let up=r.cross(direction,right);
    return [r.add(origin,r.scale(right,-radius)),r.add(origin,r.scale(right,radius)),
        r.add(origin,r.scale(up,-radius)),r.add(origin,r.scale(up,radius))];
}
pub fn cameraEdits(flags:List<Bool>)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for active in flags {
        if active {out=out.push(i);}
        i=i+1;
    }
    return out.freeze();
}
