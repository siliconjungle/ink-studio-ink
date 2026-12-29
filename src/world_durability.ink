module Studio.WorldDurability;
import "portworld_core.ink" as core;
import "rig.ink" as r;
import "js_math.ink" as m;

// pu46-world-durability. A missing per-part law inherits the material's
// evaluated coefficients. Beam stations include both ends of the member.
record Fatigue {endurance:f64,life:f64,exponent:f64,}
record Plastic {threshold:f64,creep:f64,limit:f64,}
record Material {fatigue:Option<Fatigue>,plastic:Option<Plastic>,}
record Structure {axis:u32,sections:u32,bearings:String,fatigue:Option<Fatigue>,plastic:Option<Plastic>,}
record Wear {sectionModulus:f64,maxPlay:f64,travelRate:f64,failure:String,fatigue:Option<Fatigue>,}
pub fn structure()->Structure {
    return Structure{axis:0,sections:8,bearings:"ends",fatigue:None,plastic:None};
}
pub fn wear()->Wear {
    return Wear{sectionModulus:1f64,maxPlay:0.15f64,travelRate:0f64,failure:"report",fatigue:None};
}
fn validLaw(law:Option<Fatigue>)->Bool {
    return law.fold(fn(f)=>core.structural(true,f.endurance,f.life,f.exponent),fn(unit)=>true);
}
pub fn checkStructure(s:Structure)->Result<Structure,String> {
    if s.axis>2 || s.sections<2 || s.sections>12 || (s.bearings!="ends" && s.bearings!="fixed-start") {
        return Err("Invalid beam structure");
    }
    if !validLaw(s.fatigue) {return Err("Invalid structural material fatigue");}
    if !s.plastic.fold(fn(p)=>core.structural(false,p.threshold,p.creep,p.limit),fn(unit)=>true) {
        return Err("Invalid structural material plastic");
    }
    return Ok(s);
}
pub fn checkWear(s:Wear)->Result<Wear,String> {
    if !core.inside(s.sectionModulus,1e-6f64,1e6f64) || !core.inside(s.maxPlay,0f64,1e3f64) ||
        !core.inside(s.travelRate,0f64,1e6f64) || (s.failure!="report" && s.failure!="detach") {
        return Err("Invalid joint wear settings");
    }
    if !validLaw(s.fatigue) {return Err("Invalid structural material fatigue");}
    return Ok(s);
}
fn axis(p:r.Point,k:u32)->f64 {return core.coordinate(p,k);}
fn replace(p:r.Point,k:u32,x:f64)->r.Point {
    if k==0 {return r.Point{..p,x:x};}
    if k==1 {return r.Point{..p,y:x};}
    return r.Point{..p,z:x};
}
fn finite(p:r.Point)->Bool {return is_finite(p.x)&&is_finite(p.y)&&is_finite(p.z);}
fn validTrack(t:core.Track)->Bool {
    return is_finite(t.last) && is_finite(t.turn) && (t.direction==0f64 || m.abs(t.direction)==1f64) &&
        core.inside(t.cycles,0f64,9007199254740991f64) && core.inside(t.damage,0f64,1f64);
}
fn lawFor(local:Option<Fatigue>,material:Material)->Option<Fatigue> {
    return if local==None {material.fatigue} else {local};
}
fn track(old:core.Track,value:f64,law:Option<Fatigue>)->core.Track {
    if core.stable(old.last,value) {return old;}
    return law.fold(fn(f)=>core.cycle(old,value,true,f.endurance,f.exponent,f.life),
        fn(unit)=>core.cycle(old,value,false,1f64,1f64,1f64));
}
record Joint {track:core.Track,wear:f64,play:f64,actual:f64,stress:f64,failed:Bool,}
pub fn jointInitial(value:f64)->Joint {
    return Joint{track:core.tracker(),wear:0f64,play:0f64,actual:value,stress:0f64,failed:false};
}
pub fn jointValidate(j:Joint)->Result<Joint,String> {
    if validTrack(j.track) && core.inside(j.wear,0f64,1f64) && core.inside(j.play,0f64,1e3f64) &&
        is_finite(j.actual) && is_finite(j.stress) {return Ok(j);}
    return Err("Invalid saved joint wear");
}
pub fn joint(old:Joint,s:Wear,material:Material,before:f64,value:f64,load:f64)->Joint {
    let law=lawFor(s.fatigue,material);
    let stress=core.stress(value-before,old.stress,load,s.sectionModulus);
    let next=track(old.track,stress,law);
    let endurance=law.fold(fn(f)=>f.endurance,fn(unit)=>1f64);
    let w=core.joint(old.wear,old.actual,s.travelRate,value-before,stress,endurance,s.maxPlay,next.damage,value);
    return Joint{track:next,wear:w.wear,play:w.play,actual:w.actual,stress:stress,failed:old.failed || w.failed};
}
record Bend {axis:u32,offsets:List<r.Point>,}
record Body {half:r.Point,rotation:r.Matrix,position:r.Point,velocity:r.Point,angular:r.Point,bend:Option<Bend>,}
pub fn validateBend(b:Bend)->Result<Bend,String> {
    if b.axis<=2 && length(b.offsets)>=3 && length(b.offsets)<=13 &&
        foldl(b.offsets,true,fn(p)=>fn(ok)=>ok && finite(p) && axis(p,b.axis)==0f64) {return Ok(b);}
    return Err("Invalid saved permanent bend");
}
fn shift(body:Body,b:Bend,p:r.Point)->r.Point {
    return core.offset(b.offsets,axis(body.half,b.axis),axis(p,b.axis));
}
pub fn bendPoint(body:Body,p:r.Point)->r.Point {
    return body.bend.fold(fn(b)=>core.bend(p,shift(body,b,p),false),fn(unit)=>p);
}
pub fn unbendPoint(body:Body,p:r.Point)->r.Point {
    return body.bend.fold(fn(b)=>core.bend(p,shift(body,b,p),true),fn(unit)=>p);
}
pub fn unbendNormal(body:Body,p:r.Point,n:Option<r.Point>)->Option<r.Point> {
    return body.bend.fold(fn(b)=>n.map(fn(v)=>replace(v,b.axis,
        core.normal(b.offsets,axis(body.half,b.axis),axis(p,b.axis),v,b.axis))),fn(unit)=>n);
}
pub fn physicalAt(body:Body,k:u32,u:f64)->r.Point {
    let local=replace(r.zero(),k,core.along(axis(body.half,k),u));
    return core.physical(body.position,body.rotation,bendPoint(body,local));
}
fn section(parent:Body,b:Bend,child:Body,k:u32,local:r.Point)->Body {
    if k!=b.axis {return child;}
    let delta=shift(parent,b,local);
    let motion=core.fragment(child.rotation,delta,child.position,child.velocity,child.angular);
    let offsets=b.offsets.map_indexed(fn(i)=>fn(p)=>core.child_offset(b.offsets,axis(parent.half,k),
        axis(local,k),axis(child.half,k),f64_from_u32(i),delta));
    return Body{..child,position:motion.position,velocity:motion.velocity,bend:Some(Bend{axis:k,offsets:offsets})};
}
pub fn fragment(parent:Body,child:Body,k:u32,local:r.Point)->Body {
    return parent.bend.fold(fn(b)=>section(parent,b,child,k,local),fn(unit)=>child);
}
record Cell {channels:List<core.Track>,curvature:r.Point,stress:r.Point,peakStress:f64,}
record Beam {axis:u32,failed:Bool,yielded:Bool,loads:f64,cells:List<Cell>,}
record Load {point:r.Point,force:r.Point,}
record Response {next:Beam,bend:Option<Bend>,hot:u32,}
fn fresh()->Cell {
    return Cell{channels:[core.tracker(),core.tracker(),core.tracker()],curvature:r.zero(),stress:r.zero(),peakStress:0f64};
}
pub fn beamInitial(spec:Structure)->Beam {
    return Beam{axis:spec.axis,failed:false,yielded:false,loads:0f64,cells:buffer_fill(spec.sections+1,fresh()).freeze()};
}
fn validCell(c:Cell,k:u32)->Bool {
    return is_finite(c.peakStress) && c.peakStress>=0f64 && finite(c.stress) && finite(c.curvature) &&
        axis(c.curvature,k)==0f64 && length(c.channels)==3 && foldl(c.channels,true,fn(t)=>fn(ok)=>ok && validTrack(t));
}
pub fn beamValidate(b:Beam,s:Structure)->Result<Beam,String> {
    if b.axis==s.axis && core.inside(b.loads,0f64,9007199254740991f64) && b.loads==floor(b.loads) &&
        length(b.cells)==s.sections+1 && foldl(b.cells,true,fn(c)=>fn(ok)=>ok && validCell(c,s.axis)) {return Ok(b);}
    return Err("Invalid saved beam fatigue");
}
pub fn damage(cell:Cell)->f64 {return core.damage(cell.channels.map(fn(t)=>t.damage));}
record Station {cell:Cell,yielded:Bool,changed:Bool,}
fn station(old:Cell,stress:r.Point,law:Material,ends:Bool,dt:f64)->Station {
    let channels=old.channels.map_indexed(fn(i)=>fn(t)=>track(t,axis(stress,i),law.fatigue));
    let strength=core.magnitude(stress);
    let yielded=law.plastic.fold(fn(p)=>p.creep!=0f64 && p.limit!=0f64 && strength>p.threshold,fn(unit)=>false);
    var curve:r.Point=old.curvature;
    if yielded {
        curve=law.plastic.fold(fn(p)=>core.creep(old.curvature,stress,strength,p.threshold,p.creep,p.limit,ends,dt),
            fn(unit)=>old.curvature);
    }
    let cell=Cell{channels:channels,curvature:curve,stress:stress,peakStress:m.max(old.peakStress,strength)};
    return Station{cell:cell,yielded:yielded,changed:curve!=old.curvature};
}
fn hottest(cells:List<Cell>)->u32 {
    var hot:u32=0;
    var peak:f64=0f64;
    var stress:f64= -1f64;
    var i:u32=0;
    for c in cells {
        let d=damage(c);
        if d>peak || (d==peak && c.peakStress>stress) {
            hot=i;
            peak=d;
            stress=c.peakStress;
        }
        i=i+1;
    }
    return hot;
}
pub fn beam(row:Beam,body:Body,s:Structure,material:Material,loads:List<Load>,dt:f64)->Response {
    let ends=s.bearings=="ends";
    let h=axis(body.half,s.axis);
    let local=loads.map(fn(v)=>core.local_load(body.rotation,body.position,v.point,v.force,s.axis,h));
    let law=Material{fatigue:lawFor(s.fatigue,material),plastic:if s.plastic==None {material.plastic} else {s.plastic}};
    let stations=row.cells.map_indexed(fn(i)=>fn(c)=>station(c,
        core.beam_stress(local,body.half,s.axis,f64_from_u32(i),f64_from_u32(s.sections),ends),law,ends,dt));
    let cells=stations.map(fn(v)=>v.cell);
    let hot=hottest(cells);
    let next=Beam{..row,cells:cells,loads:f64_from_u32(length(local)),
        failed:row.failed || damage(cells.at_or(hot,fresh()))>=1f64,
        yielded:foldl(stations,row.yielded,fn(v)=>fn(any)=>any || v.yielded)};
    let update=foldl(stations,false,fn(v)=>fn(any)=>any || v.changed ||
        (body.bend==None && core.magnitude(v.cell.curvature)>1e-8f64));
    let bend:Option<Bend>=if update {Some(Bend{axis:s.axis,offsets:core.offsets(cells.map(fn(c)=>c.curvature),h,ends)})} else {body.bend};
    return Response{next:next,bend:bend,hot:hot};
}
