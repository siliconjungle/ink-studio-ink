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
    if panels==0 || !(width>0f64 && height>0f64) || !is_finite(width*height) {return None;}
    let area=pixels(c)/f64_from_u32(panels);
    let k=m.min(if ratio>0f64 {ratio} else {1f64},sqrt(area/(width*height)));
    return Some(Frame{width:n.round(width*k),height:n.round(height*k),pixelSize:1f64/k});
}
