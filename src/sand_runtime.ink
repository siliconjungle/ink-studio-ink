module Studio.SandRuntime;
import "geometry_profile.ink" as seq;
import "sand_grid.ink" as g;
import "sand_state.ink" as st;
import "sand_sources.ink" as sources;
import "sand_transport.ink" as transport;
import "sand_heat.ink" as heat;
import "sand_phase.ink" as phase;
import "sand_blast.ink" as blast;

// Chunks are traversed from the floor up. Only the horizontal scan
// changes direction between steps, and only for the transport pass.
record Axis { lo:u32,hi:u32, }
record Tile { id:u32,x:Axis,y:Axis,z:Axis, }
record Plan { tiles:List<Tile>,inputs:sources.Plan, }
fn limit(p:u32,end:u32)->Axis {
    let first=p*8;
    return Axis{lo:if first==0 {1} else {first},hi:if first+8<end-1 {first+8} else {end-1}};
}
fn tile(dim:g.Size,c:g.Size,id:u32)->Tile {
    return Tile{id:id,x:limit(c.x,dim.x),y:limit(c.y,dim.y),z:limit(c.z,dim.z)};
}
pub fn prepare(spec:g.Spec)->Plan {
    let n=spec.field.n;
    let shape=g.chunks(n);
    let tiles=seq.indices(g.volume(shape)).map(fn(k)=>tile(n,st.coords(shape,k),k));
    return Plan{tiles:tiles,inputs:sources.prepare(spec)};
}
fn moveCell(s:st.Live,i:u32)->st.Live {
    let m=s.material.at_or(i,1);
    if m<=1 || s.stamp.at_or(i,0)==s.sid {return s;}
    return transport.move(s,i,m);
}
fn forward(a:Axis,i:u32,reverse:Bool)->u32 {
    return if reverse {a.hi-1-i} else {a.lo+i};
}
fn shiftRow(s:st.Live,x:Axis,base:u32,flip:Bool)->st.Live {
    var run:st.Live=s;
    for dx in 0..8 {
        if dx<x.hi-x.lo {run=moveCell(run,base+forward(x,dx,flip));}
    }
    return run;
}
fn moveTile(s:st.Live,t:Tile)->st.Live {
    let n=s.spec.field.n;
    let flip=(s.sid&1)!=0;
    var run:st.Live=s;
    for dy in 0..8 {
        if dy<t.y.hi-t.y.lo {
            for dz in 0..8 {
                if dz<t.z.hi-t.z.lo {
                    let base=g.index(n,0,t.y.lo+dy,forward(t.z,dz,!flip));
                    run=shiftRow(run,t.x,base,flip);
                }
            }
        }
    }
    return run;
}
record Layer { cells:st.Live,warm:Bool, }
fn reactCell(layer:Layer,i:u32)->Layer {
    let transfer=heat.conduct(layer.cells,i);
    let next=phase.react(transfer.s,i,transfer.t);
    return Layer{cells:next,warm:layer.warm||transfer.warm};
}
fn warmRow(layer:Layer,x:Axis,start:u32)->Layer {
    var next:Layer=layer;
    for dx in 0..8 {if x.lo+dx<x.hi {next=reactCell(next,start+x.lo+dx);}}
    return next;
}
fn warmTile(s:st.Live,t:Tile)->st.Live {
    let n=s.spec.field.n;
    var run:Layer=Layer{cells:s,warm:false};
    for dy in 0..8 {
        if t.y.lo+dy<t.y.hi {
            for dz in 0..8 {
                if t.z.lo+dz<t.z.hi {
                    let base=g.index(n,0,t.y.lo+dy,t.z.lo+dz);
                    run=warmRow(run,t.x,base);
                }
            }
        }
    }
    return if run.warm {st.changed(run.cells,t.id)} else {run.cells};
}
fn detonate(s:st.Live)->st.Live {
    let queued=s.pending.freeze();
    var run:st.Live=st.Live{..s,pending:Buffer.empty()};
    for cmd in queued {run=blast.blastAt(run,cmd.p,cmd.radius,cmd.power,700f64,true,false);}
    return run;
}
pub fn step(s:st.Live,plan:Plan)->st.Live {
    var run:st.Live=sources.feed(st.beginTick(s),plan.inputs);
    for t in plan.tiles {
        if run.awake.at_or(t.id,0)>0 {run=moveTile(run,t);}
    }
    for t in plan.tiles {
        if run.awake.at_or(t.id,0)>0 {run=warmTile(run,t);}
    }
    return st.endTick(blast.stepFlying(detonate(run)));
}
pub fn advance(s:st.Live,plan:Plan,ticks:u32)->st.Live {
    return repeat_until(ticks,s,fn(v)=>false,fn(i)=>fn(v)=>step(v,plan));
}
