module Studio.RenderEdgeTests;

import "../src/edge_antialias.ink" as edge;
import "../src/render_edge_pixels.ink" as pixels;
import "../src/render_grid.ink" as grid;
import "std:render" as render;

// tests/realtime-rendering.test.js at ee23e527e767bd90a47edc8a817c6774dbfd7a83.
// The original driver's draw is a three-vertex triangle on texture unit 3.
// Its two allocations are 640 by 360 and 320 by 180. Repeating either
// request reuses the first completeness status, including a failed one.
fn start()->edge.Resident {
    return edge.retain(edge.create("resolved",3,"vertex","fragment_antialias",[],[]));
}
fn has(t:edge.Target)->Bool {return t.attachment.fold(fn(a)=>true,fn(unit)=>false);}
fn test_invalid_or_repeated_size_does_not_recreate_storage()->Bool {
    let initial=edge.target(start(),0,1,fn(w,h)=>true);
    let first=edge.target(initial.next,640,360,fn(w,h)=>w==640 && h==360);
    let again=edge.target(first.next,640,360,fn(w,h)=>false);
    let bad=edge.target(again.next,320,180,fn(w,h)=>false);
    let same=edge.target(bad.next,320,180,fn(w,h)=>true);
    return !has(initial) && !initial.allocate && has(first) && first.allocate && first.resize &&
        has(again) && !again.resize && !again.allocate && bad.resize && !bad.allocate &&
        !has(bad) && !has(same) && !same.resize && same.next==bad.next;
}
fn test_incomplete_resize_has_no_pass_and_frees_only_the_owned_attachment()->Bool {
    let a=edge.target(start(),640,360,fn(w,h)=>true);
    let b=edge.target(a.next,320,180,fn(w,h)=>false);
    let first=edge.dispose(b.next);
    let again=edge.dispose(first.next);
    let next=edge.target(again.next,320,180,fn(w,h)=>true);
    return first.release==Some(a.next.stage.target) && again.release.fold(fn(v)=>false,fn(unit)=>true) &&
        edge.present(b,1280,720).fold(fn(v)=>false,fn(unit)=>true) &&
        has(next) && next.allocate && next.resize && next.next.stage==a.next.stage;
}
fn test_present_uses_destination_viewport_and_preserves_texture_unit()->Bool {
    let a=edge.target(start(),640,360,fn(w,h)=>true);
    let viewport=render.Viewport{x:0,y:0,width:1280,height:720};
    let pass=edge.present(a,1280,720);
    let wanted=render.Binding{slot:3,source:"resolved",resource:render.Resource.FloatTexture,vertex:false,fragment:true};
    return pass==Some(render.with_viewport(a.next.stage.present,Some(viewport))) &&
        a.next.stage.present.bindings==[wanted] && a.next.stage.present.draw==render.direct(3,1) &&
        !a.next.stage.present.blend;
}

fn frame(w:u32,h:u32,data:List<u32>)->grid.Frame {return grid.Frame{w:w,h:h,pixels:data,alpha:true};}
fn enabled(f:grid.Frame)->edge.Target {return edge.target(start(),f.w,f.h,fn(w,h)=>true);}
fn result(f:grid.Frame,panes:List<render.Viewport>)->List<u32> {
    return pixels.present(enabled(f),f,panes).fold(fn(q)=>q.pixels,fn(e)=>[]);
}
fn diagonal(a:u32,b:u32)->grid.Frame {return frame(3,3,[b,b,b,a,b,b,a,a,b]);}

// The source shader uses a four-neighbor contrast gate before its two
// linear samples at ±0.88 along the strongest Sobel axis. For these
// high-contrast diagonals the surviving values also match the original
// paq-filter-images.js antialias on RGB with radius 0.88, intensity 0.83,
// threshold 0.15/4 and clamp addressing. Flat crosses remain unfiltered.
fn test_displayed_contrast_ignores_source_alpha_and_corner_only_edges()->Bool {
    let a=diagonal(0,0x00ffffff);
    let b=diagonal(0x88000000,0xccffffff);
    let expected:List<u32>=[0xffe2e2e2,0xffffffff,0xffffffff,0xff2e2e2e,0xffa4a4a4,0xffffffff,0xff000000,0xff2e2e2e,0xffe2e2e2];
    return result(a,[])==expected && result(b,[])==expected;
}
fn test_colored_edges_preserve_both_clamped_corners()->Bool {
    let f=diagonal(0x00988844,0x0032127c);
    return result(f,[])==[0xff3e2076,0xff32127c,0xff32127c,0xff86734e,0xff563c68,0xff32127c,0xff988844,0xff86734e,0xff3e2076];
}
fn test_contrast_ramp_and_minimum_weight()->Bool {
    let low=diagonal(0,0x000b0b0b);
    let faint=diagonal(0,0x000c0c0c);
    let more=diagonal(0,0x00181818);
    return result(low,[])==low.pixels.map(fn(v)=>v|4278190080) &&
        result(faint,[])==faint.pixels.map(fn(v)=>v|4278190080) &&
        result(more,[])==[0xff171717,0xff181818,0xff181818,0xff020202,0xff141414,0xff181818,0xff000000,0xff020202,0xff171717];
}
fn test_equal_red_and_green_energy_uses_the_green_diagonal()->Bool {
    let f=frame(3,3,[0x000000ff,0x000000ff,0x0047ffff,0,0x0000ffff,0x0000ffff,0x0047ff00,0x0000ff00,0x0000ffff]);
    return result(f,[])==[0xff0000e2,0xff072eff,0xff3ce2ff,0xff072e2e,0xff00a4cd,0xff07d6ff,0xff3ce200,0xff0cff2e,0xff00ffe2];
}
fn test_split_views_do_not_reconstruct_across_a_divider()->Bool {
    let source=frame(6,3,[0,0,0,0xffffff,0xffffff,0xffffff,0,0,0,0xffffff,0xffffff,0xffffff,0,0,0,0,0,0]);
    let left=render.Viewport{x:0,y:0,width:3,height:3};
    let right=render.Viewport{..left,x:3};
    let full=result(source,[]);
    let split=result(source,[left,right]);
    return full.at_or(8,0)==0xff1d1d1d && full.at_or(9,0)==0xffa4a4a4 &&
        split==source.pixels.map(fn(word)=>word|4278190080) && result(source,[right,left])==split &&
        result(source,[right]).at_or(8,1)==0;
}
fn test_resize_mismatch_invalid_rect_and_unsupported_target()->Bool {
    let source=diagonal(0,0xffffff);
    let wider=render.Viewport{x:1,y:0,width:3,height:3};
    let incomplete=edge.target(start(),3,3,fn(w,h)=>false);
    let other=edge.target(start(),2,3,fn(w,h)=>true);
    return pixels.present(incomplete,source,[]).fold(fn(v)=>v==source,fn(e)=>false) &&
        pixels.present(other,source,[]).fold(fn(v)=>false,fn(e)=>true) &&
        pixels.present(enabled(source),source,[wider]).fold(fn(v)=>false,fn(e)=>true);
}
