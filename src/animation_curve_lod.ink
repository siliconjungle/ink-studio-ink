module Studio.AnimationCurveLod;

import "rig.ink" as r;
import "animation_bones.ink" as bones;
import "geometry_math.ink" as m;
import "splats_strands.ink" as strand;
import "splats_curve.ink" as tags;
import "splats_drivers.ink" as drivers;
import "deform_splats.ink" as d;
import "animation_spine_pose.ink" as packed;

// curve-lod.js measureGroup. The caller resolves keep/partition tests
// into compatible and supplies world-space centres for any positionAt.
record Rows {
    data:List<f32>,stations:List<f32>,timing:List<f32>,pattern:List<f32>,clips:List<f32>,
    compatible:List<Bool>,forbidden:List<Bool>,positions:List<r.Point>,scale:List<f64>,alpha:List<f64>,
}
record Camera {view:r.Transform,near:f64,ortho:Bool,focal:f64,artScale:f64,}
record Range {first:u32,end:u32,}
record Group {proxy:Range,detail:List<Range>,}
record Thresholds {w0:f64,w1:f64,s0:f64,s1:f64,}
record Span {a:r.Point,b:r.Point,radius:f64,start:f64,end:f64,}
record Measure {valid:Bool,width:f64,spacing:f64,}
pub fn rows(data:List<f32>,stations:List<f32>)->Rows {
    return Rows{data:data,stations:stations,timing:[],pattern:[],clips:[],compatible:[],forbidden:[],positions:[],scale:[],alpha:[]};
}
pub fn thresholds()->Thresholds {return Thresholds{w0:0.45f64,w1:0.85f64,s0:0.42f64,s1:0.85f64};}
fn value(a:List<f32>,i:u32)->f64 {return f64_from_f32(a.at_or(i,0.0));}
fn allowed(v:Rows,i:u32,group:f64,shadow:Bool)->Bool {
    return !v.forbidden.at_or(i,false) && value(v.timing,i*8)==0f64 && value(v.pattern,i*16)==0f64 &&
        d.read(v.clips,i*12+3)==r.zero() && d.read(v.clips,i*12+9)==r.zero() && (shadow || group>0f64) &&
        v.alpha.at_or(i,value(v.data,i*16+3))>0f64;
}
fn shape(v:Rows,i:u32)->strand.Shape {
    let q=i*16;
    let a=d.read(v.data,q+4);
    let b=d.read(v.data,q+8);
    let cov=r.axes(a,r.point(a.y,b.x,b.y),r.point(a.z,b.y,b.z));
    return strand.dimensions(cov,value(v.data,q+12),value(v.data,q+13),v.scale.at_or(i,1f64));
}
fn empty()->Span {return Span{a:r.zero(),b:r.zero(),radius:0f64,start:0f64,end:0f64};}
fn span(v:Rows,c:Camera,i:u32,shadow:Bool,detail:Bool)->Span {
    let q=i*16;
    let marker=value(v.data,q+15);
    let group=tags.curveGroup(marker);
    let start=value(v.stations,i*7+1);
    let end=value(v.stations,i*7+2);
    let total=value(v.stations,i*7+3);
    if !v.compatible.at_or(i,true) || total<=0f64 || end<=start || strand.section(marker,group)!=0f64 ||
        !strand.isRow(0f64,value(v.data,q+11),value(v.data,q+12),value(v.data,q+13)) ||
        (detail && !allowed(v,i,group,shadow)) {return empty();}
    let row=shape(v,i);
    let center=v.positions.at_or(i,d.read(v.data,q));
    let sign=if r.dot(row.axis,d.read(v.stations,i*7+4))<0f64 {-1f64} else {1f64};
    let offset=r.scale(row.axis,row.half*sign);
    let support=if shadow {tags.curveSupport(0f64,group,group==0f64 && -161291.375f64-marker>=3f64)} else {1f64};
    // roundSpan maps the centre array. The default Float32Array view
    // rounds both endpoints before the camera transform; point arrays do not.
    let a=r.sub(center,offset);
    let b=r.add(center,offset);
    let narrow=i>=length(v.positions);
    return Span{a:r.place(c.view,if narrow {bones.rounded(a)} else {a}),
        b:r.place(c.view,if narrow {bones.rounded(b)} else {b}),
        radius:row.radius*support,start:start/total,end:end/total};
}
fn spans(v:Rows,c:Camera,range:Range,shadow:Bool,detail:Bool)->List<Span> {
    if range.first>=range.end || range.end>wrapping_shr(length(v.data),4) {return [];}
    return packed.indices(range.end-range.first).map(fn(i)=>span(v,c,range.first+i,shadow,detail));
}
fn complete(items:List<Span>)->Bool {
    var end:f64=0f64;
    var ok:Bool=true;
    for a in items {
        ok=ok && a.radius>0f64 && m.abs(a.start-end)<=1e-8f64;
        end=a.end;
    }
    return ok && end>=1f64-1e-8f64;
}
fn at(s:Span,u:f64)->r.Point {return m.lerp(s.a,s.b,(u-s.start)/(s.end-s.start));}
record ErrorBound {offset:f64,depth:f64,stretch:f64,}
fn errorAt(fine:Span,coarse:Span,u:f64,ortho:Bool)->ErrorBound {
    let a=at(fine,u);
    let b=at(coarse,u);
    let depth=r.min(-a.z-fine.radius,-b.z-coarse.radius);
    let stretch=if ortho || depth<=0f64 {1f64} else {r.max(drivers.stretch(a),drivers.stretch(b))};
    return ErrorBound{offset:m.dist(a,b),depth:depth,stretch:stretch};
}
fn spacing(fine:Span,coarse:Span,c:Camera,shadow:Bool,prior:f64)->f64 {
    let a=errorAt(fine,coarse,r.max(fine.start,coarse.start),c.ortho);
    let b=errorAt(fine,coarse,r.min(fine.end,coarse.end),c.ortho);
    let depth=r.min(a.depth,b.depth);
    if depth<c.near {return -1f64;}
    let scale=if c.ortho {1f64} else {r.max(a.stretch,b.stretch)/depth};
    return drivers.spacing(prior,c.focal/c.artScale,r.max(a.offset,b.offset),coarse.radius-fine.radius,shadow,scale);
}
fn invalid()->Measure {return Measure{valid:false,width:0f64,spacing:0f64};}
fn measureSpan(a:Span,guide:List<Span>,c:Camera,shadow:Bool,limit:Thresholds,old:Measure)->Measure {
    let depth=r.min(-a.a.z,-a.b.z)-a.radius;
    if depth<c.near {return invalid();}
    let scale=if c.ortho {1f64} else {r.max(drivers.stretch(a.a),drivers.stretch(a.b))/depth};
    let w=drivers.width(old.width,a.radius,c.focal/c.artScale,scale);
    if w>=limit.w1 {return invalid();}
    var gap:f64=old.spacing;
    var done:Bool=false;
    for b in guide {
        if !done && b.end>a.start {
            gap=spacing(a,b,c,shadow,gap);
            done=b.end>=a.end-1e-9f64 || gap<0f64 || gap>=limit.s1;
        }
    }
    return Measure{valid:gap>=0f64 && gap<limit.s1,width:w,spacing:gap};
}
pub fn measureGroup(v:Rows,c:Camera,g:Group,shadow:Bool,limit:Thresholds)->Measure {
    if c.near<=0f64 || c.artScale<=0f64 {return invalid();}
    let guide=spans(v,c,g.proxy,shadow,false);
    var result:Measure=Measure{valid:complete(guide),width:0f64,spacing:0f64};
    for range in g.detail {
        if result.valid {
            let values=spans(v,c,range,shadow,true);
            if !complete(values) {result=invalid();}
            for a in values {if result.valid {result=measureSpan(a,guide,c,shadow,limit,result);}}
        }
    }
    return result;
}
fn range(a:Range)->drivers.Span {return drivers.Span{first:f64_from_u32(a.first),end:f64_from_u32(a.end)};}
// As in coverageFrame, never suppress the fine rows on a posed rig.
pub fn coverage(v:Rows,c:Camera,g:Group,t:Thresholds,posed:Bool,protected:Bool,stats:drivers.Stats)->Option<drivers.Decision> {
    if posed || !v.compatible.at_or(g.proxy.first,true) {return None;}
    let measured=measureGroup(v,c,g,false,t);
    let step=if measured.valid {drivers.detail(t.w0,t.w1,t.s0,t.s1,measured.width,measured.spacing)} else {16f64};
    return Some(drivers.decision(step,protected,range(g.proxy),g.detail.map(fn(a)=>range(a)),stats));
}
