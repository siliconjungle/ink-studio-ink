module StudioPhysicsSand;

import "physics_matter.ink" as matter;
import "geometry_math.ink" as g;
import "rig.ink" as r;
import "particle_stage.ink" as pool;
import "marks.ink" as marks;

// k9-matter.js, KIT.sand. Every grain owns a pool index even after a
// subsequent pour wraps that index. The most recent put in *update*
// order wins the visible slot. Columns remember ground at first access.
record Grain {i:u32,body:matter.Body,col:f32,jx:f64,jz:f64,}
record Column {ix:f64,iz:f64,base:f64,grains:List<Grain>,}
record Sand {
    stage:pool.Stage,cell:f64,slope:f64,columns:List<Column>,falling:List<Grain>,count:u32,dirty:Bool,
}
// KIT.sand
pub fn sand(stage:pool.Stage,cell:f64,slope:f64)->Sand {
    return Sand{stage:stage,cell:if cell==0f64 {0.16f64} else {cell},slope:if slope==0f64 {1.6f64} else {slope},
        columns:[],falling:[],count:0,dirty:false};
}
record Pour {seed:u32,cursor:u32,falling:Buffer<Grain>,}
record Source {p:r.Point,spread:f64,cell:f64,first:u32,n:u32,palette:List<f32>,}
fn grain(q:Pour,source:Source)->Pour {
    let x=g.rnd(q.seed);
    let y=g.rnd(x.state);
    let z=g.rnd(y.state);
    let vx=g.rnd(z.state);
    let vz=g.rnd(vx.state);
    let color=g.rnd(vz.state);
    let jx=g.rnd(color.state);
    let jz=g.rnd(jx.state);
    let d=source.spread;
    let p=r.add(source.p,r.point((x.value-0.5f64)*d,y.value*0.3f64,(z.value-0.5f64)*d));
    let v=r.point((vx.value-0.5f64)*0.6f64,-1f64,(vz.value-0.5f64)*0.6f64);
    let slot=g.unsigned(floor(color.value*f64_from_u32(length(source.palette))));
    let next=Grain{i:source.first+q.cursor,body:matter.Body{x:p,v:v},col:source.palette.at_or(slot,0.0),
        jx:(jx.value-0.5f64)*source.cell*0.5f64,jz:(jz.value-0.5f64)*source.cell*0.5f64};
    return Pour{seed:jz.state,cursor:rem_or(q.cursor+1,source.n,0),falling:q.falling.push(next)};
}
pub fn pour(s:Sand,p:r.Point,n:u32,palette:List<u32>,spread:f64)->Sand {
    let st=s.stage;
    let colors=st.colors;
    let src=Source{p:p,first:st.pool.first,n:st.pool.n,cell:s.cell,spread:if spread==0f64 {0.3f64} else {spread},
        palette:palette.map(fn(i)=>colors.at_or(i,0.0))};
    let q=Pour{seed:st.seed,cursor:st.cursor,falling:buffer(s.falling)};
    let issued=repeat_until(n,q,fn(row)=>false,fn(i)=>fn(row)=>grain(row,src));
    let next=pool.Stage{..st,cursor:issued.cursor,seed:issued.seed};
    return Sand{..s,stage:next,count:s.count+n,falling:issued.falling.freeze()};
}
fn column(ix:f64,iz:f64,base:f64)->Column {
    return Column{ix:ix,iz:iz,base:base,grains:[]};
}
fn center(i:f64,cell:f64)->f64 {return (i+0.5f64)*cell;}
pub fn top(c:Column,cell:f64)->f64 {return c.base+f64_from_u32(length(c.grains))*cell*0.8f64;}
record Height {next:Sand,value:f64,}
pub fn heightAt(s:Sand,x:f64,z:f64,ground:fn(f64,f64)->f64)->Height {
    let ix=floor(x/s.cell);
    let iz=floor(z/s.cell);
    var found:Bool=false;
    var value:f64=0f64;
    for c in s.columns {
        if c.ix==ix && c.iz==iz {found=true;value=top(c,s.cell);}
    }
    if found {return Height{next:s,value:value};}
    let base=ground(center(ix,s.cell),center(iz,s.cell));
    return Height{next:Sand{..s,columns:s.columns.concat([column(ix,iz,base)])},value:base};
}

// The index is scratch only. The stored columns are in JavaScript Map
// insertion order, including empty neighbours discovered during a pass.
record Slot {x:f64,z:f64,i:u32,}
record Write {i:u32,p:r.Point,size:f64,col:f32,}
record Work {
    table:Map<u64,List<Slot>>,cols:Buffer<Column>,n:u32,draws:Buffer<Write>,moved:Bool,dirty:Bool,
}
fn bits(x:f64)->u64 {return if x==0f64 {0} else {f64_bits(x)};}
fn hash(x:f64,z:f64)->u64 {return bits(x)*1099511628211^bits(z);}
fn start(s:Sand)->Work {
    var table:Map<u64,List<Slot>>=Map.empty();
    if !s.dirty && length(s.falling)==0 {
        return Work{table:table,cols:Buffer.empty(),n:0,draws:Buffer.empty(),moved:false,dirty:false};
    }
    var i:u32=0;
    for c in s.columns {
        let key=hash(c.ix,c.iz);
        let row=Slot{x:c.ix,z:c.iz,i:i};
        let slots=table.get_or(key,[]);
        table=table.set(key,slots.concat([row]));
        i=i+1;
    }
    return Work{table:table,cols:buffer(s.columns),n:i,draws:Buffer.empty(),moved:false,dirty:s.dirty};
}
fn index(slots:List<Slot>,x:f64,z:f64,n:u32)->u32 {
    return foldl(slots,n,fn(row)=>fn(i)=>if row.x==x && row.z==z {row.i} else {i});
}
fn add(q:Work,x:f64,z:f64,base:f64)->Work {
    let key=hash(x,z);
    let slots=q.table.get_or(key,[]);
    let table=q.table.set(key,slots.concat([Slot{x:x,z:z,i:q.n}]));
    return Work{..q,table:table,n:q.n+1,cols:q.cols.push(column(x,z,base))};
}
fn place(q:Work,i:u32,gr:Grain,cell:f64)->Work {
    let old=q.cols.at_or(i,column(0f64,0f64,0f64));
    let c=Column{..old,grains:old.grains.concat([gr])};
    let p=r.point(center(c.ix,cell)+gr.jx,top(c,cell)-cell*0.4f64,center(c.iz,cell)+gr.jz);
    let draw=Write{i:gr.i,p:p,size:cell*0.62f64,col:gr.col};
    return Work{..q,cols:q.cols.set(i,c),draws:q.draws.push(draw),dirty:true};
}
fn paint(st:pool.Stage,draws:List<Write>)->pool.Stage {
    if length(draws)==0 {return st;}
    var surface:pool.Surface=pool.surface(st);
    for draw in draws {
        if !st.physicsOwned.at_or(draw.i,false) {
            surface=pool.put(surface,draw.i,pool.particle(draw.p),marks.round_mark(draw.size),draw.col);
        }
    }
    return pool.publish(st,surface);
}

fn ids(n:u32)->List<u32> {
    let positions:Buffer<u32>=buffer_fill(n,0);
    return positions.freeze().map_indexed(fn(i)=>fn(value)=>i);
}
fn empty()->Grain {
    return Grain{i:0,body:matter.Body{x:r.zero(),v:r.zero()},col:0.0,jx:0f64,jz:0f64};
}
fn pushAir(q:Work,gr:Grain,cell:f64)->Work {
    return Work{..q,draws:q.draws.push(Write{i:gr.i,p:gr.body.x,size:cell*0.55f64,col:gr.col})};
}
record Flight {work:Work,active:Buffer<Grain>,}
record Target {slot:u32,x:f64,z:f64,fresh:Bool,}
fn destination(slots:List<Slot>,n:u32,x:f64,z:f64)->Target {
    let k=index(slots,x,z,n);
    return Target{slot:k,x:x,z:z,fresh:k==n};
}
fn arrive(f:Flight,gr:Grain,target:Target,base:f64,cell:f64)->Flight {
    let q=if target.fresh {add(f.work,target.x,target.z,base)} else {f.work};
    let stack=q.cols.at_or(target.slot,column(0f64,0f64,0f64));
    if gr.body.x.y<=top(stack,cell) {return Flight{work:place(q,target.slot,gr,cell),active:f.active};}
    return Flight{work:pushAir(q,gr,cell),active:f.active.push(gr)};
}
fn falling(s:Sand,dt:f64)->List<Grain> {
    let n=length(s.falling);
    let source=s.falling;
    return ids(n).map(fn(i)=>advance(source.at_or(n-1-i,empty()),dt));
}
fn advance(gr:Grain,dt:f64)->Grain {return Grain{..gr,body:matter.fall(gr.body,dt)};}
record Landing {flight:Flight,target:Target,}
fn destinationOf(f:Flight,gr:Grain,cell:f64)->Landing {
    let x=floor(gr.body.x.x/cell);
    let z=floor(gr.body.x.z/cell);
    let slots=f.work.table.get_or(hash(x,z),[]);
    let t=destination(slots,f.work.n,x,z);
    return Landing{flight:f,target:t};
}
fn survivors(active:Buffer<Grain>)->List<Grain> {
    let backwards=active.freeze();
    let count=length(backwards);
    return backwards.map_indexed(fn(i)=>fn(row)=>backwards.at_or(count-1-i,row));
}
fn slide(q:Work,i:u32,c:Column,slots:List<u32>,heights:List<f64>,cell:f64,slope:f64)->Work {
    let way=matter.sand_direction(top(c,cell),heights,cell,slope);
    if way==4 {return q;}
    let count=length(c.grains);
    let gr=c.grains.at_or(count-1,empty());
    let reduced=Column{..c,grains:c.grains.take(count-1)};
    let next=Work{..q,cols:q.cols.set(i,reduced),moved:true};
    return place(next,slots.at_or(way,0),gr,cell);
}
record Neighbours {work:Work,targets:List<Target>,}
fn requests(q:Work,i:u32)->Neighbours {
    let c=q.cols.at_or(i,column(0f64,0f64,0f64));
    if length(c.grains)==0 {return Neighbours{work:q,targets:[]};}
    let east=destination(q.table.get_or(hash(c.ix+1f64,c.iz),[]),q.n,c.ix+1f64,c.iz);
    let west=destination(q.table.get_or(hash(c.ix-1f64,c.iz),[]),q.n,c.ix-1f64,c.iz);
    let north=destination(q.table.get_or(hash(c.ix,c.iz+1f64),[]),q.n,c.ix,c.iz+1f64);
    let south=destination(q.table.get_or(hash(c.ix,c.iz-1f64),[]),q.n,c.ix,c.iz-1f64);
    return Neighbours{work:q,targets:[east,west,north,south]};
}
fn redistribute(prev:Work,i:u32,cell:f64,slope:f64,targets:List<Target>,bases:List<f64>)->Work {
    if length(targets)==0 {return prev;}
    let c=prev.cols.at_or(i,column(0f64,0f64,0f64));
    var q:Work=prev;
    var slots:Buffer<u32>=Buffer.empty();
    var heights:Buffer<f64>=Buffer.empty();
    var k:u32=0;
    for t in targets {
        let slot=if t.fresh {q.n} else {t.slot};
        if t.fresh {q=add(q,t.x,t.z,bases.at_or(k,0f64));}
        let neighbour=q.cols.at_or(slot,c);
        slots=slots.push(slot);
        heights=heights.push(top(neighbour,cell));
        k=k+1;
    }
    return slide(q,i,c,slots.freeze(),heights.freeze(),cell,slope);
}
fn done(s:Sand,q:Work,falling:List<Grain>)->Sand {
    if !s.dirty && length(s.falling)==0 {return s;}
    let dirty=q.dirty && (q.moved || length(falling)>0);
    let next=paint(s.stage,q.draws.freeze());
    return Sand{..s,stage:next,falling:falling,columns:q.cols.freeze(),dirty:dirty};
}
pub fn update(s:Sand,dt:f64,ground:fn(f64,f64)->f64)->Sand {
    let cell=s.cell;
    var f:Flight=Flight{work:start(s),active:Buffer.empty()};
    for gr in falling(s,dt) {
        let landing=destinationOf(f,gr,cell);
        let t=landing.target;
        let base=if t.fresh {ground(center(t.x,cell),center(t.z,cell))} else {0f64};
        f=arrive(landing.flight,gr,t,base,cell);
    }
    let live=survivors(f.active);
    var q:Work=f.work;
    // Each pass snapshots the old Map keys. Neighbours created during
    // this pass may only release grains on a later pass.
    for pass in 0..3 {
        let count=if q.dirty {q.n} else {0};
        for i in ids(count) {
            let plan=requests(q,i);
            let bases=plan.targets.map(fn(t)=>if t.fresh {ground(center(t.x,cell),center(t.z,cell))} else {0f64});
            q=redistribute(plan.work,i,cell,s.slope,plan.targets,bases);
        }
    }
    return done(s,q,live);
}
pub fn flat(s:Sand,dt:f64,height:f64)->Sand {
    return update(s,dt,fn(x,z)=>height);
}
