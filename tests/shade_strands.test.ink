module Studio.ShadeStrandTests;

import "../src/rig.ink" as r;
import "../src/splats_frames.ink" as frames;
import "../src/splats_strands.ink" as kernel;
import "../src/shade_depth.ink" as depth;
import "../src/shade_dash.ink" as pattern;
import "../src/shade_strands.ink" as curves;
import "../src/shade_strand_hits.ink" as hits;
import "../src/shade_strand_map.ink" as projection;
import "shade_shadow_fixture.ink" as f;
import "shade_pbr_fixture.ink" as check;

fn layer(lo:f64,hi:f64,alpha:f64,id:f64)->depth.Layer {
    return depth.Layer{low:lo,high:hi,opacity:alpha,group:id};
}
fn test_overlapping_hard_caps_collapse_once_even_across_a_chain()->Bool {
    let front=layer(1f64,2f64,0.3f64,1f64);
    let back=layer(0f64,1f64,0.8f64,1f64);
    let strand=layer(0f64,2f64,0.3f64,1f64);
    let third=layer(2.0000009f64,3f64,0.45f64,1f64);
    let separate=layer(1f64,2f64,0.7f64,2f64);
    let soft=layer(1f64,1f64,0.1f64,0f64);
    let tied=layer(1f64,2f64,0.4f64,1f64);
    return projection.add([front],back)==[strand] && projection.add([back],front)==[strand] &&
        projection.add([front],tied)==[tied] && projection.add([soft],soft)==[soft,soft] &&
        projection.add([front,separate,third],back)==[separate,layer(0f64,3f64,0.45f64,1f64)];
}
fn test_compaction_discards_occluded_ranges_and_multiplies_the_stable_tail()->Bool {
    let a=layer(3f64,4f64,0.5f64,1f64);
    let b=layer(4f64,5f64,0.125f64,2f64);
    let c=layer(2f64,4f64,0.25f64,3f64);
    let d=layer(2f64,3f64,0.75f64,4f64);
    let e=layer(1f64,2f64,0.5f64,5f64);
    let low=layer(0f64,1f64,0.25f64,6f64);
    let layers=[d,a,low,c,b,e];
    return projection.compact(layers,3f64)==[a,c,b] && projection.compact(layers,5f64)==[] &&
        projection.compact(layers,1f64)==[b,a,c,depth.Layer{..d,opacity:0.875f64}] &&
        projection.compact(layers,0f64)==[b,a,c,depth.Layer{..d,opacity:0.90625f64}];
}
fn span(hard:Bool,flat:Bool,beta:Bool)->curves.Strand {
    let axes=r.identity();
    return curves.Strand{start:r.scale(axes.x,-1f64),end:axes.x,axis:axes.x,length:2f64,radius:0.25f64,support:1.25f64,
        profiled:flat,major:axes.y,minor:r.scale(axes.z,2f64),flat:flat,beta:beta,group:if hard {1f64} else {0f64},
        opacity:0.6f64,tau:kernel.tau(0.6f64),clips:[],dash:None};
}
fn ray(x:f64,y:f64)->hits.Ray {return hits.Ray{origin:r.point(x,y,1f64),direction:r.point(0f64,0f64,-1f64)};}
fn test_trim_caps_and_projected_planes_distinguish_hard_and_density_sections()->Bool {
    let hard=span(true,false,false);
    let soft=span(false,false,false);
    let a=curves.Clip{point:r.zero(),normal:r.identity().x};
    let b=curves.Clip{point:r.zero(),normal:r.identity().z};
    let cut=curves.Strand{..hard,clips:[a,b]};
    let projected=curves.Strand{..soft,clips:[a,b]};
    let center=hits.sample(hard,ray(0f64,0f64));
    let clipped=hits.sample(cut,ray(0f64,0f64));
    let flat=hits.sample(span(true,true,false),ray(0f64,0f64));
    return center.distance==0.75f64 && center.exit==1.25f64 && clipped.distance==0.75f64 && clipped.exit==1f64 &&
        flat.distance==0.875f64 && flat.exit==1.125f64 && hits.sample(cut,ray(-0.1f64,0f64)).alpha==0f64 &&
        hits.sample(projected,ray(-0.1f64,0f64)).alpha==0f64 && hits.sample(projected,ray(0f64,0f64)).alpha>0.5f64 &&
        hits.sample(hard,ray(1.26f64,0f64)).alpha==0f64 && hits.sample(curves.Strand{..hard,opacity:9e-6f64},ray(0f64,0f64)).alpha==0f64;
}
fn dash()->pattern.Dash {
    return pattern.Dash{anchor:"arc",spacing:1f64,phase:0f64,duty:0.5f64,axis:"u",offOpacity:0.25f64,
        periodicU:false,periodicV:false,twistedU:false};
}
fn attach(d:pattern.Dash)->Option<pattern.Pattern> {
    let rows=[1f64,0f64,2f64,2f64,0f64,0.25f64,2f64,0.25f64,-1f64,0f64,0f64,0f64,1f64,0f64,0f64,1f64];
    let path=pattern.Path{rows:rows,programs:[Some(d)]};
    return pattern.attach(path,0,r.identity(),r.identity().x,r.zero(),1f64);
}
fn test_reversed_arc_chart_twists_and_screen_only_dashes()->Bool {
    let s=span(true,false,false);
    let arc=curves.Strand{..s,dash:attach(dash())};
    let d=pattern.Dash{..dash(),anchor:"chart",axis:"v",periodicU:true,twistedU:true};
    let chart=curves.Strand{..s,dash:attach(d)};
    let soft=curves.Strand{..span(false,false,false),dash:arc.dash};
    let hit=hits.sample(soft,ray(0.25f64,0f64));
    return attach(pattern.Dash{..d,anchor:"screen"})==None && attach(pattern.Dash{..d,duty:1f64})==None &&
        hits.sample(arc,ray(0.25f64,0f64)).alpha==0.15f64 && hits.sample(arc,ray(-0.25f64,0f64)).alpha==0.6f64 &&
        hits.sample(chart,ray(0.25f64,0f64)).alpha==0.6f64 && hits.sample(chart,ray(-0.25f64,0f64)).alpha==0.15f64 &&
        hit.alpha>0.15f64 && check.close(hit.alpha,kernel.alpha(hit.density*0.25f64));
}
fn test_trailing_window_reverses_in_pose_and_folds_transmittance_into_opacity()->Bool {
    let data=f.strand();
    let frame=frames.sample(frames.world(data),0f64,0);
    let rows=[1f64,0f64,1f64,0f64,2f64,-1f64,0f64,0f64,0f64,0f64,1f64,0f64,2f64,1f64,0f64,0f64];
    let program=curves.Program{start:0f64,end:1f64,width:0.5f64,opacity:0.8f64,lifetime:Some(1f64)};
    let windows=curves.animate(rows,[Some(program)],1.25f64,fn(q)=>curves.Trail{width:q.u,fade:q.age});
    let source=curves.Source{..curves.empty(),windows:windows,optics:[1.5]};
    let alpha=curves.opacity(source,0,data,0.5f64);
    let strand=curves.build(source,0,data,frame,alpha).fold(fn(s)=>s,fn(e)=>span(true,false,false));
    let full=curves.build(curves.empty(),0,data,frame,1f64).fold(fn(s)=>s,fn(e)=>span(true,false,false));
    let stale=curves.animate(rows,[Some(program)],3f64,fn(q)=>curves.Trail{width:1f64,fade:1f64});
    let old=curves.Source{..source,windows:stale};
    return length(windows)==2 && windows.at_or(1,None)==None && check.close(alpha,0.1f64) &&
        check.close(strand.length,full.length*0.5f64) && check.close(strand.radius,full.radius*0.25f64) &&
        check.close(strand.start.x,-0.125f64*full.length) && check.close(strand.end.x,0.375f64*full.length) &&
        curves.opacity(old,0,data,1f64)==0f64 && curves.build(old,0,data,frame,1f64)==None;
}
fn test_invalid_markers_nonpositive_widths_and_missing_optics()->Bool {
    let data=f.strand();
    let row=frames.sample(frames.world(data),0f64,0);
    let flags=buffer(data).set(11,17.0).freeze();
    let bad=buffer(data).set(15,-1048587.0).freeze();
    let zero=buffer(data).set(12,0.0).freeze();
    let oval=buffer(data).set(15,-1048585.0).set(14,1.0).freeze();
    return curves.isCurve(data,0) && !curves.isCurve(flags,0) && !curves.isCurve(bad,0) && !curves.isCurve(zero,0) &&
        curves.build(curves.empty(),0,oval,row,1f64)==None && curves.opacity(curves.empty(),0,data,0.25f64)==0.25f64;
}
fn filled()->projection.State {
    return projection.State{map:buffer_fill(1,depth.empty()),layers:Map.empty(),indices:Buffer.empty(),fragments:2000000};
}
fn test_budget_boundary_rejects_the_next_translucent_hit_but_accepts_an_opaque_cap()->Bool {
    let grid=depth.Grid{axes:r.identity(),minU:-0.5f64,minV:-0.5f64,width:1,height:1,texel:1f64,filter:0,bias:0f64};
    let q=span(true,false,false);
    let item=curves.project(q,r.identity());
    let opaque=curves.Projected{..item,strand:curves.Strand{..q,opacity:1f64}};
    let full=projection.cast(filled(),grid,item);
    let solid=projection.cast(filled(),grid,opaque);
    return projection.finish(full,grid)==Err("Curve shadows exceeded the translucent shadow fragment budget") &&
        projection.finish(solid,grid).fold(fn(d)=>d.map==[0.25] && d.stacks==[],fn(e)=>false);
}
fn test_finite_gaussian_and_beta_densities_for_oval_and_flat_sections()->Bool {
    // Unlit coverage from CurveSplat.sample with radius 1/4, axis X,
    // aspect 1/2 and a ray through the projected silhouette edge.
    let line=ray(0f64,0.25f64);
    let oval=curves.Strand{..span(false,true,false),flat:false};
    let far=ray(0f64,0.52f64);
    let round=hits.sample(span(false,false,false),line);
    let flat=hits.sample(span(false,true,true),line);
    return round.distance==1f64 && check.close(flat.distance,1f64) &&
        check.close(round.alpha,0.42634275922491716f64) &&
        check.close(hits.sample(span(false,false,true),line).alpha,0.41154854214067305f64) &&
        check.close(hits.sample(oval,line).alpha,0.24259836231027143f64) &&
        check.close(hits.sample(curves.Strand{..oval,beta:true},line).alpha,0.2328941025781858f64) &&
        check.close(hits.sample(span(false,true,false),line).alpha,0.20484057277342263f64) &&
        check.close(flat.alpha,0.20617438577741193f64) && hits.sample(span(false,true,true),far).alpha==0f64;
}
