module StudioPortfieldSolver;
import "portfield_tiles.ink" as t;
import "portfield_graph.ink" as h;
import "portfield_sample.ink" as s;
import "geometry_profile.ink" as g;
import "js_math.ink" as m;

record Grid {w:u32,h:u32,wrapX:Bool,wrapZ:Bool,active:List<Bool>,boundary:List<u32>,seed:u32,key:u32,limit:u32,back:u32,}
record Rule {cell:u32,tiles:List<u32>,direction:u32,socket:u32,error:u32,}
record Model {grid:Grid,lib:t.Library,rank:List<u32>,order:List<u32>,adjacent:List<List<u32>>,}
record Entry {bits:t.Bits,allowed:t.Bits,total:f64,score:f64,}
record Cache {items:Map<u64,List<Entry>>,counts:Buffer<u32>,checks:u32,last:Entry,}
fn blank()->Entry {return Entry{bits:t.empty(),allowed:t.empty(),total:0f64,score:0f64};}
fn cache()->Cache {return Cache{items:Map.empty(),counts:buffer_fill(5,0),checks:0,last:blank()};}
fn calculate(bits:t.Bits,ids:List<u32>,direction:u32,lib:t.Library)->Entry {
    let weights=ids.map(fn(i)=>t.weight(lib.tiles,i));
    if direction==4 {
        let sum=foldl(weights,0f64,fn(w)=>fn(q)=>q+w);
        let logs=foldl(weights,0f64,fn(w)=>fn(q)=>q+w*m.log(w));
        return Entry{bits:bits,allowed:t.empty(),total:sum,score:m.log(sum)-logs/sum};
    }
    let table=lib.compatibility.at_or(direction,[]);
    let allowed=foldl(ids,t.empty(),fn(i)=>fn(q)=>t.union(q,table.at_or(i,t.empty())));
    return Entry{..blank(),bits:bits,allowed:allowed};
}
fn lookup(q:Cache,bits:t.Bits,dir:u32,lib:t.Library)->Cache {
    let key=t.key(bits)*5+word_widen_u32_to_u64(dir);
    let bucket=q.items.get_or(key,[]);
    let old=foldl(bucket,blank(),fn(e)=>fn(prev)=>if t.equal(e.bits,bits) {e} else {prev});
    if !t.none(old.bits) {return Cache{..q,last:old};}
    let ids=t.members(bits,length(lib.tiles));
    let entry=calculate(bits,ids,dir,lib);
    let count=q.counts.at_or(dir,0);
    let checks=q.checks+length(ids);
    if count>=4096 {return Cache{..q,last:entry,checks:checks};}
    return Cache{items:q.items.set(key,bucket.concat([entry])),counts:q.counts.set(dir,count+1),checks:checks,last:entry};
}
fn charge(q:Cache,n:u32)->Cache {return Cache{..q,checks:q.checks+n};}
fn adjacent(i:u32,d:u32,c:Grid)->u32 {
    let n=c.w*c.h;
    let x=rem_or(i,c.w,0);
    let z=quot_or(i,c.w,0);
    if (!c.wrapX && ((d==3 && x==0) || (d==1 && x+1==c.w))) ||
        (!c.wrapZ && ((d==0 && z==0) || (d==2 && z+1==c.h))) {return n;}
    let a=rem_or(x+c.w+(if d==1 {2} else {if d==3 {0} else {1}})-1,c.w,0);
    let b=rem_or(z+c.h+(if d==2 {2} else {if d==0 {0} else {1}})-1,c.h,0);
    let other=b*c.w+a;
    return if c.active.at_or(other,false) {other} else {n};
}
fn model(c:Grid,lib:t.Library)->Model {
    let ids=g.indices(c.w*c.h);
    let keys=ids.map(fn(i)=>word_widen_u32_to_u64(t.decimal(c.seed,i))*65536+word_widen_u32_to_u64(i));
    let order=keys.sort().map(fn(key)=>word_narrow_u64_to_u32(key&65535));
    var ranks:Buffer<u32>=buffer_fill(length(ids),0);
    var rank:u32=0;
    for i in order {ranks=ranks.set(i,rank);rank=rank+1;}
    let neighbors=ids.map(fn(i)=>g.indices(4).map(fn(d)=>adjacent(i,d,c)));
    return Model{grid:c,lib:lib,rank:ranks.freeze(),order:order,adjacent:neighbors};
}
record Update {cell:u32,old:t.Bits,}
record Trail {items:Buffer<Update>,size:u32,capacity:u32,}
record Choice {cell:u32,marker:u32,remaining:t.Bits,}
record Stack {items:Buffer<Choice>,size:u32,}
record Wave {items:Buffer<u32>,size:u32,cursor:u32,capacity:u32,marks:Buffer<u32>,version:u32,}
record State {domains:Buffer<t.Bits>,scores:Buffer<f64>,cache:Cache,heap:h.Heap,trail:Trail,stack:Stack,wave:Wave,
    status:u32,conflict:u32,dir:u32,decisions:u32,backtracks:u32,draws:u32,}
fn choice()->Choice {return Choice{cell:0,marker:0,remaining:t.empty()};}
fn start(n:u32)->State {
    let trail=Trail{items:Buffer.empty(),capacity:0,size:0};
    let stack=Stack{items:buffer_fill(n,choice()),size:0};
    let wave=Wave{items:buffer_fill(n,0),size:0,capacity:n,cursor:0,marks:buffer_fill(n,0),version:1};
    return State{domains:buffer_fill(n,t.empty()),scores:buffer_fill(n,0f64),cache:cache(),heap:h.Heap{items:Buffer.empty(),capacity:0,size:0},
        trail:trail,stack:stack,wave:wave,status:0,conflict:n,dir:4,decisions:0,backtracks:0,draws:0};
}

fn register(q:State,cell:u32,ctx:Model)->State {
    let bits=q.domains.at_or(cell,t.empty());
    if !t.many(bits) {return q;}
    let next=lookup(q.cache,bits,4,ctx.lib);
    let score=next.last.score;
    let item=h.Edge{cell:ctx.rank.at_or(cell,0),cost:score};
    return State{..q,cache:next,heap:h.push(q.heap,item),scores:q.scores.set(cell,score)};
}
fn save(q:Trail,cell:u32,bits:t.Bits)->Trail {
    let item=Update{cell:cell,old:bits};
    if q.size==q.capacity {return Trail{items:q.items.push(item),size:q.size+1,capacity:q.capacity+1};}
    return Trail{..q,items:q.items.set(q.size,item),size:q.size+1};
}
fn assign(q:State,cell:u32,bits:t.Bits,ctx:Model)->State {
    let before=q.domains.at_or(cell,t.empty());
    let trail=save(q.trail,cell,before);
    return register(State{..q,trail:trail,domains:q.domains.set(cell,bits)},cell,ctx);
}
fn enqueue(w:Wave,cell:u32)->Wave {
    if w.marks.at_or(cell,0)==w.version {return w;}
    let marks=w.marks.set(cell,w.version);
    if w.size==w.capacity {return Wave{..w,items:w.items.push(cell),marks:marks,size:w.size+1,capacity:w.capacity+1};}
    return Wave{..w,items:w.items.set(w.size,cell),marks:marks,size:w.size+1};
}
fn restrict(q:State,cell:u32,d:u32,socket:u32,self:Bool,ctx:Model)->State {
    let domain=q.domains.at_or(cell,t.empty());
    let ids=t.members(domain,length(ctx.lib.tiles));
    var bits:t.Bits=t.empty();
    for i in ids {
        let tile=ctx.lib.tiles.at_or(i,t.Tile{weight:0f64,sockets:[]});
        let valid=if self {t.contains(ctx.lib.compatibility.at_or(d,[]).at_or(i,t.empty()),i)} else {tile.sockets.at_or(d,0)==socket};
        if valid {bits=t.union(bits,t.bit(i));}
    }
    return State{..q,cache:charge(q.cache,length(ids)),domains:q.domains.set(cell,bits)};
}
fn initial(q:State,cell:u32,full:t.Bits,ctx:Model)->State {
    if (q.status!=0 || q.cache.checks>ctx.grid.limit) || !ctx.grid.active.at_or(cell,false) {return q;}
    var out:State=State{..q,domains:q.domains.set(cell,full)};
    let neighbors=ctx.adjacent.at_or(cell,[]);
    for d in g.indices(4) {
        let next=neighbors.at_or(d,0);
        let label=ctx.grid.boundary.at_or(d,0);
        if next==cell || (next==length(ctx.order) && label!=0) {out=restrict(out,cell,d,label,next==cell,ctx);}
    }
    return out;
}
fn constrain(q:State,r:Rule,ctx:Model)->State {
    if (q.status!=0 || q.cache.checks>ctx.grid.limit) {return q;}
    if r.error!=0 {return State{..q,status:r.error};}
    if r.direction<4 {return restrict(q,r.cell,r.direction,r.socket,false,ctx);}
    let bits=t.intersect(q.domains.at_or(r.cell,t.empty()),t.domain(r.tiles));
    return State{..q,domains:q.domains.set(r.cell,bits)};
}
fn seed(q:State,cell:u32,ctx:Model)->State {
    if (q.status!=0 || q.cache.checks>ctx.grid.limit) || !ctx.grid.active.at_or(cell,false) {return q;}
    if t.none(q.domains.at_or(cell,t.empty())) {return State{..q,status:2,conflict:cell};}
    return register(State{..q,wave:enqueue(q.wave,cell)},cell,ctx);
}
fn relax(q:State,cell:u32,d:u32,ctx:Model)->State {
    let other=ctx.adjacent.at_or(cell,[]).at_or(d,0);
    if other==cell || other==length(ctx.order) || q.conflict<length(ctx.order) || (q.status!=0 || q.cache.checks>ctx.grid.limit) {return q;}
    let bits=q.domains.at_or(cell,t.empty());
    let old=q.domains.at_or(other,t.empty());
    let updated=lookup(charge(q.cache,1),bits,d,ctx.lib);
    let after=t.intersect(old,updated.last.allowed);
    let next=State{..q,cache:updated};
    if t.equal(old,after) {return next;}
    if t.none(after) {return State{..next,conflict:other,dir:rem_or(d+2,4,0)};}
    return assign(State{..next,wave:enqueue(next.wave,other)},other,after,ctx);
}
fn dequeue(w:Wave,cell:u32)->Wave {
    return Wave{..w,cursor:w.cursor+1,marks:w.marks.set(cell,0)};
}
fn propagate(q:State,ctx:Model)->State {
    let cell=q.wave.items.at_or(q.wave.cursor,0);
    let init=State{..q,wave:dequeue(q.wave,cell)};
    return foldl(g.indices(4),init,fn(d)=>fn(state)=>relax(state,cell,d,ctx));
}
fn spread(q:State,ctx:Model)->State {
    return repeat_until(ctx.grid.limit+length(ctx.order)+1,q,
        fn(v)=>v.wave.cursor>=v.wave.size || v.conflict<length(ctx.order) || (v.status!=0 || v.cache.checks>ctx.grid.limit),
        fn(i)=>fn(v)=>propagate(v,ctx));
}
record Draw {remaining:f64,chosen:t.Bits,checks:u32,}
fn draw(old:Draw,i:u32,lib:t.Library)->Draw {
    if !t.none(old.chosen) {return old;}
    let next=old.remaining-t.weight(lib.tiles,i);
    return Draw{remaining:next,checks:old.checks+1,chosen:if next<0f64 {t.bit(i)} else {t.empty()}};
}
fn attempt(q:State,ctx:Model,decision:Choice)->State {
    let entry=lookup(q.cache,decision.remaining,4,ctx.lib);
    let chance=s.random(ctx.grid.key,q.draws)*entry.last.total;
    let ids=t.members(decision.remaining,length(ctx.lib.tiles));
    let init=Draw{remaining:chance,chosen:t.empty(),checks:0};
    let pick=foldl(ids,init,fn(i)=>fn(state)=>draw(state,i,ctx.lib));
    let chosen=if t.none(pick.chosen) {t.bit(ids.at_or(0,0))} else {pick.chosen};
    let update=Choice{..decision,remaining:t.exclude(decision.remaining,chosen)};
    let stack=Stack{size:q.stack.size,items:q.stack.items.set(q.stack.size-1,update)};
    let version=q.wave.version+1;
    let wave=Wave{..q.wave,cursor:0,size:0,version:version};
    let ready=State{..q,stack:stack,wave:enqueue(wave,decision.cell),conflict:length(ctx.order),dir:4,draws:q.draws+1,cache:charge(entry,pick.checks)};
    return spread(assign(ready,decision.cell,chosen,ctx),ctx);
}
fn decide(q:State,ctx:Model)->State {
    if q.heap.size==0 {return State{..q,status:1};}
    let item=q.heap.items.at_or(0,h.zero());
    let cell=ctx.order.at_or(item.cell,0);
    let domain=q.domains.at_or(cell,t.empty());
    let next=State{..q,heap:h.pop(q.heap)};
    if !t.many(domain) || item.cost!=next.scores.at_or(cell,0f64) {return next;}
    let decision=Choice{cell:cell,marker:next.trail.size,remaining:domain};
    let size=next.stack.size+1;
    let stack=Stack{..next.stack,size:size};
    return attempt(State{..next,stack:stack,decisions:next.decisions+1},ctx,decision);
}
fn undo(q:State,ctx:Model)->State {
    let update=q.trail.items.at_or(q.trail.size-1,Update{cell:0,old:t.empty()});
    let size=q.trail.size-1;
    let trail=Trail{..q.trail,size:size};
    return register(State{..q,trail:trail,domains:q.domains.set(update.cell,update.old)},update.cell,ctx);
}
fn retry(q:State,ctx:Model)->State {
    if q.stack.size==0 {return State{..q,status:2};}
    let decision=q.stack.items.at_or(q.stack.size-1,choice());
    let restored=repeat_until(q.trail.size,q,fn(state)=>state.trail.size<=decision.marker,fn(i)=>fn(state)=>undo(state,ctx));
    if t.none(decision.remaining) {
        let size=restored.stack.size-1;
        return State{..restored,stack:Stack{..restored.stack,size:size}};
    }
    if restored.cache.checks>ctx.grid.limit {return restored;}
    if restored.backtracks>=ctx.grid.back {return State{..restored,status:3};}
    return attempt(State{..restored,backtracks:restored.backtracks+1},ctx,decision);
}
fn advance(q:State,ctx:Model)->State {
    if q.conflict<length(ctx.order) {return retry(q,ctx);}
    return decide(q,ctx);
}
record Output {status:u32,conflict:u32,dir:u32,decisions:u32,backtracks:u32,checks:u32,ids:List<u32>,}
fn finish(q:State,ctx:Model)->Output {
    let exhausted=q.cache.checks>ctx.grid.limit;
    let status:u32=if exhausted {4} else {q.status};
    let n=length(ctx.lib.tiles);
    let ids=if status==1 {q.domains.freeze().map(fn(bits)=>t.members(bits,n).at_or(0,n))} else {[]};
    return Output{status:status,conflict:q.conflict,dir:q.dir,decisions:q.decisions,backtracks:q.backtracks,
        checks:if exhausted {ctx.grid.limit} else {q.cache.checks},ids:ids};
}
pub fn solve(lib:t.Library,c:Grid,rules:List<Rule>)->Output {
    let ctx=model(c,lib);
    let ids=g.indices(length(ctx.order));
    let full=t.domain(g.indices(length(lib.tiles)));
    let base=foldl(ids,start(length(ids)),fn(i)=>fn(q)=>initial(q,i,full,ctx));
    let pinned=foldl(rules,base,fn(rule)=>fn(q)=>constrain(q,rule,ctx));
    let ready=foldl(ids,pinned,fn(i)=>fn(q)=>seed(q,i,ctx));
    let first=spread(ready,ctx);
    if (first.status!=0 || first.cache.checks>ctx.grid.limit) || first.conflict<length(ids) {return finish(State{..first,status:if first.status==0 {2} else {first.status}},ctx);}
    let init=State{..first,trail:Trail{..first.trail,size:0}};
    let end=repeat_until(c.limit*6+length(ids)*4+1,init,fn(q)=>(q.status!=0 || q.cache.checks>ctx.grid.limit),fn(i)=>fn(q)=>advance(q,ctx));
    return finish(end,ctx);
}
