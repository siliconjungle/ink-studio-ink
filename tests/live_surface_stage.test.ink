module Studio.LiveSurfaceStageTest;
import "../src/live_surface_stage.ink" as st;
import "../src/geometry_live_surface.ink" as l;
import "../src/rig.ink" as r;

fn spec()->l.Spec {
    return l.Spec{min:r.point(-1f64,-1f64,-1f64),max:r.point(1f64,1f64,1f64),cell:1f64,capacity:8};
}
fn scene(i:u32)->st.Scene {
    let walk=st.Pose{..st.idle(),origin:r.point(f64_from_u32(i),0f64,0f64),height:1f64,biting:i==6||i==7};
    let p=if i==3||i==4 {st.flight(r.point(f64_from_u32(i),2f64,5f64),0.7f64,0.6f64,0.8f64,2f64)} else {walk};
    return st.Scene{site:1,revision:i,visible:true,actors:[p]};
}
fn skin(x:f64,eye:u32)->st.Skin {
    let ball=l.dab(r.point(x,0f64,0f64),r.point(0.5f64,0.5f64,0.5f64),0.125f64);
    return st.Skin{..st.emptySkin(),tape:[ball],eyes:[f32_from_f64(f64_from_u32(eye))],glances:[f32_from_f64(x)]};
}
fn face(i:u32)->st.Skin {
    if i==6||i==7 {
        return st.Skin{..st.emptySkin(),teeth:l.Packet{vertices:buffer_fill(30,f32_from_f64(1f64)).freeze(),indices:[0,1,2,0,2,3,0,3,1,1,3,2,99,99,99],count:4,written:12}};
    }
    return skin(0f64,i);
}
fn done(s:st.Stage)->st.Stage {return st.finish(s,l.evaluate(s.stream));}
fn view(s:st.Stage,q:st.Scene,a:st.Skin)->st.Frame {
    return st.present(s,q,fn(i)=>a).fold(fn(f)=>f,fn(e)=>st.Frame{next:s,uploads:[],draws:[]});
}
fn expected(q:st.Draw,i:u32)->Bool {
    if i==7 {return q.mode==3&&q.written==12&&q.origin.x==7f64&&q.height==1f64;}
    let ok=q.mode==1&&q.written==36&&f64_from_f32(q.eyes.at_or(0,f32_from_f64(0f64)))==f64_from_u32(i-1);
    if i==2 {return ok&&q.origin.x==2f64;}
    return ok&&q.origin.x==4.2f64&&q.origin.y==2f64&&q.origin.z==6.6f64&&q.yaw==0.7f64&&q.height==1f64;
}
// e1d8ce650ac93bf3b952ac1a9534eec9da2aa4fc render/inkling.js
// refresh + drawElements probe. A completed packet before each new
// revision. Walk follows current X, flight follows capture, bite hides body.
fn sequence(stream:l.Stream)->Bool {
    var s:st.Stage=st.stage(stream);
    var ok:Bool=true;
    for i in 1..9 {
        let f=view(s,scene(i),face(i));
        let visible=i==2||i==4||i==7;
        ok=ok&&length(f.draws)==(if visible {1} else {0})&&length(f.uploads)==(if i==1 {0} else {1});
        for q in f.draws {ok=ok&&expected(q,i);}
        if i==7 {
            for u in f.uploads {
                ok=ok&&length(u.snapshot.teeth.vertices)==24&&length(u.snapshot.teeth.indices)==12;
            }
        }
        s=done(f.next);
    }
    return ok;
}
fn test_walk_launch_bite()->Bool {
    return l.surfaceStream([spec()]).fold(fn(w)=>sequence(w),fn(e)=>false);
}

// The second camera sees the same front. A busy refresh may not consume
// a revision, and switching away then back must discard the old response.
fn switching(w:l.Stream)->Bool {
    let a=view(st.stage(w),scene(1),face(1));
    let busy=view(a.next,scene(2),face(2));
    let b=view(done(busy.next),scene(2),face(2));
    let mirror=view(done(b.next),scene(2),st.emptySkin());
    let c=view(mirror.next,scene(5),face(5));
    let hidden=view(c.next,st.Scene{..scene(5),site:2,visible:false},face(5));
    let back=view(done(hidden.next),scene(5),skin(1f64,9));
    let d=view(done(back.next),scene(8),face(8));
    return busy.next.stream.busy&&length(busy.draws)==0&&length(b.draws)==1&&
        mirror.next.stream.ready&&mirror.draws==b.draws&&length(mirror.uploads)==0&&
        length(c.draws)==1&&length(hidden.next.front)==0&&length(back.draws)==0&&
        back.next.stream.busy&&length(d.draws)==1&&d.draws.map(fn(q)=>q.eyes)==[[f32_from_f64(9f64)]]&&
        d.uploads.map(fn(u)=>f64_from_f32(u.body.vertices.at_or(0,f32_from_f64(0f64)))>0.83f64)==[true];
}
fn test_site_change_in_flight()->Bool {
    return l.surfaceStream([spec()]).fold(fn(w)=>switching(w),fn(e)=>false);
}

// kit/live-surface-net.js. Rounding the centre to Float32 makes both
// samples exactly zero (outside), while direct sculpt retains one inside.
fn boundary(w:l.Stream)->Bool {
    let b=skin(0.499999999f64,1);
    let a=view(st.stage(w),scene(1),b);
    let worker=view(done(a.next),scene(2),face(2));
    let failed=st.finish(a.next,Err("worker unavailable"));
    let direct=view(failed,scene(2),b);
    return length(worker.uploads)==1&&length(worker.draws)==0&&worker.uploads.map(fn(u)=>u.body.written)==[0]&&
        !failed.stream.active&&length(direct.draws)==1&&direct.draws.map(fn(q)=>q.written)==[36]&&
        direct.uploads.map(fn(u)=>f64_from_f32(u.body.vertices.at_or(5,f32_from_f64(0f64)))== -0.4255075454711914f64)==[true];
}
fn test_worker_fallback()->Bool {
    return l.surfaceStream([spec()]).fold(fn(w)=>boundary(w),fn(e)=>false);
}

fn slots(w:l.Stream)->Bool {
    let low=st.Pose{..st.idle(),height:0.052f64};
    let high=st.Pose{..st.idle(),height:0.05201f64};
    let q=st.Scene{..scene(1),actors:[low,high,low,high]};
    let a=view(st.stage(w),q,face(1));
    let b=view(done(a.next),st.Scene{..q,revision:2,actors:[high,high,low,low]},face(2));
    let c=view(done(b.next),st.Scene{..q,revision:3,actors:[low,low,low,low]},face(5));
    let d=view(c.next,st.Scene{..q,revision:3,actors:[high,high,high,high]},face(8));
    return b.uploads.map(fn(u)=>u.body.written)==[0,36,0,36]&&b.draws.map(fn(x)=>x.slot)==[1]&&
        length(c.draws)==0&&c.next.stream.ready&&length(c.uploads)==0&&
        d.uploads.map(fn(u)=>u.body.written)==[36,36,0,0]&&d.draws.map(fn(x)=>x.slot)==[0,1];
}
fn test_four_slot_waterline()->Bool {
    return l.surfaceStream([spec(),spec(),spec(),spec()]).fold(fn(w)=>slots(w),fn(e)=>false);
}
