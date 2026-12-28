module Studio.RenderFramePacingTest;
import "../src/render_frame_pacing.ink" as p;

// rendering/frame-pacing.js ee23e527e767bd90a47edc8a817c6774dbfd7a83.
// Each run starts with sample(0,true). Input times are RAF milliseconds.
fn run(c:p.Controller,count:u32,dt:f64)->p.Controller {
    return repeat_until(count,c,fn(v)=>false,fn(i)=>fn(v)=>p.sample(v,v.clock.last+dt,true));
}
fn start()->p.Controller {return p.sample(p.create(),0f64,true);}
fn bad(levels:List<f64>)->Bool {return p.createWith(levels).fold(fn(v)=>false,fn(e)=>e=="Pixel budgets must be positive integers, highest first");}
fn test_validation()->Bool {
    return bad([]) && bad([1f64,1f64]) && bad([0f64]) && bad([2f64,3f64]) && bad([1.5f64]) &&
        bad([9007199254740992f64]) && bad([f64_from_bits(9221120237041090560)]) &&
        p.createWith([9007199254740991f64]).fold(fn(c)=>p.pixels(run(c,100,25f64))==9007199254740991f64,fn(e)=>false);
}
fn test_overload_and_retry()->Bool {
    let a=run(start(),84,25f64);
    let b=run(a,16,25f64);
    let c=run(b,478,16f64);
    let d=run(c,122,16f64);
    let e=run(d,42,25f64);
    let f=run(e,108,25f64);
    let g=run(f,2255,16f64);
    return p.pixels(a)==1296000f64 && p.pixels(run(a,1,25f64))==991440f64 &&
        p.pixels(c)==991440f64 && p.pixels(run(c,1,16f64))==1296000f64 &&
        e.clock.quality.retry==43150f64 && p.pixels(e)==991440f64 &&
        p.pixels(g)==756000f64 && p.pixels(run(g,1,16f64))==991440f64;
}
fn mixed(c:p.Controller,pairs:u32)->p.Controller {
    return repeat_until(pairs,c,fn(v)=>false,fn(i)=>fn(v)=>run(run(v,1,8f64),1,16f64));
}
fn test_screen_change()->Bool {
    let fast=run(start(),120,8f64);
    let a=mixed(fast,8);
    let b=mixed(fast,90);
    let slow=run(b,160,16f64);
    return fast.clock.screen.high && p.pixels(a)==1296000f64 && p.pixels(run(a,1,8f64))==991440f64 &&
        p.pixels(b)==576000f64 && !slow.clock.screen.high && p.pixels(slow)==576000f64;
}
fn test_pause_stall_and_recreate()->Bool {
    let a=run(start(),90,25f64);
    let stalled=run(a,1,201f64);
    let paused=p.sample(a,2300f64,false);
    let resumed=p.sample(paused,2310f64,true);
    return p.pixels(run(stalled,62,25f64))==991440f64 && p.pixels(run(stalled,63,25f64))==756000f64 &&
        p.pixels(paused)==991440f64 && resumed.clock.window.elapsed==0f64 &&
        p.sample(a,a.clock.last,true).clock.window.elapsed==0f64 && p.sample(a,5f64,true).clock.window.frames==0f64 &&
        p.pixels(p.reset(a))==1296000f64;
}
fn test_resize()->Bool {
    let c=p.createWith([40000f64,20000f64]).fold(fn(v)=>v,fn(e)=>p.create());
    let low=run(p.sample(c,0f64,true),85,25f64);
    return p.fit(low,400f64,400f64,2f64,2).fold(fn(v)=>v.width==100f64 && v.height==100f64 && v.pixelSize==4f64,fn(u)=>false) &&
        p.fit(low,50f64,40f64,0f64,1).fold(fn(v)=>v.width==50f64 && v.height==40f64,fn(u)=>false) &&
        p.fit(low,0f64,40f64,1f64,1).fold(fn(v)=>false,fn(u)=>true) && p.pixels(p.reset(low))==40000f64;
}
fn test_exact_stall_boundary()->Bool {
    let a=run(start(),84,25f64);
    return p.pixels(run(a,1,200f64))==991440f64 && p.pixels(run(a,1,201f64))==1296000f64 &&
        p.pixels(run(a,1,0f64))==1296000f64 && p.pixels(run(a,1,-20f64))==1296000f64;
}
fn test_jitter_and_independent_clocks()->Bool {
    let fast=run(start(),120,8f64);
    let jitter=repeat_until(500,fast,fn(v)=>false,fn(i)=>fn(v)=>run(run(v,1,10f64),1,6.7f64));
    return p.pixels(jitter)==1296000f64 && jitter.clock.screen.high && p.pixels(mixed(fast,90))==576000f64;
}

// Slate app.js e1d8ce650ac93bf3b952ac1a9534eec9da2aa4fc, layout and RAF.
fn story()->p.Activity {
    return p.Activity{automatic:true,castDetail:true,fixedArt:false,raw:false,debug:false,crystal:false,hidden:false,
        editing:false,playing:false,nativePlay:false,running:true,hud:false,offer:false};
}
fn cycle(c:p.Clocks,a:p.Activity)->p.Clocks {
    return repeat_until(86,c,fn(v)=>false,fn(i)=>fn(v)=>p.sampleViews(v,f64_from_u32(i)*25f64,a));
}
fn test_playtest_control()->Bool {
    let base=p.Clocks{world:p.create(),play:p.create()};
    let sandbox=p.Activity{..story(),editing:true,playing:true,hud:true,running:false};
    let active=cycle(base,sandbox);
    let native=cycle(base,p.Activity{..sandbox,nativePlay:true});
    let offered=cycle(base,p.Activity{..sandbox,offer:true});
    let hidden=cycle(base,p.Activity{..story(),hidden:true});
    let crystal=cycle(base,p.Activity{..story(),crystal:true});
    return p.pixels(active.world)==1296000f64 && p.pixels(active.play)==991440f64 &&
        p.pixels(native.play)==1296000f64 && p.pixels(offered.play)==1296000f64 &&
        p.pixels(hidden.world)==1296000f64 && p.pixels(crystal.world)==1296000f64;
}
fn test_live_panels_and_framing()->Bool {
    let a=story();
    let clocks=cycle(p.Clocks{world:p.create(),play:p.create()},a);
    let grid:Option<p.Split>=Some(p.Split{columns:2,rows:2,panels:3});
    let play=p.Activity{..a,editing:true,playing:true};
    return p.castFrame(clocks,a,1921f64,1081f64,2f64,true,grid)==Some(p.Frame{width:766f64,height:431f64,pixelSize:1.253354552289517f64}) &&
        p.castFrame(clocks,play,1921f64,1081f64,2f64,true,grid)==Some(p.Frame{width:876f64,height:493f64,pixelSize:1.0962375152378314f64}) &&
        p.castFrame(clocks,p.Activity{..a,raw:true},1921f64,1081f64,2f64,false,grid)==Some(p.Frame{width:1142f64,height:642f64,pixelSize:0.8413870447605603f64}) &&
        p.castFrame(clocks,a,1920f64,1200f64,2f64,true,None)==Some(p.Frame{width:1328f64,height:747f64,pixelSize:1.4462030521243743f64}) &&
        p.castFrame(clocks,p.Activity{..a,fixedArt:true},1920f64,1200f64,2f64,true,None)==None;
}
