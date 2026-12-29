module Studio.PaletteReviewTests;
import "../src/portcolor_palette_review.ink" as p;
import "../src/portcolor_palette_colors.ink" as c;

fn test_reversals_gaps_and_collapses()->Bool {
    let stops=c.palette([0x151925,0x333640,0x292c39,0xe2cdb6]);
    let resolved:List<Option<List<f64>>>=[None,Some(c.rgb(0x303030)),Some(c.rgb(0x303030)),Some(c.rgb(0xe2cdb6))];
    let report=p.reviewRamp(p.Definition{..p.settings(stops),resolved:Some(resolved)});
    let flags=report.map(fn(r)=>r.flags).fold(fn(v)=>v,fn(e)=>[]);
    let reversals=flags.filter(fn(f)=>f.kind=="reversal").map(fn(f)=>f.indices);
    let gaps=flags.filter(fn(f)=>f.kind=="missing-midtones").map(fn(f)=>f.indices);
    let uneven=flags.filter(fn(f)=>f.kind=="uneven-step").map(fn(f)=>f.indices);
    let collapse=flags.filter(fn(f)=>f.kind=="resolved-collapse");
    return reversals==[[1,2]] && gaps==[[1,3]] && uneven==[[0,1],[2,3]] &&
        report.map(fn(r)=>r.direction)==Ok("ascending") && collapse.map(fn(f)=>f.color)==[Some("#303030")] &&
        collapse.map(fn(f)=>f.authoredDuplicate)==[Some(false)] &&
        report.map(fn(r)=>r.steps.filter(fn(s)=>s.indices==[1,2]).map(fn(s)=>s.resolvedDelta))==Ok([Some(0f64)]) &&
        report.map(fn(r)=>r.stops.filter(fn(s)=>s.index==0).map(fn(s)=>s.resolvedLightness))==Ok([None]);
}
fn test_positioned_descending_and_duplicate_stops()->Bool {
    let d=p.settings(c.palette([0x999999,0x777777,0x555555,0x1a1a1a]));
    let positions=[0f64,0.2444090458943338f64,0.5017988274670963f64,1f64];
    let report=p.reviewRamp(p.Definition{..d,positions:Some(positions),thresholds:p.Thresholds{..d.thresholds,maxGap:1f64}});
    let gray:Option<List<f64>>=Some(c.rgb(0x222222));
    let flat=p.reviewRamp(p.Definition{..p.settings(c.palette([0x333333,0x333333])),resolved:Some([gray,gray])});
    return report.map(fn(r)=>r.direction)==Ok("descending") && report.map(fn(r)=>r.flags)==Ok([]) &&
        report.map(fn(r)=>r.steps.filter(fn(s)=>s.deviation>=1e-12f64))==Ok([]) &&
        flat.map(fn(r)=>r.direction)==Ok("flat") &&
        flat.map(fn(r)=>r.flags.map(fn(f)=>f.kind))==Ok(["duplicate-stop","resolved-collapse"]) &&
        flat.map(fn(r)=>r.flags.map(fn(f)=>f.authoredDuplicate))==Ok([None,Some(true)]);
}
fn test_direction_fallback_to_departure_and_explicit_override()->Bool {
    let d=p.settings(c.palette([0x777777,0x111111,0x777777]));
    let auto=p.reviewRamp(d);
    let forced=p.reviewRamp(p.Definition{..d,direction:"ascending"});
    let one=p.reviewRamp(p.settings(c.palette([0])));
    return auto.map(fn(r)=>r.direction)==Ok("descending") &&
        auto.map(fn(r)=>r.flags.filter(fn(f)=>f.kind=="reversal").map(fn(f)=>f.indices))==Ok([[1,2]]) &&
        forced.map(fn(r)=>r.flags.filter(fn(f)=>f.kind=="reversal").map(fn(f)=>f.indices))==Ok([[0,1]]) &&
        one.map(fn(r)=>r.direction)==Ok("flat") && one.map(fn(r)=>r.steps)==Ok([]) &&
        c.order([0.5f64,0.5000000000000001f64,0f64,0.5f64,0f64])==[2,4,0,3,1];
}
fn test_position_resolution_and_threshold_guards()->Bool {
    let d=p.settings(c.palette([0,1]));
    let issue="Use 1–256 ramp stops, a valid direction, and thresholds in [0, 1]";
    return p.reviewRamp(p.Definition{..d,positions:Some([0.5f64,0.5f64])})==Err("Ramp positions must increase in [0, 1] with one position per stop") &&
        p.reviewRamp(p.Definition{..d,resolved:Some([None])})==Err("Supply one resolved color or null per ramp stop") &&
        p.reviewRamp(p.Definition{..d,thresholds:p.Thresholds{..d.thresholds,maxGap:1.1f64}})==Err(issue) &&
        p.reviewRamp(p.settings([]))==Err(issue) && p.reviewRamp(p.Definition{..d,direction:"flat"})==Err(issue) &&
        p.reviewRamp(p.settings([[0f64,0f64,2f64]]))==Err("Ramp review stops need finite RGB colors");
}
