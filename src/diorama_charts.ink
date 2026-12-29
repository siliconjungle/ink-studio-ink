module Studio.DioramaCharts;
import "std:json" as j;
import "rig.ink" as r;
import "geometry_math.ink" as g;
import "diorama_frames.ink" as frames;
import "diorama_space.ink" as space;
import "diorama_data.ink" as schema;
import "portscene_services.ink" as scene;
import "portauthor_document.ink" as d;
import "portauthor_references.ink" as refs;
import "portauthor_assets.ink" as assets;
import "portauthor_records.ink" as records;
import "portauthor_json.ink" as safe;
import "props_library.ink" as keys;

// Coordinates-only projection. The original only exposes the individual
// chart readers and channel flags when no placement wraps the projector.
record Channels {maskNames:List<String>,hasOpacity:Bool,hasNormal:Bool,hasInkControls:Bool,}
record Projector {ids:List<String>,charts:List<scene.Chart>,pose:space.Space,channels:Option<Channels>,}
record Hit {chart:String,distance:f64,facing:f64,uv:List<f64>,}
fn validMask(id:String)->Bool {
    let bytes=refs.bytes(id);
    let first=bytes.at_or(0,0);
    if first<97 || first>122 || length(bytes)>48 || !records.named(id) {return false;}
    return foldl(bytes,true,fn(b)=>fn(ok)=>ok && ((b>=97 && b<=122) || (b>=48 && b<=57) || b==95 || b==45));
}
fn masks(raw:j.Json)->Result<List<String>,String> {
    if raw==j.null() {return Ok([]);}
    let names=refs.items(raw).map(fn(v)=>j.as_text(v).fold(fn(s)=>s,fn(e)=>""));
    if !refs.array(raw) || length(names)>16 || length(names.filter(fn(k)=>!validMask(k)))>0 ||
        length(keys.order(names))!=length(names) {
        return Err("Rest surface masks need up to 16 unique lowercase IDs");
    }
    return Ok(names);
}
fn validPadding(row:j.Json)->Bool {
    if !d.has(row,"padding") {return true;}
    let v=assets.numbers(d.get(row,"padding"));
    return length(v)==2 && foldl(v,true,fn(x)=>fn(ok)=>ok && x>=0f64 && x<0.5f64);
}
fn parse(id:String,row:j.Json)->Result<scene.Chart,String> {
    if !records.named(id) || keys.units(id)>200 ||
        !refs.only(row,["origin","u","v","depth","twoSided","stamps","minFacing","padding"]) {
        return Err(string_concat("Invalid rest surface chart ",id));
    }
    let o=frames.pointValue(d.get(row,"origin"));
    let u=frames.pointValue(d.get(row,"u"));
    let v=frames.pointValue(d.get(row,"v"));
    let depth=assets.num(row,"depth",0.035f64);
    let facing=assets.num(row,"minFacing",0.5f64);
    let two=if d.has(row,"twoSided") {d.get(row,"twoSided")} else {j.boolean(false)};
    if o==None || u==None || v==None || !(depth>0f64 && depth<=1e4f64) || !(facing>=0f64 && facing<=1f64) ||
        (two!=j.boolean(true) && two!=j.boolean(false)) {
        return Err("Surface chart needs a finite origin, UV axes, positive depth and a facing cosine from 0 to 1");
    }
    if !validPadding(row) {return Err("Rest chart padding needs two normalized insets in [0, 0.5)");}
    let x=u.fold(fn(a)=>a,fn(b)=>r.zero());
    let y=v.fold(fn(a)=>a,fn(b)=>r.zero());
    let cross=r.cross(x,y);
    let det=r.dot(cross,cross);
    if !(det>1e-12f64 && det>r.dot(x,x)*r.dot(y,y)*1e-10f64) {return Err("Surface chart UV axes must span a plane");}
    return Ok(scene.Chart{origin:o.fold(fn(a)=>a,fn(b)=>r.zero()),u:x,v:y,n:g.unit(cross),depth:depth,
        two:two==j.boolean(true),threshold:facing});
}
fn channels(rows:List<j.Member>,names:List<String>)->Result<Channels,String> {
    var flags:Channels=Channels{maskNames:names,hasOpacity:false,hasNormal:false,hasInkControls:false};
    var error:String="";
    for row in rows {
        let stamps=d.get(row.value,"stamps");
        if error=="" && stamps!=j.null() && !refs.array(stamps) {error="chart.stamps?.some is not a function";}
        for stamp in refs.items(stamps) {
            if error=="" && stamp==j.null() {error="Cannot read properties of null (reading 'channel')";}
            let key=d.text(stamp,"channel");
            let ink=schema.contains(["shadow-band","hatch","outline","light-spill"],key);
            flags=Channels{..flags,hasOpacity:flags.hasOpacity || key=="opacity",hasNormal:flags.hasNormal || key=="normal",
                hasInkControls:flags.hasInkControls || ink};
        }
    }
    if error!="" {return Err(error);}
    return Ok(flags);
}

fn projection(raw:j.Json)->Result<Projector,String> {
    let charts=d.get(raw,"charts");
    let rows=d.fields(charts);
    if !refs.only(raw,["charts","masks"]) || length(rows)==0 || length(rows)>32 {
        return Err("Expected one to 32 named rest surface charts");
    }
    let names=masks(d.get(raw,"masks"))?;
    let issue=safe.check(charts);
    if issue!="" {return Err(issue);}
    let order=keys.order(rows.map(fn(p)=>p.key));
    var ids:List<String>=[];
    var planes:List<scene.Chart>=[];
    var error:String="";
    for i in order {
        if error=="" {
            let row=rows.at_or(i,d.member("",j.null()));
            let plane=parse(row.key,row.value);
            ids=ids.concat([row.key]);
            error=plane.fold(fn(c)=>"",fn(e)=>e);
            planes=planes.concat(plane.fold(fn(c)=>[c],fn(e)=>[]));
        }
    }
    if error!="" {return Err(error);}
    let flags=channels(rows,names)?;
    return Ok(Projector{ids:ids,charts:planes,pose:space.identity(),channels:Some(flags)});
}
pub fn surfaceChartWith(solid:j.Json,frame:fn(r.Point)->r.Matrix)->Result<Projector,String> {
    let local=projection(d.get(solid,"surfaceState"))?;
    let pose=space.resolveWith(solid,frame)?;
    return Ok(if pose==space.identity() {local} else {Projector{..local,pose:pose,channels:None}});
}
pub fn surfaceChart(solid:j.Json)->Result<Projector,String> {
    return surfaceChartWith(solid,fn(rotation)=>space.axes(rotation));
}
fn hit(id:String,value:scene.Projection)->Option<Hit> {
    if !value.valid {return None;}
    return Some(Hit{chart:id,distance:value.distance,facing:value.facing,uv:value.uv});
}
pub fn locate(s:Projector,point:r.Point,normal:r.Point)->Option<Hit> {
    let best=scene.locate(s.charts,space.inverse(s.pose,point),space.inverseDirection(s.pose,normal));
    return hit(s.ids.at_or(best.slot,""),best.hit);
}
fn named(s:Projector,key:String)->Option<scene.Chart> {
    var found:Option<scene.Chart>=None;
    var i:u32=0;
    for c in s.charts {
        if s.ids.at_or(i,"")==key {found=Some(c);}
        i=i+1;
    }
    return found;
}
fn sample(c:scene.Chart,p:r.Point,n:r.Point,eligible:Bool)->scene.Projection {
    return scene.project(p,n,c.origin,c.u,c.v,c.n,c.depth,c.two,c.threshold,eligible);
}
// Inspection ignores depth and facing, but still clips to the chart.
pub fn inspect(s:Projector,key:String,point:r.Point,normal:r.Point)->Option<Hit> {
    let p=space.inverse(s.pose,point);
    let n=space.inverseDirection(s.pose,normal);
    return named(s,key).fold(fn(c)=>hit(key,sample(c,p,n,false)),fn(u)=>None);
}
pub fn chart(s:Projector,key:String)->Option<scene.Chart> {
    return if s.channels==None {None} else {named(s,key)};
}
pub fn read(c:scene.Chart,point:r.Point,normal:r.Point)->Option<List<f64>> {
    let projected=sample(c,point,normal,true);
    return if projected.valid {Some(projected.uv)} else {None};
}
