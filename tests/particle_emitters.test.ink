module Studio.ParticleEmitterTests;
import "../src/particle_stage.ink" as ps;
import "../src/particle_emitters.ink" as fx;
import "../src/geometry_math.ink" as math;
import "../src/rig.ink" as r;
import "../src/splat_builder.ink" as b;

// k7-particles.js with K.seed(123) before each event.
fn pool()->Result<ps.Stage,String> {
    let s=ps.create(b.makeBuilder(1,[0,0xffffff]),4)?;
    return Ok(ps.Stage{..s,seed:123});
}
fn origin()->r.Point {return r.point(1f64,2f64,3f64);}
fn first(s:ps.Stage)->ps.Emission {return s.slots.at_or(0,ps.empty()).e;}
fn close(a:f64,c:f64)->Bool {return math.abs(a-c)<1e-10f64;}
fn compare(s:ps.Stage)->Bool {
    let a=fx.dust(s,origin(),1,[1],0f64);
    let d=first(a);
    let sparks=fx.sparks(s,origin(),1,[1],None,0f64);
    let hot=first(sparks);
    let chip=first(fx.chips(s,origin(),1,[1],r.zero(),0f64));
    return close(d.p.x,1.1997852282897419f64)&&close(d.v.y,0.5425278367009014f64)&&close(d.size,0.08654436415527016f64)&&
        math.rnd(a.seed).state==1875546790 && math.rnd(sparks.seed).state==1628673942 &&
        close(hot.v.x,2.039843064873373f64)&&close(hot.v.y,6.123066115756702f64)&&hot.bounce==0.3f64&&
        close(chip.v.y,3.73942795309718f64)&&close(chip.life,1.326254178676754f64)&&chip.grav==16f64;
}
fn test_dust_sparks_chips_seed_and_velocity()->Bool {return pool().fold(fn(s)=>compare(s),fn(e)=>false);}
fn air(s:ps.Stage)->Bool {
    let a=first(fx.embers(s,origin(),1,[1]));
    let c=first(fx.smoke(s,origin(),1,[1]));
    let rays=fx.ring(s,origin(),2f64,[1],0,0f64);
    let ring=fx.ring(s,origin(),2f64,[1],3,0f64);
    return close(a.p.y,2.2178337483201176f64)&&close(a.life,2.8103678880259393f64)&&a.grav== -0.6f64&&
        close(c.size,0.1503364161774516f64)&&close(c.v.y,0.7935952886007727f64)&&c.drag==0.6f64&&
        rays.issued==40&&rays.cursor==0&&rays.seed==s.seed&&ring.cursor==3&&first(ring).v==r.point(4f64,0f64,0f64);
}
fn test_rising_embers_smoke_and_ring_wrap()->Bool {return pool().fold(fn(s)=>air(s),fn(e)=>false);}
fn lightning(s:ps.Stage)->Bool {
    let q=fx.bolt(s,origin(),r.point(1f64,2f64,4f64),[1],None);
    let e=first(q);
    let last=q.slots.at_or(3,ps.empty()).e;
    let end=math.mad(last.p,last.axis.fold(fn(x)=>x,fn(u)=>r.zero()),last.span/1.1f64);
    return q.issued==4&&math.rnd(q.seed).state==1003884751&&e.fixed&&close(e.span,0.22398216815970307f64)&&
        close(e.p.x,0.8780819459519615f64)&&close(e.p.z,3.1223581913305374f64)&&math.dist(end,r.point(1f64,2f64,4f64))<1e-10f64;
}
fn test_jagged_bolt_stops_at_destination()->Bool {return pool().fold(fn(s)=>lightning(s),fn(e)=>false);}
fn still(s:ps.Stage)->Bool {
    let firstPuff=fx.smoke(s,origin(),1,[1]);
    let a=ps.step(firstPuff,0.2f64,1f64,fn(p,t)=>None,fn(x,z)=> -1e9f64);
    let c=ps.step(firstPuff,0.2f64,1f64,fn(p,t)=>Some(r.zero()),fn(x,z)=> -1e9f64);
    let v=(first(firstPuff).v.y+0.08f64)*0.88f64;
    return close(first(a).v.y,v)&&close(first(c).v.y,v*0.28f64)&&
        close(first(a).p.y,first(firstPuff).p.y+0.2f64*v);
}
fn test_direct_update_distinguishes_absent_and_zero_flow()->Bool {return pool().fold(fn(s)=>still(s),fn(e)=>false);}
