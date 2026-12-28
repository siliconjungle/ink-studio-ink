module Studio.AnimationCurveDraw;
import "animation_playback.ink" as play;
import "animation_skin_pose.ink" as live;
import "animation_curve_lod.ink" as lod;
import "animation_spine_pose.ink" as packed;
import "splats_drivers.ink" as drivers;
import "geometry_math.ink" as m;

// CurveLod.coverageFrame. Input order is the renderer's visible row order.
// Only coverage aggregates take part. Shadow guides are never colour rows.
record Aggregate {group:lod.Group,opacity:f64,thresholds:lod.Thresholds,protected:Bool,}
record Row {index:u32,opacity:f64,code:f64,}
record Draw {data:List<f32>,rows:List<Row>,stats:drivers.Stats,decisions:List<drivers.Decision>,}
pub fn visible(code:f64,x:u32,y:u32)->Bool {
    let a=x^y;
    let rank=4*(2*(a&1)+(y&1))+(a&2)+quot_or(y&2,2,0);
    return if code>0f64 {f64_from_u32(rank)<code} else {f64_from_u32(rank)>= -code};
}
fn decide(v:lod.Rows,c:lod.Camera,item:Aggregate,partitions:List<u32>,stats:drivers.Stats)->drivers.Decision {
    let g=item.group;
    let first=g.proxy.first;
    let partition=partitions.at_or(first,0);
    var same:Bool=true;
    if length(partitions)>0 {
        same=samePartition(g,partitions,partition);
    }
    if !same {
        return drivers.decision(16f64,false,lod.range(g.proxy),[],stats);
    }
    let a=lod.coverage(v,c,g,item.thresholds,false,item.protected,stats);
    return a.fold(fn(d)=>d,fn(unit)=>drivers.Decision{grouped:0f64,requested:0f64,marks:[],stats:stats});
}
fn samePartition(g:lod.Group,partitions:List<u32>,partition:u32)->Bool {
    var same:Bool=true;
    for span in buffer(g.detail).push(g.proxy).freeze() {
        same=same && span.end>span.first;
        for j in packed.indices(if same {span.end-span.first} else {0}) {
            same=same && partitions.at_or(span.first+j,0)==partition;
        }
    }
    return same;
}
fn writeRows(v:lod.Rows,item:Aggregate,step:drivers.Decision,prior:Map<u32,Row>)->Map<u32,Row> {
    var changes:Map<u32,Row>=prior;
    for mark in step.marks {
        for j in packed.indices(m.unsigned(mark.end-mark.first)) {
            let i=m.unsigned(mark.first)+j;
            let alpha=if mark.proxy {item.opacity} else {if mark.hide {0f64} else {opacity(v,i)}};
            changes=changes.set(i,Row{index:i,opacity:alpha,code:mark.code});
        }
    }
    return changes;
}
pub fn coverageFrame(v:lod.Rows,c:lod.Camera,groups:List<Aggregate>,order:List<u32>,partitions:List<u32>,posed:Bool)->Draw {
    var stats:drivers.Stats=drivers.Stats{groups:0f64,grouped:0f64,blending:0f64,individual:0f64,proxySpans:0f64,replacedSpans:0f64};
    var decisions:Buffer<drivers.Decision>=Buffer.empty();
    var changes:Map<u32,Row>=Map.empty();
    for item in groups {
        let g=item.group;
        let first=g.proxy.first;
        if !posed && item.opacity>0f64 && v.compatible.at_or(first,true) {
            let step=decide(v,c,item,partitions,stats);
            stats=step.stats;
            decisions=decisions.push(step);
            changes=writeRows(v,item,step,changes);
        }
    }
    var rows:Buffer<Row>=Buffer.empty();
    for i in order {
        let row=changes.get_or(i,Row{index:i,opacity:opacity(v,i),code:0f64});
        if v.compatible.at_or(i,true) && row.opacity>0f64 {rows=rows.push(row);}
    }
    return Draw{data:v.data,rows:rows.freeze(),stats:stats,decisions:decisions.freeze()};
}
fn opacity(v:lod.Rows,i:u32)->f64 {return v.alpha.at_or(i,f64_from_f32(v.data.at_or(i*16+3,0.0)));}
pub fn aggregates(rig:play.Rig,protect:List<Bool>,limits:List<lod.Thresholds>)->List<Aggregate> {
    let ranges=rig.bindings.map(fn(a)=>lod.Range{first:a.binding.first,end:a.binding.first+length(a.binding.rows)});
    var groups:Buffer<Aggregate>=Buffer.empty();
    var i:u32=0;
    for a in rig.proxies {
        if a.settings.coverage && !a.settings.shadow {
            let detail=a.members.map(fn(b)=>ranges.at_or(b.index,lod.Range{first:0,end:0}));
            let proxy=lod.Range{first:a.first,end:a.first+a.settings.samples};
            groups=groups.push(Aggregate{group:lod.Group{proxy:proxy,detail:detail},opacity:a.opacity,
                thresholds:limits.at_or(i,lod.thresholds()),protected:protect.at_or(i,false)});
        }
        i=i+1;
    }
    return groups.freeze();
}
// A CPU snapshot resolves the palette before projection. Live GPU skinning
// retains all details, since these carrier positions are not final yet.
pub fn playback(frame:play.Frame,c:lod.Camera,bake:Bool,keep:List<Bool>,partitions:List<u32>,protect:List<Bool>,limits:List<lod.Thresholds>)->Draw {
    let display=frame.draw.display;
    let data=if bake {live.posed(display)} else {display.world.data};
    let s=frame.rig.surface;
    let v=lod.Rows{..lod.rows(data,s.stations),clips:s.clips,timing:s.timing,pattern:s.pattern,compatible:keep};
    let groups=aggregates(frame.rig,protect,limits);
    return coverageFrame(v,c,groups,packed.indices(quot_or(length(data),16,0)),partitions,!bake);
}
