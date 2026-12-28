module Studio.ParticleHitTests;
import "../src/particle_impacts.ink" as p;
import "../src/rig.ink" as r;

// secondary-emission.test.js, ee23e527e767bd90a47edc8a817c6774dbfd7a83
fn water()->p.Receiver {
    return p.Receiver{id:"basin",material:"water",y:0f64,left:-2f64,back:-1f64,right:0f64,front:1f64};
}
fn planes()->List<p.Receiver> {
    let stone=p.Receiver{..water(),id:"paving",material:"stone",left:0f64,right:2f64};
    let ledge=p.Receiver{..stone,id:"ledge",y:1f64,left:-0.5f64,right:0.5f64,back:-0.5f64,front:0.5f64};
    return [water(),stone,ledge];
}
fn shot(id:String,x:f64)->p.Launch {
    let q=p.launch(id,0f64,r.point(x,2f64,0f64),r.point(0f64,-2f64,0f64));
    return p.Launch{..q,radius:0.1f64,gravity:0f64};
}
fn close(a:f64,b:f64)->Bool {return a>b-1e-9f64&&a<b+1e-9f64;}
fn pass(s:p.SurfaceSet,x:f64,z:f64,y:f64,to:f64)->Result<Option<p.Hit>,String> {
    return p.sweep(s,r.point(x,y,z),r.point(x,to,z),0.1f64);
}
fn sweepChecks()->Result<Bool,String> {
    let s=p.receivers(planes())?;
    let h=pass(s,-0.25f64,0f64,3f64,-1f64)?;
    let up=pass(s,1f64,0f64,-0.5f64,3f64)?;
    let edge=pass(s,0.5f64,0f64,1f64,0.1f64)?;
    let far=pass(s,1f64,1f64,1f64,0f64)?;
    let left=pass(s,0f64,-1f64,0.1f64,-1f64)?;
    return Ok(h.fold(fn(a)=>a.receiver=="ledge"&&a.point==r.point(-0.25f64,1f64,0f64)&&close(a.fraction,0.475f64),fn(u)=>false)&&
        up==None&&far==None&&edge.fold(fn(a)=>a.receiver=="paving"&&a.fraction==1f64,fn(u)=>false)&&
        left.fold(fn(a)=>a.receiver=="paving"&&a.fraction==0f64,fn(u)=>false));
}
fn test_first_receiver_bounds_and_endpoint_hits()->Bool {return sweepChecks()==Ok(true);}
fn authored()->Result<Bool,String> {
    let rises=p.Launch{..shot("rises",1f64),point:r.point(1f64,-0.4f64,0f64),velocity:r.point(0f64,4f64,0f64),gravity:8f64};
    let expires=p.Launch{..shot("expires",-1f64),life:0.5f64};
    let s=p.Spec{receivers:planes(),particles:[shot("fall-water",-1f64),shot("under-ledge",0.25f64),shot("outside",3f64),rises,expires]};
    let t=p.compile(s)?;
    return views(t);
}
fn views(t:p.Track)->Result<Bool,String> {
    let at=p.frame(t,0.2f64)?;
    let late=p.frame(t,0.96f64)?;
    let end=p.frame(t,2f64)?;
    let rebuilt=p.compile(p.snapshot(t))?;
    let replay=p.frame(rebuilt,0.2f64)?;
    let first=p.Dot{point:r.point(-1f64,1.6f64,0f64),radius:0.1f64,rgb:[255,231,175],alpha:255};
    return Ok(correct(p.contacts(t))&&t.duration==2f64&&
        length(at)==5&&at.take(1)==[first]&&length(late)==1&&length(end)==0&&at==replay);
}
fn test_authored_flight_times_contacts_and_frames()->Bool {return authored()==Ok(true);}

fn correct(rows:List<p.Contact>)->Bool {
    return rows.map(fn(h)=>h.receiver)==["ledge","paving","basin"]&&
        rows.map(fn(h)=>h.particle)==["under-ledge","rises","fall-water"]&&
        rows.map_indexed(fn(i)=>fn(h)=>close(h.time,[0.45f64,0.8535533905932737f64,0.95f64].at_or(i,0f64)))==[true,true,true]&&
        length(rows.filter(fn(h)=>close(h.speed,2.82842712474619f64)))==1;
}
fn boundaries()->Result<Bool,String> {
    let instant=p.Launch{..shot("touching",0f64),point:r.point(0f64,1f64+0.13f64,0f64),radius:0.13f64};
    let expired=p.Launch{..shot("edge",-1f64),life:0.95f64};
    let next=p.Launch{..shot("next",-1f64),time:2f64};
    let s=p.Spec{receivers:planes(),particles:[instant,expired,shot("z",-1f64),shot("a",-1f64),next]};
    let t=p.compile(s)?;
    let start=p.frame(t,0f64)?;
    let cutoff=p.frame(t,0.95f64)?;
    let rest=p.frame(t,2f64)?;
    return Ok(p.contacts(t).map(fn(q)=>q.particle)==["touching","a","z","next"]&&
        length(start)==3 && length(cutoff)==0 && length(rest)==1 && close(t.duration,2.95f64));
}
fn test_touching_ties_and_half_open_lifetime()->Bool {return boundaries()==Ok(true);}
fn test_invalid_launch_ids_planes_and_ranges()->Bool {
    let a=shot("first",0f64);
    let s=p.Spec{receivers:planes(),particles:[a,a]};
    let bad=p.Launch{..a,time:999999f64};
    return p.receivers([water(),water()]).fold(fn(v)=>false,fn(e)=>true)&&
        p.receivers([p.Receiver{..water(),left:0f64}]).fold(fn(v)=>false,fn(e)=>true)&&
        p.compile(s).fold(fn(v)=>false,fn(e)=>true)&&
        p.compile(p.Spec{..s,particles:[bad]}).fold(fn(v)=>false,fn(e)=>true)&&
        p.compile(p.Spec{..s,particles:[p.Launch{..a,id:"Upper"}]}).fold(fn(v)=>false,fn(e)=>true);
}
fn grazing()->Result<Bool,String> {
    let basin=p.Receiver{..water(),id:"other"};
    let s=p.receivers([water(),basin])?;
    let h=p.sweep(s,r.point(-3f64,1f64,0f64),r.point(1f64,-1f64,0f64),0f64)?;
    let bad=p.sweep(s,r.zero(),r.zero(),101f64);
    return Ok(h.fold(fn(a)=>a.receiver=="basin"&&a.point==r.point(-1f64,0f64,0f64),fn(u)=>false)&&
        bad.fold(fn(v)=>false,fn(e)=>true));
}
fn test_diagonal_sweep_uses_intersection_and_first_tie()->Bool {return grazing()==Ok(true);}

// A fast downward launch retains its small positive time even where
// adding the negative velocity to sqrt(discriminant) would round to zero.
fn nearPlane()->Result<Bool,String> {
    let drop=p.Launch{..shot("near",-1f64),point:r.point(-1f64,0.10000001f64,0f64),
        velocity:r.point(1f64,-1e6f64,-2f64),gravity:9.81f64};
    let tangent=p.Launch{..shot("tangent",-1f64),point:r.point(-1f64,-0.875f64,0f64),
        velocity:r.point(0f64,4f64,0f64),radius:0.125f64,gravity:8f64};
    let track=p.compile(p.Spec{receivers:[water()],particles:[drop,tangent]})?;
    let visible=p.frame(track,0f64)?;
    let found=p.contacts(track).filter(fn(h)=>h.id=="particle-impact/near"&&h.time>0f64&&h.time<1.1e-14f64&&
        h.normal==r.point(0f64,1f64,0f64)&&h.heading==r.point(1f64,0f64,-2f64));
    return Ok(length(found)==1&&length(p.contacts(track))==1&&length(visible)==2);
}
fn test_fast_drop_and_tangent_rejection()->Bool {return nearPlane()==Ok(true);}
