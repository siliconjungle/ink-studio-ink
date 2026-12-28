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

fn rejectSecond(span:plan.Span)->Option<String> {
    if span.start==5 {return Some("lost");}
    return None;
}
fn test_interrupted_run_and_fractional_css()->Bool {
    let a=plan.submitRows([1,0,1,0,0,1,1,0,1],1,rejectSecond);
    let b=plan.submitRows(a.rows,1,fn(run)=>None);
    return a.error==Some("lost") && a.completed==[plan.Span{start:0,end:3}] &&
        a.rows==[0,0,0,0,0,1,1,0,1] && b.completed==[plan.Span{start:5,end:9}] && b.error==None &&
        b.rows==[0,0,0,0,0,0,0,0,0] && plan.artScaleCss(1920.5f64,1080f64,1f64,Some(518400f64),18f64)==Ok(3f64);
}
fn test_column_major_product()->Bool {
    let proj:List<f32>=[1.17,0.0,0.0,0.0,0.0,1.6,0.0,0.0,0.0,0.0,-1.2,-1.0,0.0,0.0,-0.3,0.0];
    let view:List<f32>=[0.7,0.0,0.2,0.0,0.0,1.0,0.0,0.0,0.3,0.0,-0.7,0.0,0.21,-0.17,-2.0,1.0];
    return plan.cameraClip(proj,view)==Ok([0.8189999461174011f64,0f64,-0.24000000953674316f64,-0.20000000298023224f64,
        0f64,1.600000023841858f64,0f64,0f64,0.35100001096725464f64,0f64,0.8400000333786011f64,0.699999988079071f64,
        0.24569998681545258f64,-0.2720000147819519f64,2.1000001430511475f64,2f64]);
}
fn test_retained_output()->Bool {
    let clip=[1f64,0f64,0f64,0f64,0f64,1f64,0f64,0f64,0f64,0f64,1f64,0f64,0f64,0f64,0f64,1f64];
    let data=cloud().map(fn(v)=>f32_from_f64(v));
    let packed=plan.staticGroupsPacked(data,11,[plan.Span{start:9,end:10}],2).fold(fn(v)=>v,fn(e)=>[]);
    return plan.visibleInto(packed,clip,[0,0,0,0,0,0,0,0,19],1f64,1.025f64,0.35f64)==
        Ok(plan.Selection{indices:[2,3,4,5,6,7,8,9,19],count:8});
}
fn test_shared_pose_and_split_view_directory()->Bool {
    let rows:List<u32>=[20,21,22,23,24,25,26,27];
    let groups=[plan.ViewGroup{offset:0,blocks:2,mask:5},plan.ViewGroup{offset:4,blocks:1,mask:8}];
    let packet=plan.packedViews(rows,groups,13);
    return packet==Some([5,10,20,21,22,23,24,25,26,27,32+34*65536,36+38*65536,99]) &&
        plan.packedViews(rows,groups,12)==None &&
        plan.packedViews(rows,[plan.ViewGroup{offset:0,blocks:5,mask:3}],99)==None;
}
fn test_full_split_group_limit()->Bool {
    // 126 two-part groups plus a three-part group, all drawn to four
    // eyes, reach the 255-block limit of the current hedge header.
    let poses:Buffer<u32>=buffer_fill(1016,7);
    let blank:Buffer<u32>=buffer_fill(127,0);
    let groups=blank.freeze().map_indexed(fn(i)=>fn(v)=>plan.ViewGroup{offset:i*8,blocks:choose(i==126,3,2),mask:15});
    let words=plan.packedViews(poses.freeze(),groups,2048).fold(fn(v)=>v,fn(u)=>[]);
    return length(words)==1528 && words.take(2)==[1020,1018] &&
        words.at_or(1018,0)==32+33*65536 && words.at_or(1527,0)==16170+16171*65536;
}
fn test_three_poses_visible_in_second_eye()->Bool {
    let poses:Buffer<u32>=buffer_fill(24,0);
    let groups=[plan.ViewGroup{offset:0,blocks:3,mask:2},plan.ViewGroup{offset:8,blocks:3,mask:2},
        plan.ViewGroup{offset:16,blocks:3,mask:2}];
    let words=plan.packedViews(poses.freeze(),groups,2048).fold(fn(v)=>v,fn(u)=>[]);
    return words.take(2)==[9,26] && length(words)==31 &&
        words.drop(26)==[33+37*65536,41+161*65536,165+169*65536,289+293*65536,297];
}
