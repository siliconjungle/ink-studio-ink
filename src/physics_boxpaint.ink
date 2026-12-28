module StudioPhysicsBoxPaint;
import "physics_stamps.ink" as coat;
import "physics_groups.ink" as group;
import "physics_colliders.ink" as hull;
import "geometry_math.ink" as g;
import "rig.ink" as r;

// pu38-world-surface-state.js. Local edits are applied through each face's
// atlas window. Pose changes and resizes preserve the old rest dimensions.
record Face {body:String,side:String,window:coat.Rect,chart:coat.Chart,fresh:Bool,}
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
    return Face{body:b.id,side:side,window:coat.full(),chart:coat.chart(chartId(b.id,side),span,defs,[]),fresh:false};
}
fn index(atlas:List<Face>,body:String,side:String)->u32 {
    let n=length(atlas);
    return repeat_until(n,0,fn(i)=>matches(atlas.at_or(i,missing()),body,side),fn(i)=>fn(j)=>j+1);
}
fn matches(f:Face,body:String,side:String)->Bool {return f.body==body && f.side==side;}
fn missing()->Face {return Face{body:"",side:"",window:coat.full(),chart:coat.blank(),fresh:false};}
pub fn find(atlas:List<Face>,body:String,side:String)->Face {return atlas.at_or(index(atlas,body,side),missing());}
pub fn apply(atlas:List<Face>,b:group.Body,defs:List<coat.Channel>,e:Edit)->Result<List<Face>,String> {
    if !isFace(e.side) || !b.simple || b.id!=e.body || e.stamp.window!=coat.full() {return Err("A surface stamp needs a box body and face");}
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
    let half=hull.half(b.parts);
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
        if !group.find(rows,f.body).simple || !isFace(f.side) || !coat.window(f.window) ||
            index(atlas,f.body,f.side)!=i || f.chart.defs!=defs || !coat.ready(f.chart) {ok=false;}
        for side in names() {if find(atlas,f.body,side).body=="" {ok=false;}}
        i=i+1;
    }
    return ok;
}
