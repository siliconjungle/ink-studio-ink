module StudioPortfieldAttributes;
import "rig.ink" as r;
import "js_math.ink" as m;
import "geometry_profile.ink" as g;

fn norm(v:r.Point)->f64 {return m.hypot_all([v.x,v.y,v.z]);}
pub fn distance(a:r.Point,b:r.Point)->f64 {return norm(r.sub(a,b));}
pub fn derivative(a:f64,b:f64,h:f64)->f64 {return (a-b)/(2f64*h);}
record Step {valid:Bool,done:Bool,p:r.Point,normal:r.Point,}
pub fn advance(p:r.Point,d:r.Point,sd:f64,h:f64)->Step {
    let length=norm(d);
    let normal=r.scale(d,1f64/length);
    let done=m.abs(sd)<h*0.1f64;
    let at=if done {p} else {r.add(p,r.scale(normal,-sd/length))};
    return Step{valid:length>0f64 && is_finite(length),done:done,p:at,normal:normal};
}
record Choice {valid:Bool,first:u32,strong:u32,total:f64,count:u32,constant:Bool,}
fn include(q:Choice,w:f64,i:u32,ids:List<u32>,weights:List<f64>)->Choice {
    if !(w>1e-10f64) {return q;}
    let first=if q.count==0 {i} else {q.first};
    let strong=if q.count==0 || w>weights.at_or(q.strong,0f64) {i} else {q.strong};
    let id=ids.at_or(i,0);
    return Choice{valid:q.valid && id!=0,first:first,strong:strong,total:q.total+w,count:q.count+1,
        constant:q.constant && ids.at_or(first,0)==id};
}
pub fn selectRows(weights:List<f64>,ids:List<u32>)->Choice {
    let initial=Choice{valid:true,first:0,strong:0,total:0f64,count:0,constant:true};
    return foldl(g.indices(length(weights)),initial,fn(i)=>fn(q)=>include(q,weights.at_or(i,0f64),i,ids,weights));
}
pub fn linear(rows:List<List<f64>>,weights:List<f64>,size:u32,total:f64)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    for k in g.indices(size) {
        var i:u32=0;
        var x:f64=0f64;
        for row in rows {
            let weight=weights.at_or(i,0f64);
            if weight>1e-10f64 {x=x+row.at_or(k,0f64)*weight/total;}
            i=i+1;
        }
        out=out.push(x);
    }
    return out.freeze();
}
pub fn mean(points:List<r.Point>)->r.Point {
    let p=foldl(points,r.zero(),fn(a)=>fn(sum)=>r.add(sum,a));
    let count=f64_from_u32(length(points));
    return r.point(p.x/count,p.y/count,p.z/count);
}
pub fn total(weights:List<f64>)->f64 {return foldl(weights,0f64,fn(w)=>fn(sum)=>sum+w);}
pub fn normalize(weights:List<f64>,sum:f64)->List<f64> {return weights.map(fn(w)=>w/sum);}
pub fn accumulate(x:f64,a:f64,b:f64)->f64 {return x+a*b;}
pub fn edgeWeight(a:r.Point,b:r.Point,c:f64)->f64 {return m.max(1e-10f64,distance(a,b))*c;}
pub fn match(d:f64,limit:f64)->Bool {return d<=limit;}
pub fn component(x:f64,i:u32)->f64 {return x+f64_from_u32(i);}
pub fn midpoint(a:r.Point,b:r.Point)->r.Point {return r.add(a,r.scale(r.sub(b,a),0.5f64));}
pub fn subtract(a:r.Point,b:r.Point)->r.Point {return r.sub(a,b);}
pub fn cross(a:r.Point,b:r.Point)->r.Point {return r.cross(a,b);}
pub fn scale(a:r.Point,s:f64)->r.Point {return r.scale(a,s);}
pub fn length3(a:r.Point)->f64 {return norm(a);}
record Projection {valid:Bool,t:f64,d:f64,}
pub fn edge(a:r.Point,b:r.Point,p:r.Point)->Projection {
    let axis=r.sub(b,a);
    let length=r.dot(axis,axis);
    let t=r.sat(r.dot(r.sub(p,a),axis)/length);
    return Projection{valid:length!=0f64,t:t,d:distance(p,r.add(a,r.scale(axis,t)))};
}
fn axis(x:f64,a:f64,b:f64)->f64 {
    let d=m.max(m.max(a-x,x-b),0f64);
    return d*d;
}
pub fn box(p:r.Point,a:r.Point,b:r.Point)->f64 {
    return 0f64+axis(p.x,a.x,b.x)+axis(p.y,a.y,b.y)+axis(p.z,a.z,b.z);
}
record Decision {distance:f64,split:f64,take:Bool,}
pub fn consider(a:r.Point,b:r.Point,q:f64,p:f64,index:f64,best:f64,d:f64)->Decision {
    let candidate=distance(a,b);
    return Decision{distance:candidate,split:q-p,take:candidate<d || (candidate==d && index<best)};
}

// The host interns heterogeneous source IDs in stable JSON order. Flatten
// prior edits into original contributors before normalizing each new step.
record Source {id:u32,weight:f64,}
record Group {id:u32,from:List<Source>,}
record Expansion {sums:Buffer<f64>,keys:Buffer<u32>,}
fn merge(e:Expansion,id:u32,w:f64)->Expansion {
    let old=e.sums.at_or(id,0f64);
    let keys=if old==0f64 {e.keys.push(id)} else {e.keys};
    return Expansion{sums:e.sums.set(id,old+w),keys:keys};
}
fn expand(group:Group,prior:Buffer<List<Source>>,known:Buffer<Bool>,sums:Buffer<f64>)->Expanded {
    var e:Expansion=Expansion{sums:sums,keys:Buffer.empty()};
    for row in group.from {
        if known.at_or(row.id,false) {
            for a in prior.at_or(row.id,[]) {
                e=merge(e,a.id,row.weight*a.weight);
            }
        } else {
            e=merge(e,row.id,row.weight);
        }
    }
    let keys=e.keys.freeze();
    var values:Buffer<f64>=e.sums;
    var total:f64=0f64;
    var valid:Bool=true;
    for key in keys {
        let w=values.at_or(key,0f64);
        if w<=0f64 || !is_finite(w) {valid=false;}
        total=total+w;
    }
    var rows:Buffer<Source>=Buffer.empty();
    for key in keys.sort() {
        let w=values.at_or(key,0f64);
        rows=rows.push(Source{id:key,weight:w/total});
        values=values.set(key,0f64);
    }
    return Expanded{valid:valid,rows:rows.freeze(),sums:values,prior:prior,known:known};
}
record Expanded {valid:Bool,rows:List<Source>,sums:Buffer<f64>,prior:Buffer<List<Source>>,known:Buffer<Bool>,}
record Lineage {valid:Bool,groups:List<Group>,}
fn empty()->List<Source> {return [];}
pub fn lineage(groups:List<Group>,size:u32)->Lineage {
    var known:Buffer<Bool>=buffer_fill(size,false);
    var prior:Buffer<List<Source>>=buffer_fill(size,empty());
    var sums:Buffer<f64>=buffer_fill(size,0f64);
    var out:Buffer<Group>=Buffer.empty();
    var valid:Bool=true;
    for group in groups {
        let e=expand(group,prior,known,sums);
        valid=valid && e.valid && length(e.rows)<=250000;
        prior=e.prior.set(group.id,e.rows);
        known=e.known.set(group.id,true);
        sums=e.sums;
        out=out.push(Group{id:group.id,from:e.rows});
    }
    return Lineage{valid:valid,groups:out.freeze()};
}
