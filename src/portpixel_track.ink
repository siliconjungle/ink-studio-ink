module StudioPixelTracking;
import "portpixel_assign.ink" as assignment;
import "js_number.ink" as n;
import "js_math.ink" as m;
record Bounds { x:f64,y:f64,width:f64,height:f64, }
record Region { id:u32,area:f64,bounds:Bounds,x:f64,y:f64,vx:f64,vy:f64,time:f64,missed:u32,confidence:f64,col:u32, }
record Options { time:f64,distance:f64,ratio:f64,overlap:f64,missed:u32,limit:u32,next:f64, }
fn empty()->Region {
    return Region{id:0,area:0f64,bounds:Bounds{x:0f64,y:0f64,width:0f64,height:0f64},x:0f64,y:0f64,vx:0f64,
        vy:0f64,time:0f64,missed:0,confidence:0f64,col:0};
}
fn zeros(size:u32)->Buffer<u32> { return buffer_fill(size,0); }
pub fn cells(boxes:List<Bounds>)->f64 {
    var count:f64=0f64;
    for b in boxes { count=count+(b.width+1f64)*(b.height+1f64); }
    return count;
}
pub fn limits(b:Bounds)->List<List<f64>> {
    return [[b.x-0.5f64,b.y-0.5f64],[b.x+b.width+0.5f64,b.y+b.height+0.5f64]];
}
pub fn sample(b:Bounds,x:f64,y:f64,w:f64)->f64 {
    let u=floor(x);
    let v=floor(y);
    return if u>=b.x && v>=b.y && u<b.x+b.width && v<b.y+b.height { v*w+u } else { -1f64 };
}
pub fn detections(labels:List<u32>,w:u32,boxes:List<Bounds>,areas:List<f64>)->List<Region> {
    var sx:Buffer<f64>=buffer_fill(length(boxes)+1,0f64);
    var sy:Buffer<f64>=buffer_fill(length(boxes)+1,0f64);
    var p:u32=0;
    for id in labels {
        if id>0 {
            let x=sx.at_or(id,0f64)+(f64_from_u32(rem_or(p,w,0))+0.5f64);
            let y=sy.at_or(id,0f64)+(f64_from_u32(quot_or(p,w,0))+0.5f64);
            sx=sx.set(id,x);
            sy=sy.set(id,y);
        }
        p=p+1;
    }
    let xs=sx.freeze();
    let ys=sy.freeze();
    return boxes.map_indexed(fn(i)=>fn(b)=>Region{..empty(),bounds:b,col:i,area:areas.at_or(i,1f64),
        x:xs.at_or(i+1,0f64)/areas.at_or(i,1f64),y:ys.at_or(i+1,0f64)/areas.at_or(i,1f64)});
}
fn cost(a:Region,b:Region,o:Options,forbidden:f64)->f64 {
    let dt=o.time-a.time;
    let dx=a.vx*dt;
    let dy=a.vy*dt;
    let distance=m.hypot(b.x-a.x-dx,b.y-a.y-dy);
    let gate=o.distance*f64_from_u32(a.missed+1);
    let ratio=m.min(a.area,b.area)/m.max(a.area,b.area);
    if distance>gate || ratio<o.ratio { return forbidden; }
    let left=a.bounds.x+dx;
    let top=a.bounds.y+dy;
    let q=b.bounds;
    let overlap=m.max(0f64,m.min(q.x+q.width,left+a.bounds.width)-m.max(q.x,left))*
        m.max(0f64,m.min(q.y+q.height,top+a.bounds.height)-m.max(q.y,top));
    let total=q.width*q.height+a.bounds.width*a.bounds.height-overlap;
    return 0.7f64*distance/gate+0.2f64*(1f64-ratio)+0.1f64*(1f64-overlap/total);
}
record Frame { labels:List<u32>,previous:List<u32>,width:u32,height:u32, }
fn moved(f:Frame,p:u32,t:Region,time:f64)->u32 {
    let x=f64_from_u32(rem_or(p,f.width,0))+n.round(t.vx*(time-t.time));
    let y=f64_from_u32(quot_or(p,f.width,0))+n.round(t.vy*(time-t.time));
    if x<0f64 || y<0f64 || x>=f64_from_u32(f.width) || y>=f64_from_u32(f.height) { return 0; }
    return f.labels.at_or(n.uint32(y)*f.width+n.uint32(x),0);
}
fn intersections(f:Frame,tracks:List<Region>,stride:u32,time:f64)->List<u32> {
    var table:Buffer<u32>=zeros(length(tracks)*stride*2);
    var p:u32=0;
    for row in f.previous {
        if row>0 {
            let base=(row-1)*stride*2;
            let a=base+f.labels.at_or(p,0);
            let b=base+stride+moved(f,p,tracks.at_or(row-1,empty()),time);
            let same=table.at_or(a,0)+1;
            let shifted=table.at_or(b,0)+1;
            table=table.set(a,same).set(b,shifted);
        }
        p=p+1;
    }
    return table.freeze();
}
fn primary(pairs:List<u32>,count:u32)->List<u32> {
    var result:Buffer<u32>=zeros(count);
    var col:u32=1;
    for row in pairs {
        if row>0 { result=result.set(row-1,col); }
        col=col+1;
    }
    return result.freeze();
}
record Link { row:u32,col:u32,weight:f64, }
record Links { children:List<List<u32>>,parents:List<List<u32>>,candidates:List<Link>, }
fn alignment(table:List<u32>,row:u32,stride:u32,col:u32)->u32 {
    let a=row*stride*2;
    let b=a+stride;
    let left=table.at_or(a,0);
    let right=table.at_or(b,0);
    return if right<left || (left==right && table.at_or(b+col,0)>table.at_or(a+col,0)) { b } else { a };
}
fn linkable(tracks:List<Region>,row:u32,key:u32,col:u32,owner:u32)->Bool {
    if owner==0 || key==0 || key==col+1 || owner==row+1 { return true; }
    return tracks.at_or(owner-1,empty()).missed!=0;
}
record Build { children:Buffer<List<u32>>,parents:Buffer<List<u32>>,candidates:Buffer<Link>, }
record Context { table:List<u32>,tracks:List<Region>,pairs:List<u32>,main:List<u32>,threshold:f64, }
fn add_link(b:Build,row:u32,col:u32,weight:f64)->Build {
    let a=b.children.at_or(row,[]).concat([col]);
    let p=b.parents.at_or(col,[]).concat([row]);
    return Build{children:b.children.set(row,a),parents:b.parents.set(col,p),
        candidates:b.candidates.push(Link{row:row,col:col,weight:weight})};
}
fn link_row(ctx:Context,items:List<Region>,row:u32,b:Build)->Build {
    let t=ctx.tracks.at_or(row,empty());
    let key=ctx.main.at_or(row,0);
    let offset=alignment(ctx.table,row,length(items)+1,key);
    var out:Build=b;
    for d in items {
        let count=f64_from_u32(ctx.table.at_or(offset+d.col+1,0));
        if count>0f64 && count>=ctx.threshold*m.min(d.area,t.area) &&
            linkable(ctx.tracks,row,key,d.col,ctx.pairs.at_or(d.col,0)) {
            out=add_link(out,row,d.col,count/m.max(t.area,d.area));
        }
    }
    return out;
}
fn links(f:Frame,tracks:List<Region>,items:List<Region>,pairs:List<u32>,main:List<u32>,o:Options)->Links {
    let stride=length(items)+1;
    let table=intersections(f,tracks,stride,o.time);
    let ctx=Context{tracks:tracks,pairs:pairs,main:main,threshold:o.overlap,table:table};
    let initial=Build{children:buffer_fill(length(tracks),[]),parents:buffer_fill(length(items),[]),candidates:Buffer.empty()};
    let out=repeat_until(length(tracks),initial,fn(b)=>false,fn(i)=>fn(b)=>link_row(ctx,items,i,b));
    return Links{children:out.children.freeze(),parents:out.parents.freeze(),candidates:out.candidates.freeze()};
}
record Match { pairs:List<u32>,main:List<u32>,weights:List<f64>,done:Bool, }
fn recover(q:Match,l:Links)->Match {
    var best:Link=Link{row:0,col:0,weight:0f64};
    for c in l.candidates {
        if c.weight>best.weight && q.main.at_or(c.row,0)==0 && q.pairs.at_or(c.col,0)==0 &&
            (length(l.children.at_or(c.row,[]))>1 || length(l.parents.at_or(c.col,[]))>1) { best=c; }
    }
    if best.weight==0f64 { return Match{..q,done:true}; }
    return Match{done:false,pairs:buffer(q.pairs).set(best.col,best.row+1).freeze(),
        main:buffer(q.main).set(best.row,best.col+1).freeze(),weights:buffer(q.weights).set(best.col,best.weight).freeze()};
}
record Batch { items:List<Region>,next:f64,overflow:Bool, }
fn update(d:Region,t:Region,time:f64,penalty:f64)->Region {
    let dt=time-t.time;
    return Region{..d,id:t.id,time:time,vx:(d.x-t.x)/dt,vy:(d.y-t.y)/dt,
        confidence:(1f64-penalty)/(1f64+0.25f64*f64_from_u32(t.missed))};
}
fn assign_ids(tracks:List<Region>,items:List<Region>,q:Match,costs:List<List<f64>>,o:Options)->Batch {
    var next:f64=o.next;
    var out:Buffer<Region>=Buffer.empty();
    for d in items {
        let row=q.pairs.at_or(d.col,0);
        if row>0 {
            let weight=q.weights.at_or(d.col,0f64);
            let penalty=if weight>0f64 { 1f64-weight } else { costs.at_or(row-1,[]).at_or(d.col,0f64) };
            out=out.push(update(d,tracks.at_or(row-1,empty()),o.time,penalty));
        } else {
            out=out.push(Region{..d,id:n.uint32(next),time:o.time,confidence:0.5f64});
            next=next+1f64;
        }
    }
    return Batch{items:out.freeze(),next:next,overflow:next>4294967296f64};
}
fn ordered(items:List<Region>,by_age:Bool)->List<Region> {
    var out:Buffer<Region>=buffer_fill(length(items),empty());
    for a in items {
        var rank:u32=0;
        for b in items {
            let before=if by_age && a.missed!=b.missed { b.missed<a.missed } else { b.id<a.id };
            if before { rank=rank+1; }
        }
        out=out.set(rank,a);
    }
    return out.freeze();
}
fn retain(tracks:List<Region>,visible:List<Region>,matched:List<u32>,o:Options)->List<Region> {
    var pending:Buffer<Region>=Buffer.empty();
    var i:u32=0;
    for t in tracks {
        if matched.at_or(i,0)==0 && t.missed<o.missed { pending=pending.push(Region{..t,missed:t.missed+1}); }
        i=i+1;
    }
    var out:Buffer<Region>=buffer(visible);
    for t in ordered(pending.freeze(),true) {
        if out.len()<o.limit { out=out.push(t); }
    }
    return ordered(out.freeze(),false);
}
record Event { kind:String,prior:List<u32>,after:List<u32>,center:List<f64>,missed:u32, }
fn event(kind:String,prior:List<Region>,after:List<Region>,missed:u32)->Event {
    let subjects=if length(after)>0 { after } else { prior };
    var area:f64=0f64;
    var x:f64=0f64;
    var y:f64=0f64;
    for t in subjects {
        area=area+t.area;
        x=x+t.x*t.area;
        y=y+t.y*t.area;
    }
    return Event{kind:kind,prior:prior.map(fn(t)=>t.id).sort(),after:after.map(fn(t)=>t.id).sort(),
        center:[x/area,y/area],missed:missed};
}
fn events(tracks:List<Region>,visible:List<Region>,q:Match,l:Links)->List<Event> {
    var out:Buffer<Event>=Buffer.empty();
    var row:u32=0;
    for children in l.children {
        if length(children)>1 {
            out=out.push(event("split",[tracks.at_or(row,empty())],children.map(fn(i)=>visible.at_or(i,empty())),0));
        }
        row=row+1;
    }
    var col:u32=0;
    for parents in l.parents {
        if length(parents)>1 {
            out=out.push(event("merge",parents.map(fn(i)=>tracks.at_or(i,empty())),[visible.at_or(col,empty())],0));
        }
        col=col+1;
    }
    row=0;
    for t in tracks {
        let children=l.children.at_or(row,[]);
        let related=length(children)>1 || length(l.parents.at_or(children.at_or(0,length(visible)),[]))>1;
        if t.missed==0 && q.main.at_or(row,0)==0 && !related { out=out.push(event("disappear",[t],[],0)); }
        row=row+1;
    }
    for d in visible {
        let parents=l.parents.at_or(d.col,[]);
        let related=length(parents)>1 || length(l.children.at_or(parents.at_or(0,length(tracks)),[]))>1;
        let owner=q.pairs.at_or(d.col,0);
        if owner>0 && !related {
            let t=tracks.at_or(owner-1,empty());
            if t.missed>0 { out=out.push(event("reappear",[t],[d],t.missed)); }
        }
    }
    return out.freeze();
}
record Output { tracks:List<Region>,visible:List<Region>,events:List<Event>,next:f64,overflow:Bool,labels:List<u32>,previous:List<u32>, }
fn finish(f:Frame,b:Batch,tracks:List<Region>,changes:List<Event>)->Output {
    let ids=b.items.map(fn(d)=>d.id);
    var rows:Buffer<u32>=zeros(length(ids)+1);
    var i:u32=1;
    for t in tracks {
        if t.missed==0 { rows=rows.set(t.col+1,i); }
        i=i+1;
    }
    let indices=rows.freeze();
    return Output{tracks:tracks,visible:ordered(b.items,false),events:changes,next:b.next,overflow:b.overflow,
        labels:f.labels.map(fn(id)=>if id==0 { 0 } else { ids.at_or(id-1,0) }),
        previous:f.labels.map(fn(id)=>indices.at_or(id,0))};
}
pub fn advance(f:Frame,tracks:List<Region>,items:List<Region>,o:Options)->Output {
    let forbidden=f64_from_u32(length(tracks)+2);
    let costs=tracks.map(fn(t)=>items.map(fn(d)=>cost(t,d,o,forbidden)));
    let pairs=assignment.solve(costs,length(items));
    let main=primary(pairs,length(tracks));
    let l=links(f,tracks,items,pairs,main,o);
    let initial=Match{pairs:pairs,main:main,weights:buffer_fill(length(items),0f64).freeze(),done:false};
    let q=repeat_until(length(items),initial,fn(a)=>a.done,fn(i)=>fn(a)=>recover(a,l));
    let batch=assign_ids(tracks,items,q,costs,o);
    let next=retain(tracks,batch.items,q.main,o);
    return finish(f,batch,next,events(tracks,batch.items,q,l));
}
pub fn timestamp(frame:f64,fps:f64)->f64 { return frame/fps; }
record Budget { regions:u32,vertices:u32, }
pub fn budget(old:Budget,counts:List<List<u32>>,contours:Bool)->Budget {
    var vertices:u32=old.vertices;
    if contours {
        for rings in counts {
            for size in rings { vertices=vertices+size; }
        }
    }
    return Budget{regions:old.regions+length(counts),vertices:vertices};
}
