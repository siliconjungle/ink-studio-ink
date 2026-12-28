module Studio.RenderStageCurves;

import "portcolor_core.ink" as core;
import "render_color_stages.ink" as c;
import "render_stage_space.ink" as space;

// color-curves.js sampler. Lane zero maps luminance through a color
// ramp. The following RGB lanes use their own knots and scalar handles.
// Compile the horizontal handle coordinates once, before a table bake.
record Handle {x:f64,y:f64,}
record Knot {x:f64,value:c.RGB,mode:String,incoming:Option<Handle>,outgoing:Option<Handle>,}
record Segment {a:c.Stop,b:c.Stop,mode:String,x1:f64,x2:f64,y1:f64,y2:f64,}
record Path {lane:u32,cycling:Bool,first:c.Stop,last:c.Stop,segments:List<Segment>,}

fn point(p:Knot)->c.Stop {return c.stop(p.x,p.value);}
fn handles(a:Knot,b:Knot,scalar:Bool)->Segment {
    let width=b.x-a.x;
    let left=if scalar {a.value.r} else {0f64};
    let right=if scalar {b.value.r} else {1f64};
    let x1=a.outgoing.fold(fn(h)=>core.fraction(h.x,a.x,width),fn(unit)=>1f64/3f64);
    let x2=b.incoming.fold(fn(h)=>core.fraction(h.x,a.x,width),fn(unit)=>2f64/3f64);
    let y1=a.outgoing.fold(fn(h)=>h.y,fn(unit)=>core.mix(left,right,1f64/3f64));
    let y2=b.incoming.fold(fn(h)=>h.y,fn(unit)=>core.mix(left,right,2f64/3f64));
    return Segment{a:point(a),b:point(b),mode:a.mode,x1:x1,x2:x2,y1:y1,y2:y2};
}
fn plain(a:Knot,b:Knot)->Segment {
    return Segment{a:point(a),b:point(b),mode:a.mode,x1:0f64,x2:1f64,y1:0f64,y2:1f64};
}
fn build(first:Knot,points:List<Knot>,lane:u32,cycling:Bool)->Result<Path,String> {
    var left:Knot=first;
    var valid:Bool=true;
    var rows:Buffer<Segment>=Buffer.empty();
    for right in points {
        let ok=core.increasing(left.x,right.x);
        let edge=if ok && left.mode=="bezier" {handles(left,right,lane!=0)} else {plain(left,right)};
        valid=valid && ok && core.unit(edge.x1) && core.unit(edge.x2) && edge.x1<=edge.x2;
        rows=rows.push(edge);
        left=right;
    }
    if !valid || (cycling && !is_finite(left.x-first.x)) {
        return Err("Expected increasing stops and ordered horizontal Bezier handles");
    }
    return Ok(Path{lane:lane,cycling:cycling,first:point(first),last:point(left),segments:rows.freeze()});
}
fn edgeAt(p:Path,x:f64)->Segment {
    // Lower bound on the right edge. A stop always owns the point at
    // its exact coordinate, including after a step interpolation.
    var lo:u32=0;
    var hi:u32=length(p.segments)-1;
    let fallback=Segment{a:p.first,b:p.last,mode:"linear",x1:0f64,x2:1f64,y1:0f64,y2:1f64};
    while lo<hi limit 8 {
        let mid=core.midpoint(lo,hi);
        if p.segments.at_or(mid,fallback).b.x<x {lo=mid+1;} else {hi=mid;}
    }
    return p.segments.at_or(lo,fallback);
}
fn interpolate(s:Segment,x:f64,scalar:Bool)->c.RGB {
    if x==s.b.x {return s.b.value;}
    let t=core.fraction(x,s.a.x,s.b.x-s.a.x);
    if s.mode!="bezier" {return c.blend(s.a.value,s.b.value,core.weight(s.mode,t));}
    if scalar {
        let y=core.bezier(t,s.x1,s.x2,s.a.value.r,s.y1,s.y2,s.b.value.r);
        return c.rgb(y,y,y);
    }
    let y=core.bezier(t,s.x1,s.x2,0f64,s.y1,s.y2,1f64);
    return c.blend(s.a.value,s.b.value,y);
}
fn sample(p:Path,input:f64)->c.RGB {
    let x=if p.cycling && (input<p.first.x || input>=p.last.x) {
        core.cycle(input,p.first.x,p.last.x,p.last.x-p.first.x)
    } else {input};
    if x<=p.first.x {return p.first.value;}
    if x>=p.last.x {return p.last.value;}
    return interpolate(edgeAt(p,x),x,p.lane!=0);
}
fn channels(paths:List<Path>,input:c.RGB,base:c.RGB,readInput:Bool)->c.RGB {
    var out:c.RGB=base;
    for p in paths {
        if p.lane==0 {out=sample(p,c.luma(input));}
        let source=if readInput {input} else {out};
        if p.lane==1 {out=c.rgb(sample(p,source.r).r,out.g,out.b);}
        if p.lane==2 {out=c.rgb(out.r,sample(p,source.g).r,out.b);}
        if p.lane==3 {out=c.rgb(out.r,out.g,sample(p,source.b).r);}
    }
    return out;
}
pub fn transfer(paths:List<Path>,input:c.RGB)->c.RGB {
    let base=c.rgb(c.clip(input.r),c.clip(input.g),c.clip(input.b));
    return channels(paths,input,base,false);
}
// color-curves.js prepare. In an explicit contract, scalar curves read
// their own input channels unless a luminance ramp supplies all three.
// Unspecified channels pass through to the declared output primaries.
pub fn declared(paths:List<Path>,input:c.RGB,profile:space.Contract)->c.RGB {
    let ribbon=foldl(paths,false,fn(p)=>fn(found)=>found || p.lane==0);
    if ribbon {return channels(paths,input,input,false);}
    let output=space.Profile{..profile.output,policy:"preserve"};
    let base=space.transform(profile.input,output,input);
    return channels(paths,input,base,true);
}
