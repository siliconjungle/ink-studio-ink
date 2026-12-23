module StudioGeometryDecimate;
import "geometry_quadmesh.ink" as d;
import "geometry_quadrics.ink" as q;
import "geometry_math.ink" as m;
import "rig.ink" as r;
import "js_math.ink" as math;

record Work {state:d.State,heap:q.Heap,stats:d.Stats,capped:Bool,}
fn add(options:d.Options,e:d.Edge,w:Work)->Work {
    if w.capped {return w;}
    let a=w.state.nodes.at_or(e.a,q.missing());
    let b=w.state.nodes.at_or(e.b,q.missing());
    if a.parent>0||b.parent>0||a.locked||b.locked {return w;}
    if w.stats.pairs>=options.maxPairs {return Work{..w,capped:true};}
    let stats=d.Stats{..w.stats,pairs:w.stats.pairs+1};
    let pair=q.pair(e.a,e.b,a,b);
    if pair.error>options.maxError*options.maxError {return Work{..w,stats:stats};}
    return Work{..w,heap:q.push(w.heap,pair),stats:stats};
}
fn enqueue(options:d.Options,edges:List<d.Edge>,w:Work)->Work {
    return repeat_until(length(edges),w,fn(v)=>v.capped,
        fn(i)=>fn(v)=>add(options,edges.at_or(i,d.edge(0,0)),v));
}
fn contains(ids:List<u32>,k:u32)->Bool {
    return repeat_until(length(ids),false,fn(hit)=>hit,fn(i)=>fn(hit)=>d.id(ids,i)==k);
}
fn distinct(ids:List<u32>)->List<u32> {
    var seen:Map<u32,Bool>=Map.empty();
    var out:Buffer<u32>=Buffer.empty();
    for i in ids {
        if !seen.get_or(i,false) {
            seen=seen.set(i,true);
            out=out.push(i);
        }
    }
    return out.freeze();
}
record Local {id:u32,face:q.Face,}
record Neighborhood {incident:List<Local>,touched:List<u32>,removed:u32,valid:Bool,}
fn adjacent(rows:List<Local>,v:u32)->List<u32> {
    var ids:Buffer<u32>=Buffer.empty();
    for row in rows {
        if contains(row.face.ids,v) {
            for i in row.face.ids {if i!=v {ids=ids.push(i);}}
        }
    }
    return distinct(ids.freeze());
}
fn check(rows:List<Local>,pair:q.Pair,removed:u32)->Neighborhood {
    let a=adjacent(rows,pair.a);
    let b=adjacent(rows,pair.b);
    let common=length(a.filter(fn(i)=>contains(b,i)));
    // Every incident face containing both endpoints contributes a distinct
    // third vertex to the link. Duplicate triangles are forbidden at input
    // and on every edit, so equality of these sizes proves link equality.
    let valid=removed>0&&removed<=2&&common==removed;
    return Neighborhood{incident:rows,touched:distinct([pair.a].concat(a).concat(b)),removed:removed,valid:valid};
}

// Keep each vertex's Set iteration order. A new incident face is appended
// after all unaffected faces, which also fixes normal summation order.
record Change {id:u32,face:q.Face,}
record Plan {rows:List<Change>,valid:Bool,uv:List<f64>,}
fn rewrite(face:q.Face,pair:q.Pair,uv:List<f64>)->q.Face {
    let ids=face.ids.map(fn(i)=>if i==pair.b {pair.a} else {i});
    let mapped=face.uv.map_indexed(fn(k)=>fn(corner)=>if d.id(ids,k)==pair.a {uv} else {corner});
    return q.Face{..face,ids:ids,uv:mapped};
}
fn updated(v:r.Point,id:u32,pair:q.Pair)->r.Point {return if id==pair.a {pair.point} else {v};}
fn replacement(face:q.Face,a:r.Point,b:r.Point,c:r.Point,minNormal:f64)->q.Face {
    let cross=q.normal(a,b,c);
    let len=m.len(cross);
    if len<d.eps()||r.dot(face.normal,cross)<minNormal*len {return q.Face{..face,alive:false};}
    return q.Face{..face,normal:r.scale(cross,1f64/len)};
}
record Prepared {state:d.State,plan:Plan,}
fn prepare(state:d.State,local:Neighborhood,pair:q.Pair,uv:List<f64>,minNormal:f64)->Prepared {
    var next:Buffer<Change>=Buffer.empty();
    var seen:Map<u64,Bool>=Map.empty();
    var valid:Bool=local.valid;
    for row in local.incident {
        let old=row.face;
        if valid&&!(contains(old.ids,pair.a)&&contains(old.ids,pair.b)) {
            let face=rewrite(old,pair,uv);
            let i=d.id(face.ids,0);
            let j=d.id(face.ids,1);
            let k=d.id(face.ids,2);
            let a=updated(state.nodes.at_or(i,q.missing()).point,i,pair);
            let b=updated(state.nodes.at_or(j,q.missing()).point,j,pair);
            let c=updated(state.nodes.at_or(k,q.missing()).point,k,pair);
            let candidate=replacement(face,a,b,c,minNormal);
            let key=d.triplet(face.ids);
            // A duplicate outside the incident set is impossible because
            // each surviving replacement contains the retained endpoint.
            valid=candidate.alive&&!seen.get_or(key,false)&&!q.changed(old.uv,candidate.uv);
            seen=seen.set(key,true);
            next=next.push(Change{id:row.id,face:candidate});
        }
    }
    return Prepared{state:state,plan:Plan{rows:next.freeze(),valid:valid,uv:uv}};
}
fn commit(state:d.State,local:Neighborhood,plan:Plan,pair:q.Pair)->d.State {
    var nodes:Buffer<q.Node>=state.nodes;
    var faces:Buffer<q.Face>=state.faces;
    for row in local.incident {
        for i in row.face.ids {
            let node=nodes.at_or(i,q.missing());
            nodes=nodes.set(i,q.Node{..node,faces:node.faces.filter(fn(id)=>id!=row.id)});
        }
        faces=faces.set(row.id,q.Face{..row.face,alive:false});
    }
    for change in plan.rows {
        faces=faces.set(change.id,change.face);
        for i in change.face.ids {
            let node=nodes.at_or(i,q.missing());
            nodes=nodes.set(i,q.Node{..node,faces:node.faces.concat([change.id])});
        }
    }
    let a=nodes.at_or(pair.a,q.missing());
    let b=nodes.at_or(pair.b,q.missing());
    let merged=q.Node{..a,point:pair.point,uv:plan.uv,q:q.combine(a.q,b.q),mass:a.mass+b.mass};
    nodes=nodes.set(pair.a,merged);
    nodes=nodes.set(pair.b,q.Node{..b,parent:pair.a+1});
    return d.State{nodes:nodes,faces:faces,center:state.center,active:state.active-local.removed};
}
record Dirty {state:d.State,edges:List<d.Edge>,}
fn invalidate(state:d.State,touched:List<u32>,capped:Bool)->Dirty {
    var nodes:Buffer<q.Node>=state.nodes;
    var seen:Map<u64,Bool>=Map.empty();
    var edges:Buffer<d.Edge>=Buffer.empty();
    for i in touched {
        let node=nodes.at_or(i,q.missing());
        nodes=nodes.set(i,q.Node{..node,version:node.version+1});
        if node.parent==0&&!capped {
            for id in node.faces {
                let face=state.faces.at_or(id,q.blank());
                for j in face.ids {
                    let e=d.edge(i,j);
                    let key=d.key(e);
                    if i!=j&&!seen.get_or(key,false) {
                        seen=seen.set(key,true);
                        edges=edges.push(e);
                    }
                }
            }
        }
    }
    let mesh=d.State{nodes:nodes,faces:state.faces,active:state.active,center:state.center};
    return Dirty{state:mesh,edges:edges.freeze()};
}
fn accept(options:d.Options,pair:q.Pair,touched:List<u32>,w:Work)->Work {
    let peak=math.max(w.stats.maxError,sqrt(pair.error));
    let stats=d.Stats{..w.stats,collapsed:w.stats.collapsed+1,maxError:peak};
    if w.state.active<=options.goal {return Work{..w,stats:stats};}
    let changed=invalidate(w.state,touched,w.capped);
    let next=Work{state:changed.state,heap:w.heap,stats:stats,capped:w.capped};
    return enqueue(options,changed.edges,next);
}
fn collapse(options:d.Options,pair:q.Pair,a:q.Node,b:q.Node,w:Work)->Work {
    let ids=distinct(a.faces.concat(b.faces));
    var rows:Buffer<Local>=Buffer.empty();
    for id in ids {rows=rows.push(Local{id:id,face:w.state.faces.at_or(id,q.blank())});}
    let removed=length(a.faces)+length(b.faces)-length(ids);
    let local=check(rows.freeze(),pair,removed);
    let proposal=prepare(w.state,local,pair,q.interpolate(a,b,pair.point),options.minNormal);
    if !proposal.plan.valid {
        let stats=d.Stats{..w.stats,rejected:w.stats.rejected+1};
        return Work{state:proposal.state,heap:w.heap,stats:stats,capped:w.capped};
    }
    let state=commit(proposal.state,local,proposal.plan,pair);
    let next=Work{state:state,heap:w.heap,stats:w.stats,capped:w.capped};
    return accept(options,pair,local.touched,next);
}
fn visit(options:d.Options,w:Work)->Work {
    let pair=w.heap.items.at_or(0,q.emptyPair());
    let a=w.state.nodes.at_or(pair.a,q.missing());
    let b=w.state.nodes.at_or(pair.b,q.missing());
    let next=Work{..w,heap:q.pop(w.heap)};
    if a.parent>0||b.parent>0||a.version!=pair.av||b.version!=pair.bv {return next;}
    return collapse(options,pair,a,b,next);
}
pub fn target(n:u32,ratio:f64)->u32 {return m.unsigned(floor(f64_from_u32(n)*ratio));}
pub fn simplify(raw:d.Input,options:d.Options)->d.Output {
    let start=d.begin(raw,options);
    if start.error!="" {return d.fail(start.error);}
    if start.state.active<=options.goal {return d.finish(raw,start.state,d.stats(),"ok");}
    let work=Work{state:start.state,heap:q.heap(),stats:d.stats(),capped:false};
    let initial=enqueue(options,start.edges,work);
    let end=repeat_until(options.maxPairs,initial,fn(w)=>w.heap.size==0||w.state.active<=options.goal,
        fn(i)=>fn(w)=>visit(options,w));
    let status=if end.state.active<=options.goal {"ok"} else {if end.capped {"budget"} else {"constrained"}};
    return d.finish(raw,end.state,end.stats,status);
}
