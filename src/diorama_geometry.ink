module Studio.DioramaGeometry;
import "std:json" as j;
import "rig.ink" as r;
import "geometry_math.ink" as g;
import "geometry_metadata.ink" as meta;
import "geometry_spatial.ink" as boxes;
import "geometry_sdf.ink" as sdf;
import "portauthor_document.ink" as d;
import "portauthor_references.ink" as refs;
import "portauthor_assets.ink" as values;
import "diorama_space.ink" as space;
import "diorama_warp.ink" as warp;
import "diorama_shapes.ink" as shape;
import "diorama_charts.ink" as charts;
import "diorama_schema.ink" as schema;
import "noise.ink" as noise;
import "js_math.ink" as math;

record Bump {amplitude:f64,frequency:f64,phase:f64,}
record Body {center:r.Point,radius:f64,tight:Option<boxes.Box>,bump:Option<Bump>,reach:f64,}
record Options {group:u32,blend:f64,res:f64,whole:Bool,}
record Joint {how:String,size:f64,steps:f64,mask:Bool,preserveRamps:Bool,cap:Option<j.Json>,}
record Skin {kind:String,amount:f64,scale:f64,}
record Material {raw:j.Json,role:String,ramp:String,}
enum Op {Draw(shape.Shape),Join(Joint),Warp(warp.Warp),Skin(Skin),Register,}

// Postorder commands form contiguous subtrees. The right child ends one
// instruction before its parent. Binary nodes also store the first child's
// last instruction. Keep the outer transform separate for rest-space edits.
record Line {
    first:u32,left:u32,op:Op,local:Body,body:Body,pose:space.Space,options:Options,
    material:Material,explicit:Bool,projector:Option<charts.Projector>,source:j.Json,
}
fn material(value:j.Json)->Material {
    let raw=if value==j.null() {j.text("stone")} else {value};
    let ramp=j.as_text(raw).fold(fn(s)=>s,fn(e)=>d.text(raw,"role"));
    let role=if d.has(raw,"materialId") {d.text(raw,"materialId")} else {ramp};
    return Material{raw:raw,role:role,ramp:ramp};
}
fn empty()->Line {
    let body=Body{center:r.zero(),radius:0f64,tight:None,bump:None,reach:0f64};
    let options=Options{group:0,blend:0f64,res:0.09f64,whole:false};
    return Line{first:0,left:0,op:Op.Register,local:body,body:body,pose:space.identity(),options:options,
        material:material(j.null()),explicit:false,projector:None,source:j.null()};
}
fn bound(a:Body)->warp.Bound {return warp.Bound{center:a.center,radius:a.radius};}
fn body(b:warp.Bound,reach:f64)->Body {
    return Body{center:b.center,radius:b.radius,tight:None,bump:None,reach:reach};
}
fn radiusBox(a:Body)->Option<boxes.Box> {
    if !is_finite(a.radius)||a.radius>=1e8f64 {return None;}
    return Some(boxes.expand(boxes.box(a.center,a.center),a.radius));
}
fn measure(line:Line)->Option<boxes.Box> {
    let b=line.body;
    let sphere=meta.Sphere{center:b.center,radius:b.radius,blend:line.options.blend};
    let measured=meta.geometryBound(sphere,b.tight,b.bump.fold(fn(n)=>n.amplitude,fn(u)=>0f64));
    return if measured.valid {Some(measured.bounds)} else {None};
}
fn bump(row:j.Json,group:u32)->Option<Bump> {
    let phase=values.num(row,"bumpPhase",f64_from_u32(group));
    let pair=values.numbers(d.get(row,"bump"));
    if length(pair)==2 {return Some(Bump{amplitude:pair.at_or(0,0f64),frequency:pair.at_or(1,0f64),phase:phase});}
    if d.text(row,"kind")!="rock" {return None;}
    let raw=d.get(row,"r");
    let radius=values.numbers(raw).at_or(1,d.number(raw));
    // The builder forwards an explicit phase only with an authored bump.
    return Some(Bump{amplitude:radius*0.42f64,frequency:1.1f64/radius,phase:f64_from_u32(group)});
}
fn noisy(b:Body,n:Option<Bump>)->Body {
    return Body{..b,bump:n,radius:b.radius+n.fold(fn(q)=>q.amplitude,fn(u)=>0f64)};
}
fn transformedRadius(radius:f64,scale:f64)->f64 {return if radius<1e8f64 {radius*scale} else {radius};}
fn rigid(b:Body,t:space.Uniform)->Body {
    let f=space.Space{rigid:Some(t),affine:None};
    let matrix=r.multiply(t.basis,r.diagonal(t.scale,t.scale,t.scale));
    let frame=r.Transform{axes:matrix,offset:space.point(f,r.zero())};
    let tight:Option<boxes.Box>=b.tight.fold(fn(v)=>Some(boxes.bounds(frame,v)),fn(u)=>None);
    let n:Option<Bump>=b.bump.fold(fn(v)=>Some(Bump{..v,amplitude:v.amplitude*t.scale}),fn(u)=>None);
    return Body{center:space.point(f,b.center),radius:transformedRadius(b.radius,t.scale),tight:tight,bump:n,reach:b.reach*t.scale};
}
fn place(b:Body,t:space.Space)->Body {
    let a=t.rigid.fold(fn(q)=>rigid(b,q),fn(u)=>b);
    // An affine freezes displacement into the local field. Its radius
    // already includes the bump and a separate margin no longer applies.
    return t.affine.fold(fn(q)=>Body{center:r.place(q.forward,a.center),radius:transformedRadius(a.radius,q.envelope),
        tight:a.tight.fold(fn(v)=>Some(boxes.bounds(q.forward,v)),fn(u)=>None),bump:None,reach:a.reach*q.envelope},fn(u)=>a);
}
fn push(line:Line,t:space.Space)->Line {return Line{..line,body:place(line.local,t),pose:t};}
fn node(first:u32,left:u32,op:Op,b:Body,o:Options,mat:Material,row:j.Json,applyNoise:Bool)->Line {
    let local=if applyNoise {noisy(b,bump(row,o.group))} else {b};
    let explicit=d.has(row,"mat");
    let projector:Option<charts.Projector>=if d.has(row,"surfaceState") {
        charts.projection(d.get(row,"surfaceState")).fold(fn(v)=>Some(v),fn(e)=>None)
    } else {None};
    return Line{first:first,left:left,op:op,body:local,local:local,options:o,pose:space.identity(),source:row,
        material:if explicit {material(d.get(row,"mat"))} else {mat},explicit:explicit,projector:projector};
}
fn draw(index:u32,s:shape.Shape,row:j.Json,o:Options)->Line {
    let b=Body{center:s.model.center,radius:s.model.bound,tight:s.tight,bump:None,reach:s.reach};
    return node(index,index,Op.Draw(s),b,o,material(j.null()),row,true);
}
fn clip(index:u32,a:Line,row:j.Json,o:Options)->Result<Line,String> {
    if a.body.radius>=1e8f64 {return Err("A guide clip needs a bounded operand");}
    let at=shape.vector(row,"at");
    let n=g.unit(shape.vector(row,"normal"));
    let side=g.dist(a.body.center,at)+a.body.radius+a.options.res*2f64;
    let x=g.perp(n);
    let ax=r.axes(x,r.cross(n,x),n);
    let half=shape.uniform(side);
    let m=sdf.box(g.mad(at,n,side),Some(ax),half,0f64);
    let s=shape.primitive(m,Some(sdf.geometryBounds(m,half,false)),0f64);
    return Ok(Line{..draw(index,s,j.null(),o),material:a.material});
}
fn joint(row:j.Json,modifier:Bool)->Joint {
    let kind=d.text(row,"kind");
    let mask=kind=="mask"||kind=="clip-plane";
    let keep=kind=="clip-plane"||d.text(row,"mode")=="keep";
    let how=if mask {if keep {"common"} else {"cut"}} else {d.text(row,"how")};
    let exact=schema.contains(["union","cut","common"],how);
    let size=if mask {0f64} else {values.num(row,"size",if modifier&&exact {0f64} else {0.2f64})};
    let cap:Option<j.Json>=if d.has(row,"cutSurface") {Some(d.get(d.get(row,"cutSurface"),"material"))} else {None};
    return Joint{how:how,size:size,steps:values.num(row,"steps",3f64),mask:mask,cap:cap,
        preserveRamps:modifier&&d.get(row,"preserveRamps")==j.boolean(true)};
}
fn combined(a:Body,b:Body,op:Joint)->warp.Bound {
    if op.mask {return if op.how=="common"&&b.radius<a.radius {bound(b)} else {bound(a)};}
    if a.radius>1e8f64||b.radius>1e8f64 {return warp.Bound{center:r.zero(),radius:1e9f64+op.size};}
    let center=r.add(r.scale(a.center,0.5f64),r.scale(b.center,0.5f64));
    let radius=r.max(g.dist(center,a.center)+a.radius,g.dist(center,b.center)+b.radius);
    return warp.Bound{center:center,radius:radius+op.size};
}
fn join(a:Line,index:u32,b:Line,row:j.Json,o:Options,modifier:Bool)->Line {
    let op=joint(row,modifier);
    let extra=if modifier {r.max(a.body.reach,b.body.reach)} else {0f64};
    let result=body(combined(a.body,b.body,op),op.size*1.1f64+extra);
    return node(a.first,index,Op.Join(op),result,o,a.material,row,true);
}
fn skin(row:j.Json,kind:String)->Skin {
    if kind=="shell" {return Skin{kind:kind,amount:values.num(row,"t",0f64)/2f64,scale:1f64};}
    if kind=="bubbles" {return Skin{kind:kind,amount:values.num(row,"h",0.12f64),scale:values.num(row,"cell",0.5f64)};}
    return Skin{kind:kind,amount:values.num(row,"by",0f64),scale:values.num(row,"scale",1.5f64)};
}
fn deform(a:Line,index:u32,row:j.Json,o:Options,modifier:Bool)->Result<Line,String> {
    let k=d.text(row,"kind");
    let start=bound(a.body);
    let extra=if modifier {a.body.reach} else {0f64};
    if k=="warp"||k=="fold" {
        let w=warp.make(row,start,a.body.reach)?;
        let changed=body(warp.bounds(w,start),w.reach+extra);
        return Ok(node(a.first,index,Op.Warp(w),changed,o,a.material,row,true));
    }
    if !schema.contains(["shell","swell","rough","bubbles"],k) {return Err(string_concat("Unsupported diorama modifier ",k));}
    let mode=skin(row,k);
    let factor=if k=="shell" {0.5f64} else {if k=="swell" {0.3f64} else {1.2f64}};
    let changed=warp.Bound{..start,radius:start.radius+r.max(0f64,mode.amount)};
    let reach=math.abs(mode.amount)*factor+extra;
    return Ok(node(a.first,index,Op.Skin(mode),body(changed,reach),o,a.material,row,true));
}
fn register(a:Line,index:u32,row:j.Json,o:Options)->Line {
    // S.add restores the outer group and spacing after the modifier stack.
    let local=Body{..a.body,bump:None};
    let made=node(a.first,index,Op.Register,local,o,a.material,row,false);
    return Line{..made,material:a.material};
}
fn displacement(tables:noise.Noise,p:r.Point,b:Bump,distance:f64)->f64 {
    if distance>b.amplitude+0.25f64 {return distance-b.amplitude;}
    let q=r.scale(p,b.frequency);
    let n=noise.noise3(tables,q.x+b.phase*3.7f64,q.y,q.z);
    return distance-b.amplitude*(n*1.5f64-0.75f64);
}
fn displaced(line:Line,tables:noise.Noise,p:r.Point,distance:f64,placed:Bool)->f64 {
    let k=if placed {line.pose.rigid.fold(fn(v)=>v.scale,fn(u)=>1f64)} else {1f64};
    let q=if placed {line.pose.affine.fold(fn(a)=>r.place(a.back,p),fn(u)=>p)} else {p};
    let a=if placed {line.pose.affine.fold(fn(v)=>v.scale,fn(u)=>1f64)} else {1f64};
    return a*line.local.bump.fold(fn(v)=>displacement(tables,q,Bump{..v,amplitude:v.amplitude*k},distance*k),fn(u)=>distance*k);
}
fn lattice(v:f64,cell:f64)->f64 {let u=v/cell;return (u-floor(u)-0.5f64)*2f64;}
fn coat(s:Skin,p:r.Point,tables:noise.Noise,distance:f64)->f64 {
    if s.kind=="shell" {return math.abs(distance)-s.amount;}
    if s.kind=="swell" {return distance-s.amount;}
    if s.kind=="rough" {
        let q=r.scale(p,s.scale);
        // In the source, by sets the support and reach. The noise itself
        // enters the distance function at its original amplitude.
        return (distance+(noise.noise3(tables,q.x,q.y,q.z)-0.5f64))*0.8f64;
    }
    let w=r.point(lattice(p.x,s.scale),lattice(p.y,s.scale),lattice(p.z,s.scale));
    let dome=sqrt(r.max(0f64,1f64-r.dot(w,w)/(0.9f64*0.9f64)));
    return (distance-s.amount*dome)*0.7f64;
}
