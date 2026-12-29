module Studio.ShadeStrandMap;

import "rig.ink" as r;
import "geometry_vectors.ink" as geometry;
import "portsky_order.ink" as stable;
import "shade_depth.ink" as depth;
import "shade_shadow_map.ink" as projection;
import "shade_strands.ink" as curves;
import "shade_strand_hits.ink" as hits;

fn lastOverlap(layers:List<depth.Layer>,q:depth.Layer)->u32 {
    var found:u32=length(layers);
    var i:u32=0;
    for item in layers {
        if item.group==q.group && geometry.overlapsDepth([q.low,q.high],[item.low,item.high]) {found=i;}
        i=i+1;
    }
    return found;
}
fn union(a:depth.Layer,b:depth.Layer)->depth.Layer {
    let opacity=if a.high==b.high {r.max(a.opacity,b.opacity)} else {if a.high>b.high {a.opacity} else {b.opacity}};
    return depth.Layer{group:a.group,low:r.min(a.low,b.low),high:r.max(a.high,b.high),opacity:opacity};
}
// A single strand can have overlapping caps, even across a chain of
// pieces. Only the front cap contributes opacity. Ungrouped density
// kernels, including coincident ones, remain independent.
fn add(layers:List<depth.Layer>,value:depth.Layer)->List<depth.Layer> {
    if value.group==0f64 {return layers.concat([value]);}
    var remaining:List<depth.Layer>=layers;
    var merged:depth.Layer=value;
    var search:Bool=true;
    for unused in layers {
        if search {
            let at=lastOverlap(remaining,merged);
            search=at<length(remaining);
            if search {
                merged=union(remaining.at_or(at,merged),merged);
                remaining=remaining.take(at).concat(remaining.drop(at+1));
            }
        }
    }
    return remaining.concat([merged]);
}
fn compact(layers:List<depth.Layer>,opaque:f64)->List<depth.Layer> {
    let visible=layers.filter(fn(q)=>q.high>opaque);
    if length(visible)<=4 {return visible;}
    let sorted=stable.sortedIndices(visible.map(fn(q)=> -q.high),visible.map_indexed(fn(i)=>fn(q)=>i));
    let fallback=depth.Layer{low:0f64,high:0f64,opacity:0f64,group:0f64};
    let front=sorted.take(4).map(fn(i)=>visible.at_or(i,fallback));
    let tail=front.at_or(3,fallback);
    var transmission:f64=1f64-tail.opacity;
    for index in sorted.drop(4) {transmission=transmission*(1f64-visible.at_or(index,fallback).opacity);}
    return front.take(3).concat([depth.Layer{..tail,opacity:1f64-transmission}]);
}

record State {
    map:Buffer<f32>,layers:Map<u32,List<depth.Layer>>,indices:Buffer<u32>,fragments:u32,
}
fn store(state:State,index:u32,s:curves.Projected,hit:hits.Hit)->State {
    let z=s.eye-hit.distance;
    if hit.alpha>=1f64 {return State{..state,map:projection.opaque(state.map,index,z)};}
    if !(hit.alpha>0f64 && z>f64_from_f32(state.map.at_or(index,depth.empty()))) {return state;}
    let row=state.layers.get_or(index,[]);
    let indices=if length(row)==0 {state.indices.push(index)} else {state.indices};
    let layer=depth.Layer{low:s.eye-hit.exit,high:z,opacity:hit.alpha,group:s.strand.group};
    return State{..state,indices:indices,layers:state.layers.set(index,add(row,layer)),fragments:state.fragments+1};
}
fn cast(before:State,g:depth.Grid,s:curves.Projected)->State {
    let rect=projection.bounds(g,s.box);
    let direction=r.scale(g.axes.z,-1f64);
    var state:State=before;
    var y:u32=rect.y0;
    while y<rect.y1 && state.fragments<=2000000 limit 1024 {
        let v=projection.center(g.minV,y,g.texel);
        var x:u32=rect.x0;
        while x<rect.x1 && state.fragments<=2000000 limit 1024 {
            let u=projection.center(g.minU,x,g.texel);
            let ray=hits.Ray{origin:projection.origin(g,u,v,s.eye),direction:direction};
            let hit=hits.sample(s.strand,ray);
            if hit.alpha>0f64 {state=store(state,y*g.width+x,s,hit);}
            x=x+1;
        }
        y=y+1;
    }
    return state;
}
// Preserve first-hit order when assigning the sparse table's storage.
// Later opaque strands may hide layers already inserted into the table.
fn finish(state:State,g:depth.Grid)->Result<depth.Depth,String> {
    if state.fragments>2000000 {return Err("Curve shadows exceeded the translucent shadow fragment budget");}
    let map=state.map.freeze();
    var out:Buffer<depth.Stack>=Buffer.empty();
    for index in state.indices.freeze() {
        let row=compact(state.layers.get_or(index,[]),f64_from_f32(map.at_or(index,depth.empty())));
        if length(row)>0 {out=out.push(depth.Stack{index:index,layers:row});}
    }
    return Ok(depth.depth(g,map,out.freeze()));
}
fn raster(before:Buffer<f32>,g:depth.Grid,strands:List<curves.Projected>)->Result<depth.Depth,String> {
    var state:State=State{map:before,layers:Map.empty(),indices:Buffer.empty(),fragments:0};
    for item in strands {
        if state.fragments<=2000000 {state=cast(state,g,item);}
    }
    return finish(state,g);
}
