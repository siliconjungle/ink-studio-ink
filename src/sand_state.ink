module Studio.SandState;

import "sand_grid.ink" as g;
import "sand_materials.ink" as mat;
import "rig.ink" as r;
import "js_number.ink" as n;

record Blast {p:r.Point,radius:f64,power:f64,push:Bool,}
record Live {
    spec:g.Spec,material:Buffer<u32>,temp:Buffer<f64>,life:Buffer<u32>,tone:Buffer<u32>,baked:Buffer<u32>,
    stamp:Buffer<u32>,sid:u32,steps:u32,rng:u32,
    awake:Buffer<u32>,redraw:Buffer<u32>,chStamp:Buffer<u32>,changed:Buffer<u32>,
    uncovered:Buffer<u32>,events:Buffer<Blast>,pending:Buffer<Blast>,
    flying:List<g.Particle>,ages:List<u32>,flyDirty:Bool,
}
record Roll {s:Live,value:f64,}
pub fn roll(s:Live)->Roll {
    let next=mat.next(s.rng);
    return Roll{s:Live{..s,rng:next},value:mat.unit(next)};
}
// Read the buffers in place. Passing Live to another function transfers
// its ownership, while individual immutable configuration fields are shared.
pub fn row(spec:g.Spec,k:u32)->mat.Row {return spec.table.rows.at_or(k,spec.wall);}
pub fn kind(spec:g.Spec,k:u32)->u32 {return row(spec,k).state;}
pub fn heat(s:Live,i:u32,value:f64)->Live {return Live{..s,temp:s.temp.set(i,g.single(value))};}
pub fn offset(i:u32,amount:u32,add:Bool)->u32 {
    if add {return i+amount;}
    if amount>i {return 4294967295;}
    return i-amount;
}
pub fn neighbor(ncells:g.Size,i:u32,dir:u32)->u32 {
    let amount=if dir<2 {1} else {if dir<4 {ncells.x} else {ncells.x*ncells.z}};
    return offset(i,amount,(dir&1)!=0);
}
pub fn coords(dim:g.Size,i:u32)->g.Size {
    let row=n.uint32(f64_div(f64_from_u32(i),f64_from_u32(dim.x)));
    let y=n.uint32(f64_div(f64_from_u32(row),f64_from_u32(dim.z)));
    return g.Size{x:i-dim.x*row,y:y,z:row-y*dim.z};
}
pub fn asPoint(c:g.Size)->r.Point {return r.point(f64_from_u32(c.x),f64_from_u32(c.y),f64_from_u32(c.z));}
pub fn fromInt(k:i32)->u32 {return n.uint32(f64_from_i32(k));}

fn words(total:u32,value:u32)->Buffer<u32> {return buffer_fill(total,value);}
record Samples { values:Buffer<u32>,rng:u32, }
fn tones(q:g.Grid)->Samples {
    var data:Buffer<u32>=Buffer.empty();
    var seed:u32=mat.gridSeed(q.seed);
    for unused in q.material {
        seed=mat.next(seed);
        data=data.push(mat.tone(seed));
    }
    return Samples{values:data,rng:seed};
}
fn lifetime(spec:g.Spec,seed:u32)->Samples {
    var data:Buffer<u32>=Buffer.empty();
    var k:u32=seed;
    for m in spec.field.material {
        if m>1 {
            let result=mat.drawLife(row(spec,m),k);
            k=result.state;
            data=data.push(result.value);
        } else {data=data.push(0);}
    }
    return Samples{values:data,rng:k};
}
pub fn create(spec:g.Spec)->Live {
    let q=spec.field;
    let cells=g.volume(q.n);
    let parts=g.volume(g.chunks(q.n));
    let colors=tones(q);
    let lives=lifetime(spec,colors.rng);
    return Live{spec:spec,material:buffer(q.material),temp:buffer(q.temp),life:lives.values,
        tone:colors.values,baked:buffer(q.baked),stamp:words(cells,0),sid:0,steps:0,rng:lives.rng,
        awake:words(parts,6),redraw:words(parts,1),chStamp:words(parts,0),changed:Buffer.empty(),
        uncovered:Buffer.empty(),events:Buffer.empty(),pending:Buffer.empty(),flying:[],ages:[],flyDirty:false};
}
pub fn frame(s:Live)->g.Frame {
    return g.Frame{spec:s.spec,material:s.material.freeze(),temp:s.temp.freeze(),baked:s.baked.freeze(),
        tone:s.tone.freeze(),life:s.life.freeze(),redraw:s.redraw.freeze(),flying:s.flying,steps:s.steps};
}
fn chunkIndex(dim:g.Size,c:g.Size)->u32 {
    return g.index(dim,wrapping_shr(c.x,3),wrapping_shr(c.y,3),wrapping_shr(c.z,3));
}
pub fn chunkOf(dim:g.Size,i:u32)->u32 {return chunkIndex(g.chunks(dim),coords(dim,i));}
fn edge(c:g.Size,dir:u32)->Bool {
    let k=if dir<2 {c.x} else {if dir<4 {c.z} else {c.y}};
    return (k&7)==(dir&1)*7;
}
pub fn changed(s:Live,c:u32)->Live {
    let tag=s.steps+1;
    if s.chStamp.at_or(c,tag)==tag {return s;}
    return Live{..s,chStamp:s.chStamp.set(c,tag),changed:s.changed.push(c)};
}
fn mark(s:Live,i:u32)->Live {
    let dim=s.spec.field.n;
    let chunks=g.chunks(dim);
    let c=coords(dim,i);
    let j=chunkIndex(chunks,c);
    let w=changed(s,j);
    var mask:Buffer<u32>=w.redraw.set(j,1);
    for dir in 0..6 {
        if edge(c,dir) {
            let side=neighbor(chunks,j,dir);
            if side<g.volume(chunks) {mask=mask.set(side,1);}
        }
    }
    return Live{..w,redraw:mask};
}
fn uncover(s:Live,i:u32)->Live {
    return Live{..s,baked:s.baked.set(i,0),uncovered:s.uncovered.push(i)};
}
// Peel only the neighbours directly adjacent to the opened cell.
// Do not recurse through the whole connected solid.
pub fn touched(s:Live,i:u32)->Live {
    if s.baked.at_or(i,0)==0 {return mark(s,i);}
    let dim=s.spec.field.n;
    var next:Live=uncover(s,i);
    for direction in 0..6 {
        let j=neighbor(dim,i,direction);
        if next.baked.at_or(j,0)!=0 {next=mark(uncover(next,j),j);}
    }
    return mark(next,i);
}

fn nearAxis(start:u32,delta:u32)->u32 {
    if delta==0 {return offset(start,1,false);}
    return start+(delta-1);
}
fn awaken(values:Buffer<u32>,dim:g.Size,c:g.Size,x:u32,y:u32,z:u32)->Buffer<u32> {
    let dx=nearAxis(c.x,x);
    let dy=nearAxis(c.y,y);
    let dz=nearAxis(c.z,z);
    if dx>=dim.x || dy>=dim.y || dz>=dim.z {return values;}
    let at=g.index(dim,dx,dy,dz);
    return if values.at_or(at,0)<8 {values.set(at,8)} else {values};
}
pub fn wakeAround(s:Live,chunk:u32)->Live {
    let dim=g.chunks(s.spec.field.n);
    let c=coords(dim,chunk);
    var values:Buffer<u32>=s.awake;
    for y in 0..3 {
        for z in 0..3 {
            for x in 0..3 {values=awaken(values,dim,c,x,y,z);}
        }
    }
    return Live{..s,awake:values};
}
pub fn wakeAt(s:Live,i:u32)->Live {
    let j=chunkOf(s.spec.field.n,i);
    return wakeAround(touched(s,i),j);
}
fn exchanged<T>(a:Buffer<T>,i:u32,j:u32,fallback:T)->Buffer<T> {
    let first=a.at_or(i,fallback);
    let second=a.at_or(j,fallback);
    return a.set(i,second).set(j,first);
}
pub fn swap(s:Live,i:u32,j:u32)->Live {
    let clear:u32=0;
    let moved=Live{..s,material:exchanged<u32>(s.material,i,j,clear),temp:exchanged<f64>(s.temp,i,j,0f64),
        life:exchanged<u32>(s.life,i,j,clear),tone:exchanged<u32>(s.tone,i,j,clear),
        stamp:s.stamp.set(i,s.sid).set(j,s.sid)};
    return touched(touched(moved,i),j);
}
pub fn become(s:Live,i:u32,k:u32)->Live {
    let lifetimeSample=mat.drawLife(row(s.spec,k),s.rng);
    let color=mat.drawTone(lifetimeSample.state);
    let changedCell=Live{..s,material:s.material.set(i,k),life:s.life.set(i,lifetimeSample.value),
        tone:s.tone.set(i,color.value),rng:color.state,stamp:s.stamp.set(i,s.sid)};
    return touched(changedCell,i);
}

// A render or worker boundary freezes the cell buffers once. The same
// frame backs the renderer and the next simulation, including lifetimes,
// contact stamps and the stream position used for random sampling.
record State {
    cells:g.Frame,stamp:List<u32>,sid:u32,rng:u32,awake:List<u32>,chStamp:List<u32>,
    changed:List<u32>,uncovered:List<u32>,events:List<Blast>,pending:List<Blast>,
    ages:List<u32>,flyDirty:Bool,
}
pub fn snapshot(s:Live)->State {
    let view=g.Frame{spec:s.spec,material:s.material.freeze(),temp:s.temp.freeze(),baked:s.baked.freeze(),
        tone:s.tone.freeze(),life:s.life.freeze(),redraw:s.redraw.freeze(),flying:s.flying,steps:s.steps};
    return State{cells:view,stamp:s.stamp.freeze(),sid:s.sid,rng:s.rng,awake:s.awake.freeze(),
        chStamp:s.chStamp.freeze(),changed:s.changed.freeze(),uncovered:s.uncovered.freeze(),
        events:s.events.freeze(),pending:s.pending.freeze(),ages:s.ages,flyDirty:s.flyDirty};
}
pub fn restore(q:State)->Live {
    let f=q.cells;
    return Live{spec:f.spec,material:buffer(f.material),temp:buffer(f.temp),life:buffer(f.life),
        tone:buffer(f.tone),baked:buffer(f.baked),stamp:buffer(q.stamp),sid:q.sid,steps:f.steps,rng:q.rng,
        awake:buffer(q.awake),redraw:buffer(f.redraw),chStamp:buffer(q.chStamp),changed:buffer(q.changed),
        uncovered:buffer(q.uncovered),events:buffer(q.events),pending:buffer(q.pending),
        flying:f.flying,ages:q.ages,flyDirty:q.flyDirty};
}
pub fn afterDraw(s:State)->State {
    return State{..s,cells:g.Frame{..s.cells,redraw:words(length(s.cells.redraw),0).freeze()},flyDirty:false};
}
pub fn beginTick(s:Live)->Live {
    let id=(s.sid+1)&65535;
    return Live{..s,sid:choose(id==0,1,id),changed:Buffer.empty()};
}
pub fn endTick(s:Live)->Live {
    let marks=s.changed.freeze();
    let flags=s.awake.freeze();
    let awake=flags.map(fn(k)=>if k>0 {k-1} else {0});
    var next:Live=Live{..s,awake:buffer(awake),changed:buffer(marks)};
    for c in marks {next=wakeAround(next,c);}
    return Live{..next,steps:next.steps+1};
}
