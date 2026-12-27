module Studio.LiveTest;
import "../src/geometry_live_surface.ink" as l;
import "../src/rig.ink" as r;
fn spec()->l.Spec {return l.Spec{min:r.point(-1f64,-1f64,-1f64),max:r.point(1f64,1f64,1f64),cell:1f64,capacity:8};}
fn ball()->l.Brush {return l.dab(r.zero(),r.point(0.5f64,0.5f64,0.5f64),0.09f64);}
fn test_ball()->Bool {
    return l.liveSurfaceNet(spec()).fold(fn(g)=>l.update(g,[ball()]).fold(fn(p)=>p.count==8&&p.written==36,fn(e)=>false),fn(e)=>false);
}

fn near(a:f64,b:f64)->Bool {return a-b<1e-6f64&&b-a<1e-6f64;}
fn at(p:l.Packet,i:u32)->f64 {return f64_from_f32(p.vertices.at_or(i,f32_from_f64(9f64)));}
fn shape(p:l.Packet)->Bool {
    let first:List<u32>=[3,1,0,3,0,2];
    var ok:Bool=true;
    for i in 0..6 {ok=ok&&p.indices.at_or(i,9)==first.at_or(i,8);}
    return ok&&near(at(p,0),-1f64/6f64)&&near(at(p,3),-1f64/sqrt(3f64))
        &&near(at(p,42),1f64/6f64)&&near(at(p,47),1f64/sqrt(3f64));
}
fn test_normals_and_winding()->Bool {
    return l.liveSurfaceNet(spec()).fold(fn(g)=>l.update(g,[ball()]).fold(fn(p)=>shape(p),fn(e)=>false),fn(e)=>false);
}
fn test_carve()->Bool {
    let cut=l.carve(r.zero(),r.point(0.25f64,0.25f64,0.25f64),0.09f64);
    return l.liveSurfaceNet(spec()).fold(fn(g)=>l.update(g,[ball(),cut]).fold(fn(p)=>p.count==0&&p.written==0,fn(e)=>false),fn(e)=>false);
}
fn test_capacity()->Bool {
    let small=l.Spec{..spec(),capacity:7};
    return l.liveSurfaceNet(small).fold(fn(g)=>l.update(g,[ball()]).fold(fn(p)=>false,fn(e)=>true),fn(e)=>false);
}
fn packet(s:l.Stream,i:u32)->l.Packet {return s.packets.at_or(i,l.emptyPacket());}
fn frames(s:l.Stream)->Bool {
    let a=l.submit(s,[[ball()],[ball()]]);
    let b=l.submit(a,[]);
    let ready=l.complete(b,l.evaluate(b));
    let moved=l.Brush{..ball(),p:r.point(1f64,0f64,0f64)};
    let c=l.submit(ready,[[moved]]);
    let next=l.complete(c,l.evaluate(c));
    let dead=l.submit(l.dispose(next),[[ball()]]);
    return a.busy&&!a.ready&&ready.ready&&shape(packet(ready,1))&&next.ready&&!next.busy
        &&packet(next,1).written==0&&near(at(packet(next,0),0),5f64/6f64)&&!dead.active&&!dead.busy;
}
fn test_stream()->Bool {
    return l.surfaceStream([spec(),spec()]).fold(fn(s)=>frames(s),fn(e)=>false);
}
fn test_rebirth_grids()->Bool {
    let hand=l.Spec{min:r.point(-2.18f64,-0.68f64,-1.97f64),max:r.point(2.38f64,4.03f64,3.51f64),cell:0.045f64,capacity:24300};
    let blot=l.Spec{min:r.point(-1.13f64,-1.22f64,-1.03f64),max:r.point(1.15f64,1.55f64,1.07f64),cell:0.051f64,capacity:4750};
    let well=l.Spec{min:r.point(-2.06f64,-0.59f64,-2.06f64),max:r.point(2.06f64,3.44f64,2.06f64),cell:0.056f64,capacity:32768};
    return l.liveSurfaceNet(hand).fold(fn(g)=>g.nx==105&&g.ny==108&&g.nz==125,fn(e)=>false)
        &&l.liveSurfaceNet(blot).fold(fn(g)=>g.nx==48&&g.ny==58&&g.nz==45,fn(e)=>false)
        &&l.liveSurfaceNet(well).fold(fn(g)=>g.nx==77&&g.ny==75&&g.nz==77,fn(e)=>false);
}

// A well finger at its original 0.056 spacing and lattice phase, cropped
// outside the brush support. Only three adjacent Y samples are negative.
fn test_well_finger()->Bool {
    let p=r.point(0.012f64,-0.03f64,0.012f64);
    let radius=r.point(0.04f64,0.059f64,0.04f64);
    let finger=l.dab(p,radius,0.066f64);
    let extent=r.point(0.336f64,0.336f64,0.336f64);
    let well=l.Spec{min:r.sub(p,extent),max:r.add(p,extent),cell:0.056f64,capacity:32768};
    return l.liveSurfaceNet(well).fold(fn(g)=>l.update(g,[finger]).fold(fn(v)=>
        v.count==16&&v.written==84&&length(v.vertices)==96,fn(e)=>false),fn(e)=>false);
}
fn test_smooth_and_recorded()->Bool {
    let b=ball();
    let c=l.recordBrush(b);
    let stroke=l.Stroke{c:r.zero(),a:r.zero(),small:0.5f64,band:1f64,cut:false,k:0.09f64};
    let d=l.blend(stroke,f32_from_f64(-0.5f64),0f64,0f64);
    return near(f64_from_f32(d),-0.5225f64)&&c.k==0.09000000357627869f64;
}
