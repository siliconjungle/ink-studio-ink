module StudioPortfieldMaps;
import "portfield_plane.ink" as p;
import "geometry_profile.ink" as g;
import "js_math.ink" as m;

record Matrix {rows:List<List<f64>>,mirror:Bool,error:u32,}
record Pair {direct:Matrix,back:Matrix,pole:List<f64>,inversePole:List<f64>,}
fn x(a:List<f64>)->f64 {return a.at_or(0,0f64);}
fn y(a:List<f64>)->f64 {return a.at_or(1,0f64);}
fn norm(a:List<f64>)->f64 {return m.hypot(x(a),y(a));}
fn row(q:Matrix,i:u32)->List<f64> {return q.rows.at_or(i,[]);}
fn reflect(a:List<f64>,mirror:Bool)->List<f64> {return if mirror {p.conjugate(a)} else {a};}
fn normalize(q:Matrix)->Matrix {
    if q.error!=0 {return q;}
    let scale=foldl(q.rows,0f64,fn(a)=>fn(s)=>m.max(s,norm(a)));
    if !is_finite(scale) || scale==0f64 {return Matrix{..q,error:1};}
    let v=Matrix{..q,rows:q.rows.map(fn(a)=>a.map(fn(b)=>b/scale))};
    let a=p.mul(row(v,0),row(v,3));
    let b=p.mul(row(v,1),row(v,2));
    return if norm(p.sub(a,b))<=1e-14f64*m.max(norm(a),norm(b)) {Matrix{..v,error:2}} else {v};
}
fn quotient(a:List<f64>,b:List<f64>,size:f64)->List<f64> {
    if size==0f64 {return [];}
    let v=p.mul(a.map(fn(z)=>z/size),p.conjugate(b.map(fn(z)=>z/size)));
    return if m.abs(x(v))<=1e12f64 && m.abs(y(v))<=1e12f64 {v} else {[]};
}
fn pole(q:Matrix)->List<f64> {
    let a=row(q,2);
    let v=quotient(p.scale(row(q,3),-1f64),a,norm(a));
    return if length(v)==0 {[]} else {reflect(v,q.mirror)};
}
pub fn evaluate(q:Matrix,a:List<f64>)->List<f64> {
    if m.abs(x(a))>1e12f64 || m.abs(y(a))>1e12f64 {return [];}
    let z=reflect(a,q.mirror);
    let u=p.mul(row(q,2),z);
    let d=row(q,3);
    let v=p.add(u,d);
    let size=norm(v);
    if size<=1e-12f64*m.max(norm(d),norm(u)) {return [];}
    return quotient(p.add(p.mul(row(q,0),z),row(q,1)),v,size);
}
fn make(raw:Matrix)->Pair {
    let q=normalize(raw);
    let r=[row(q,3),p.scale(row(q,1),-1f64),p.scale(row(q,2),-1f64),row(q,0)];
    let inv=Matrix{..q,rows:r.map(fn(a)=>reflect(a,q.mirror))};
    return Pair{direct:q,back:inv,pole:pole(q),inversePole:pole(inv)};
}
pub fn mobius(rows:List<List<f64>>)->Pair {return make(Matrix{rows:rows,mirror:false,error:0});}
pub fn inversion(a:f64,b:f64,r:f64)->Pair {
    return make(Matrix{rows:[[a,b],[r*r-a*a-b*b,0f64],[1f64,0f64],[-a,b]],mirror:true,error:0});
}
fn product(a:Matrix,b:Matrix,i:u32,j:u32)->List<f64> {
    return p.add(p.mul(row(a,i),row(b,j)),p.mul(row(a,i+1),row(b,j+2)));
}
fn chain(q:Matrix,a:Matrix)->Matrix {
    if q.error!=0 {return q;}
    if a.error!=0 {return a;}
    let b=Matrix{..q,rows:q.rows.map(fn(v)=>reflect(v,a.mirror))};
    return normalize(Matrix{rows:[product(a,b,0,0),product(a,b,0,1),product(a,b,2,0),product(a,b,2,1)],mirror:q.mirror!=a.mirror,error:0});
}
fn identity()->Matrix {return Matrix{rows:[[1f64,0f64],[0f64,0f64],[0f64,0f64],[1f64,0f64]],mirror:false,error:0};}
pub fn compose(maps:List<Matrix>)->Pair {return make(foldl(maps,identity(),fn(a)=>fn(q)=>chain(q,a)));}
pub fn power(q:Matrix,count:u32)->Pair {
    var out:Matrix=identity();
    var cur:Matrix=q;
    for j in g.indices(7) {
        let k=wrapping_shr(count,j);
        if (k&1)==1 {out=chain(out,cur);}
        if k>1 {cur=chain(cur,cur);}
    }
    return make(out);
}
record Spiral {center:List<f64>,radius:f64,ratio:f64,angle:f64,twist:f64,depth:u32,}
record Level {index:u32,scale:f64,angle:f64,radius:f64,innerRadius:f64,map:Pair,}
record Hit {level:u32,point:List<f64>,}
fn level(c:Spiral,i:u32)->Level {
    let scale=m.pow(c.ratio,f64_from_u32(i));
    let angle=c.angle*f64_from_u32(i);
    let a=p.scale(p.unit(angle),scale);
    let shift=p.sub(c.center,p.mul(a,c.center));
    return Level{index:i,scale:scale,angle:angle,radius:c.radius*scale,innerRadius:c.radius*m.pow(c.ratio,f64_from_u32(i+1)),map:mobius([a,shift,[0f64,0f64],[1f64,0f64]])};
}
pub fn levels(c:Spiral)->List<Level> {return g.indices(c.depth+1).map(fn(i)=>level(c,i));}
pub fn resolve(c:Spiral,a:List<f64>)->Hit {
    let d=p.sub(a,c.center);
    let r=norm(d);
    let miss=Hit{level:0,point:[]};
    if r==0f64 || r>c.radius || r<c.radius*m.pow(c.ratio,f64_from_u32(c.depth+1)) {return miss;}
    let zero:u32=0;
    let i=foldl(g.indices(c.depth+1),zero,fn(j)=>fn(k)=>if r<=c.radius*m.pow(c.ratio,f64_from_u32(j)) {j} else {k});
    let scale=m.pow(c.ratio,f64_from_u32(i));
    let sweep=0f64-c.angle*f64_from_u32(i)-c.twist*m.log(r/c.radius);
    let v=p.add(c.center,p.mul(d,p.unit(sweep)).map(fn(z)=>z/scale));
    return if m.abs(x(v))<=1e12f64 && m.abs(y(v))<=1e12f64 {Hit{level:i,point:v}} else {miss};
}
