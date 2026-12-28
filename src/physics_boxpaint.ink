module StudioPhysicsBoxPaint;
import "physics_stamps.ink" as coat;
import "physics_groups.ink" as group;
import "physics_colliders.ink" as hull;
import "geometry_math.ink" as g;
import "rig.ink" as r;
import "portsocial_charts.ink" as charts;

// pu38-world-surface-state.js. Local edits are applied through each face's
// atlas window. Pose changes and resizes preserve the old rest dimensions.
record Style {material:String,ramp:List<u32>,}
pub fn plain()->Style {return Style{material:"",ramp:[]};}
fn styleOk(s:Style)->Bool {
    return (s.material=="" || coat.validName(s.material)) && length(s.ramp)<=16 &&
        foldl(s.ramp,true,fn(i)=>fn(ok)=>ok && i<=255);
}
record Face {style:Style,body:String,side:String,window:coat.Rect,chart:coat.Chart,fresh:Bool,}
record Edit {body:String,side:String,stamp:coat.Stamp,}
record Location {face:String,uv:coat.UV,}
record Reading {body:String,face:String,uv:coat.UV,fresh:Bool,sample:coat.Sample,}
fn names()->List<String> {return ["-x","+x","-y","+y","-z","+z"];}
pub fn isFace(side:String)->Bool {return foldl(names(),false,fn(v)=>fn(old)=>old || side==v);}
fn axis(side:String)->u32 {
    if side=="-x" || side=="+x" {return 0;}
    return if side=="-y" || side=="+y" {1} else {2};
}
fn local(half:r.Point,side:String)->coat.UV {
    let k=axis(side);
    return coat.uv(if k==0 {half.z} else {half.x},if k==1 {half.z} else {half.y});
}
fn chartId(body:String,side:String)->String {return string_concat(body,string_concat("/",side));}
fn face(b:group.Body,side:String,defs:List<coat.Channel>)->Face {
    let span=local(r.scale(hull.half(b.parts),2f64),side);
    return Face{style:plain(),body:b.id,side:side,window:coat.full(),chart:coat.chart(chartId(b.id,side),span,defs,[]),fresh:false};
}
fn index(atlas:List<Face>,body:String,side:String)->u32 {
    let n=length(atlas);
    return repeat_until(n,0,fn(i)=>matches(atlas.at_or(i,missing()),body,side),fn(i)=>fn(j)=>j+1);
}
fn matches(f:Face,body:String,side:String)->Bool {return f.body==body && f.side==side;}
fn missing()->Face {return Face{style:plain(),body:"",side:"",window:coat.full(),chart:coat.blank(),fresh:false};}
pub fn find(atlas:List<Face>,body:String,side:String)->Face {return atlas.at_or(index(atlas,body,side),missing());}
pub fn init(b:group.Body,defs:List<coat.Channel>,style:Style,edits:List<Edit>)->Result<List<Face>,String> {
    if !b.simple || b.id=="" || !styleOk(style) {return Err("Invalid box surface");}
    let rows=names().map(fn(side)=>Face{..face(b,side,defs),style:style});
    if !valid(rows,[b],defs) {return Err("Invalid box charts");}
    var state:Result<List<Face>,String>=Ok(rows);
    for e in edits {
        state=state.fold(fn(fs)=>apply(fs,b,defs,e),fn(err)=>Err(err));
    }
    return state;
}
fn slice(source:Face,b:group.Body,k:u32,i:u32,n:u32)->Face {
    let a=axis(source.side);
    let u=if a==0 {2f64} else {0f64};
    let negative=source.side=="-x" || source.side=="-y" || source.side=="-z";
    let cut=charts.sliceFace(f64_from_u32(a),u,negative,f64_from_u32(k),f64_from_u32(i),f64_from_u32(n));
    if cut.create {return Face{..face(b,source.side,source.chart.defs),fresh:true,style:source.style};}
    if cut.retain {return Face{..source,body:b.id};}
    let lo=coat.into(coat.uv(cut.x0,cut.y0),source.window);
    let hi=coat.into(coat.uv(cut.x1,cut.y1),source.window);
    return Face{..source,body:b.id,window:coat.rect(lo,hi)};
}
// Immutable chart values preserve the shared rest ID. Updating a face below
// replaces its own value only, so a second fragment keeps the old paint.
pub fn fragment(atlas:List<Face>,parent:String,child:group.Body,k:u32,i:u32,n:u32)->Result<List<Face>,String> {
    let rows=atlas.filter(fn(f)=>f.body==parent);
    if length(rows)==0 {return Ok(atlas);}
    if length(rows)!=6 || !child.simple || k>=3 || i>=n || child.id=="" ||
        find(atlas,child.id,"-x").body!="" {return Err("Invalid surface fragment");}
    return Ok(atlas.concat(rows.map(fn(f)=>slice(f,child,k,i,n))));
}
pub fn prune(atlas:List<Face>,bodies:List<group.Body>)->List<Face> {
    return atlas.filter(fn(f)=>group.find(bodies,f.body).id!="");
}
pub fn checkStamp(e:Edit,defs:List<coat.Channel>)->Bool {
    return e.body!="" && isFace(e.side) && e.stamp.window==coat.full() &&
        coat.ready(coat.chart("local",coat.uv(1f64,1f64),defs,[e.stamp]));
}
pub fn apply(atlas:List<Face>,b:group.Body,defs:List<coat.Channel>,e:Edit)->Result<List<Face>,String> {
    if !checkStamp(e,defs) || !b.simple || b.id!=e.body {return Err("A surface stamp needs a box body and face");}
    let faces=if find(atlas,b.id,e.side).body=="" {atlas.concat(names().map(fn(side)=>face(b,side,defs)))} else {atlas};
    let i=index(faces,b.id,e.side);
    let before=faces.at_or(i,missing());
    let after=coat.append(before.chart,coat.Stamp{..e.stamp,window:before.window})?;
    return Ok(buffer(faces).set(i,Face{..before,chart:after}).freeze());
}
fn nearest(p:r.Point,half:r.Point)->String {
    let x=g.abs(g.abs(p.x)-half.x);
    let y=g.abs(g.abs(p.y)-half.y);
    let z=g.abs(g.abs(p.z)-half.z);
    if x<=y && x<=z {return if p.x<0f64 {"-x"} else {"+x"};}
    if y<=z {return if p.y<0f64 {"-y"} else {"+y"};}
    return if p.z<0f64 {"-z"} else {"+z"};
}
pub fn frame(b:group.Body,point:r.Point,chosen:String)->Location {
    let p=r.apply(r.transpose(b.rotation),r.sub(point,b.position));
    return locate(hull.half(b.parts),p,chosen);
}
fn locate(half:r.Point,p:r.Point,chosen:String)->Location {
    let side=if chosen=="" {nearest(p,half)} else {chosen};
    let q=local(p,side);
    let span=local(r.scale(half,2f64),side);
    return Location{face:side,uv:coat.uv(r.sat(0.5f64+q.u/span.u),r.sat(0.5f64+q.v/span.v))};
}
pub fn sample(atlas:List<Face>,body:String,p:Location)->Result<Reading,String> {
    let row=find(atlas,body,p.face);
    if row.body=="" || !coat.isUv(p.uv) {return Err("Unknown face or invalid UV");}
    let read=coat.sample(row.chart,coat.into(p.uv,row.window))?;
    return Ok(Reading{body:body,face:p.face,uv:p.uv,fresh:row.fresh,sample:read});
}
pub fn valid(atlas:List<Face>,rows:List<group.Body>,defs:List<coat.Channel>)->Bool {
    if length(atlas)>6144 || length(atlas)>length(rows)*6 {return false;}
    var ok:Bool=true;
    var i:u32=0;
    for f in atlas {
        if !coat.validName(f.chart.id) || group.find(rows,f.body).id=="" || !styleOk(f.style) || !group.find(rows,f.body).simple || !isFace(f.side) || !coat.window(f.window) ||
            index(atlas,f.body,f.side)!=i || f.chart.defs!=defs || !coat.ready(f.chart) {ok=false;}
        for side in names() {if find(atlas,f.body,side).body=="" || find(atlas,f.body,side).style!=f.style {ok=false;}}
        i=i+1;
    }
    return ok;
}

fn dominant(n:r.Point)->String {
    let x=g.abs(n.x);
    let y=g.abs(n.y);
    let z=g.abs(n.z);
    if x>=y && x>=z {return if n.x<0f64 {"-x"} else {"+x"};}
    if y>=z {return if n.y<0f64 {"-y"} else {"+y"};}
    return if n.z<0f64 {"-z"} else {"+z"};
}
pub fn frameNormal(b:group.Body,point:r.Point,n:r.Point)->Location {
    return frame(b,point,dominant(r.apply(r.transpose(b.rotation),n)));
}
pub fn beamFrame(b:hull.Bend,point:r.Point,n:r.Point)->Location {
    let inv=r.transpose(b.rotation);
    let p=r.apply(inv,r.sub(point,b.position));
    let direction=hull.restNormal(b,p,r.apply(inv,n));
    return locate(b.half,hull.unbend(b,p),dominant(direction));
}
record Material {id:String,finish:coat.Finish,}
pub fn materialSampler(atlas:List<Face>,body:String,p:Location,base:Material,palette:List<r.Point>)->Result<Material,String> {
    if length(palette)==0 {return Err("Missing surface palette");}
    let hit=sample(atlas,body,p)?;
    let style=if hit.fresh {find(atlas,body,p.face).style} else {plain()};
    let raw=if length(style.ramp)>0 {style.ramp} else {base.finish.indices};
    let fallback:u32=if length(palette)>1 {1} else {0};
    let indices=raw.map(fn(i)=>if i<length(palette) {i} else {fallback});
    let finish=coat.finish(indices,palette,base.finish.albedo,base.finish.roughness,hit.sample);
    return Ok(Material{id:if style.material!="" {style.material} else {base.id},finish:finish});
}

// A captured shape lives in asset space. Authored chart edits have priority
// over its retained face even when the edit has no active stain.
record Capture {body:group.Body,atlas:List<Face>,}
pub fn captured(shape:group.Body,rows:List<Face>,extra:List<coat.Channel>)->Result<Capture,String> {
    let defs=coat.channels(extra)?;
    if length(rows)!=6 || !valid(rows,[shape],defs) {return Err("Invalid retained body surface");}
    return Ok(Capture{body:group.Body{..shape,rotation:r.identity()},atlas:rows});
}
record Bound {id:String,appearance:coat.Appearance,captured:Bool,fresh:Bool,}
pub fn capturedAppearance(c:Capture,edits:List<coat.Projector>,point:r.Point,model:coat.Model,base:Material,palette:List<r.Point>)->Result<Bound,String> {
    let edited=coat.projected(edits,point,model.normal);
    if edited.chart!="" {
        let a=coat.appearance(base.finish,model,palette,edits,edited);
        return Ok(Bound{id:base.id,appearance:a,captured:false,fresh:false});
    }
    let at=frameNormal(c.body,point,model.normal);
    let hit=sample(c.atlas,c.body.id,at)?;
    let style=if hit.fresh {find(c.atlas,c.body.id,at.face).style} else {plain()};
    let indices=if length(style.ramp)>0 {style.ramp} else {base.finish.indices};
    let src=coat.Finish{..base.finish,indices:indices};
    let result=coat.appearance(src,model,palette,[],hit.sample);
    return Ok(Bound{id:if style.material!="" {style.material} else {base.id},appearance:result,captured:true,fresh:hit.fresh});
}
pub fn bindCaptured(c:Capture,edits:List<coat.Projector>,point:r.Point,n:r.Point,base:Material,palette:List<r.Point>)->Result<Material,String> {
    let q=capturedAppearance(c,edits,point,coat.model(n),base,palette)?;
    return Ok(Material{id:q.id,finish:q.appearance.finish});
}
