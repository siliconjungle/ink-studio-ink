module StudioPortfieldStream;
import "geometry_profile.ink" as g;
import "js_math.ink" as m;
import "portfield_scheduler.ink" as s;
record Level {bytes:f64,splats:f64,maxDistance:f64,ready:Bool,loading:Bool,}
record Row {levels:List<Level>,views:List<u32>,layer:u32,layerLimit:f64,limit:f64,distance:f64,selected:Bool,projected:u32,visible:Bool,detail:f64,}
record Limits {bytes:f64,splats:f64,count:u32,layers:u32,coarse:Bool,retain:Bool,detail:Bool,}
record State {bytes:f64,splats:f64,used:Buffer<f64>,order:Buffer<u32>,levels:Buffer<u32>,changed:Bool,}
record Allocation {bytes:f64,splats:f64,used:List<f64>,order:List<u32>,levels:List<u32>,}
fn at(v:List<f64>,i:u32)->f64 {return v.at_or(i,0f64);}
pub fn guard(w:List<f64>,pixels:f64,height:f64,aspect:f64)->List<f64> {
    let y=2f64*pixels/height;
    let x=y/aspect;
    return [at(w,0)-x,at(w,1)+x,at(w,2)-y,at(w,3)+y];
}
pub fn project(errors:List<f64>,scale:f64,old:u32,target:f64,band:f64)->u32 {
    var level:u32=old;
    for i in g.indices(length(errors)) {
        if level>0 && at(errors,level-1)*scale<=target*(1f64-band) {level=level-1;}
    }
    for i in g.indices(length(errors)) {
        if level+1<length(errors) && at(errors,level)*scale>target*(1f64+band) {level=level+1;}
    }
    return level;
}
fn level(r:Row,i:u32)->Level {return r.levels.at_or(i,Level{bytes:0f64,splats:0f64,maxDistance:0f64,ready:false,loading:false});}
fn row(rows:List<Row>,i:u32)->Row {
    return rows.at_or(i,Row{levels:[],views:[],layer:0,layerLimit:0f64,limit:0f64,distance:0f64,selected:false,projected:16,visible:false,detail:0f64});
}
fn delta(r:Row,old:Level,next:Level)->f64 {return (next.splats-old.splats)*f64_from_u32(length(r.views));}
fn fit(q:State,c:Limits,r:Row,i:u32,j:u32)->State {
    let prior=q.levels.at_or(i,16);
    let a=level(r,prior);
    let b=level(r,j);
    let bytes=q.bytes-a.bytes+b.bytes;
    let extra=delta(r,a,b);
    let splats=q.splats+extra;
    let layer=q.used.at_or(r.layer,0f64)+extra;
    if bytes>c.bytes || splats>c.splats || b.splats>r.limit || layer>r.layerLimit {return State{..q,changed:false};}
    let order=if prior==16 {q.order.push(i)} else {q.order};
    return State{bytes:bytes,splats:splats,used:q.used.set(r.layer,layer),levels:q.levels.set(i,j),order:order,changed:true};
}
fn base(q:State,c:Limits,r:Row,i:u32)->State {
    if q.levels.at_or(i,16)!=16 {return q;}
    return fit(q,c,r,i,0);
}
fn tryUpgrade(q:State,c:Limits,r:Row,i:u32,j:u32)->State {
    if !r.selected && r.projected==16 && r.distance>level(r,j).maxDistance {return q;}
    return fit(q,c,r,i,j);
}
fn upgrade(q:State,c:Limits,r:Row,i:u32,ceiling:u32)->State {
    let wanted=if !r.selected && r.projected<ceiling {r.projected} else {ceiling};
    let n=if q.levels.at_or(i,16)==16 {0} else {wanted};
    return repeat_until(n,State{..q,changed:false},fn(v)=>v.changed,fn(k)=>fn(v)=>tryUpgrade(v,c,r,i,wanted-k));
}
fn priorities(rows:List<Row>,ids:List<u32>)->List<u32> {
    let ranks=ids.map(fn(i)=>s.Request{id:i,priority:row(rows,i).detail});
    return s.order(ranks).map(fn(r)=>r.id);
}
fn initial(rows:List<Row>,c:Limits)->State {
    var q:State=State{bytes:0f64,splats:0f64,used:buffer_fill(c.layers,0f64),order:Buffer.empty(),levels:buffer_fill(length(rows),16),changed:false};
    let ids=g.indices(length(rows));
    for view in g.indices(c.count) {
        let matches=ids.filter(fn(i)=>foldl(row(rows,i).views,false,fn(id)=>fn(found)=>found || id==view));
        if length(matches)>0 {
            let i=matches.at_or(0,0);
            q=base(q,c,row(rows,i),i);
        }
    }
    for i in ids {
        let r=row(rows,i);
        if r.selected {q=upgrade(base(q,c,r,i),c,r,i,length(r.levels)-1);}
    }
    for i in ids {q=base(q,c,row(rows,i),i);}
    return q;
}
pub fn allocate(rows:List<Row>,c:Limits)->Allocation {
    var q:State=initial(rows,c);
    let ids=g.indices(length(rows));
    let visible=if c.detail {priorities(rows,ids.filter(fn(i)=>row(rows,i).visible))} else {ids};
    for i in visible {
        let r=row(rows,i);
        if !r.selected {q=upgrade(q,c,r,i,length(r.levels)-1);}
    }
    var prefetch:u32=2;
    if c.detail {
        for i in ids {
            let r=row(rows,i);
            if !r.selected && !r.visible {
                q=upgrade(q,c,r,i,if prefetch>0 {length(r.levels)-1} else {0});
                if q.changed {prefetch=prefetch-1;} else {
                    let zero:u32=0;
                    let last=foldl(g.indices(length(r.levels)),zero,fn(j)=>fn(old)=>if level(r,j).ready {j} else {old});
                    q=upgrade(q,c,r,i,last);
                }
            }
        }
    }
    return Allocation{bytes:q.bytes,splats:q.splats,used:q.used.freeze(),order:q.order.freeze(),levels:q.levels.freeze()};
}
record Fallback {index:u32,wait:Bool,extra:f64,}
fn fallback(r:Row,j:u32,remaining:f64,spare:f64,layer:f64,c:Limits)->Fallback {
    let b=level(r,j);
    let none=Fallback{index:16,wait:false,extra:0f64};
    if b.ready {return none;}
    var found:Fallback=none;
    var any:Bool=false;
    for k in g.indices(length(r.levels)) {
        let u=level(r,k);
        if u.ready {
            any=true;
            if u.bytes<=remaining {
                if k<j {found=Fallback{..none,index:k};}
                if k>j && found.index==16 && c.retain && u.splats<=r.limit {
                    let extra=delta(r,b,u);
                    if extra<=spare && extra<=layer {found=Fallback{..none,index:k,extra:extra};}
                }
            }
        }
    }
    if !any && c.coarse && j>0 && level(r,0).bytes<=remaining && !b.loading {return Fallback{..none,index:0,wait:true};}
    return found;
}
record Request {i:u32,j:u32,wait:Bool,}
record Extra {backup:List<u32>,requests:List<Request>,bytes:f64,guards:List<u32>,guarded:f64,}
fn refinementOrder(rows:List<Row>,list:List<Request>)->List<Request> {
    let ids=g.indices(length(list));
    let ranks=ids.map(fn(k)=>s.Request{id:k,priority:row(rows,list.at_or(k,Request{i:0,j:0,wait:false}).i).detail});
    let sorted=s.order(ranks).map(fn(e)=>list.at_or(e.id,Request{i:0,j:0,wait:false}));
    return sorted.filter(fn(e)=>row(rows,e.i).selected).concat(sorted.filter(fn(e)=>!row(rows,e.i).selected));
}
record Backups {extra:f64,splats:f64,layers:Buffer<f64>,indices:Buffer<u32>,requests:Buffer<Request>,details:Buffer<Request>,}
fn append(q:Backups,c:Limits,a:Allocation,r:Row,i:u32)->Backups {
    let j=a.levels.at_or(i,16);
    let layer=q.layers.at_or(r.layer,0f64);
    let b=fallback(r,j,c.bytes-a.bytes-q.extra,c.splats-a.splats-q.splats,r.layerLimit-at(a.used,r.layer)-layer,c);
    let req=Request{i:i,j:j,wait:b.wait};
    if b.index==16 {
        if c.coarse {return Backups{..q,requests:q.requests.push(req)};}
        return q;
    }
    let details=if c.coarse {q.details.push(req)} else {q.details};
    return Backups{extra:q.extra+level(r,b.index).bytes,splats:q.splats+b.extra,layers:q.layers.set(r.layer,layer+b.extra),
        indices:q.indices.set(i,b.index),requests:q.requests.push(Request{i:i,j:b.index,wait:false}),details:details};
}
pub fn extras(rows:List<Row>,c:Limits,a:Allocation,guards:List<f64>)->Extra {
    var coarse:Buffer<Request>=Buffer.empty();
    if !c.coarse {
        for i in a.order {coarse=coarse.push(Request{i:i,j:a.levels.at_or(i,0),wait:false});}
    }
    var q:Backups=Backups{extra:0f64,splats:0f64,layers:buffer_fill(c.layers,0f64),indices:buffer_fill(length(rows),16),requests:coarse,details:Buffer.empty()};
    for i in a.order {q=append(q,c,a,row(rows,i),i);}
    return finish(rows,c,a,guards,q.extra,q.indices.freeze(),q.requests.freeze(),q.details.freeze());
}
fn finish(rows:List<Row>,c:Limits,a:Allocation,guards:List<f64>,extra:f64,indices:List<u32>,initial:List<Request>,details:List<Request>)->Extra {
    let requests=initial.concat(if c.detail {refinementOrder(rows,details)} else {details});
    var used:f64=0f64;
    var retained:Buffer<u32>=Buffer.empty();
    for k in g.indices(length(guards)) {
        if a.bytes+extra+used+at(guards,k)<=c.bytes {used=used+at(guards,k);retained=retained.push(k);}
    }
    return Extra{bytes:extra,backup:indices,requests:requests,guards:retained.freeze(),guarded:used};
}

record Metrics {selected:Bool,distance:f64,scale:f64,limit:f64,}
pub fn merge(a:Metrics,b:Metrics)->Metrics {
    return Metrics{selected:a.selected || b.selected,distance:m.min(a.distance,b.distance),scale:m.max(a.scale,b.scale),limit:m.min(a.limit,b.limit)};
}
pub fn drawLimit(density:f64,pixels:f64)->f64 {return floor(density*pixels);}
pub fn rank(entries:List<Metrics>)->List<u32> {
    let sorted=s.order(entries.map_indexed(fn(i)=>fn(e)=>s.Request{id:i,priority:0f64-e.distance}));
    let ids=sorted.map(fn(q)=>q.id);
    let selected=entries.map(fn(e)=>e.selected);
    return ids.filter(fn(i)=>selected.at_or(i,false)).concat(ids.filter(fn(i)=>!selected.at_or(i,false)));
}
record Draw {layer:u32,views:u32,splats:f64,scale:f64,error:f64,backup:Bool,}
record Summary {ready:u32,fallback:u32,drawSplats:f64,layers:List<f64>,errors:List<f64>,}
pub fn summary(draws:List<Draw>,count:u32)->Summary {
    var total:f64=0f64;
    var ready:u32=0;
    var layers:Buffer<f64>=buffer_fill(count,0f64);
    for d in draws {
        let amount=d.splats*f64_from_u32(d.views);
        total=total+amount;
        if !d.backup {ready=ready+1;}
        let prev=layers.at_or(d.layer,0f64);
        layers=layers.set(d.layer,prev+amount);
    }
    return Summary{ready:ready,fallback:length(draws)-ready,drawSplats:total,layers:layers.freeze(),errors:draws.map(fn(d)=>d.error*d.scale)};
}
