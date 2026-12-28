module Studio.SceneTrace;
import "scene_sampled.ink" as sampled;
import "geometry_sampled_tiles.ink" as tiles;
import "geometry_spatial.ink" as spatial;
import "rig.ink" as r;
import "scene_intervals.ink" as analytic;
import "scene_mesh.ink" as mesh;
import "scene_shapes.ink" as shapes;
import "scene_raster.ink" as raster;
import "geometry_math.ink" as math;
import "js_trig.ink" as trig;
import "portlens_core.ink" as lens;
import "portlens_optics.ink" as optics;
import "portscene_core.ink" as c;
import "portscene_sdf.ink" as sdf;

// par-geometry-trace.js. Local emitters are evaluated at their prepared
// world positions. A point light is a line light with no incidence term.
record Camera {composition:Option<lens.Pair>,target:Option<r.Point>,dist:Option<f64>,yaw:f64,pitch:f64,fov:f64,ortho:Bool,pose:Option<r.Transform>,}
record Sun {direction:r.Point,ambient:f64,intensity:f64,shadows:Bool,}
record Light {at:r.Point,radius:f64,normal:r.Point,line:Bool,twoSided:Bool,intensity:f64,rgb:r.Point,shadows:Bool,}
record Options {intervals:Bool,width:u32,height:u32,camera:Camera,sun:Sun,locals:List<Light>,color:r.Point,background:r.Point,
    transparent:Bool,steps:u32,epsilon:Option<f64>,stepScale:f64,shades:u32,shadows:Bool,}
pub fn options()->Options {
    let cam=Camera{composition:None,target:None,dist:None,yaw:0.42f64,pitch:0.25f64,fov:38f64*r.pi()/180f64,ortho:false,pose:None};
    let sun=Sun{direction:r.point(-0.6f64,0.8f64,0.4f64),ambient:0.34f64,intensity:0.87f64,shadows:true};
    return Options{intervals:false,width:128,height:128,camera:cam,sun:sun,locals:[],color:math.divide(r.point(184f64,137f64,100f64),255f64),
        background:math.divide(r.point(23f64,30f64,49f64),255f64),transparent:false,steps:104,epsilon:None,stepScale:0.76f64,shades:8,shadows:true};
}
record View {pose:r.Transform,near:f64,far:f64,focal:f64,ortho:Bool,}
record Frame {value:raster.Image,rgb:List<u32>,alpha:List<u32>,coverage:List<f64>,depth:List<f64>,normal:List<r.Point>,
    position:List<r.Point>,objectId:List<u32>,materialId:List<u32>,objects:List<String>,materials:List<String>,hits:u32,queries:u32,intervalRays:u32,sampledRays:u32,camera:View,}
record Scene {lattice:Option<sampled.Field>,tiles:Option<tiles.Tiles>,bounded:Bool,intervals:Bool,f:shapes.Field,o:Options,view:View,radius:f64,eps:f64,bins:f64,cast:Bool,sun:r.Point,colors:List<c.Swatch>,objects:List<String>,materials:List<String>,}
fn view(f:shapes.Field,o:Options,radius:f64)->Result<View,String> {
    let cam=o.camera;
    let d=cam.dist.fold(fn(x)=>x,fn(unit)=>r.max(0.6f64,radius*3.7f64));
    let target=cam.target.fold(fn(p)=>p,fn(unit)=>r.add(f.bounds.min,r.scale(r.sub(f.bounds.max,f.bounds.min),0.5f64)));
    if !(cam.fov>0f64&&cam.fov<r.pi()&&d>0f64)||!is_finite(d+cam.yaw+cam.pitch)||!mesh.vector(target) {return Err("Invalid orbit or lens");}
    let eye=d+(if cam.ortho&&cam.pose==None {lens.setback(radius)} else {0f64});
    let framed=cam.composition.fold(fn(p)=>lens.target(target,cam.yaw,cam.pitch,d,lens.frameAngle(trig.tan(cam.fov/2f64)),
        p.x,p.y,f64_from_u32(o.width)/f64_from_u32(o.height)),fn(u)=>target);
    let pose=cam.pose.fold(fn(p)=>p,fn(unit)=>lens.orbit(cam.yaw,cam.pitch,eye,framed));
    let focal=c.focal(f64_from_u32(o.height),trig.tan(cam.fov/2f64),if cam.ortho {d} else {1f64});
    return Ok(View{pose:pose,near:lens.nearClip(d),far:400f64,focal:focal,ortho:cam.ortho});
}
fn labels(names:List<String>)->List<String> {return sdf.catalog(raster.catalog(names),"signed-field");}
fn validLight(l:Light)->Bool {
    return mesh.vector(l.at)&&mesh.vector(l.normal)&&l.radius>0f64&&is_finite(l.radius)&&
        l.intensity>=0f64&&is_finite(l.intensity)&&mesh.color(l.rgb)&&(l.line||math.len(l.normal)>1e-9f64);
}
fn valid(o:Options)->Bool {
    let s=o.sun;
    return o.width>0&&o.height>0&&o.width<=4096&&o.height<=4096&&o.steps>=4&&o.steps<=256&&o.stepScale>=0.001f64&&o.stepScale<=1f64&&
        o.shades<=256&&mesh.color(o.background)&&mesh.color(o.color)&&math.len(s.direction)>=1e-8f64&&mesh.vector(s.direction)&&
        s.ambient>=0f64&&s.ambient<=4f64&&s.intensity>=0f64&&s.intensity<=4f64&&length(o.locals)<=16;
}
fn scene(f:shapes.Field,o:Options,colors:List<c.Swatch>)->Result<Scene,String> {
    if !valid(o)||!shapes.domain(f.bounds)||!foldl(o.locals,true,fn(l)=>fn(ok)=>ok&&validLight(l)) {return Err("Invalid signed-field render settings");}
    let size=o.width*o.height;
    if size>524288||size*o.steps>36000000||size*o.steps*(2+length(o.locals))>84000000 {return Err("Signed-field render exceeds its ray budget");}
    let radius=math.dist(f.bounds.min,f.bounds.max)/2f64;
    let eps=o.epsilon.fold(fn(v)=>v,fn(unit)=>c.epsilon(radius,f64_from_u32(o.width),f64_from_u32(o.height)));
    if !(eps>=1e-9f64&&eps<=radius*0.25f64) {return Err("Invalid hit epsilon");}
    let v=view(f,o,radius)?;
    let bins=r.max(0f64,f64_from_u32(o.shades)-1f64);
    let saturated=if bins>0f64 {c.ambientBin(o.sun.ambient,bins)==bins} else {o.sun.ambient>=1f64};
    return Ok(Scene{lattice:None,tiles:None,bounded:false,intervals:o.intervals&&analytic.eligible(f.plan,size*(2+length(o.locals))),f:f,o:o,view:v,radius:radius,eps:eps,bins:bins,cast:o.shadows&&!saturated,
        sun:math.unit(o.sun.direction),colors:colors,objects:labels(f.plan.objects),materials:labels(f.plan.materials)});
}
record Trace {distance:f64,queries:u32,hit:Bool,}
fn clip(s:Scene,p:r.Point,d:r.Point,start:f64,end:f64)->optics.Span {
    let a=s.f.bounds.min;
    let b=s.f.bounds.max;
    let x=optics.slab(start,end,p.x,d.x,a.x-s.eps,b.x+s.eps);
    if !x.hit {return x;}
    let y=optics.slab(x.lo,x.hi,p.y,d.y,a.y-s.eps,b.y+s.eps);
    if !y.hit {return y;}
    return optics.slab(y.lo,y.hi,p.z,d.z,a.z-s.eps,b.z+s.eps);
}
fn step(s:Scene,p:r.Point,d:r.Point,t:Trace)->Trace {
    let sd=shapes.sample(s.f,c.rayPoint(p,d,t.distance)).value;
    let hit=math.abs(sd)<=s.eps;
    return Trace{queries:t.queries+1,hit:hit,distance:if hit {t.distance} else {c.advance(t.distance,sd,s.eps,s.o.stepScale)}};
}
fn trace(s:Scene,p:r.Point,d:r.Point,start:f64,end:f64)->Trace {
    let span=if s.lattice!=None&&!s.bounded {optics.Span{lo:start,hi:end,hit:true,changed:false}} else {clip(s,p,d,start,end)};
    if s.lattice!=None&&span.hit {
        let at=s.lattice.fold(fn(f)=>sampled.trace(f,p,d,span.lo,span.hi,start==0f64),fn(u)=>f64_from_bits(9218868437227405312));
        return Trace{distance:at,queries:1,hit:is_finite(at)};
    }
    let init=Trace{distance:span.lo,queries:0,hit:false};
    if s.intervals&&span.hit {
        let at=analytic.firstHit(s.f.plan,analytic.Ray{o:p,d:d},span.lo,span.hi);
        return Trace{distance:at,queries:1,hit:is_finite(at)};
    }
    return repeat_until(s.o.steps,init,fn(t)=>!span.hit||t.hit||t.distance>span.hi,fn(i)=>fn(t)=>step(s,p,d,t));
}
fn difference(f:shapes.Field,p:r.Point,a:r.Point)->f64 {
    return shapes.sample(f,r.add(p,a)).value-shapes.sample(f,r.sub(p,a)).value;
}
fn normal(s:Scene,p:r.Point,d:r.Point)->r.Point {
    if s.lattice!=None {
        let gradient=s.lattice.fold(fn(f)=>sampled.differences(f,p,s.eps),fn(u)=>r.zero());
        return math.norm(gradient,r.scale(d,-1f64));
    }
    let x=difference(s.f,p,r.point(s.eps,0f64,0f64));
    let y=difference(s.f,p,r.point(0f64,s.eps,0f64));
    let z=difference(s.f,p,r.point(0f64,0f64,s.eps));
    return math.norm(r.point(x,y,z),r.scale(d,-1f64));
}
record LightSum {rgb:r.Point,queries:u32,}
fn grey(x:f64)->r.Point {return r.point(x,x,x);}
record Contribution {heading:r.Point,reach:f64,cast:Bool,energy:r.Point,}
fn contribution(s:Scene,p:r.Point,n:r.Point,l:Light,bounded:Bool)->Option<Contribution> {
    let delta=r.sub(l.at,p);
    let d=math.len(delta);
    if d<1e-7f64||d>=l.radius {return None;}
    let q=c.localLight(n,delta,d,s.eps,l.line,l.normal,l.twoSided);
    let gain=c.gain(q.facing,d,l.radius,l.intensity);
    if q.facing<=0f64||(bounded&&gain<=0f64) {return None;}
    return Some(Contribution{heading:q.heading,reach:q.reach,cast:s.cast&&l.shadows,energy:r.scale(l.rgb,gain)});
}
fn sources(s:Scene,p:r.Point,n:r.Point,bounded:Bool)->List<Contribution> {
    let sun=s.o.sun;
    let cosine=c.sunFacing(n,s.sun);
    let direct=sun.intensity*cosine;
    let cast=s.cast&&sun.shadows&&sun.intensity>0f64;
    let visible=length(s.o.locals)>0||s.bins==0f64||(sun.ambient+direct)*s.bins>=c.ambientBin(sun.ambient,s.bins)+0.5f64;
    var items:List<Contribution>=[];
    if cosine>0f64&&(!cast||visible)&&(!bounded||direct>0f64) {
        items=[Contribution{heading:s.sun,reach:s.radius*2.5f64,cast:cast,energy:grey(direct)}];
    }
    for l in s.o.locals {
        items=contribution(s,p,n,l,bounded).fold(fn(v)=>items.concat([v]),fn(u)=>items);
    }
    return items;
}
fn illuminate(s:Scene,p:r.Point,n:r.Point,ink:r.Point)->LightSum {
    let bounded=s.cast&&s.bins>=1f64&&s.bins<=3f64&&foldl(s.o.locals,false,fn(l)=>fn(v)=>v||l.shadows);
    let items=sources(s,p,n,bounded);
    let base=grey(s.o.sun.ambient);
    if bounded {
        let lo=foldl(items,base,fn(i)=>fn(total)=>if i.cast {total} else {r.add(total,i.energy)});
        let hi=foldl(items,base,fn(i)=>fn(total)=>r.add(total,i.energy));
        if shaded(lo,ink,s.bins)==shaded(hi,ink,s.bins) {return LightSum{rgb:lo,queries:0};}
    }
    let bias=c.rayPoint(p,n,s.eps*5f64);
    var sum:r.Point=base;
    var queries:u32=0;
    for item in items {
        let t=if item.cast {trace(s,bias,item.heading,0f64,item.reach)} else {Trace{distance:0f64,hit:false,queries:0}};
        queries=queries+t.queries;
        if !t.hit {sum=r.add(sum,item.energy);}
    }
    return LightSum{rgb:sum,queries:queries};
}
record Pixel {rgb:r.Point,alpha:f64,depth:f64,normal:r.Point,position:r.Point,owner:u32,material:u32,queries:u32,hit:Bool,}
fn shaded(level:r.Point,ink:r.Point,bins:f64)->r.Point {
    return r.point(c.shade(level.x,ink.x,bins),c.shade(level.y,ink.y,bins),c.shade(level.z,ink.z,bins));
}
fn surface(s:Scene,p:r.Point)->c.SliceColor {
    if s.lattice!=None {return c.SliceColor{rgb:s.o.color,owner:1,material:1};}
    let paint=shapes.sample(s.f,p).paint;
    let updated=sdf.Paint{..paint,objectId:if paint.objectId=="" {"signed-field"} else {paint.objectId},
        materialId:if paint.materialId=="" {"signed-field"} else {paint.materialId}};
    return c.slicePaint(sdf.Hit{value:0f64,paint:updated},s.colors,s.o.color,s.objects,s.materials);
}
fn single(x:f64)->f64 {return f64_from_f32(f32_from_f64(x));}
fn rounded(p:r.Point)->r.Point {return r.point(single(p.x),single(p.y),single(p.z));}
fn expose(s:Scene,q:lens.Ray,t:Trace)->Pixel {
    let p=c.rayPoint(q.origin,q.direction,t.distance);
    let n=normal(s,p,q.direction);
    let ink=surface(s,p);
    let lit=illuminate(s,p,n,ink.rgb);
    return Pixel{rgb:shaded(lit.rgb,ink.rgb,s.bins),alpha:255f64,depth:single(t.distance*q.axial),normal:rounded(n),
        position:rounded(p),owner:ink.owner,material:ink.material,queries:t.queries+lit.queries,hit:true};
}
fn pixel(s:Scene,i:u32)->Pixel {
    let w=s.o.width;
    let x=f64_from_u32(rem_or(i,w,0))+0.5f64;
    let h=f64_from_u32(s.o.height);
    let y=h-f64_from_u32(quot_or(i,w,0))-0.5f64;
    let v=s.view;
    let q=lens.ray(v.pose.axes,v.pose.offset,x,y,f64_from_u32(w),h,v.focal,v.ortho);
    let col=quot_or(rem_or(i,w,0),8,0);
    let tile:u32=col+quot_or(quot_or(i,w,0),8,0)*quot_or(w+7,8,0);
    let near=s.tiles.fold(fn(b)=>r.max(v.near,b.near.at_or(tile,v.near)),fn(u)=>v.near);
    let far=s.tiles.fold(fn(b)=>r.min(v.far,b.far.at_or(tile,v.far)),fn(u)=>v.far);
    let t=if near<=far {trace(s,q.origin,q.direction,near/q.axial,far/q.axial)} else {Trace{hit:false,distance:0f64,queries:0}};
    if t.hit {return expose(s,q,t);}
    let bg=s.o.background;
    let rgb=if s.o.transparent {r.zero()} else {r.point(c.byte(bg.x),c.byte(bg.y),c.byte(bg.z))};
    return Pixel{rgb:rgb,alpha:if s.o.transparent {0f64} else {255f64},depth:f64_from_bits(9218868437227405312),
        normal:r.zero(),position:r.zero(),owner:0,material:0,queries:t.queries,hit:false};
}
fn pack(s:Scene,rows:List<Pixel>,queries:u32,hits:u32)->Frame {
    var data:Buffer<f64>=Buffer.empty();
    var rgb:Buffer<u32>=Buffer.empty();
    for p in rows {
        data=data.push(p.rgb.x).push(p.rgb.y).push(p.rgb.z).push(p.alpha);
        rgb=rgb.push(math.unsigned(p.rgb.x)).push(math.unsigned(p.rgb.y)).push(math.unsigned(p.rgb.z));
    }
    let image=raster.Image{width:s.o.width,height:s.o.height,channels:4,data:data.freeze()};
    return Frame{value:image,rgb:rgb.freeze(),alpha:if s.o.transparent {rows.map(fn(p)=>math.unsigned(p.alpha))} else {[]},
        coverage:rows.map(fn(p)=>if p.hit {1f64} else {0f64}),depth:rows.map(fn(p)=>p.depth),normal:rows.map(fn(p)=>p.normal),
        position:rows.map(fn(p)=>p.position),objectId:rows.map(fn(p)=>p.owner),materialId:rows.map(fn(p)=>p.material),
        objects:s.objects,materials:s.materials,hits:hits,queries:if s.intervals||s.lattice!=None {0} else {queries},
        sampledRays:if s.lattice!=None {queries} else {0},intervalRays:if s.intervals {queries} else {0},camera:s.view};
}
record Scan {pixels:Buffer<Pixel>,hits:u32,queries:u32,work:u32,}
fn scan(s:Scene,i:u32,a:Scan)->Scan {
    let p=pixel(s,i);
    let hit:u32=if p.hit {1} else {0};
    let calls:u32=if s.intervals {0} else {p.queries};
    return Scan{pixels:a.pixels.push(p),hits:a.hits+hit,queries:a.queries+p.queries,work:a.work+calls+6*hit};
}
pub fn render(f:shapes.Field,o:Options,colors:List<c.Swatch>)->Result<Frame,String> {
    let s=scene(f,o,colors)?;
    return capture(s,quot_or(120000000,f.plan.work,0));
}
pub fn renderSampled(field:sampled.Field,bounds:Option<spatial.Box>,o:Options)->Result<Frame,String> {
    let extent=bounds.fold(fn(b)=>b,fn(u)=>spatial.box(field.grid.lo,field.grid.hi));
    // A sampled field has no analytic operators or authored pigments.
    let plan=sdf.Plan{ops:[],work:1,objects:[],materials:[],tagged:false};
    let base=scene(shapes.Field{bounds:extent,plan:plan},Options{..o,intervals:false},[])?;
    let v=base.view;
    let limits=if bounds==None&&o.width*o.height>=1024 {
        sampled.ranges(field,v.pose,v.ortho,v.focal,o.width,o.height)
    } else {None};
    return capture(Scene{..base,lattice:Some(field),tiles:limits,bounded:bounds!=None},120000000);
}
fn capture(s:Scene,limit:u32)->Result<Frame,String> {
    let o=s.o;
    let init=Scan{pixels:Buffer.empty(),hits:0,queries:0,work:0};
    let result=repeat_until(o.width*o.height,init,fn(a)=>a.work>limit,fn(i)=>fn(a)=>scan(s,i,a));
    if result.work>limit {return Err("Field sampling budget exceeded");}
    return Ok(pack(s,result.pixels.freeze(),result.queries,result.hits));
}
