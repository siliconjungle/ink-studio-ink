module Studio.RenderFramePacing;
import "portlens_pacing.ink" as pacing;
import "js_number.ink" as n;
import "js_math.ink" as m;

// One controller per independent animation-frame clock. Levels are pixel
// counts, not dimensions. Changing viewport size does not reset the clock.
record Controller {levels:List<f64>,clock:pacing.State,}
pub fn create()->Controller {
    return Controller{levels:[1296000f64,991440f64,756000f64,576000f64],clock:pacing.initial()};
}
pub fn createWith(levels:List<f64>)->Result<Controller,String> {
    let error="Pixel budgets must be positive integers, highest first";
    if length(levels)==0 {return Err(error);}
    var limit:f64=9007199254740992f64;
    var valid:Bool=true;
    for v in levels {
        valid=valid && is_finite(v) && v>=1f64 && v<limit && floor(v)==v;
        limit=v;
    }
    if !valid {return Err(error);}
    return Ok(Controller{levels:levels,clock:pacing.initial()});
}
pub fn pixels(c:Controller)->f64 {return c.levels.at_or(c.clock.quality.level,0f64);}
pub fn sample(c:Controller,now:f64,playing:Bool)->Controller {
    return Controller{..c,clock:pacing.sample(c.clock,now,playing,length(c.levels))};
}
// Explicit recreation with the same ladder, distinct from sample(..., false).
pub fn reset(c:Controller)->Controller {return Controller{..c,clock:pacing.initial()};}

record Frame {width:f64,height:f64,pixelSize:f64,}
// Slate layout's adaptive cast-detail branch. The caller supplies one
// panel's CSS dimensions and the number of panels sharing the budget.
pub fn fit(c:Controller,width:f64,height:f64,ratio:f64,panels:u32)->Option<Frame> {
    return fitPixels(pixels(c),width,height,ratio,panels);
}
fn fitPixels(budget:f64,width:f64,height:f64,ratio:f64,panels:u32)->Option<Frame> {
    if panels==0 || !(width>0f64 && height>0f64) || !is_finite(width*height) {return None;}
    let area=budget/f64_from_u32(panels);
    let k=m.min(if ratio>0f64 {ratio} else {1f64},sqrt(area/(width*height)));
    return Some(Frame{width:n.round(width*k),height:n.round(height*k),pixelSize:1f64/k});
}

// Two RAF clocks share one viewport. A sandbox may remain interactive
// while the host story is paused. Only the sandbox HUD knows about offers.
record Clocks {world:Controller,play:Controller,}
record Activity {
    automatic:Bool,castDetail:Bool,fixedArt:Bool,raw:Bool,debug:Bool,crystal:Bool,hidden:Bool,
    editing:Bool,playing:Bool,nativePlay:Bool,running:Bool,hud:Bool,offer:Bool,
}
record Split {columns:u32,rows:u32,panels:u32,}
pub fn sampleViews(c:Clocks,now:f64,a:Activity)->Clocks {
    let adaptive=a.automatic && a.castDetail && !a.fixedArt && !a.raw && !a.debug && !a.crystal && !a.hidden;
    let control=if a.nativePlay {a.running} else {a.hud && !a.offer};
    return Clocks{world:sample(c.world,now,adaptive && !a.editing && a.running),
        play:sample(c.play,now,adaptive && a.playing && control)};
}
fn viewPixels(c:Clocks,a:Activity)->f64 {
    if a.raw {return 2200000f64;}
    if !a.automatic || a.debug || (!a.playing && a.editing) {return 1296000f64;}
    return if a.playing {pixels(c.play)} else {pixels(c.world)};
}
// None delegates fixed-art and pixel-grid layouts to their own policies.
// A partial last row shares the budget by live view count, not grid area.
pub fn castFrame(c:Clocks,a:Activity,width:f64,height:f64,ratio:f64,framed:Bool,split:Option<Split>)->Option<Frame> {
    if a.fixedArt || (!a.raw && !a.castDetail) {return None;}
    let w=m.max(1f64,width);
    let h=m.max(1f64,height);
    let budget=viewPixels(c,a);
    if split!=None {
        let grid=split.fold(fn(v)=>v,fn(u)=>Split{columns:0,rows:0,panels:0});
        if grid.columns==0 || grid.rows==0 {return None;}
        return fitPixels(budget,w/f64_from_u32(grid.columns),h/f64_from_u32(grid.rows),ratio,grid.panels);
    }
    if framed {
        let units=m.min(w/16f64,h/9f64);
        return fitPixels(budget,16f64*units,9f64*units,ratio,1);
    }
    return fitPixels(budget,m.max(2f64,w),m.max(2f64,h),ratio,1);
}
