module StudioModelExport;
import "geometry_math.ink" as m;
import "geometry_profile.ink" as p;
import "geometry_planes.ink" as sorting;
import "js_math.ink" as numeric;
import "js_number.ink" as number;
import "rig.ink" as r;

fn num(i:u32)->f64 {return f64_from_u32(i);}
fn idx(x:f64)->u32 {return u32_from_f64(x).fold(fn(i)=>i,fn(unit)=>0);}
fn get(ps:List<r.Point>,i:u32)->r.Point {return ps.at_or(i,r.zero());}
fn pos(ps:List<r.Point>,face:List<u32>,j:u32)->r.Point {return get(ps,face.at_or(j,0));}
fn clamp(x:f64)->f64 {return r.max(0f64,r.min(1f64,x));}
record Frame {time:f64,dt:f64,}
pub fn times(duration:f64,fps:f64)->List<Frame> {
    let steps=clipSteps(duration,fps);
    var last:f64=0f64;
    var frames:Buffer<Frame>=Buffer.empty();
    for i in p.indices(idx(steps)+1) {
        let t=clipTime(duration,num(i),steps);
        frames=frames.push(Frame{time:t,dt:t-last});
        last=t;
    }
    return frames.freeze();
}
pub fn triples(n:u32)->List<List<u32>> {
    return p.indices(idx(ceil(num(n)/3f64))).map(fn(i)=>[i+i+i,i+i+i+1,i+i+i+2].filter(fn(j)=>j<n));
}
record Edge {vertices:List<u32>,materials:List<u32>,seams:List<Bool>,}
fn seam(e:Edge,j:u32)->Bool {
    let first=e.materials.at_or(0,0);
    return e.seams.at_or(j,false) || foldl(e.materials,false,fn(v)=>fn(b)=>b || v!=first);
}
pub fn cuts(es:List<Edge>,n:u32)->List<List<List<u32>>> {
    return p.indices(n).map(fn(j)=>es.filter(fn(e)=>seam(e,j)).map(fn(e)=>e.vertices));
}
fn normal(ps:List<r.Point>,face:List<u32>)->r.Point {
    let a=pos(ps,face,0);
    return m.unit(r.cross(r.sub(pos(ps,face,1),a),r.sub(pos(ps,face,2),a)));
}
fn normalsFor(ps:List<r.Point>,face:List<u32>,ns:List<r.Point>,ids:List<u32>,i:u32)->List<r.Point> {
    let fallback=normal(ps,face);
    let rows=p.indices(3).map(fn(j)=>get(ns,ids.at_or(i+i+i+j,0)));
    return rows.map(fn(n)=>if m.len(n)>0f64 {n} else {fallback});
}
pub fn normals(ps:List<r.Point>,faces:List<List<u32>>,ns:List<r.Point>,ids:List<u32>)->List<List<r.Point>> {
    return faces.map_indexed(fn(i)=>fn(f)=>normalsFor(ps,f,ns,ids,i));
}
record Tri {source:u32,local:List<u32>,ids:List<u32>,}
fn split(ps:List<r.Point>,f:List<u32>)->List<List<u32>> {
    if length(f)==3 {return [[0,1,2]];}
    if m.dist(pos(ps,f,0),pos(ps,f,2))<=m.dist(pos(ps,f,1),pos(ps,f,3)) {return [[0,1,2],[0,2,3]];}
    return [[0,1,3],[1,2,3]];
}
pub fn tessellate(ps:List<r.Point>,fs:List<List<u32>>)->List<Tri> {
    var out:Buffer<Tri>=Buffer.empty();
    var i:u32=0;
    for f in fs {
        for tri in split(ps,f) {out=out.push(Tri{source:i,local:tri,ids:tri.map(fn(j)=>f.at_or(j,0))});}
        i=i+1;
    }
    return out.freeze();
}
record Sample {center:r.Point,normal:r.Point,}
fn centroid(ps:List<r.Point>,f:List<u32>)->r.Point {
    return r.scale(foldl(f,r.zero(),fn(i)=>fn(a)=>r.add(a,get(ps,i))),1f64/num(length(f)));
}
pub fn probes(ps:List<r.Point>,fs:List<List<u32>>)->List<Sample> {
    return fs.map(fn(f)=>Sample{center:centroid(ps,f),normal:normal(ps,f)});
}
record Settings {counts:List<f64>,over:Bool,depth:f64,minDepth:f64,maxNodes:f64,tolerance:f64,}
pub fn settings(lo:List<f64>,hi:List<f64>,step:f64,cap:f64,adaptive:Bool)->Settings {
    let sizes=hi.map_indexed(fn(i)=>fn(v)=>r.max(1f64,ceil((v-lo.at_or(i,0f64))/step)));
    let over=foldl(sizes,1f64,fn(x)=>fn(v)=>v*x)>cap;
    let counts=if adaptive {sizes.map(fn(x)=>r.min(x,256f64))} else {sizes};
    let depth=r.max(2f64,r.min(8f64,ceil(numeric.log2(foldl(counts,0f64,fn(x)=>fn(v)=>r.max(v,x))))));
    return Settings{counts:counts,over:over && !adaptive,depth:depth,minDepth:r.max(2f64,depth-3f64),
        maxNodes:r.min(520000f64,cap),tolerance:step*0.24f64};
}
fn edgeSamples(lo:f64,hi:f64,n:f64)->List<f64> {
    return p.indices(idx(n)+1).map(fn(i)=>lo+(hi-lo)*num(i)/n);
}
record Border {a:u32,b:u32,c:u32,sides:List<f64>,rows:List<f64>,columns:List<f64>,}
fn border(lo:List<f64>,hi:List<f64>,n:List<f64>,a:u32,b:u32,c:u32)->Border {
    return Border{a:a,b:b,c:c,sides:[lo.at_or(a,0f64),hi.at_or(a,0f64)],
        rows:edgeSamples(lo.at_or(b,0f64),hi.at_or(b,0f64),n.at_or(b,1f64)),
        columns:edgeSamples(lo.at_or(c,0f64),hi.at_or(c,0f64),n.at_or(c,1f64))};
}
pub fn borders(lo:List<f64>,hi:List<f64>,n:List<f64>)->List<Border> {
    return [border(lo,hi,n,0,1,2),border(lo,hi,n,1,2,0),border(lo,hi,n,2,0,1)];
}
// Group undirected pairs. Each group must consist of exactly two opposite uses.
pub fn manifold(fs:List<List<u32>>,n:u32)->Bool {
    var keys:Buffer<f64>=Buffer.empty();
    var directions:Buffer<Bool>=Buffer.empty();
    for f in fs {
        var a:u32=f.at_or(length(f)-1,0);
        for b in f {
            let forward=a<b;
            keys=keys.push(if forward {num(a)*num(n)+num(b)} else {num(b)*num(n)+num(a)});
            directions=directions.push(forward);
            a=b;
        }
    }
    return paired(keys.freeze(),directions.freeze());
}
fn paired(keys:List<f64>,ds:List<Bool>)->Bool {
    var previous:f64= -1f64;
    var one:Bool=false;
    var dir:Bool=false;
    var ok:Bool=true;
    for i in sorting.order(keys) {
        let key=keys.at_or(i,0f64);
        let d=ds.at_or(i,false);
        if one {ok=ok && previous==key && dir!=d;}
        else {ok=ok && previous!=key;}
        previous=key;
        dir=d;
        one= !one;
    }
    return ok && !one;
}

// Sort quantized coordinates, then number representatives in input order.
fn quantize(pt:r.Point,lo:r.Point,q:f64)->r.Point {
    let v=m.divide(r.sub(pt,lo),q);
    return r.point(number.round(v.x),number.round(v.y),number.round(v.z));
}
fn ranks(ps:List<r.Point>)->List<u32> {
    let byZ=sorting.order(ps.map(fn(v)=>v.z));
    let byY=sorting.order(byZ.map(fn(i)=>get(ps,i).y)).map(fn(i)=>byZ.at_or(i,0));
    return sorting.order(byY.map(fn(i)=>get(ps,i).x)).map(fn(i)=>byY.at_or(i,0));
}
fn representatives(ps:List<r.Point>)->List<u32> {
    var first:Buffer<u32>=buffer_fill(length(ps),0);
    var last:u32=length(ps);
    for i in ranks(ps) {
        let a=get(ps,i);
        let b=get(ps,last);
        if last==length(ps) || a.x!=b.x || a.y!=b.y || a.z!=b.z {last=i;}
        first=first.set(i,last);
    }
    return first.freeze();
}
record Weld {keep:List<u32>,faces:List<List<u32>>,}
pub fn weld(ps:List<r.Point>,fs:List<List<u32>>,lo:r.Point,hi:r.Point)->Weld {
    let q=m.largest(r.sub(hi,lo))*1e-9f64;
    let first=representatives(ps.map(fn(v)=>quantize(v,lo,q)));
    var keep:Buffer<u32>=Buffer.empty();
    var aliases:Buffer<u32>=buffer_fill(length(ps),0);
    var n:u32=0;
    for i in p.indices(length(ps)) {
        let j=first.at_or(i,0);
        if j==i {
            keep=keep.push(i);
            aliases=aliases.set(i,n);
            n=n+1;
        } else {
            let k=aliases.at_or(j,0);
            aliases=aliases.set(i,k);
        }
    }
    let ids=aliases.freeze();
    return Weld{keep:keep.freeze(),faces:fs.map(fn(f)=>f.map(fn(i)=>ids.at_or(i,0)))};
}
pub fn tails(ps:List<r.Point>,axis:r.Point,height:f64,n:f64)->List<r.Point> {
    let len=r.max(height/n,0.02f64);
    return ps.map(fn(v)=>m.mad(v,axis,len));
}
record Influence {id:u32,weight:f64,}
pub fn puppetWeight(a:u32,b:u32,w:f64)->List<Influence> {
    if w<=0f64 {return [Influence{id:a,weight:1f64}];}
    return [Influence{id:a,weight:1f64-w},Influence{id:b,weight:w}];
}
record Zone {active:Bool,strength:f64,w:f64,}
pub fn zone(pt:r.Point,c:r.Point,axis:r.Point,radius:f64)->Zone {
    let d=m.dist(pt,c);
    let k=clamp(0.5f64+r.dot(r.sub(pt,c),m.unit(axis))/(2f64*radius));
    let ratio=d/radius;
    return Zone{active:d<radius,strength:1f64-ratio*ratio,w:k*k*(3f64-2f64*k)};
}
pub fn blend(z:Zone,base:List<f64>,a:List<f64>,b:List<f64>)->List<f64> {
    return base.map(fn(v)=>v*(1f64-z.strength)).concat(a.map(fn(v)=>v*z.strength*(1f64-z.w))).concat(b.map(fn(v)=>v*z.strength*z.w));
}
record JointTotals {total:f64,point:r.Point,}
pub fn heads(ps:List<r.Point>,weights:List<List<Influence>>,n:u32)->List<r.Point> {
    let blank=JointTotals{total:0f64,point:r.zero()};
    var totals:Buffer<JointTotals>=buffer_fill(n,blank);
    var i:u32=0;
    for row in weights {
        let pt=get(ps,i);
        for w in row {
            if w.weight>0f64 {
                let old=totals.at_or(w.id,blank);
                totals=totals.set(w.id,JointTotals{total:old.total+w.weight,point:m.mad(old.point,pt,w.weight)});
            }
        }
        i=i+1;
    }
    return totals.freeze().map(fn(t)=>if t.total>0f64 {r.scale(t.point,1f64/t.total)} else {r.zero()});
}
pub fn tail(head:r.Point)->r.Point {return r.add(head,r.point(0f64,0.15f64,0f64));}
pub fn length3(v:r.Point)->f64 {return m.len(v);}
pub fn palette(rgb:r.Point)->f64 {return rgb.x*65536f64+rgb.y*256f64+rgb.z;}
pub fn color(channels:r.Point)->r.Point {
    let rgb=m.divide(channels,255f64);
    return r.point(linear(rgb.x),linear(rgb.y),linear(rgb.z));
}
pub fn shade(modifier:f64)->f64 {return clamp(0.55f64+modifier);}
pub fn opacity(value:f64,a:f64)->f64 {return number.round(value*clamp(a)*255f64)/255f64;}
pub fn roughness(base:f64,weight:f64,value:f64)->f64 {return base*(1f64-weight)+value;}
pub fn emission(base:r.Point,add:r.Point)->r.Point {return r.add(base,add);}
record Layer {lo:r.Point,hi:r.Point,resolution:f64,}
pub fn layer(a:f64,b:f64,lo:r.Point,hi:r.Point)->Layer {
    let step=r.min(a,b);
    let margin=r.point(step*2f64,step*2f64,step*2f64);
    return Layer{lo:r.sub(lo,margin),hi:r.add(hi,margin),resolution:step};
}
pub fn gradient(pt:r.Point,res:f64)->List<r.Point> {
    let h=probeStep(res);
    return [r.point(pt.x+h,pt.y,pt.z),r.point(pt.x,pt.y+h,pt.z),r.point(pt.x,pt.y,pt.z+h)];
}
record Snap {valid:Bool,point:r.Point,normal:r.Point,}
pub fn snap(pt:r.Point,normal:r.Point,res:f64,d:f64,values:r.Point)->Snap {
    let h=probeStep(res);
    let g=r.sub(values,r.point(d,d,d));
    let size=m.len(g);
    let n=m.norm(g,normal);
    let ok=size>h*0.05f64 && r.dot(n,normal)>0.2f64 && numeric.abs(d)<res*2f64;
    let delta=r.max(-res,r.min(res,-d*h/size));
    return Snap{valid:ok,point:if ok {m.mad(pt,n,delta)} else {pt},normal:if ok {n} else {normal}};
}

fn display(c:f64)->f64 {
    return if c<=0.0031308f64 {12.92f64*c} else {1.055f64*numeric.pow(c,1f64/2.4f64)-0.055f64};
}
fn hue(rgb:r.Point,deg:f64)->r.Point {
    let hi=r.max(rgb.x,r.max(rgb.y,rgb.z));
    let lo=r.min(rgb.x,r.min(rgb.y,rgb.z));
    let c=hi-lo;
    if c==0f64 {return rgb;}
    let h=if hi==rgb.x {(rgb.y-rgb.z)/c} else {if hi==rgb.y {2f64+(rgb.z-rgb.x)/c} else {4f64+(rgb.x-rgb.y)/c}};
    let angle=number.remainder(number.remainder(h+deg/60f64,6f64)+6f64,6f64);
    let half=c*(1f64-numeric.abs(number.remainder(angle,2f64)-1f64));
    let sectors=[r.point(c,half,0f64),r.point(half,c,0f64),r.point(0f64,c,half),r.point(0f64,half,c),r.point(half,0f64,c),r.point(c,0f64,half)];
    return r.add(get(sectors,idx(floor(angle))),r.point(lo,lo,lo));
}
pub fn grade(rgb:r.Point,tint:r.Point,deg:f64)->r.Point {
    let v=r.point(clamp(rgb.x*tint.x),clamp(rgb.y*tint.y),clamp(rgb.z*tint.z));
    if deg==0f64 {return v;}
    let h=hue(r.point(display(v.x),display(v.y),display(v.z)),deg);
    return r.point(linear(h.x),linear(h.y),linear(h.z));
}

// Opaque mesh records remain on the host. The base omits the attachment
// collection and receives a unary callback, before any attachment is visited.
record PartOrder {baseFields:List<u32>,}
pub fn baseOrder(attachments:List<Bool>)->PartOrder {
    return PartOrder{baseFields:p.indices(length(attachments)).filter(fn(i)=>!attachments.at_or(i,false))};
}
pub fn attachedOrder(n:u32)->List<u32> {return p.indices(n);}
pub fn boneSlices(first:f64,n:u32)->List<f64> {
    return p.indices(n).map(fn(i)=>12f64*(first+num(i)));
}

// BEGIN raised mesh expressions
// Generated by scripts/raising/portmesh.mjs
pub fn linear(web_local_0:f64)->f64 {
return choose((web_local_0<=f64_from_bits(4585990280393462802)),number.divide(web_local_0,f64_from_bits(4623462931452961751)),numeric.pow(number.divide(number.add(web_local_0,f64_from_bits(4588087156379966505)),f64_from_bits(4607430116779522785)),f64_from_bits(4612586738352862003)));
}
pub fn clipSteps(web_local_0:f64,web_local_1:f64)->f64 {
return ceil(number.multiply(web_local_0,web_local_1));
}
pub fn clipTime(web_local_0:f64,web_local_1:f64,web_local_2:f64)->f64 {
return number.divide(number.multiply(web_local_0,web_local_1),web_local_2);
}
pub fn probeStep(web_local_0:f64)->f64 {
return numeric.max(f64_from_bits(4532020583610935537),number.multiply(web_local_0,f64_from_bits(4590068740216009523)));
}
pub fn ramp(web_local_0:f64,web_local_1:f64)->f64 {
return numeric.min(number.subtract(web_local_0,f64_from_bits(4607182418800017408)),floor(number.multiply(web_local_0,web_local_1)));
}
record Shape_simplifySettings_0 {maxError:f64,minNormal:f64,}
pub fn simplifySettings(web_local_0:f64)->Shape_simplifySettings_0 {
return Shape_simplifySettings_0{maxError:number.multiply(web_local_0,f64_from_bits(4604660403008689930)),minNormal:f64_from_bits(4595653203753948938)};
}
