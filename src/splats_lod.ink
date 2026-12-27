module StudioSplatLod;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "js_math.ink" as math;
import "js_number.ink" as n;

record Totals {foreground:u32,missing:u32,extra:u32,ok:Bool,}
pub fn accumulate(a:List<f64>,b:List<f64>,threshold:f64,prior:Totals)->Totals {
    var foreground:u32=prior.foreground;
    var missing:u32=prior.missing;
    var extra:u32=prior.extra;
    var i:u32=0;
    var ok:Bool=prior.ok;
    for x in a {
        let y=b.at_or(i,0f64);
        if !(x>=0f64&&x<=1f64&&y>=0f64&&y<=1f64) {ok=false;}
        if x>=threshold {
            foreground=foreground+1;
            if y<threshold {missing=missing+1;}
        } else {if y>=threshold {extra=extra+1;}}
        i=i+1;
    }
    return Totals{foreground:foreground,missing:missing,extra:extra,ok:ok};
}
record Coverage {accepted:Bool,foreground:u32,missing:u32,extra:u32,missingFraction:f64,extraFraction:f64,}
pub fn coverage(t:Totals,maxMissing:f64,maxExtra:f64)->Coverage {
    let count=r.max(1f64,f64_from_u32(t.foreground));
    let missing=f64_from_u32(t.missing)/count;
    let extra=f64_from_u32(t.extra)/count;
    return Coverage{accepted:missing<=maxMissing&&extra<=maxExtra,foreground:t.foreground,missing:t.missing,
        extra:t.extra,missingFraction:missing,extraFraction:extra};
}
record Cov {a:f64,b:f64,c:f64,d:f64,e:f64,f:f64,}
pub fn valid(q:Cov)->Bool {
    let eps=1e-10f64;
    let peak=r.max(q.a,r.max(q.d,q.f));
    let left=q.a*(q.d*q.f-q.e*q.e);
    let centerTerm=q.b*(q.b*q.f-q.e*q.c);
    let right=q.c*(q.b*q.e-q.d*q.c);
    let det=left-centerTerm+right;
    let tol=eps*peak*peak;
    if q.a<=0f64||q.d<=0f64||q.f<=0f64 {return false;}
    if q.a*q.d<q.b*q.b-tol||q.d*q.f<q.e*q.e-tol {return false;}
    return q.a*q.f>=q.c*q.c-tol&&det>=-eps*math.pow(peak,3f64);
}
pub fn normal(p:r.Point)->Bool {return m.len(p)>=1e-10f64;}
pub fn pack(p:r.Point,c:r.Point,q:Cov,opacity:f64,scale:f64)->List<f64> {
    let rgb=n.round(c.x*255f64)+256f64*n.round(c.y*255f64)+65536f64*n.round(c.z*255f64);
    return [p.x,p.y,p.z,opacity*scale,q.a,q.b,q.c,rgb,q.d,q.e,q.f,0f64,0f64,0f64,0f64,0f64];
}

record Input {p:r.Point,normal:r.Point,alpha:f64,flags:f64,variance:List<f64>,style:f64,fine:f64,locked:Bool,labels:List<f64>,}
record Brush {point:r.Point,radius:f64,}
record Key {values:List<f64>,id:u32,}
record Group {sum:r.Point,square:f64,count:f64,}
fn empty()->Group {return Group{sum:r.zero(),square:0f64,count:0f64};}
fn key(row:Input,unit:f64)->List<f64> {
    let p=row.p;
    let normal=row.normal;
    return row.labels.concat([n.round(row.flags),floor(p.x*unit),floor(p.y*unit),floor(p.z*unit),
        n.round(normal.x*2f64),n.round(normal.y*2f64),n.round(normal.z*2f64)]);
}
fn hash(values:List<f64>)->u32 {
    var h:u32=2166136261;
    for v in values {h=word_narrow_u64_to_u32(word_widen_u32_to_u64(h^n.uint32(v))*16777619);}
    return h;
}
fn same(a:List<f64>,b:List<f64>)->Bool {
    var i:u32=0;
    var ok:Bool=true;
    for v in a {
        if v!=b.at_or(i,0f64) {ok=false;}
        i=i+1;
    }
    return ok;
}
// Keep the largest projected brush in each local-space voxel. The first
// occurrence owns the draw slot even if a later brush replaces it. Compare
// complete signed coordinates so rows in large volumes cannot alias.
pub fn dominant(rows:List<Brush>,cell:f64)->List<u32> {
    if !(cell>0f64) {return [];}
    var table:Map<u32,List<Key>>=Map.empty();
    var picks:Buffer<u32>=Buffer.empty();
    var sizes:Buffer<f64>=Buffer.empty();
    var slots:u32=0;
    var i:u32=0;
    for row in rows {
        let p=row.point;
        let values=[n.round(p.x/cell),n.round(p.y/cell),n.round(p.z/cell)];
        let h=hash(values);
        let bucket=table.get_or(h,[]);
        var id:u32=0;
        for item in bucket {if same(item.values,values) {id=item.id;}}
        if id==0 {
            slots=slots+1;
            table=table.set(h,bucket.concat([Key{values:values,id:slots}]));
            picks=picks.push(i);
            sizes=sizes.push(row.radius);
        } else {
            if row.radius>sizes.at_or(id-1,0f64) {
                picks=picks.set(id-1,i);
                sizes=sizes.set(id-1,row.radius);
            }
        }
        i=i+1;
    }
    return picks.freeze();
}
fn eligible(row:Input)->Bool {
    if row.locked||row.alpha<1f64||row.p.y< -30f64||row.fine>0.5f64 {return false;}
    return (n.uint32(row.style)&2048)==0&&(n.uint32(n.round(row.flags))&15)==0;
}
record Groups {ids:List<u32>,rows:List<Group>,}
fn group(rows:List<Input>,unit:f64)->Groups {
    var ids:Buffer<u32>=Buffer.empty();
    var sums:Buffer<Group>=Buffer.empty();
    var table:Map<u32,List<Key>>=Map.empty();
    var count:u32=0;
    for row in rows {
        var id:u32=0;
        if eligible(row) {
            let values=key(row,unit);
            let h=hash(values);
            let bucket=table.get_or(h,[]);
            for item in bucket {if same(item.values,values) {id=item.id;}}
            if id==0 {
                count=count+1;
                id=count;
                table=table.set(h,bucket.concat([Key{values:values,id:id}]));
                sums=sums.push(empty());
            }
            let q=sums.at_or(id-1,empty());
            sums=sums.set(id-1,Group{sum:m.add(q.sum,row.p),square:q.square+m.dot(row.p,row.p),count:q.count+1f64});
        }
        ids=ids.push(id);
    }
    return Groups{ids:ids.freeze(),rows:sums.freeze()};
}
record Pick {best:f64,sample:u32,variance:f64,}
fn none()->Pick {return Pick{best:f64_from_bits(9218868437227405312),sample:0,variance:0f64};}
fn center(g:Group)->r.Point {return r.point(g.sum.x/g.count,g.sum.y/g.count,g.sum.z/g.count);}
fn nearest(rows:List<Input>,groups:Groups)->List<Pick> {
    var picks:Buffer<Pick>=buffer_fill(length(groups.rows),none());
    var i:u32=0;
    for row in rows {
        let id=groups.ids.at_or(i,0);
        if id>0 {
            let g=groups.rows.at_or(id-1,empty());
            let d=m.sub(row.p,center(g));
            let dist=m.dot(d,d);
            if dist<picks.at_or(id-1,none()).best {
                let v=row.variance;
                picks=picks.set(id-1,Pick{best:dist,sample:i,variance:v.at_or(0,0f64)+v.at_or(1,0f64)+v.at_or(2,0f64)});
            }
        }
        i=i+1;
    }
    return picks.freeze();
}
fn scale(g:Group,pick:Pick)->f64 {
    let c=center(g);
    let spread=r.max(0f64,g.square/g.count-c.x*c.x-c.y*c.y-c.z*c.z)+pick.best;
    return r.min(31f64,n.round((sqrt(1f64+spread/pick.variance)-1f64)*16f64));
}
record Level {indices:List<u32>,representative:List<u32>,next:List<f64>,scale:List<f64>,}
record Assignment {j:u32,code:f64,}
fn assign(i:u32,id:u32,groups:Groups,picks:List<Pick>)->Assignment {
    let fallback=Assignment{j:i,code:0f64};
    if id==0 {return fallback;}
    let g=groups.rows.at_or(id-1,empty());
    let pick=picks.at_or(id-1,none());
    if g.count<=1f64||pick.variance<=0f64 {return fallback;}
    return Assignment{j:pick.sample,code:if i==pick.sample {scale(g,pick)} else {0f64}};
}
pub fn compile(rows:List<Input>,cell:f64)->Level {
    let groups=group(rows,1f64/cell);
    let picks=nearest(rows,groups);
    var indices:Buffer<u32>=Buffer.empty();
    var reps:Buffer<u32>=Buffer.empty();
    var next:Buffer<f64>=buffer_fill(length(rows),-1f64);
    var scales:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for id in groups.ids {
        let q=assign(i,id,groups,picks);
        let j=q.j;
        if i!=j {
            let previous=next.at_or(j,-1f64);
            next=next.set(i,previous);
            next=next.set(j,f64_from_u32(i));
        }
        if i==j {indices=indices.push(i);}
        reps=reps.push(j);
        scales=scales.push(q.code);
        i=i+1;
    }
    return Level{indices:indices.freeze(),representative:reps.freeze(),next:next.freeze(),scale:scales.freeze()};
}
record Restore {representatives:List<u32>,extras:List<u32>,}
pub fn restore(reps:List<u32>,next:List<f64>,changed:List<f64>)->Restore {
    var selected:Buffer<u32>=Buffer.empty();
    var extras:Buffer<u32>=Buffer.empty();
    var seen:Map<u32,u32>=Map.empty();
    for value in changed {
        if value>=0f64&&value<f64_from_u32(length(reps))&&value==floor(value) {
            let sample=reps.at_or(n.uint32(value),0);
            if next.at_or(sample,-1f64)>=0f64&&seen.get_or(sample,0)==0 {
                selected=selected.push(sample);
                seen=seen.set(sample,1);
            }
        }
    }
    var i:u32=0;
    for sample in reps {
        if i!=sample&&seen.get_or(sample,0)!=0 {extras=extras.push(i);}
        i=i+1;
    }
    return Restore{representatives:selected.freeze(),extras:extras.freeze()};
}
record Walk {cursor:f64,order:Buffer<u32>,}
fn follow(next:List<f64>,s:Walk)->Walk {
    let j=n.uint32(s.cursor);
    return Walk{cursor:next.at_or(j,-1f64),order:s.order.push(j)};
}
pub fn visit(next:List<f64>,representatives:List<u32>)->List<u32> {
    var order:Buffer<u32>=Buffer.empty();
    for id in representatives {
        let initial=Walk{cursor:next.at_or(id,-1f64),order:order};
        let walk=repeat_until(length(next),initial,fn(s)=>s.cursor<0f64,fn(i)=>fn(s)=>follow(next,s));
        order=walk.order;
    }
    return order.freeze();
}
