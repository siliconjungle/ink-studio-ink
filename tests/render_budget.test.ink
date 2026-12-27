module Test.RenderBudget;

import "../src/render_budget.ink" as plan;

// Original FrameBudget at ee23e527e767bd90a47edc8a817c6774dbfd7a83.
// The last splat belongs to a short group. Group four moves in the shader
// and group five contains a single authored mutable slot.
fn point(x:f64,y:f64,tag:f64)->List<f64> {
    return [x,y,0f64,0f64,0f64,0f64,0f64,0f64,0f64,0f64,0f64,tag,0f64,0f64,0f64,0f64];
}
fn cloud()->List<f64> {
    let near=point(-4f64,1f64,1f64).concat(point(-3f64,0f64,0f64)).concat(point(0.43f64,0f64,0f64)).concat(point(0.84f64,0f64,0f64));
    let wide=[2f64,0f64,0f64,0f64,0.09f64,0f64,0f64,0f64,0.04f64,0f64,0.01f64,7f64,0f64,0f64,0f64,0f64];
    let flag=[2.15f64,0f64,0f64,0f64,0.01f64,0f64,0f64,0f64,0.01f64,0f64,0.01f64,20f64,0f64,0f64,0f64,0f64];
    let moving=point(-7f64,0f64,2f64).concat(point(0f64,-6f64,0f64));
    let far=point(5f64,0f64,0f64);
    return near.concat(wide).concat(flag).concat(moving).concat(far).concat(far).concat(point(2.5f64,0f64,0f64));
}
fn groups()->List<plan.Group> {
    return plan.staticGroups(cloud(),11,[plan.Span{start:9,end:10}],2).fold(fn(v)=>v,fn(reason)=>[]);
}
fn visible(x:f64,scale:f64)->List<u32> {
    let matrix=[1f64,0f64,0f64,0f64,0f64,1f64,0f64,0f64,0f64,0f64,1f64,0f64,x,0f64,0f64,1f64];
    return plan.visibleIndices(groups(),matrix,scale,1.025f64,0.35f64).fold(fn(v)=>v,fn(reason)=>[]);
}
fn test_side_planes_preserve_ids_and_mobile_groups()->Bool {
    return length(groups())==6 && visible(0f64,1f64)==[2,3,4,5,6,7,8,9] && visible(0f64,0.5f64)==[2,3,6,7,8,9];
}
fn test_camera_translation_and_last_group()->Bool {
    return visible(-2f64,1f64)==[2,3,4,5,6,7,8,9,10] && visible(1.7f64,1f64)==[0,1,6,7,8,9];
}
fn test_input_checks()->Bool {
    return plan.staticGroups([],0,[],0).fold(fn(v)=>false,fn(reason)=>true) &&
        plan.staticGroups(cloud(),12,[],128).fold(fn(v)=>false,fn(reason)=>true) &&
        plan.staticGroups([],0,[],128).fold(fn(v)=>length(v)==0,fn(reason)=>false) &&
        plan.visibleIndices([],[],1f64,1f64,0f64).fold(fn(v)=>false,fn(reason)=>true);
}
fn test_scale_and_cap()->Bool {
    return plan.artScale(1920,1080,1f64,Some(518400f64),18f64)==Ok(2f64) &&
        plan.artScale(1921,1080,1f64,Some(518400f64),18f64)==Ok(3f64) &&
        plan.artScale(3840,2160,2f64,Some(1f64),18f64)==Ok(18f64) &&
        plan.artScale(320,200,24f64,None,18f64)==Ok(24f64) &&
        plan.artScale(320,200,1f64,Some(0f64),18f64).fold(fn(v)=>false,fn(reason)=>true);
}
fn test_only_acknowledged_rows_clear()->Bool {
    let rows:List<u32>=[0,1,0,1,1,0,0,3,0,2,0];
    let first=plan.Span{start:1,end:5};
    let retry=plan.Span{start:7,end:10};
    let pending=plan.uploaded(rows,first);
    return plan.uploadRows(rows,1)==[first,retry] && plan.uploadRows(pending,1)==[retry] &&
        plan.uploadRows(plan.uploaded(pending,retry),1)==[] && length(plan.uploadRows(rows,0))==4;
}
