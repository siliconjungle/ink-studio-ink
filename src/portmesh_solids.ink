module StudioSolids;
import "geometry_patch.ink" as hash;
import "geometry_math.ink" as m;
import "geometry_profile.ink" as p;
import "geometry_spatial.ink" as s;
import "js_math.ink" as numeric;
import "js_number.ink" as number;
import "js_vectors.ink" as vectors;
import "rig.ink" as r;

pub fn unit(a:r.Point)->r.Point {return m.unit(a);}
pub fn magnitude(a:r.Point)->f64 {return m.len(a);}
pub fn distance(a:r.Point,b:r.Point)->f64 {return m.dist(a,b);}
pub fn center(a:r.Point,b:r.Point)->r.Point {return m.lerp(a,b,0.5f64);}
pub fn reach(a:r.Point,b:r.Point,radius:f64)->f64 {return m.dist(a,b)/2f64+radius;}
pub fn capsule(pt:r.Point,a:r.Point,b:r.Point,radius:f64)->f64 {
    let d=r.sub(b,a);
    let q=r.sub(pt,a);
    let length2=r.dot(d,d);
    let t=r.sat(r.dot(q,d)/(if length2==0f64 {1f64} else {length2}));
    return m.len(r.sub(q,r.scale(d,t)))-radius;
}
pub fn cone(pt:r.Point,a:r.Point,axis:r.Point,angle:f64)->f64 {
    let q=r.sub(pt,a);
    let h=r.dot(q,axis);
    return sqrt(r.max(0f64,r.dot(q,q)-h*h))*numeric.cos(angle)-h*numeric.sin(angle);
}


fn at(ps:List<r.Point>,i:u32)->r.Point {return ps.at_or(i,r.zero());}
fn eps()->f64 {return 1e-7f64;}
record Plane {normal:r.Point,offset:f64,}
record Face {points:List<r.Point>,normal:r.Point,error:u32,offset:f64,}
fn face(ps:List<r.Point>,ids:List<u32>,mid:r.Point)->Face {
    let ring=ids.map(fn(i)=>at(ps,i));
    let a=at(ring,0);
    let cross=r.cross(r.sub(at(ring,1),a),r.sub(at(ring,2),a));
    let axis=m.unit(cross);
    let flip=r.dot(axis,r.sub(a,mid))<0f64;
    let n=if flip {r.scale(axis,-1f64)} else {axis};
    let points=if flip {p.indices(length(ring)).map(fn(i)=>at(ring,length(ring)-1-i))} else {ring};
    let d=r.dot(n,at(points,0));
    let bad=foldl(ps,false,fn(q)=>fn(v)=>v || r.dot(n,q)>d+eps()*10f64) ||
        foldl(points,false,fn(q)=>fn(v)=>v || m.abs(r.dot(n,q)-d)>eps()*10f64);
    return Face{normal:n,points:points,offset:d,error:if m.len(cross)<eps() {1} else {if bad {2} else {0}}};
}
record Solid {shell:List<Face>,planes:List<Plane>,bounds:s.Box,valid:Bool,}
pub fn convex(ps:List<r.Point>,fs:List<List<u32>>)->Solid {
    let mid=r.scale(foldl(ps,r.zero(),fn(q)=>fn(v)=>r.add(v,q)),1f64/f64_from_u32(length(ps)));
    let shell=fs.map(fn(ids)=>face(ps,ids,mid));
    var planes:List<Plane>=[];
    var points:Buffer<r.Point>=Buffer.empty();
    for f in shell {
        let duplicate=foldl(planes,false,fn(q)=>fn(v)=>v || (m.dist(q.normal,f.normal)<eps() && m.abs(q.offset-f.offset)<eps()));
        if !duplicate {planes=planes.concat([Plane{normal:f.normal,offset:f.offset}]);}
        for q in f.points {points=points.push(q);}
    }
    let valid=length(planes)>=4 && foldl(planes,true,fn(q)=>fn(v)=>v && r.dot(q.normal,mid)<q.offset-eps());
    return Solid{shell:shell,planes:planes,bounds:s.boxOf(points.freeze()),valid:valid};
}
pub fn field(planes:List<Plane>,q:r.Point)->f64 {
    return foldl(planes,-numeric.infinity(),fn(a)=>fn(v)=>numeric.max(v,r.dot(a.normal,q)-a.offset));
}
record Hit {i:u32,t:f64,pt:r.Point,}
pub fn clip(planes:List<Plane>,o:r.Point,d:r.Point,limit:f64)->List<Hit> {
    let n=length(planes);
    var lo:f64=0f64;
    var hi:f64=limit;
    var entry:u32=n;
    var exit:u32=n;
    var i:u32=0;
    var ok:Bool=true;
    for q in planes {
        let den=r.dot(q.normal,d);
        let gap=q.offset-r.dot(q.normal,o);
        if m.abs(den)<eps() {if gap<0f64 {ok=false;}}
        else {
            let t=gap/den;
            if den<0f64 && t>lo {lo=t;entry=i;}
            if den>0f64 && t<hi {hi=t;exit=i;}
        }
        i=i+1;
    }
    if !ok || lo>hi {return [];}
    return [Hit{i:entry,t:lo,pt:m.mad(o,d,lo)},Hit{i:exit,t:hi,pt:m.mad(o,d,hi)}].filter(fn(h)=>h.i<n && h.t>=0f64 && h.t<=limit);
}
record Tri {points:List<r.Point>,uv:List<List<f64>>,}
pub fn mesh(shell:List<Face>)->List<Tri> {
    var triangles:Buffer<Tri>=Buffer.empty();
    for f in shell {
        let o=at(f.points,0);
        let x=m.unit(r.sub(at(f.points,1),o));
        let y=r.cross(f.normal,x);
        let uv=f.points.map(fn(q)=>[r.dot(r.sub(q,o),x),r.dot(r.sub(q,o),y)]);
        for j in p.indices(length(f.points)-2) {
            let ids=[j-j,j+1,j+2];
            triangles=triangles.push(Tri{points:ids.map(fn(k)=>at(f.points,k)),uv:ids.map(fn(k)=>uv.at_or(k,[]))});
        }
    }
    return triangles.freeze();
}
fn uint(x:f64)->u32 {return u32_from_f64(x).fold(fn(i)=>i,fn(unit)=>0);}
record Sampling {o:r.Point,edge:r.Point,rise:r.Point,len:f64,rows:f64,}
pub fn samplePlan(ps:List<r.Point>,spacing:f64)->Sampling {
    let a=at(ps,0);
    let b=at(ps,1);
    let c=at(ps,2);
    let ab=m.dist(a,b);
    let bc=m.dist(b,c);
    let ca=m.dist(c,a);
    let ring=if ab>=bc && ab>=ca {ps} else {if bc>=ca {[b,c,a]} else {[c,a,b]}};
    let o=at(ring,0);
    let edge=r.sub(at(ring,1),o);
    let rise=r.sub(at(ring,2),o);
    let axis=m.unit(edge);
    let height=m.len(r.sub(rise,r.scale(axis,r.dot(rise,axis))));
    return Sampling{o:o,edge:edge,rise:rise,len:m.len(edge),rows:r.max(1f64,ceil(height/spacing))};
}
pub fn sampleRow(a:Sampling,spacing:f64,row:f64)->List<r.Point> {
    let t=row/a.rows;
    let cols=r.max(1f64,ceil((1f64-t)*a.len/spacing));
    return p.indices(if row==a.rows {1} else {uint(cols)+1}).map(fn(j)=>r.add(a.o,
        r.add(r.scale(a.edge,(1f64-t)*f64_from_u32(j)/cols),r.scale(a.rise,t))));
}
pub fn determinant(a:r.Matrix)->f64 {return m.det(a);}
pub fn corners(o:r.Point,h:r.Point,a:r.Matrix)->List<r.Point> {
    let ring=[r.point(-h.x,-h.y,-h.z),r.point(h.x,-h.y,-h.z),r.point(h.x,h.y,-h.z),r.point(-h.x,h.y,-h.z)];
    return ring.concat(ring.map(fn(v)=>r.point(v.x,v.y,h.z))).map(fn(q)=>r.add(o,r.apply(a,q)));
}
record Span {o:r.Point,h:r.Point,axes:r.Matrix,run:f64,}
fn transverse(v:r.Point)->r.Point {
    return m.unit(r.cross(if m.abs(v.y)<0.9f64 {r.point(0f64,1f64,0f64)} else {r.point(1f64,0f64,0f64)},v));
}
pub fn beam(a:r.Point,b:r.Point,width:f64,depth:f64)->Span {
    let x=m.unit(r.sub(b,a));
    let y=transverse(x);
    let d=m.dist(a,b);
    return Span{o:r.scale(r.add(a,b),0.5f64),h:r.point(d/2f64,width/2f64,depth/2f64),run:d,
        axes:r.transpose(r.axes(x,y,r.cross(x,y)))};
}
pub fn upright(a:r.Point,b:r.Point,width:f64,height:f64,up:r.Point,extension:f64)->Span {
    let v=m.unit(up);
    let along=r.sub(b,a);
    let plan=m.mad(along,v,-r.dot(along,v));
    let run=m.len(plan);
    let x=m.unit(r.cross(v,plan));
    return Span{o:m.mad(r.scale(r.add(a,b),0.5f64),v,height/2f64),h:r.point(width/2f64,height/2f64,run/2f64+extension),
        run:run,axes:r.transpose(r.axes(x,v,r.scale(along,1f64/run)))};
}
record Tube {ps:List<r.Point>,fs:List<List<u32>>,}
pub fn tube(a:r.Point,b:r.Point,radius:f64,n:u32)->Tube {
    let axis=m.unit(r.sub(b,a));
    let x=transverse(axis);
    let y=r.cross(axis,x);
    let ids=p.indices(n);
    let angles=ids.map(fn(i)=>f64_from_u32(i)*2f64*3.141592653589793f64/f64_from_u32(n));
    let ring=angles.map(fn(t)=>r.add(r.scale(x,radius*numeric.cos(t)),r.scale(y,radius*numeric.sin(t))));
    let next=ids.map(fn(i)=>if i+1==n {0} else {i+1});
    let sides=next.map_indexed(fn(i)=>fn(j)=>[i,j,j+n,i+n]);
    return Tube{ps:ring.map(fn(v)=>r.add(a,v)).concat(ring.map(fn(v)=>r.add(b,v))),
        fs:[ids,ids.map(fn(i)=>i+n)].concat(sides)};
}


record Interval {x:f64,y:f64,}
fn cut(ring:List<Interval>,u:f64,v:f64,c:f64)->List<Interval> {
    var out:Buffer<Interval>=Buffer.empty();
    let zero=Interval{x:0f64,y:0f64};
    for i in p.indices(length(ring)) {
        let a=ring.at_or(i,zero);
        let b=ring.at_or(if i+1==length(ring) {0} else {i+1},zero);
        let x=a.x*u+a.y*v+c;
        let y=b.x*u+b.y*v+c;
        if x<=eps() {out=out.push(a);}
        if (x<=eps())!=(y<=eps()) {
            let f=(x-eps())/(x-y);
            out=out.push(Interval{x:a.x+(b.x-a.x)*f,y:a.y+(b.y-a.y)*f});
        }
    }
    return out.freeze();
}
pub fn interval(planes:List<Plane>,a:r.Point,b:r.Point,n:r.Point,lo:f64,hi:f64)->Interval {
    let d=r.sub(b,a);
    let start=[Interval{x:0f64,y:lo},Interval{x:1f64,y:lo},Interval{x:1f64,y:hi},Interval{x:0f64,y:hi}];
    let ring=foldl(planes,start,fn(q)=>fn(ps)=>cut(ps,r.dot(q.normal,d),r.dot(q.normal,n),r.dot(q.normal,a)-q.offset));
    return Interval{x:foldl(ring,1f64,fn(v)=>fn(x)=>r.min(v.x,x)),y:foldl(ring,0f64,fn(v)=>fn(x)=>r.max(v.x,x))};
}
pub fn occlusion(planes:List<Plane>,ps:List<r.Point>,tol:f64)->Bool {
    return foldl(planes,false,fn(q)=>fn(v)=>v || foldl(ps,true,fn(pt)=>fn(ok)=>ok && r.dot(q.normal,pt)>=q.offset-tol+eps()));
}
pub fn gap(b:s.Box,q:r.Point)->f64 {
    let a=r.sub(b.min,q);
    let c=r.sub(q,b.max);
    return m.len(r.point(r.max(0f64,r.max(a.x,c.x)),r.max(0f64,r.max(a.y,c.y)),r.max(0f64,r.max(a.z,c.z))));
}
pub fn mad(a:r.Point,b:r.Point,k:f64)->r.Point {return m.mad(a,b,k);}
pub fn envelope(ps:List<r.Point>)->s.Box {return s.boxOf(ps);}
pub fn cell(b:s.Box)->f64 {return r.max(0.25f64,r.min(2f64,m.dist(b.min,b.max)/12f64));}
pub fn bucket(pt:r.Point,delta:f64,cell:f64)->r.Point {
    return r.point(floor((pt.x+delta)/cell),floor((pt.y+delta)/cell),floor((pt.z+delta)/cell));
}


record Facet {id:u32,normal:r.Point,center:r.Point,area:f64,}
record Surface {bounds:s.Box,facets:List<Facet>,}
fn facet(ps:List<r.Point>,ids:List<u32>,i:u32)->Facet {
    let a=at(ps,ids.at_or(0,0));
    let b=at(ps,ids.at_or(1,0));
    let c=at(ps,ids.at_or(2,0));
    let raw=r.cross(r.sub(b,a),r.sub(c,a));
    let size=m.len(raw);
    return Facet{id:i,center:r.scale(r.add(a,r.add(b,c)),1f64/3f64),area:size/2f64,
        normal:if size<=1e-12f64 {r.zero()} else {r.scale(raw,1f64/size)}};
}
pub fn surface(ps:List<r.Point>,fs:List<List<u32>>)->Surface {
    return Surface{bounds:if length(ps)==0 {s.Box{min:r.zero(),max:r.zero()}} else {s.boxOf(ps)},
        facets:fs.map_indexed(fn(i)=>fn(f)=>facet(ps,f,i)).filter(fn(f)=>f.area>5e-13f64)};
}
record Frame {axes:r.Matrix,origin:r.Point,cell:r.Point,}
pub fn frame(a:r.Point,b:s.Box,c:r.Point)->Frame {
    let x=m.rot(r.point(1f64,0f64,0f64),a.x);
    let y=m.rot(r.point(0f64,1f64,0f64),a.y);
    let z=m.rot(r.point(0f64,0f64,1f64),a.z);
    return Frame{axes:r.multiply(z,r.multiply(y,x)),origin:r.scale(r.add(b.min,b.max),0.5f64),cell:c};
}
fn mul(q:r.Point,c:r.Point)->r.Point {return r.point(q.x*c.x,q.y*c.y,q.z*c.z);}
pub fn world(f:Frame,q:r.Point)->r.Point {return r.add(f.origin,r.apply(f.axes,mul(q,f.cell)));}
pub fn localNormal(f:Frame,q:r.Point)->r.Point {return mul(r.apply(r.transpose(f.axes),q),f.cell);}
fn local(f:Frame,q:r.Point)->r.Point {
    let v=r.apply(r.transpose(f.axes),r.sub(q,f.origin));
    return r.point(v.x/f.cell.x,v.y/f.cell.y,v.z/f.cell.z);
}
record Domain {box:s.Box,lattice:s.Box,}
pub fn domain(f:Frame,b:s.Box)->Domain {
    let ps=p.indices(8).map(fn(i)=>r.point(if (i&1)==0 {b.min.x} else {b.max.x},
        if (i&2)==0 {b.min.y} else {b.max.y},if (i&4)==0 {b.min.z} else {b.max.z}));
    let box=s.boxOf(ps.map(fn(q)=>local(f,q)));
    let a=box.min;
    let c=box.max;
    return Domain{box:box,lattice:s.Box{min:r.point(floor(a.x),floor(a.y),floor(a.z)),max:r.point(ceil(c.x),ceil(c.y),ceil(c.z))}};
}
pub fn groups(ps:List<r.Point>,angle:f64,size:f64,spatial:Bool)->List<r.Point> {
    let k=numeric.sin(angle);
    if spatial {return ps.map(fn(v)=>r.point(floor(v.x/size),floor(v.y/size),floor(v.z/size)));}
    return ps.map(fn(v)=>r.point(number.round(v.x/k),number.round(v.y/k),number.round(v.z/k)));
}
record Paint {variation:f64,light:r.Point,ambient:f64,steps:f64,emissive:Bool,seed:u32,}
record Color {tint:r.Point,base:r.Point,group:u32,first:Bool,}
fn byte(x:f64)->f64 {return r.max(0f64,r.min(255f64,number.round(x)));}
fn shade(c:Paint,n:r.Point,base:r.Point,h:u32)->r.Point {
    let dot=r.max(0f64,r.dot(n,m.unit(c.light)));
    let k=c.steps-1f64;
    let tone=if k==0f64 {0.5f64} else {number.round(dot*k)/k};
    let value=(if c.emissive {1f64} else {c.ambient+(1f64-c.ambient)*tone})*
        (1f64-c.variation+2f64*c.variation*(f64_from_u32(wrapping_shr(h,8))/16777215f64));
    let v=r.scale(base,value);
    return r.point(byte(v.x),byte(v.y),byte(v.z));
}
pub fn paint(c:Paint,ns:List<r.Point>,names:List<List<u32>>,keys:List<u32>,palette:List<r.Point>,custom:List<r.Point>)->List<Color> {
    let hashes=names.map(fn(name)=>hash.hash(name,c.seed));
    let count=f64_from_u32(length(palette));
    var seen:Buffer<Bool>=buffer_fill(length(names),false);
    var out:Buffer<Color>=Buffer.empty();
    for i in p.indices(length(ns)) {
        let group=keys.at_or(i,0);
        let h=hashes.at_or(group,0);
        let base=custom.at_or(i,at(palette,uint(number.remainder(f64_from_u32(h),count))));
        let tint=shade(c,at(ns,i),base,h);
        out=out.push(Color{tint:tint,base:base,first:!seen.at_or(group,false),group:group});
        seen=seen.set(group,true);
    }
    return out.freeze();
}
record Materials {slots:List<u32>,first:List<u32>,colors:List<r.Point>,}
pub fn materials(colors:List<r.Point>)->Materials {
    var ids:Map<u32,u32>=Map.empty();
    var slots:Buffer<u32>=Buffer.empty();
    var first:Buffer<u32>=Buffer.empty();
    var rgb:Buffer<r.Point>=Buffer.empty();
    var i:u32=0;
    var n:u32=0;
    for c in colors {
        let k=uint(c.x*65536f64+c.y*256f64+c.z);
        let slot=ids.get_or(k,n);
        if slot==n {
            first=first.push(i);
            rgb=rgb.push(m.divide(c,255f64));
            ids=ids.set(k,n);
            n=n+1;
        }
        slots=slots.push(slot);
        i=i+1;
    }
    return Materials{slots:slots.freeze(),first:first.freeze(),colors:rgb.freeze()};
}
pub fn linearRGB(a:r.Point)->r.Point {return m.divide(a,255f64);}
pub fn ids(start:u32,n:u32)->List<u32> {return p.indices(n).map(fn(i)=>i+start);}


record Candidate {first:List<r.Point>,second:List<r.Point>,protectedEdge:Bool,protectedFace:Bool,
    material:Bool,crease:Bool,boundary:Bool,}
record Eligibility {reason:u32,alignment:f64,axis:r.Point,}
fn normal(ps:List<r.Point>)->r.Point {
    let o=at(ps,0);
    return m.unit(r.cross(r.sub(at(ps,1),o),r.sub(at(ps,2),o)));
}
fn eligibility(c:Candidate,cutoff:f64)->Eligibility {
    let skip=Eligibility{reason:0,alignment:0f64,axis:r.zero()};
    if c.protectedEdge {return Eligibility{..skip,reason:1};}
    if c.boundary {return Eligibility{..skip,reason:2};}
    if c.protectedFace {return Eligibility{..skip,reason:3};}
    if c.material {return Eligibility{..skip,reason:4};}
    if c.crease {return Eligibility{..skip,reason:5};}
    if length(c.first)!=3 || length(c.second)!=3 {return Eligibility{..skip,reason:6};}
    let a=normal(c.first);
    let b=normal(c.second);
    let dot=r.dot(a,b);
    return Eligibility{reason:if dot+1e-10f64<cutoff {7} else {0},alignment:dot,axis:m.unit(r.add(a,b))};
}
pub fn eligible(cs:List<Candidate>,angle:f64)->List<Eligibility> {
    let cutoff=numeric.cos(angle*3.141592653589793f64/180f64);
    return cs.map(fn(c)=>eligibility(c,cutoff));
}
record Rating {ok:Bool,ratio:f64,score:f64,}
pub fn rating(ps:List<r.Point>,e:Eligibility,maxRatio:f64)->Rating {
    let sides=p.indices(4).map(fn(i)=>r.sub(at(ps,if i==3 {0} else {i+1}),at(ps,i)));
    let ds=sides.map(fn(v)=>m.len(v));
    let ratio=foldl(ds,0f64,fn(d)=>fn(v)=>r.max(v,d))/foldl(ds,numeric.infinity(),fn(d)=>fn(v)=>r.min(v,d));
    let ns=sides.map(fn(v)=>m.unit(v));
    let turns=p.indices(4).map(fn(i)=>r.dot(r.cross(at(ns,i),at(ns,if i==3 {0} else {i+1})),e.axis));
    let turn=foldl(turns,numeric.infinity(),fn(t)=>fn(v)=>r.min(v,t));
    return Rating{ok:turn>0.04f64 && ratio<=maxRatio,ratio:ratio,score:turn*e.alignment/ratio};
}
record Pair {faces:List<u32>,partner:u32,}
record Decision {i:u32,reason:u32,}
pub fn choosePairs(pairs:List<Pair>,n:u32)->List<Decision> {
    let count=length(pairs);
    let blank=Pair{faces:[],partner:count};
    var busy:Buffer<Bool>=buffer_fill(n,false);
    var used:Buffer<Bool>=buffer_fill(count,false);
    var out:Buffer<Decision>=Buffer.empty();
    for i in p.indices(count) {
        if !used.at_or(i,false) {
            let a=pairs.at_or(i,blank);
            let j=a.partner;
            if j>=count {out=out.push(Decision{i:i,reason:1});}
            else {
                let ids=if i==j {a.faces} else {a.faces.concat(pairs.at_or(j,blank).faces)};
                var overlap:Bool=false;
                for k in ids {
                    if busy.at_or(k,false) || length(ids.filter(fn(v)=>v==k))>1 {overlap=true;}
                }
                if overlap {out=out.push(Decision{i:i,reason:2});}
                else {
                    for k in ids {busy=busy.set(k,true);}
                    used=used.set(i,true).set(j,true);
                    out=out.push(Decision{i:i,reason:0});
                    if i!=j {out=out.push(Decision{i:j,reason:0});}
                }
            }
        }
    }
    return out.freeze();
}
pub fn reflected(ps:List<r.Point>,axis:u32,d:f64)->List<r.Point> {
    return ps.map(fn(q)=>r.point(if axis==0 {2f64*d-q.x} else {q.x},if axis==1 {2f64*d-q.y} else {q.y},
        if axis==2 {2f64*d-q.z} else {q.z}));
}

// BEGIN raised mesh expressions
// Generated by scripts/raising/portmesh.mjs
pub fn sphere(web_local_0:f64,web_local_1:f64,web_local_2:f64,web_local_3:List<f64>,web_local_4:f64)->f64 {
return number.subtract(numeric.hypot_all([number.subtract(web_local_0,vectors.atNumber(web_local_3,0)),number.subtract(web_local_1,vectors.atNumber(web_local_3,1)),number.subtract(web_local_2,vectors.atNumber(web_local_3,2))]),web_local_4);
}
pub fn box(web_local_0:f64,web_local_1:f64,web_local_2:f64,web_local_3:List<f64>,web_local_4:List<f64>,web_local_5:f64)->f64 {
let web_local_6:f64=number.add(number.subtract(numeric.abs(number.subtract(web_local_0,vectors.atNumber(web_local_3,0))),vectors.atNumber(web_local_4,0)),web_local_5);
let web_local_7:f64=number.add(number.subtract(numeric.abs(number.subtract(web_local_1,vectors.atNumber(web_local_3,1))),vectors.atNumber(web_local_4,1)),web_local_5);
let web_local_8:f64=number.add(number.subtract(numeric.abs(number.subtract(web_local_2,vectors.atNumber(web_local_3,2))),vectors.atNumber(web_local_4,2)),web_local_5);
return number.subtract(number.add(numeric.hypot_all([numeric.max(web_local_6,f64_from_bits(0)),numeric.max(web_local_7,f64_from_bits(0)),numeric.max(web_local_8,f64_from_bits(0))]),numeric.min(numeric.max(numeric.max(web_local_6,web_local_7),web_local_8),f64_from_bits(0))),web_local_5);
}
pub fn plane(web_local_0:f64,web_local_1:f64,web_local_2:f64,web_local_3:List<f64>,web_local_4:f64)->f64 {
return number.subtract(number.add(number.add(number.multiply(web_local_0,vectors.atNumber(web_local_3,0)),number.multiply(web_local_1,vectors.atNumber(web_local_3,1))),number.multiply(web_local_2,vectors.atNumber(web_local_3,2))),web_local_4);
}
pub fn allDistance()->f64 {
return number.negate(f64_from_bits(4652007308841189376));
}
