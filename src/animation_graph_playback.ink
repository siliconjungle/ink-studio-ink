module StudioAnimationGraphPlayback;
import "animation_graph.ink" as graph;
import "animation_clip.ink" as clip;
import "animation_playback.ink" as play;
import "animation_contacts.ink" as contacts;
import "animation_contact_surfaces.ink" as surface;
import "animation_puppet.ink" as puppet;
import "animation_events.ink" as events;
import "rig.ink" as r;
import "geometry_math.ink" as geo;

// World points and captured scene surfaces share the same IK path.
// Resolve each constraint from this frame's animated, deformed puppet.
record Socket {owner:Option<u32>,point:r.Point,axes:contacts.Socket,}
record Hold {
    id:String,part:u32,point:r.Point,target:r.Point,capture:Option<surface.Capture>,socket:Option<Socket>,span:contacts.Span,
    chain:Option<surface.Chain>,helpers:List<surface.Helper>,normal:r.Point,alignment:f64,
}
record Plan {duration:f64,height:f64,holds:List<Hold>,}
record Contact {id:String,strength:f64,position:r.Point,status:String,miss:Option<f64>,normalMiss:Option<f64>,turns:List<surface.Turn>,}
record Output {values:List<clip.Value>,contacts:List<Contact>,}
record Frame {graph:graph.Graph,frame:play.Frame,contacts:List<Contact>,}
pub fn hold(id:String,part:u32,point:r.Point,target:r.Point,duration:f64)->Hold {
    let span=contacts.Span{enabled:true,start:0f64,end:duration,fadeIn:0f64,fadeOut:0f64,weight:1f64};
    return Hold{id:id,part:part,point:point,target:target,capture:None,socket:None,span:span,chain:None,helpers:[],
        normal:r.point(0f64,1f64,0f64),alignment:0f64};
}
fn parent(rig:play.Rig,i:u32)->u32 {
    return rig.parts.map(fn(p)=>p.group.parent).at_or(i,length(rig.parts));
}
fn connected(rig:play.Rig,h:Hold,c:surface.Chain)->Bool {
    return c.upper<length(rig.parts)&&c.lower<length(rig.parts)&&parent(rig,c.lower)==c.upper&&
        (h.part==c.lower||parent(rig,h.part)==c.lower)&&c.pole.fold(fn(p)=>surface.finite(p),fn(unit)=>true);
}
fn contains(ids:List<String>,id:String)->Bool {return foldl(ids,false,fn(v)=>fn(b)=>b||v==id);}
fn validSocket(rig:play.Rig,h:Hold,v:Socket)->Bool {
    if h.capture!=None||!surface.finite(v.point)||!v.axes.valid {return false;}
    let root=h.chain.fold(fn(c)=>c.upper,fn(unit)=>h.part);
    let parents=rig.parts.map(fn(p)=>p.group.parent);
    let n=length(parents);
    let owner=v.owner.fold(fn(id)=>id,fn(unit)=>n);
    let stop=repeat_until(n,owner,fn(i)=>i==root||i>=n,fn(j)=>fn(i)=>parents.at_or(i,n));
    return v.owner==None||(owner<n&&stop!=root);
}
fn valid(rig:play.Rig,h:Hold,duration:f64)->Bool {
    let span=h.span;
    let fixed=h.capture.fold(fn(cap)=>cap.hit.fold(fn(hit)=>surface.finite(hit.point)&&surface.direction(hit.normal),fn(unit)=>true),
        fn(unit)=>surface.finite(h.target)&&h.alignment==0f64);
    let target=h.socket.fold(fn(v)=>validSocket(rig,h,v),fn(unit)=>fixed);
    return events.identifier(h.id)&&h.part<length(rig.parts)&&surface.finite(h.point)&&target&&contacts.valid_range(span,duration)&&
        h.alignment>=0f64&&h.alignment<=1f64&&(h.alignment==0f64||surface.direction(h.normal))&&
        h.chain.fold(fn(c)=>connected(rig,h,c),fn(unit)=>length(h.helpers)==0);
}
fn helpers(rig:play.Rig,h:Hold)->List<surface.Helper> {
    let upper=h.chain.fold(fn(c)=>c.upper,fn(unit)=>h.part);
    let n=length(rig.parts);
    let parents=rig.parts.map(fn(p)=>p.group.parent);
    var id:u32=parents.at_or(upper,n);
    var out:List<surface.Helper>=[];
    for part in parents {
        let next=id;
        let found=h.helpers.filter(fn(v)=>v.part==next&&v.limit>0f64&&v.limit<=r.pi()/2f64&&v.weight>=0f64&&v.weight<=1f64);
        if id<n&&length(found)==1 {out=found.concat(out);}
        id=parents.at_or(id,n);
    }
    return out;
}
pub fn create(rig:play.Rig,duration:f64,height:f64,holds:List<Hold>)->Result<Plan,String> {
    var ok:Bool=is_finite(duration)&&duration>0f64&&is_finite(height)&&height>0f64;
    var ids:List<String>=[];
    var checked:Buffer<Hold>=Buffer.empty();
    for h in holds {
        let ordered=helpers(rig,h);
        ok=ok&&!contains(ids,h.id)&&valid(rig,h,duration)&&length(h.helpers)<=8&&length(h.helpers)==length(ordered);
        ids=ids.concat([h.id]);
        checked=checked.push(Hold{..h,helpers:ordered});
    }
    if !ok {return Err("Invalid contact or reach support");}
    return Ok(Plan{duration:duration,height:height,holds:checked.freeze()});
}
fn link(v:play.Local,world:r.Transform)->surface.Link {
    return surface.Link{parent:v.part.parent,pivot:play.shape(v.body,v.part.joint.pivot),world:world};
}
fn tip(locals:List<play.Local>,h:Hold)->surface.Tip {
    let body=locals.map(fn(v)=>v.body).at_or(h.part,play.fallbackBody());
    return surface.mapped(h.point,fn(p)=>play.shape(body,p));
}
fn request(locals:List<play.Local>,h:Hold)->surface.Request {
    return surface.Request{part:h.part,tip:tip(locals,h),local:h.normal,weight:h.alignment,chain:h.chain};
}
fn hit(h:Hold)->Option<surface.Hit> {return h.capture.fold(fn(v)=>v.hit,fn(unit)=>None);}
fn missed(h:Hold)->Bool {return h.capture!=None&&hit(h)==None;}
fn socketUnder(links:List<surface.Link>,h:Hold,i:u32)->Bool {
    return h.socket.fold(fn(v)=>v.owner.fold(fn(id)=>surface.under(links,id,i),fn(unit)=>false),fn(unit)=>false);
}
fn socketFrame(links:List<surface.Link>,locals:List<play.Local>,v:Socket)->contacts.Frame {
    let fixed=contacts.Frame{position:v.point,rotation:v.axes.rotation};
    if v.owner==None {return fixed;}
    let id=v.owner.fold(fn(i)=>i,fn(unit)=>0);
    let body=locals.map(fn(row)=>row.body).at_or(id,play.fallbackBody());
    let local=surface.mapped(v.point,fn(p)=>play.shape(body,p));
    let world=links.at_or(id,surface.link(length(links),r.zero())).world;
    let linear=r.multiply(world.axes,local.jacobian);
    return contacts.socket_frame(r.place(world,local.point),linear,v.axes.rotation);
}
record Target {point:r.Point,normal:r.Point,}
fn destination(links:List<surface.Link>,locals:List<play.Local>,h:Hold)->Target {
    if h.socket!=None {
        let frame=h.socket.fold(fn(v)=>socketFrame(links,locals,v),fn(unit)=>contacts.mount(r.zero(),r.zero()));
        return Target{point:frame.position,normal:contacts.socket_normal(frame)};
    }
    return hit(h).fold(fn(v)=>Target{point:v.point,normal:geo.unit(v.normal)},fn(unit)=>Target{point:h.target,normal:r.zero()});
}
fn protect(links:List<surface.Link>,active:List<Hold>,h:Hold,i:u32)->Bool {
    if socketUnder(links,h,i) {return true;}
    return foldl(active,false,fn(v)=>fn(b)=>b||(v.id!=h.id&&!missed(v)&&(surface.under(links,v.part,i)||socketUnder(links,v,i))));
}
record Goal {hold:Hold,q:surface.Request,target:r.Point,normal:r.Point,goal:r.Point,weight:f64,turns:List<surface.Turn>,}
record Solve {links:List<surface.Link>,budget:List<f64>,goals:List<Goal>,}
fn engage(links:List<surface.Link>,g:Goal)->List<surface.Link> {
    let n=g.normal;
    let q=g.q;
    if q.weight>0f64 {return surface.seat(links,q,g.goal,n,g.weight);}
    return q.chain.fold(fn(c)=>surface.reach(links,q,c,g.goal),fn(unit)=>surface.pin(links,q,g.goal,r.identity()));
}
fn applyOne(s:Solve,locals:List<play.Local>,active:List<Hold>,t:f64,h:Hold)->Solve {
    let q=request(locals,h);
    let w=contacts.strength(t,h.span);
    let dest=destination(s.links,locals,h);
    let goal=contacts.goal(surface.position(s.links,q),dest.point,w);
    let g=Goal{hold:h,q:q,target:dest.point,normal:dest.normal,goal:goal,weight:w,turns:[]};
    if missed(h) {return Solve{..s,goals:s.goals.concat([g])};}
    return solveGoal(s,active,g);
}
fn solveGoal(s:Solve,active:List<Hold>,g:Goal)->Solve {
    let h=g.hold;
    let a=surface.assist(s.links,g.q,h.helpers,g.target,g.weight,s.budget,fn(i)=>protect(s.links,active,h,i));
    return Solve{links:engage(a.rig,g),budget:a.spent,goals:s.goals.concat([Goal{..g,turns:a.turns}])};
}
fn evidence(links:List<surface.Link>,g:Goal,height:f64)->Contact {
    let p=surface.position(links,g.q);
    let row=Contact{id:g.hold.id,strength:g.weight,position:p,status:"no-surface",miss:None,normalMiss:None,turns:g.turns};
    if missed(g.hold) {return row;}
    let result=contacts.evidence(p,g.target,g.goal,height);
    let n=g.normal;
    let error=contacts.normal_error(surface.normalAt(links,g.q),n);
    return Contact{..row,status:result.status,miss:Some(result.miss),normalMiss:if g.q.weight>0f64 {Some(error)} else {None}};
}

// Convert the world-space correction back to the same local channels
// consumed by playback.solve. Parent edits already carry their children.
fn place(v:List<clip.Value>,i:u32,old:List<surface.Link>,next:List<surface.Link>,joint:puppet.Joint)->List<clip.Value> {
    let identity=surface.link(length(old),r.zero());
    let a=old.at_or(i,identity);
    let b=next.at_or(i,identity);
    let pa=old.at_or(a.parent,identity);
    let pb=next.at_or(a.parent,identity);
    if a==b&&pa==pb {return v;}
    let parentDelta=r.multiply(pb.world.axes,geo.inv(pa.world.axes));
    let prior=puppet.relative(joint).transform;
    let frame=r.multiply(parentDelta,r.multiply(a.world.axes,geo.inv(prior.axes)));
    let expected=r.add(pb.world.offset,r.apply(parentDelta,r.sub(a.world.offset,pa.world.offset)));
    let carried=r.Transform{axes:r.multiply(parentDelta,a.world.axes),offset:expected};
    let change=r.multiply(b.world.axes,geo.inv(carried.axes));
    let turn=puppet.turn(frame,change,joint.turn,joint.turned);
    let delta=r.sub(r.place(b.world,joint.pivot),r.place(carried,joint.pivot));
    let pos=puppet.move(frame,delta,joint.pos,joint.moved);
    let rows=clip.put(v,clip.Value{part:i,channel:"pos",v:clip.vector(pos)});
    let matrix=clip.vector(turn.x).concat(clip.vector(turn.y)).concat(clip.vector(turn.z));
    return clip.put(rows,clip.Value{part:i,channel:"turn",v:matrix});
}
fn adjusted(values:List<clip.Value>,locals:List<play.Local>,before:List<surface.Link>,s:Solve,height:f64)->Output {
    var out:List<clip.Value>=values;
    var i:u32=0;
    for v in locals {
        out=place(out,i,before,s.links,v.part.joint);
        i=i+1;
    }
    return Output{values:out,contacts:s.goals.map(fn(g)=>evidence(s.links,g,height))};
}
pub fn apply(plan:Plan,rig:play.Rig,values:List<clip.Value>,time:f64,selected:Option<List<String>>)->Result<Output,String> {
    if !is_finite(time) {return Err("Invalid contact sample time");}
    let t=contacts.clamp_time(time,plan.duration);
    let active=plan.holds.filter(fn(h)=>contacts.strength(t,h.span)>0f64&&selected.fold(fn(ids)=>contains(ids,h.id),fn(unit)=>true));
    if length(active)==0 {return Ok(Output{values:values,contacts:[]});}
    let locals=rig.parts.map_indexed(fn(i)=>fn(p)=>play.local(p,values,i));
    let solved=play.resolve(locals)?;
    let blank=r.Transform{axes:r.identity(),offset:r.zero()};
    let before=locals.map_indexed(fn(i)=>fn(v)=>link(v,solved.frames.at_or(i,blank)));
    var s:Solve=Solve{links:before,budget:[],goals:[]};
    for h in active {s=applyOne(s,locals,active,t,h);}
    return Ok(adjusted(values,locals,before,s,plan.height));
}
fn draw(rig:play.Rig,g:graph.Graph,o:Output,dt:f64,owned:List<Bool>)->Result<Frame,String> {
    let pose=play.solve(rig.parts,o.values)?;
    let age=g.output.time;
    let hits=g.events.filter(fn(v)=>v.hit!=None);
    let passed=hits.map(fn(v)=>v.hit.fold(fn(h)=>h.name,fn(unit)=>""));
    let rows=hits.map_indexed(fn(i)=>fn(v)=>events.Emission{index:i,time:v.time,cycle:v.hit.fold(fn(h)=>h.cycle,fn(unit)=>0f64)});
    let window=events.Window{cycles:false,overflow:false,events:rows};
    let sample=clip.Play{age:age,time:age,values:o.values,passed:passed,events:window};
    let frame=play.frame(rig,sample,pose,age,dt,owned)?;
    return Ok(Frame{graph:g,frame:frame,contacts:o.contacts});
}
// A bound machine controls contact lifetime via plant/release events.
// The standalone apply path above instead uses authored fade windows.
pub fn update(rig:play.Rig,g:graph.Graph,plan:Plan,dt:f64,owned:List<Bool>)->Result<Frame,String> {
    let names=plan.holds.map(fn(h)=>h.id);
    if !foldl(g.output.bindings.contacts,true,fn(id)=>fn(ok)=>ok&&contains(names,id)) {return Err("Missing graph contact");}
    let next=graph.advance(g,dt)?;
    let values=graph.pose(next)?;
    let span=contacts.Span{enabled:true,start:0f64,end:1f64,fadeIn:0f64,fadeOut:0f64,weight:1f64};
    let holds=plan.holds.map(fn(h)=>Hold{..h,span:contacts.Span{..span,enabled:h.span.enabled,weight:h.span.weight}});
    let solved=apply(Plan{..plan,holds:holds,duration:1f64},rig,values,0f64,Some(next.output.contacts))?;
    return draw(rig,next,solved,dt,owned);
}
