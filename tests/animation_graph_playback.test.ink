module StudioGraphPlaybackTests;
import "../src/animation_graph_playback.ink" as p;
import "../src/animation_playback.ink" as play;
import "../src/animation_skin.ink" as skin;
import "../src/animation_skin_pose.ink" as live;
import "../src/animation_graph.ink" as g;
import "../src/animation_clip.ink" as c;
import "../src/animation_motion_layers.ink" as motion;
import "../src/animation_events.ink" as e;
import "../src/animation_contacts.ink" as contacts;
import "../src/animation_contact_surfaces.ink" as s;
import "../src/deform_splats.ink" as d;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as m;
fn rig()->Result<play.Rig,String> {
    let world=d.World{frames:[],rows:[],data:[
        0.0,0.0,0.0,1.0,1.0,0.0,0.0,2.0,1.0,0.0,1.0,0.0,0.0,0.0,0.0,0.0,
        0.0,1.0,0.0,1.0,1.0,0.0,0.0,2.0,1.0,0.0,1.0,0.0,0.0,0.0,0.0,0.0]};
    let foot=play.part(world,[0,1],skin.slices(2),1,Some(r.zero()),None)?;
    return play.create(world,[foot],false);
}
fn plan(actor:play.Rig)->Result<p.Plan,String> {
    let normal=r.point(0f64,0f64,1f64);
    let hit=s.Hit{point:r.point(1f64,2f64,0f64),normal:normal,distance:1f64,surface:None,owner:None};
    let cap=s.project(r.point(1f64,2f64,1f64),r.scale(normal,-1f64),2f64,"",fn(o,a,distance)=>Some(hit))?;
    let h=p.hold("sole",0,r.zero(),r.zero(),2f64);
    return p.create(actor,2f64,1f64,[p.Hold{..h,capture:Some(cap),alignment:1f64,span:contacts.Span{..h.span,fadeIn:0.4f64}}]);
}
fn fade()->Result<Bool,String> {
    let actor=rig()?;
    let holds=plan(actor)?;
    let half=p.apply(holds,actor,[],0.2f64,None)?;
    let full=p.apply(holds,actor,[],0.4f64,None)?;
    return Ok(half.contacts.map(fn(h)=>h.status)==["reached"]&&half.contacts.map(fn(h)=>h.position)==[r.point(0.5f64,1f64,0f64)]&&
        half.contacts.map(fn(h)=>h.normalMiss.fold(fn(n)=>m.abs(n-45f64)<1e-8f64,fn(unit)=>false))==[true]&&
        full.contacts.map(fn(h)=>h.miss)==[Some(0f64)]&&c.get(full.values,0,"pos",[])==[1f64,2f64,0f64]);
}
fn test_fade()->Bool {return fade()==Ok(true);}
fn graph()->Result<g.Graph,String> {
    let clip=c.Clip{..c.clip("walk",2f64,true,[]),events:[c.Cue{at:0f64,id:"plant"},c.Cue{at:1f64,id:"lift"}]};
    let layer=g.Layer{id:"legs",entry:"walk",states:[g.state("walk","walk")],transitions:[],enabled:true};
    let plant=e.Route{name:"plant",items:[e.Response.Hold(e.Contact{contact:"sole",action:"plant"})]};
    let lift=e.Route{name:"lift",items:[e.Response.Hold(e.Contact{contact:"sole",action:"release"})]};
    return g.create([g.asset(motion.source(clip))],[layer],[],[plant,lift]);
}
fn verify(actor:play.Rig,holds:p.Plan,start:g.Graph)->Result<Bool,String> {
    let a=p.update(actor,start,holds,0f64,[])?;
    let b=p.update(a.frame.rig,a.graph,holds,1f64,[])?;
    let foot=live.posed(a.frame.draw.display);
    let free=live.posed(b.frame.draw.display);
    return Ok(a.frame.play.passed==["plant"]&&b.frame.play.passed==["lift"]&&b.contacts==[]&&
        foot.at_or(0,0.0)==1.0&&foot.at_or(1,0.0)==2.0&&foot.at_or(18,0.0)==1.0&&free.at_or(0,9.0)==0.0&&free.at_or(17,0.0)==1.0);
}
fn walk()->Result<Bool,String> {
    let actor=rig()?;
    let holds=plan(actor)?;
    let start=graph()?;
    return verify(actor,holds,start);
}
fn test_graph_skin()->Bool {return walk()==Ok(true);}

fn socketRig()->Result<play.Rig,String> {
    let world=d.World{frames:[],rows:[],data:[
        0.0,0.0,0.0,1.0,1.0,0.0,0.0,2.0,1.0,0.0,1.0,0.0,0.0,0.0,0.0,0.0,
        0.0,3.0,0.0,1.0,1.0,0.0,0.0,2.0,1.0,0.0,1.0,0.0,0.0,0.0,0.0,0.0]};
    let owner=play.part(world,[0],skin.slices(1),2,Some(r.zero()),None)?;
    let foot=play.part(world,[1],skin.slices(1),0,Some(r.point(0f64,3f64,0f64)),None)?;
    return play.create(world,[owner,foot],false);
}
fn socket()->Result<Bool,String> {
    let actor=socketRig()?;
    let up=r.point(0f64,1f64,0f64);
    let slot=p.Socket{owner:Some(0),point:up,axes:contacts.socket(up,r.zero(),false)};
    let h=p.Hold{..p.hold("sole",1,r.scale(up,3f64),r.zero(),2f64),socket:Some(slot),alignment:1f64};
    let holds=p.create(actor,2f64,1f64,[h])?;
    let base=[c.Value{part:0,channel:"pos",v:[3f64,0f64,0f64]},c.Value{part:0,channel:"rot",v:[0f64,0f64,90f64]}];
    let solved=p.apply(holds,actor,base,0.5f64,None)?;
    return Ok(solved.contacts.map(fn(v)=>m.dist(v.position,r.point(2f64,0f64,0f64))<1e-8f64)==[true]&&
        solved.contacts.map(fn(v)=>v.normalMiss)==[Some(0f64)]&&
        p.create(actor,2f64,1f64,[p.Hold{..h,part:0}])==Err("Invalid contact or reach support"));
}
fn test_moving_socket()->Bool {return socket()==Ok(true);}
