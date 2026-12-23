module StudioPortfieldPaint;
import "rig.ink" as r;
import "js_math.ink" as m;
import "portfield_surface.ink" as s;
import "portfield_sample.ink" as v;
import "portfield_graph.ink" as h;
import "portfield_topology.ink" as t;

record Brush {triangle:u32,weights:r.Point,x:f64,y:f64,direction:r.Point,color:u32,opacity:f64,}
record Pigment {r:f64,g:f64,b:f64,a:f64,}
record Frame {stamp:u32,d:f64,u:f64,v:f64,axis:r.Point,}
record Work {queue:h.Heap,frames:Buffer<Frame>,colors:Buffer<Pigment>,painted:u32,count:u32,error:u32,}
record Paint {cornerTints:List<f64>,paintedVertices:u32,traversals:u32,error:u32,}
record Job {mesh:t.Surface,brush:Brush,stamp:u32,radius:f64,limit:u32,}
fn empty()->Frame {return Frame{stamp:0,d:0f64,u:0f64,v:0f64,axis:r.zero()};}
fn clear()->Pigment {return Pigment{r:0f64,g:0f64,b:0f64,a:0f64};}
fn tint(alpha:f64,value:u32,prior:f64)->f64 {
    return m.fround(s.tint(alpha,f64_from_u32(rem_or(value,256,0))/255f64,prior));
}
fn blend(w:Work,j:Job,i:u32,frame:Frame)->Work {
    let b=j.brush;
    let radius=s.radius(frame.d,j.radius,frame.u,frame.v,b.x,b.y);
    if radius>=3f64 {return w;}
    let a=s.opacity(radius,b.opacity);
    let old=w.colors.at_or(i,clear());
    let rgb=Pigment{r:tint(a,quot_or(b.color,65536,0),old.r),g:tint(a,quot_or(b.color,256,0),old.g),
        b:tint(a,b.color,old.b),a:m.fround(s.tint(a,1f64,old.a))};
    return Work{..w,colors:w.colors.set(i,rgb),painted:if old.a==0f64 {w.painted+1} else {w.painted}};
}
fn enqueue(w:Work,id:u32,frame:Frame)->Work {
    return Work{..w,queue:h.push(w.queue,h.Edge{cell:id,cost:frame.d}),frames:w.frames.set(id,frame)};
}
fn origin(p:List<r.Point>,f:List<u32>,b:r.Point)->r.Point {
    let x=r.scale(p.at_or(f.at_or(0,0),r.zero()),b.x);
    let y=r.scale(p.at_or(f.at_or(1,0),r.zero()),b.y);
    let z=r.scale(p.at_or(f.at_or(2,0),r.zero()),b.z);
    return r.add(r.add(x,y),z);
}
fn seed(w:Work,j:Job)->Work {
    let area=j.mesh.areas.at_or(j.brush.triangle,r.zero());
    let len=v.length3(area);
    if len<1e-18f64 {return Work{..w,error:1};}
    let n=r.scale(area,1f64/len);
    let axis=s.tangent(j.brush.direction,n);
    let f=j.mesh.faces.at_or(j.brush.triangle,[]);
    let o=origin(j.mesh.points,f,j.brush.weights);
    var q:Work=w;
    for id in f {
        let delta=r.sub(j.mesh.points.at_or(id,r.zero()),o);
        let d=v.length3(delta);
        if d<3f64*j.radius {
            let frame=Frame{stamp:j.stamp,d:d,u:r.dot(delta,axis),v:r.dot(delta,r.cross(n,axis)),
                axis:s.transport(axis,n,j.mesh.normals.at_or(id,r.zero()))};
            q=enqueue(q,id,frame);
        }
    }
    return q;
}
fn unfold(j:Job,base:Frame,from:u32,to:u32,d:f64,delta:r.Point,len:f64)->Frame {
    let a=j.mesh.normals.at_or(from,r.zero());
    let b=j.mesh.normals.at_or(to,r.zero());
    let n=s.norm(r.add(a,b),a);
    let projected=s.mad(delta,n,-r.dot(delta,n));
    let size=v.length3(projected);
    let step=if size>1e-12f64 {r.scale(projected,len/size)} else {delta};
    let axis=s.transport(base.axis,a,n);
    return Frame{stamp:j.stamp,d:d,u:base.u+r.dot(step,axis),v:base.v+r.dot(step,r.cross(n,axis)),axis:s.transport(axis,n,b)};
}
fn travel(w:Work,j:Job,base:Frame,from:u32,to:u32)->Work {
    if w.error!=0 {return w;}
    if w.count>=j.limit {return Work{..w,error:2};}
    let q=Work{..w,count:w.count+1};
    let delta=r.sub(j.mesh.points.at_or(to,r.zero()),j.mesh.points.at_or(from,r.zero()));
    let len=v.length3(delta);
    let prior=q.frames.at_or(to,empty());
    let d=s.passed(base.d,len,3f64*j.radius,prior.stamp==j.stamp,prior.d);
    if d<0f64 {return q;}
    return enqueue(q,to,unfold(j,base,from,to,d,delta,len));
}
fn walk(w:Work,j:Job)->Work {
    let edge=w.queue.items.at_or(0,h.zero());
    let frame=w.frames.at_or(edge.cell,empty());
    let q=Work{..w,queue:h.pop(w.queue)};
    if frame.d!=edge.cost {return q;}
    let tinted=blend(q,j,edge.cell,frame);
    let neighbors=j.mesh.neighbors.at_or(edge.cell,[]);
    return foldl(neighbors,tinted,fn(id)=>fn(state)=>travel(state,j,frame,edge.cell,id));
}
fn stroke(w:Work,j:Job)->Work {
    if j.brush.opacity==0f64 || w.error!=0 {return w;}
    return repeat_until(j.limit+4,seed(w,j),fn(q)=>q.error!=0 || q.queue.size==0,fn(i)=>fn(q)=>walk(q,j));
}
fn pack(colors:List<Pigment>,indices:List<u32>)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    for id in indices {
        let p=colors.at_or(id,clear());
        out=out.push(p.r).push(p.g).push(p.b).push(p.a);
    }
    return out.freeze();
}
pub fn bake(points:List<r.Point>,indices:List<u32>,brushes:List<Brush>,limit:u32)->Paint {
    let mesh=t.surface(points,indices);
    let queue=h.Heap{items:Buffer.empty(),size:0,capacity:0};
    var w:Work=Work{queue:queue,frames:buffer_fill(length(points),empty()),colors:buffer_fill(length(points),clear()),
        painted:0,count:0,error:0};
    var stamp:u32=0;
    for brush in brushes {
        stamp=stamp+1;
        w=stroke(w,Job{mesh:mesh,brush:brush,stamp:stamp,radius:m.max(brush.x,brush.y),limit:limit});
    }
    return Paint{cornerTints:pack(w.colors.freeze(),indices),error:w.error,paintedVertices:w.painted,traversals:w.count};
}
