module Studio.ParticleSystem;
import "particle_stage.ink" as ps;
import "particle_impacts.ink" as impacts;
import "physics_particles.ink" as physics;
import "geometry_math.ink" as m;
import "portworld_state.ink" as transforms;
import "std:binary64_decimal" as decimal;
import "rig.ink" as r;

// A particle belongs to an emission, not to the slot currently holding
// it. A ring's cursor and total emissions also account for overwritten
// drops from rain, sparks and other batched emitters.
record Identity {first:u32,generation:u32,}
record Pose {id:Identity,position:r.Point,rotation:r.Matrix,scale:f64,}
record Drawing {pose:Pose,index:u32,body:ps.Emission,mark:physics.Mark,axis:Option<r.Point>,}
record Binding {surfaces:impacts.SurfaceSet,source:Option<String>,}
record System {stage:ps.Stage,binding:Binding,contacts:List<impacts.Contact>,}
fn number(n:u32)->String {return decimal.finite(f64_from_u32(n)).fold(fn(s)=>s,fn(unit)=>"0");}
pub fn label(id:Identity)->String {
    let prefix=string_concat("particle-",number(id.first));
    return string_concat(string_concat(prefix,"-"),number(id.generation));
}
fn identity(s:ps.Stage,i:u32)->Identity {
    let n=s.pool.n;
    let age=rem_or(s.cursor+n-1-i,n,0);
    return Identity{first:s.pool.first,generation:s.issued-1-age};
}
fn activeId(s:ps.Stage,i:u32,q:ps.Particle)->String {
    if q.left<=0f64 || !q.e.materialImpact || q.e.fixed {return "";}
    return label(identity(s,i));
}
// The source limit is measured in UTF-16 units. Skip continuation
// bytes and count the high scalar prefix of a surrogate pair twice.
fn longSource(s:String)->Bool {
    var units:u32=0;
    var i:u32=0;
    while i<string_byte_len(s) && units<=128 limit 512 {
        let c=string_byte_at(s,i).fold(fn(v)=>v,fn(u)=>0);
        if c<128 || c>=192 {units=units+choose(c>=240,2,1);}
        i=i+1;
    }
    return units>128;
}
pub fn bind(s:ps.Stage,planes:List<impacts.Receiver>,source:Option<String>)->Result<System,String> {
    let surfaces=impacts.receivers(planes)?;
    if source.fold(fn(x)=>longSource(x),fn(u)=>false) {return Err("Invalid particle source");}
    return Ok(System{stage:s,binding:Binding{surfaces:surfaces,source:source},contacts:[]});
}
// Accumulate material receipts across callbacks until the owner consumes
// them. The source prefix participates in the externally visible ID.
pub fn advance(s:System,dt:f64,time:f64,flow:fn(r.Point,f64)->Option<r.Point>,
    ground:fn(f64,f64)->f64)->Result<System,String> {
    return appendHits(s,ps.stepImpacts(s.stage,dt,time,stream(s),flow,ground));
}
// The receiving track supplies its typed add operation. Like k7 each
// primary enters that operation once, before the next emission can reuse
// the slot. Nothing is delivered again when advancing without contacts.
pub fn advanceWith(s:System,dt:f64,time:f64,flow:fn(r.Point,f64)->Option<r.Point>,ground:fn(f64,f64)->f64,
    add:fn(List<impacts.Contact>,impacts.Contact)->List<impacts.Contact>)->Result<System,String> {
    let result=ps.stepImpacts(s.stage,dt,time,stream(s),flow,ground)?;
    let track=foldl(result.contacts,s.contacts,fn(hit)=>fn(prior)=>add(prior,hit));
    return Ok(System{..s,stage:result.stage,contacts:track});
}
fn stream(s:System)->ps.ImpactStream {
    let ids=s.stage.slots.map_indexed(fn(i)=>fn(q)=>activeId(s.stage,i,q));
    return ps.ImpactStream{surfaces:s.binding.surfaces,source:s.binding.source,ids:ids};
}
fn appendHits(s:System,updated:Result<ps.ImpactFrame,String>)->Result<System,String> {
    let result=updated?;
    return Ok(System{..s,stage:result.stage,contacts:s.contacts.concat(result.contacts)});
}
pub fn clearContacts(s:System)->System {return System{..s,contacts:[]};}
fn orient(axis:Option<r.Point>)->r.Matrix {
    let a=axis.fold(fn(v)=>v,fn(u)=>r.zero());
    let size=m.len(a);
    let along=if size>0f64 {r.scale(a,1f64/size)} else {r.point(0f64,1f64,0f64)};
    let across=m.perp(along);
    return r.transpose(r.axes(across,along,r.cross(across,along)));
}
fn drawing(s:ps.Stage,i:u32,q:ps.Particle)->Drawing {
    let e=q.e;
    let mark=physics.mark(1f64-q.left/e.life,e.size,e.grow,e.fade,length(e.cols),e.v,e.streak);
    let axis:Option<r.Point>=if e.axis==None && e.streak!=0f64 {Some(mark.axis)} else {e.axis};
    let size=if mark.size==0f64 {1f64} else {m.abs(mark.size)};
    let pose=Pose{id:identity(s,i),position:e.p,rotation:orient(axis),scale:size};
    return Drawing{pose:pose,index:i,body:e,mark:mark,axis:axis};
}
fn batch(s:ps.Stage)->List<Drawing> {
    var out:Buffer<Drawing>=Buffer.empty();
    var i:u32=0;
    for q in s.slots {
        if q.left>0f64 {out=out.push(drawing(s,i,q));}
        i=i+1;
    }
    return out.freeze();
}
pub fn capture(s:ps.Stage)->List<Pose> {return batch(s).map(fn(q)=>q.pose);}
fn valid(p:Pose)->Bool {
    let x=p.position;
    return is_finite(p.scale)&&p.scale>0f64&&p.scale<=1e6f64&&impacts.vector(x)&&transforms.orientation(p.rotation);
}
fn write(w:ps.Surface,s:ps.Stage,d:Drawing,p:Pose)->ps.Surface {
    let slot=d.index+s.pool.first;
    if !ps.writable(s,slot) {return w;}
    let factor=p.scale/d.pose.scale;
    let along=r.transpose(p.rotation).y;
    let axis:Option<r.Point>=d.axis.fold(fn(v)=>Some(r.scale(along,m.len(v))),fn(u)=>None);
    let span=choose(d.body.axis==None,d.mark.span,d.body.span)*factor;
    let e=ps.Emission{..d.body,p:p.position,axis:axis,span:span};
    let mark=physics.Mark{..d.mark,size:d.mark.size*factor};
    let color=u32_from_f64(mark.slot).fold(fn(i)=>i,fn(u)=>0);
    let rgb=s.colors.at_or(e.cols.at_or(color,4294967295),0.0);
    return ps.put(w,slot,e,ps.shape(e,mark),rgb);
}
// Accept reordered rows. Index by generation without retaining the
// emitter's mutable storage in the display snapshot.
fn lookup(s:ps.Stage,rows:List<Pose>)->List<u32> {
    let n=s.pool.n;
    let base=s.cursor+n-rem_or(s.issued,n,0);
    var slots:Buffer<u32>=buffer_fill(n,length(rows));
    var i:u32=0;
    for row in rows {
        let k=rem_or(base+rem_or(row.id.generation,n,0),n,0);
        slots=slots.set(k,i);
        i=i+1;
    }
    return slots.freeze();
}
fn publish(s:ps.Stage,items:List<Drawing>,rows:List<Pose>)->Result<ps.Stage,String> {
    if length(items)!=length(rows)||length(rows)>65535 {return Err("Expected one transform per particle");}
    var w:ps.Surface=ps.surface(s);
    let indices=lookup(s,rows);
    var ok:Bool=true;
    for d in items {
        let i=indices.at_or(d.index,length(rows));
        let pose=rows.at_or(i,d.pose);
        if i>=length(rows) || pose.id!=d.pose.id || !valid(pose) {ok=false;}
        if ok {w=write(w,s,d,pose);}
    }
    if !ok {return Err("Invalid particle transform or mismatched ID");}
    return Ok(ps.publish(s,w));
}
pub fn renderTransforms(s:ps.Stage,edit:fn(f64,List<Pose>)->List<Pose>)->Result<ps.Stage,String> {
    let items=batch(s);
    return publish(s,items,edit(s.time,items.map(fn(d)=>d.pose)));
}
