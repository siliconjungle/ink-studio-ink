module StudioAuthorPlacement;
import "portauthor_core.ink" as c;
import "portauthor_prefabs.ink" as p;
import "portauthor_document.ink" as d;
import "std:json" as j;

// One interval is a scalar grid. Two intervals are independent U and V steps.
// Empty strings represent omitted lock and rounding options.
record Plane {origin:List<f64>,right:List<f64>,up:List<f64>,grid:List<f64>,rounding:String,lock:String,}
record Frame {plane:Plane,axes:List<List<f64>>,error:String,}
record Projection {point:List<f64>,gridAt:List<f64>,error:String,}
fn zero()->List<f64> {return [0f64,0f64,0f64];}
pub fn defaults()->Plane {
    return Plane{origin:zero(),right:[1f64,0f64,0f64],up:[0f64,1f64,0f64],grid:[1f64],rounding:"",lock:""};
}
fn vector(v:List<f64>,size:u32)->Bool {
    return length(v)==size && length(v.filter(fn(x)=>!is_finite(x)))==0;
}
fn clean(v:List<f64>)->List<f64> {return v.map(fn(x)=>if x==0f64 {0f64} else {x});}
fn bad(raw:Plane,error:String)->Frame {return Frame{plane:raw,axes:[],error:error};}
pub fn resolve(raw:Plane)->Frame {
    let lock=raw.lock;
    if lock!="" && lock!="x" && lock!="y" && lock!="z" {return bad(raw,"Construction plane lock must be x, y, or z");}
    if !vector(raw.origin,3) || !vector(raw.right,3) || !vector(raw.up,3) {return bad(raw,"A construction plane needs finite XYZ vectors");}
    if (length(raw.grid)!=1 && length(raw.grid)!=2) || length(raw.grid.filter(fn(x)=>!is_finite(x) || x<=0f64))>0 {
        return bad(raw,"Construction plane grid needs a positive interval or two positive intervals");
    }
    let mode=raw.rounding;
    if mode!="" && mode!="nearest" && mode!="floor" && mode!="ceiling" {return bad(raw,"Construction plane rounding must be nearest, floor, or ceiling");}
    let r=c.len(raw.right);
    let u=c.len(raw.up);
    if !is_finite(r) || !is_finite(u) || r==0f64 || u==0f64 {return bad(raw,"Construction plane axes need nonzero directions");}
    let x=c.unit(raw.right,r);
    let guide=c.unit(raw.up,u);
    if c.oblique(c.dot(x,guide)) {return bad(raw,"Construction plane right and up must be perpendicular");}
    let z=c.planeNormal(x,guide);
    let index:u32=if lock=="x" {0} else {if lock=="y" {1} else {2}};
    if lock!="" && c.lockMismatch(z.at_or(index,0f64)) {
        return bad(raw,string_concat("Construction plane normal must match its ",["X lock","Y lock","Z lock"].at_or(index,"")));
    }
    return Frame{plane:raw,axes:[clean(x),clean(c.cross(z,x)),clean(z)],error:""};
}
fn step(frame:Frame,i:u32)->f64 {return frame.plane.grid.at_or(i,frame.plane.grid.at_or(0,1f64));}
// Invalid coordinate pairs and overflow are represented by an empty vector.
pub fn quantize(frame:Frame,at:List<f64>,magnitude:f64)->List<f64> {
    if frame.error!="" || !vector(at,2) {return [];}
    let mode=frame.plane.rounding;
    return clean(at.map_indexed(fn(i)=>fn(x)=>c.quantize(x,step(frame,i),magnitude,mode=="floor",mode=="ceiling",mode=="" || mode=="nearest")));
}
pub fn point(frame:Frame,at:List<f64>)->List<f64> {
    if frame.error!="" || !vector(at,2) {return [];}
    let v=c.place(frame.plane.origin,frame.axes.at_or(0,[]),frame.axes.at_or(1,[]),at.at_or(0,0f64),step(frame,0),at.at_or(1,0f64),step(frame,1));
    return if vector(v,3) {v} else {[]};
}
pub fn project(frame:Frame,position:List<f64>,mode:String)->Projection {
    if frame.error!="" {return Projection{point:[],gridAt:[],error:frame.error};}
    if !vector(position,3) || (mode!="plane" && mode!="grid") {
        return Projection{point:[],gridAt:[],error:"Construction plane alignment needs a world point and plane or grid mode"};
    }
    let offset=c.sub(position,frame.plane.origin);
    let raw=frame.axes.take(2).map_indexed(fn(i)=>fn(axis)=>c.divide(c.dot(offset,axis),step(frame,i)));
    let at=if mode=="grid" {quantize(frame,raw,c.magnitude(position,frame.plane.origin))} else {raw};
    let result=point(frame,at);
    return Projection{point:result,gridAt:at,error:if !vector(raw,2) {"Construction plane grid coordinates need a finite [u, v] pair"}
        else {if length(result)==0 {"Construction plane grid point exceeds coordinate bounds"} else {""}}};
}

pub fn checkProvenance(row:j.Json,mesh:Bool)->Bool {
    let fields=["prefab","instance","revision","library","model"];
    let allowed=if mesh {fields.concat(["member","meshRevision"])} else {fields};
    if length(d.fields(row).filter(fn(pair)=>length(allowed.filter(fn(key)=>key==pair.key))==0))>0 {return false;}
    return p.provenance(d.text(row,"prefab"),d.text(row,"instance"),d.number(d.get(row,"revision")),
        !d.has(row,"library") || d.text(row,"library")!="",!d.has(row,"model") || p.worldName(d.text(row,"model")),
        mesh,d.text(row,"member"),d.text(row,"meshRevision")!="");
}
pub fn placedOrigin(local:Option<List<f64>>,frame:Option<p.Frame>)->List<f64> {
    let anchor=local.fold(fn(v)=>v,fn(unit)=>zero());
    return frame.fold(fn(f)=>p.point(f.basis,f.scale,f.position,anchor),fn(unit)=>anchor);
}
record Instance {id:String,parent:String,origin:List<f64>,transform:Option<p.Frame>,flipX:Bool,mirror:String,normal:List<f64>,}
record Layout {frames:List<p.Placement>,error:String,}
pub fn instance(id:String)->Instance {
    return Instance{id:id,parent:"",origin:zero(),transform:None,flipX:false,mirror:"",normal:[]};
}
fn invalid(error:String)->Layout {return Layout{frames:[],error:error};}
fn problem(rows:List<Instance>,row:Instance,parent:u32,placed:Bool,local:p.Frame,normal:List<f64>)->String {
    let n=length(rows);
    let mirror=row.mirror!="";
    if !p.worldName(row.id) || length(rows.filter(fn(item)=>item.id==row.id))!=1 {return "Invalid visual prefab instance";}
    if mirror && (placed || row.flipX || row.parent!="" || parent==n || rows.at_or(parent,row).mirror!="") {return "A live mirror needs an authored prefab source";}
    if row.parent!="" && parent==n {return "Parent must name another visual prefab instance";}
    if !vector(row.origin,3) || (mirror && (!vector(row.normal,3) || length(normal)!=3)) {return "Invalid placement origin or mirror normal";}
    if !p.validScale(local.scale) || !vector(local.position,3) || !vector(local.basis,9) {return "Invalid local transform";}
    return "";
}
// Resolve forward references before composition. A live mirror is applied
// in world space, while an independent flip is applied in local space.
pub fn placements(rows:List<Instance>)->Layout {return posed(rows,[],None);}
pub fn posed(rows:List<Instance>,rules:List<j.Json>,view:Option<p.Camera>)->Layout {
    let camera=view.fold(fn(v)=>v,fn(unit)=>p.Camera{eye:zero(),right:[],up:[],back:[]});
    if view.fold(fn(v)=>true,fn(unit)=>false) {
        if !vector(camera.eye,3) || !vector(camera.up,3) || !vector(camera.right,3) || !vector(camera.back,3) {return invalid("pose requires a finite eye and camera axes");}
        if !p.validCamera(camera) {return invalid("pose axes must be right-handed and orthonormal");}
    }
    return layout(rows,rules,camera);
}
fn layout(rows:List<Instance>,rules:List<j.Json>,camera:p.Camera)->Layout {
    var index:u32=0;
    let n=length(rows);
    let identity=p.authored(zero(),zero(),1f64,zero());
    let flip=p.reflection(zero(),[1f64,0f64,0f64]);
    var edges:Buffer<List<u32>>=Buffer.empty();
    var nodes:Buffer<p.Node>=Buffer.empty();
    var error:String="";
    for row in rows {
        let mirror=row.mirror!="";
        let dep=if mirror {row.mirror} else {row.parent};
        let ids=rows.map_indexed(fn(i)=>fn(item)=>if item.id==dep {i} else {n}).filter(fn(i)=>i<n);
        let parent=ids.at_or(0,n);
        let local=row.transform.fold(fn(f)=>f,fn(unit)=>identity);
        let placed=row.transform.fold(fn(f)=>true,fn(unit)=>false);
        let normal=if mirror && vector(row.normal,3) {p.mirrorNormal(row.normal)} else {[]};
        if error=="" {error=problem(rows,row,parent,placed,local,normal);}
        let base=if mirror {p.reflection(row.origin,normal)} else {if row.flipX {p.compose(local,flip)} else {local}};
        edges=edges.push(ids);
        let rule=rules.at_or(index,j.null());
        nodes=nodes.push(node(rule,camera,row,parent,base,placed));
        index=index+1;
    }
    if error!="" {return invalid(error);}
    let order=p.dependencies(edges.freeze());
    if length(order.at_or(1,[]))>0 {return invalid("Prefab parent cycle (including mirror links)");}
    let frames=p.solve(nodes.freeze(),order.at_or(0,[]),camera);
    if length(frames.filter(fn(f)=>!f.valid))>0 {return invalid("World transform exceeds numeric precision");}
    return Layout{frames:frames,error:""};
}
fn node(rule:j.Json,camera:p.Camera,row:Instance,parent:u32,base:p.Frame,placed:Bool)->p.Node {
    let face=rule!=j.null() && length(camera.back)>0;
    return p.Node{parent:parent,mirror:row.mirror!="",local:base,placed:placed || row.mirror!="" || row.flipX,face:face,
        origin:row.origin,byPosition:d.text(rule,"facing")=="position",upright:d.text(rule,"mode")!="full",
        step:if d.has(rule,"snapDegrees") {d.number(d.get(rule,"snapDegrees"))} else {0f64}};
}
