module Studio.DioramaShapes;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_references.ink" as refs;
import "portauthor_assets.ink" as values;
import "diorama_frames.ink" as frames;
import "diorama_space.ink" as space;
import "geometry_math.ink" as geom;
import "geometry_sdf.ink" as sdf;
import "geometry_spatial.ink" as spatial;
import "geometry_profile.ink" as poly;
import "sculpt_capture.ink" as capture;
import "sculpt_forms.ink" as forms;
import "sculpt.ink" as sculpt;
import "geometry_ground.ink" as terrain;
import "noise.ink" as noise;
import "rig.ink" as r;

pub fn tables(seed:u32)->noise.Noise {return noise.make_noise(seed ^ 2654435769);}

// Retain a sampler as well as the distance function. A keyframed lathe
// shares the native lathe's axis and sample schedule, but evaluates the
// original smooth interpolation at each requested height.
record Shape {
    model:sculpt.Model,tight:Option<spatial.Box>,reach:f64,
    ground:Option<terrain.Disc>,height:f64,profile:List<geom.Key>,
}
fn primitive(m:sculpt.Model,bounds:Option<spatial.Box>,reach:f64)->Shape {
    return Shape{model:m,tight:bounds,reach:reach,ground:None,height:0f64,profile:[]};
}
fn point(v:j.Json)->r.Point {return frames.pointValue(v).fold(fn(p)=>p,fn(u)=>r.zero());}
fn vector(s:j.Json,key:String)->r.Point {return point(d.get(s,key));}
fn number(s:j.Json,key:String,def:f64)->f64 {
    let v=d.number(d.get(s,key));
    return if is_finite(v)&&v!=0f64 {v} else {def};
}
fn axes(s:j.Json)->Option<r.Matrix> {
    return if d.has(s,"turn") {Some(space.axes(vector(s,"turn")))} else {None};
}
fn uniform(v:f64)->r.Point {return r.point(v,v,v);}
fn key(pair:j.Json)->geom.Key {
    let p=values.numbers(pair);
    return geom.Key{time:p.at_or(0,0f64),value:p.at_or(1,0f64),curve:"smooth"};
}
fn radii(raw:j.Json)->List<f64> {
    let v=d.number(raw);
    return if is_finite(v) {[v,v]} else {values.numbers(raw)};
}
fn radius(keys:List<geom.Key>,t:f64)->f64 {
    let first=keys.at_or(0,geom.Key{time:0f64,value:0f64,curve:"smooth"});
    return geom.kf(t,first,keys.drop(1));
}
fn lathe(at:r.Point,ax:Option<r.Matrix>,h:f64,raw:j.Json)->Shape {
    let parts=refs.items(raw);
    let keyed=refs.array(parts.at_or(0,j.null()));
    let keys:List<geom.Key>=if keyed {parts.map(fn(k)=>key(k))} else {[]};
    let ends=radii(raw);
    let a=if keyed {radius(keys,0f64)} else {ends.at_or(0,0f64)};
    let b=if keyed {radius(keys,1f64)} else {ends.at_or(1,0f64)};
    var width:f64=r.max(0f64,r.max(a,b));
    // The radius envelope samples 17 points even when a maximum falls
    // between samples. A function profile has no tighter shape envelope.
    if keyed {
        width=repeat(15,width,fn(i)=>fn(best)=>r.max(best,radius(keys,f64_from_u32(i+1)/16f64)));
    }
    let m=sdf.lathe(at,ax,h,a,b,width);
    let half=r.point(width,h*0.5f64,width);
    let bounds:Option<spatial.Box>=if keyed {None} else {Some(sdf.geometryBounds(m,half,false))};
    return Shape{..primitive(m,bounds,0f64),height:h,profile:keys};
}
fn tube(s:j.Json,raw:j.Json)->Shape {
    let points=refs.items(d.get(s,"pts")).map(fn(p)=>point(p));
    let pair=radii(raw);
    let a=pair.at_or(0,0f64);
    let b=pair.at_or(1,0f64);
    let path=sdf.path(points);
    var widths:Buffer<f64>=Buffer.empty();
    for q in path.segments {widths=widths.push(r.mix(a,b,q.base)).push(r.mix(a,b,q.tip));}
    let m=sdf.tube(path,widths.freeze(),r.max(0f64,r.max(a,b)));
    let tight:Option<spatial.Box>=if length(path.segments)>0 {Some(sdf.tubeBounds(m))} else {None};
    return primitive(m,tight,0f64);
}
fn regular(s:j.Json,at:r.Point,ax:r.Matrix,size:f64,rounding:f64)->Result<Shape,String> {
    let name=d.text(s,"shape");
    let planes=poly.regular(name,size,ax);
    if length(planes)==0 {return Err(string_concat("no regular solid called ",name));}
    let body=poly.poly(at,planes);
    let form=forms.Form.Poly(forms.Faceted{body:body,rounding:rounding});
    return Ok(primitive(capture.solid(at,body.radius,None,form),None,rounding));
}
fn outline(o:j.Json)->Result<List<List<poly.UV>>,String> {
    if d.has(o,"svg") {return Err("SVG path outlines need the SVG path reader");}
    if d.has(o,"rect") {
        let pair=values.numbers(d.get(o,"rect"));
        if length(pair)!=2 {return Err("A rectangle needs width and height");}
        return Ok([poly.rect(pair.at_or(0,0f64),pair.at_or(1,0f64))]);
    }
    let gear=d.has(o,"gear");
    let star=d.has(o,"star");
    let name=if gear {"gear"} else {if star {"star"} else {"ngon"}};
    let n=d.number(d.get(o,name))*(if gear {4f64} else {if star {2f64} else {1f64}});
    let count=u32_from_f64(floor(n)).fold(fn(v)=>v,fn(u)=>0);
    if count<3 {return Err("An outline needs at least three vertices");}
    let rad=number(o,"r",1f64);
    let a=if gear {rad+number(o,"depth",rad*0.2f64)} else {rad};
    let b=if star {number(o,"inner",rad*0.5f64)} else {rad};
    return Ok([poly.outline(count,a,b,0f64,gear)]);
}
fn section(s:j.Json,kind:String,at:r.Point,ax:r.Matrix,rd:f64,res:f64)->Result<Shape,String> {
    let loops=outline(d.get(s,"outline"))?;
    let turned=kind=="revolve";
    let soft=kind=="puff";
    let h=number(s,if soft {"height"} else {"depth"},0f64);
    let basis=if turned {r.identity()} else {ax};
    let shape=poly.shape(loops,at,basis,h,rd,soft,0f64,1f64);
    let bound=poly.bound(shape,turned);
    let form=forms.Form.OutlineOf(forms.Outline{shape:shape,revolve:turned,puff:soft});
    let reach=if soft {poly.reach(h,res)} else {rd};
    return Ok(primitive(capture.solid(bound.center,bound.radius,None,form),None,reach));
}

// The authoring validator checks the required fields before construction.
pub fn make(s:j.Json,res:f64)->Result<Shape,String> {
    let kind=d.text(s,"kind");
    let at=vector(s,"at");
    let ax=axes(s);
    let raw=d.get(s,"r");
    let size=d.number(raw);
    let rd=number(s,"round",0f64);
    if kind=="ground" {
        let base=sculpt.Model{..sculpt.no_model(),center:r.zero(),bound:1e9f64};
        let disc=terrain.Disc{cx:0f64,cz:0f64,radius:number(s,"rad",8f64),squash:number(s,"stretch",1f64),edge:0.16f64,res:res};
        return Ok(Shape{..primitive(base,None,0f64),ground:Some(disc)});
    }
    if kind=="ball"||kind=="rock" {
        let half=if !is_finite(size) {point(raw)} else {if kind=="rock" {r.point(1.15f64*size,0.8f64*size,size)} else {uniform(size)}};
        let m=sdf.ball(at,ax,half);
        return Ok(primitive(m,Some(sdf.geometryBounds(m,half,true)),0f64));
    }
    if kind=="box" {
        let half=vector(s,"half");
        let m=sdf.box(at,ax,half,rd);
        return Ok(primitive(m,Some(sdf.geometryBounds(m,half,false)),0f64));
    }
    if kind=="torus" {return Ok(primitive(sdf.torus(at,ax,number(s,"R",0f64),size),None,0f64));}
    if kind=="lathe" {return Ok(lathe(at,ax,number(s,"h",0f64),raw));}
    if kind=="tube" {return Ok(tube(s,raw));}
    let basis=ax.fold(fn(v)=>v,fn(u)=>r.identity());
    if kind=="regular" {return regular(s,at,basis,size,rd);}
    if kind=="extrude"||kind=="revolve"||kind=="puff" {return section(s,kind,at,basis,rd,res);}
    return Err(string_concat("Unsupported diorama shape ",kind));
}
pub fn distance(s:Shape,q:r.Point)->f64 {
    if s.ground!=None {return q.y;}
    if length(s.profile)==0 {return sdf.distance(s.model,q);}
    let p=sdf.local(s.model,q);
    return sdf.profileDistance(p,s.height,radius(s.profile,sdf.profilePosition(p,s.height)));
}
record Page {cursor:terrain.Cursor,points:Buffer<r.Point>,}
fn collect(disc:terrain.Disc,tables:noise.Noise,state:Page)->Page {
    let page=terrain.ground(disc,state.cursor);
    var out:Buffer<r.Point>=state.points;
    for row in page.points {
        let p=row.noise;
        let n=noise.fbm(tables,p.x,p.y,p.z,3);
        if terrain.keep(disc.radius,disc.edge,row.radius,n) {out=out.push(r.point(row.point.x,0f64,row.point.y));}
    }
    return Page{cursor:page.state,points:out};
}
fn ground(disc:terrain.Disc,tables:noise.Noise)->List<r.Point> {
    let start=Page{cursor:terrain.groundStart(disc),points:Buffer.empty()};
    let end=repeat_until(4294967295,start,fn(p)=>p.cursor.done,fn(i)=>fn(p)=>collect(disc,tables,p));
    return end.points.freeze();
}
pub fn samples(s:Shape,res:f64,tables:noise.Noise)->List<r.Point> {
    if res<=0f64 {return [];}
    if s.ground!=None {return s.ground.fold(fn(disc)=>ground(terrain.Disc{..disc,res:res},tables),fn(u)=>[]);}
    if length(s.profile)==0 {return sdf.samples(s.model,res);}
    let side=sdf.profileTimes(s.height,res).map(fn(t)=>radius(s.profile,t));
    return sdf.profile(s.model,s.height,side,radius(s.profile,0f64),radius(s.profile,1f64),res);
}
