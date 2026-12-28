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
// World identifiers use TargetSelectors.name, independent of the more
// restrictive channel names. JS trim includes non-ASCII space separators.
fn visible(s:String,i:u32)->Bool {
    let a=coat.byte(s,i);
    if a<128 {return !(a==32 || (a>=9 && a<=13));}
    if a<192 {return false;}
    if a>=240 {return true;}
    let b=coat.byte(s,i+1)-128;
    if a<224 {return (a-192)*64+b!=160;}
    let value=(a-224)*4096+b*64+coat.byte(s,i+2)-128;
    return !(value==5760 || (value>=8192 && value<=8202) || value==8232 || value==8233 ||
        value==8239 || value==8287 || value==12288 || value==65279);
}
fn targetName(s:String)->Bool {
    let n=coat.units(s);
    if n>256 {return false;}
    let text=repeat_until(string_byte_len(s),false,fn(q)=>q,fn(i)=>fn(q)=>visible(s,i));
    return charts.targetName(if text {1f64} else {0f64},f64_from_u32(n));
}
fn styleOk(s:Style)->Bool {
    return (s.material=="" || targetName(s.material)) && length(s.ramp)<=16 &&
        foldl(s.ramp,true,fn(i)=>fn(ok)=>ok && i<=255);
}
record Face {stateChart:String,style:Style,body:String,side:String,window:coat.Rect,chart:coat.Chart,fresh:Bool,}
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
// chart.id is the stable rest address used in events and paint queries.
// stateChart selects private storage only after editing a shared fragment.
pub fn stateId(f:Face)->String {return if f.stateChart=="" {f.chart.id} else {f.stateChart};}
fn suffix(n:u32)->String {
    var out:String="";
    var i:u32=n;
    while i>0 limit 4 {
        let digit=rem_or(i,10,0);
        out=string_concat(string_slice("0123456789",digit,digit+1).fold(fn(q)=>q,fn(e)=>""),out);
        i=quot_or(i,10,0);
    }
    return out;
}
fn occupied(atlas:List<Face>,id:String)->Bool {
    return foldl(atlas,false,fn(f)=>fn(v)=>v || stateId(f)==id);
}
fn newId(atlas:List<Face>,body:String,side:String)->String {
    let stem=chartId(body,side);
    var id:String=stem;
    var i:u32=1;
    while occupied(atlas,id) limit 6144 {
        id=string_concat(stem,string_concat("~",suffix(i)));
        i=i+1;
    }
    return id;
}
fn allocated(atlas:List<Face>,row:Face)->Face {
    let id=newId(atlas,row.body,row.side);
    return Face{..row,chart:coat.Chart{..row.chart,id:id}};
}
fn face(b:group.Body,side:String,defs:List<coat.Channel>)->Face {
    let span=local(r.scale(hull.half(b.parts),2f64),side);
    return Face{stateChart:"",style:plain(),body:b.id,side:side,window:coat.full(),chart:coat.chart(chartId(b.id,side),span,defs,[]),fresh:false};
}
fn index(atlas:List<Face>,body:String,side:String)->u32 {
    let n=length(atlas);
    return repeat_until(n,0,fn(i)=>matches(atlas.at_or(i,missing()),body,side),fn(i)=>fn(j)=>j+1);
}
fn matches(f:Face,body:String,side:String)->Bool {return f.body==body && f.side==side;}
fn missing()->Face {return Face{stateChart:"",style:plain(),body:"",side:"",window:coat.full(),chart:coat.blank(),fresh:false};}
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
fn slice(atlas:List<Face>,source:Face,b:group.Body,k:u32,i:u32,n:u32)->Face {
    let a=axis(source.side);
    let u=if a==0 {2f64} else {0f64};
    let negative=source.side=="-x" || source.side=="-y" || source.side=="-z";
    let cut=charts.sliceFace(f64_from_u32(a),u,negative,f64_from_u32(k),f64_from_u32(i),f64_from_u32(n));
    if cut.create {return allocated(atlas,Face{..face(b,source.side,source.chart.defs),fresh:true,style:source.style});}
    if cut.retain {return Face{..source,body:b.id};}
    let lo=coat.into(coat.uv(cut.x0,cut.y0),source.window);
    let hi=coat.into(coat.uv(cut.x1,cut.y1),source.window);
    return Face{..source,body:b.id,window:coat.rect(lo,hi)};
}
// Slicing a window inherits its storage until an edit separates it.
pub fn fragment(atlas:List<Face>,parent:String,child:group.Body,k:u32,i:u32,n:u32)->Result<List<Face>,String> {
    let rows=atlas.filter(fn(f)=>f.body==parent);
    if length(rows)==0 {return Ok(atlas);}
    if length(rows)!=6 || !child.simple || k>=3 || i>=n || child.id=="" ||
        find(atlas,child.id,"-x").body!="" {return Err("Invalid surface fragment");}
    return Ok(atlas.concat(rows.map(fn(f)=>slice(atlas,f,child,k,i,n))));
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
    let faces=if find(atlas,b.id,e.side).body=="" {atlas.concat(names().map(fn(side)=>allocated(atlas,face(b,side,defs))))} else {atlas};
    let i=index(faces,b.id,e.side);
    let before=faces.at_or(i,missing());
    let key=stateId(before);
    let shared=foldl(faces,false,fn(f)=>fn(v)=>v || (f.body!=b.id && stateId(f)==key));
    let next=if shared {newId(faces,b.id,e.side)} else {before.stateChart};
    let after=coat.append(before.chart,coat.Stamp{..e.stamp,window:before.window})?;
    if shared {return Ok(buffer(faces).set(i,Face{..before,stateChart:next,chart:after}).freeze());}
    return Ok(faces.map(fn(f)=>if stateId(f)==key {Face{..f,chart:coat.Chart{..after,id:f.chart.id}}} else {f}));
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
    let rest=group.bendOf(b).fold(fn(q)=>hull.unbend(q,p),fn(u)=>p);
    return locate(hull.half(b.parts),rest,chosen);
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
record Mapping {body:String,side:String,style:Style,chart:String,stateChart:String,window:coat.Rect,}
record Stored {id:String,size:coat.UV,stamps:List<coat.Stamp>,fresh:Bool,}
record Archive {faces:List<Mapping>,charts:List<Stored>,}
fn stored(f:Face)->Stored {
    return Stored{id:stateId(f),size:f.chart.size,stamps:f.chart.stamps,fresh:f.fresh};
}
fn mapping(f:Face)->Mapping {
    return Mapping{body:f.body,side:f.side,style:f.style,chart:f.chart.id,stateChart:f.stateChart,window:f.window};
}
fn storedIndex(rows:List<Stored>,id:String)->u32 {
    let none=stored(missing());
    return repeat_until(length(rows),0,fn(i)=>rows.at_or(i,none).id==id,fn(i)=>fn(v)=>v+1);
}
fn complete(atlas:List<Face>,f:Face)->Bool {
    let groupRows=atlas.filter(fn(row)=>row.body==f.body);
    if length(groupRows)!=6 {return false;}
    return foldl(names(),true,fn(side)=>fn(ok)=>ok && find(groupRows,f.body,side).style==f.style &&
        find(groupRows,f.body,side).body!="");
}
fn validFace(f:Face,rows:List<group.Body>,defs:List<coat.Channel>)->Bool {
    let b=group.find(rows,f.body);
    if b.id=="" || !b.simple || !styleOk(f.style) || !isFace(f.side) || !coat.window(f.window) {return false;}
    return targetName(f.chart.id) && targetName(stateId(f)) && f.chart.defs==defs && coat.ready(f.chart);
}
// Check that every reference to a shared state key has the same payload.
// The checkpoint stores only one copy, even for many nested fragments.
pub fn retain(atlas:List<Face>,rows:List<group.Body>,defs:List<coat.Channel>)->Result<Archive,String> {
    if length(atlas)>6144 || length(atlas)>length(rows)*6 {return Err("Too many box surfaces");}
    var chartsOut:List<Stored>=[];
    var ok:Bool=true;
    for f in atlas {
        if !validFace(f,rows,defs) || !complete(atlas,f) {ok=false;}
        let row=stored(f);
        let i=storedIndex(chartsOut,row.id);
        if i==length(chartsOut) {chartsOut=chartsOut.concat([row]);}
        if chartsOut.at_or(i,row)!=row {ok=false;}
    }
    if !ok {return Err("Invalid saved body surface correspondence");}
    return Ok(Archive{faces:atlas.map(fn(f)=>mapping(f)),charts:chartsOut});
}
pub fn valid(atlas:List<Face>,rows:List<group.Body>,defs:List<coat.Channel>)->Bool {
    return retain(atlas,rows,defs).fold(fn(v)=>true,fn(e)=>false);
}
fn resolve(f:Mapping,chartsIn:List<Stored>,defs:List<coat.Channel>)->Face {
    let id=if f.stateChart=="" {f.chart} else {f.stateChart};
    let row=chartsIn.at_or(storedIndex(chartsIn,id),stored(missing()));
    if row.id=="" {return missing();}
    return Face{body:f.body,side:f.side,style:f.style,stateChart:f.stateChart,window:f.window,fresh:row.fresh,
        chart:coat.chart(f.chart,row.size,defs,row.stamps)};
}
fn validCharts(rows:List<Stored>,defs:List<coat.Channel>)->Bool {
    if length(rows)>6144 {return false;}
    var ok:Bool=true;
    var i:u32=0;
    for row in rows {
        if !targetName(row.id) || storedIndex(rows,row.id)!=i || !coat.ready(coat.chart(row.id,row.size,defs,row.stamps)) {ok=false;}
        i=i+1;
    }
    return ok;
}
pub fn open(saved:Archive,rows:List<group.Body>,defs:List<coat.Channel>)->Result<List<Face>,String> {
    if !validCharts(saved.charts,defs) || length(saved.faces)>6144 {return Err("Invalid saved surface charts");}
    let atlas=saved.faces.map(fn(f)=>resolve(f,saved.charts,defs));
    if !valid(atlas,rows,defs) {return Err("Invalid saved body surface correspondence");}
    return Ok(atlas);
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
    return group.bendOf(b).fold(fn(q)=>beamFrame(q,point,n),
        fn(u)=>frame(b,point,dominant(r.apply(r.transpose(b.rotation),n))));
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
// pu38.bindCaptured locates once, then shades the selected material. Keep
// rest projection capabilities available to callers before the first hit.
record Binding {capture:Capture,rest:coat.Rest,palette:List<r.Point>,}
record Located {captured:Bool,fresh:Bool,face:String,uv:coat.UV,sample:coat.Sample,}
pub fn binding(c:Capture,rest:coat.Rest,palette:List<r.Point>)->Binding {
    return Binding{capture:c,rest:rest,palette:palette};
}
pub fn locateCaptured(link:Binding,point:r.Point,n:r.Point)->Result<Located,String> {
    let edited=coat.projected(link.rest.rows,point,n);
    if edited.chart!="" {
        return Ok(Located{captured:false,fresh:false,face:"",uv:edited.uv,sample:edited});
    }
    let c=link.capture;
    let hit=sample(c.atlas,c.body.id,frameNormal(c.body,point,n))?;
    return Ok(Located{captured:true,fresh:hit.fresh,face:hit.face,uv:hit.uv,sample:hit.sample});
}
pub fn applyCaptured(link:Binding,hit:Located,model:coat.Model,base:Material)->Bound {
    let c=link.capture;
    let style=if hit.captured && hit.fresh {find(c.atlas,c.body.id,hit.face).style} else {plain()};
    let indices=if length(style.ramp)>0 {style.ramp} else {base.finish.indices};
    let src=coat.Finish{..base.finish,indices:indices};
    let rows:List<coat.Projector>=if hit.captured {[]} else {link.rest.rows};
    let result=coat.appearance(src,model,link.palette,rows,hit.sample);
    return Bound{id:if style.material!="" {style.material} else {base.id},appearance:result,captured:hit.captured,fresh:hit.fresh};
}
pub fn capturedAppearance(c:Capture,edits:List<coat.Projector>,point:r.Point,model:coat.Model,base:Material,palette:List<r.Point>)->Result<Bound,String> {
    let rest=coat.Rest{rows:edits,maskNames:[],hasOpacity:false,hasNormal:false,hasInkControls:false};
    let link=binding(c,rest,palette);
    let hit=locateCaptured(link,point,model.normal)?;
    return Ok(applyCaptured(link,hit,model,base));
}
pub fn bindCaptured(c:Capture,edits:List<coat.Projector>,point:r.Point,n:r.Point,base:Material,palette:List<r.Point>)->Result<Material,String> {
    let q=capturedAppearance(c,edits,point,coat.model(n),base,palette)?;
    return Ok(Material{id:q.id,finish:q.appearance.finish});
}

// Captures are addressed in the new asset's local frame. The source
// object's ID may change, but its chart keys and UV windows must survive.
pub fn openCaptured(shape:group.Body,saved:Archive,extra:List<coat.Channel>)->Result<Capture,String> {
    if length(saved.charts)>6 || length(saved.faces)!=6 {return Err("Expected one retained body surface");}
    let defs=coat.channels(extra)?;
    let source=saved.faces.map(fn(f)=>f.body).at_or(0,"");
    if !foldl(saved.faces,true,fn(f)=>fn(ok)=>ok && f.body==source) {return Err("Mixed retained bodies");}
    let faces=saved.faces.map(fn(f)=>Mapping{..f,body:shape.id});
    let atlas=open(Archive{..saved,faces:faces},[shape],defs)?;
    return captured(shape,atlas,extra);
}
