module StudioGeometryField;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "geometry_mesh.ink" as mesh;
import "geometry_spatial.ink" as s;

// Store ownership alongside the rounded squared distance. Rounding only when
// a candidate wins preserves the reference's decisions on shared edges.
record Face { a:r.Point,b:r.Point,c:r.Point,u:r.Point,v:r.Point, }
fn face(a:r.Point,b:r.Point,c:r.Point)->Face { return Face{a:a,b:b,c:c,u:r.sub(b,a),v:r.sub(c,a)}; }
fn none()->Face { return face(r.zero(),r.zero(),r.zero()); }
record Pair { v:f64,w:f64, }
fn pair(v:f64,w:f64)->Pair { return Pair{v:v,w:w}; }
fn project(f:Face,d:r.Point)->Pair {
    let d1=r.dot(f.u,d);
    let d2=r.dot(f.v,d);
    if d1<=0f64 && d2<=0f64 { return pair(0f64,0f64); }
    let db=r.sub(d,f.u);
    let d3=r.dot(f.u,db);
    let d4=r.dot(f.v,db);
    if d3>=0f64 && d4<=d3 { return pair(1f64,0f64); }
    let vc=d1*d4-d3*d2;
    if vc<=0f64 && d1>=0f64 && d3<=0f64 { return pair(d1/(d1-d3),0f64); }
    return tip(f,d,d1,d2,d3,d4,vc);
}
fn tip(f:Face,d:r.Point,d1:f64,d2:f64,d3:f64,d4:f64,vc:f64)->Pair {
    let dc=r.sub(d,f.v);
    let d5=r.dot(f.u,dc);
    let d6=r.dot(f.v,dc);
    if d6>=0f64 && d5<=d6 { return pair(0f64,1f64); }
    let vb=d5*d2-d1*d6;
    if vb<=0f64 && d2>=0f64 && d6<=0f64 { return pair(0f64,d2/(d2-d6)); }
    let va=d3*d6-d5*d4;
    if va<=0f64 && d4-d3>=0f64 && d5-d6>=0f64 {
        let w=(d4-d3)/(d4-d3+d5-d6);
        return pair(1f64-w,w);
    }
    let scale=1f64/(va+vb+vc);
    return pair(vb*scale,vc*scale);
}
fn squared(f:Face,p:r.Point)->f64 {
    let d=r.sub(p,f.a);
    let q=project(f,d);
    let delta=r.sub(r.sub(d,r.scale(f.u,q.v)),r.scale(f.v,q.w));
    return r.dot(delta,delta);
}
pub fn triD2(p:r.Point,a:r.Point,b:r.Point,c:r.Point)->f64 { return squared(face(a,b,c),p); }
fn steps(n:u32)->List<u32> { return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(v)=>i); }
fn triangles(points:List<r.Point>,ids:List<u32>)->List<Face> {
    let corners=ids.map(fn(i)=>points.at_or(i,r.zero()));
    return steps(quot_or(length(ids),3,0)).map(fn(i)=>face(corners.at_or(i*3,r.zero()),
        corners.at_or(i*3+1,r.zero()),corners.at_or(i*3+2,r.zero())));
}
record Grid { lo:r.Point,hi:r.Point,h:f64,n:mesh.Dimensions, }
fn dimension(ext:f64,h:f64)->u32 { return m.unsigned(ceil(ext/h)+7f64); }
fn span(n:u32,h:f64)->f64 { return f64_from_u32(n-1)*h; }
pub fn grid(points:List<r.Point>,cells:f64)->Grid {
    let b=mesh.box(points);
    let ext=r.sub(b.max,b.min);
    let h=mesh.longest(ext)/cells;
    let lo=r.sub(b.min,r.point(3f64*h,3f64*h,3f64*h));
    let n=mesh.Dimensions{x:dimension(ext.x,h),y:dimension(ext.y,h),z:dimension(ext.z,h)};
    let hi=r.add(lo,r.point(span(n.x,h),span(n.y,h),span(n.z,h)));
    return Grid{lo:lo,hi:hi,h:h,n:n};
}
fn cellCount(n:mesh.Dimensions)->u32 { return n.x*n.y*n.z; }
fn cellIndex(n:mesh.Dimensions,x:u32,y:u32,z:u32)->u32 { return x+n.x*(y+n.y*z); }
fn world(g:Grid,x:u32,y:u32,z:u32)->r.Point {
    return m.mad(g.lo,r.point(f64_from_u32(x),f64_from_u32(y),f64_from_u32(z)),g.h);
}
record Sample { distance:f64,source:u32, }
fn empty()->Sample { return Sample{distance:mesh.single(1e18f64),source:0}; }
fn compare(v:Sample,j:u32,f:Face,p:r.Point)->Sample {
    let d=squared(f,p);
    if d<v.distance { return Sample{distance:mesh.single(d),source:j}; }
    return v;
}
fn cover(lower:f64,upper:f64,origin:f64,h:f64,n:u32,projection:Bool)->List<u32> {
    let a=(lower-origin)/h;
    let b=(upper-origin)/h;
    let lo=if projection { ceil(a-1f64) } else { floor(a)-1f64 };
    let hi=if projection { floor(b+1f64) } else { ceil(b)+1f64 };
    let first=m.unsigned(r.max(0f64,lo));
    let last=m.unsigned(r.min(f64_from_u32(n)-1f64,hi));
    if last<first { return []; }
    return steps(last-first+1).map(fn(i)=>first+i);
}
record Span { xs:List<u32>,ys:List<u32>,zs:List<u32>, }
fn region(g:Grid,f:Face)->Span {
    let b=s.boxOf([f.a,f.b,f.c]);
    let xs=cover(b.min.x,b.max.x,g.lo.x,g.h,g.n.x,false);
    let ys=cover(b.min.y,b.max.y,g.lo.y,g.h,g.n.y,false);
    let zs=cover(b.min.z,b.max.z,g.lo.z,g.h,g.n.z,false);
    return Span{xs:xs,ys:ys,zs:zs};
}
fn scatter(g:Grid,f:Face,j:u32,initial:Buffer<Sample>)->Buffer<Sample> {
    let span=region(g,f);
    var data:Buffer<Sample>=initial;
    for z in span.zs {
        for y in span.ys {
            for x in span.xs {
                let i=cellIndex(g.n,x,y,z);
                let best=compare(data.at_or(i,empty()),j,f,world(g,x,y,z));
                data=data.set(i,best);
            }
        }
    }
    return data;
}
fn seed(g:Grid,faces:List<Face>)->Buffer<Sample> {
    var data:Buffer<Sample>=buffer_fill(cellCount(g.n),empty());
    var j:u32=1;
    for f in faces {
        data=scatter(g,f,j,data);
        j=j+1;
    }
    return data;
}
fn visit(v:Sample,j:u32,faces:List<Face>,p:r.Point)->Sample {
    if j==0 || j==v.source { return v; }
    return compare(v,j,faces.at_or(j-1,none()),p);
}
fn order(n:u32,forward:Bool)->List<u32> {
    if forward { return steps(n); }
    return steps(n).map(fn(i)=>n-1-i);
}
fn bestAt(g:Grid,faces:List<Face>,current:Sample,pos:mesh.Dimensions,left:u32,up:u32,back:u32)->Sample {
    if (left==0 || left==current.source) && (up==0 || up==current.source) && (back==0 || back==current.source) { return current; }
    let p=world(g,pos.x,pos.y,pos.z);
    return visit(visit(visit(current,left,faces,p),up,faces,p),back,faces,p);
}
fn row(g:Grid,faces:List<Face>,initial:Buffer<Sample>,xs:List<u32>,y:u32,z:u32,upY:u32,backZ:u32)->Buffer<Sample> {
    var data:Buffer<Sample>=initial;
    var left:u32=0;
    for x in xs {
        let i=cellIndex(g.n,x,y,z);
        let up=if y==upY { 0 } else { data.at_or(cellIndex(g.n,x,upY,z),empty()).source };
        let back=if z==backZ { 0 } else { data.at_or(cellIndex(g.n,x,y,backZ),empty()).source };
        let best=bestAt(g,faces,data.at_or(i,empty()),mesh.Dimensions{x:x,y:y,z:z},left,up,back);
        left=best.source;
        data=data.set(i,best);
    }
    return data;
}
fn sweep(g:Grid,faces:List<Face>,initial:Buffer<Sample>,dir:u32)->Buffer<Sample> {
    let n=g.n;
    let xs=order(n.x,(dir&1)!=0);
    let ys=order(n.y,(dir&2)!=0);
    let zs=order(n.z,(dir&4)!=0);
    var data:Buffer<Sample>=initial;
    var lastZ:u32=zs.at_or(0,0);
    for z in zs {
        var lastY:u32=ys.at_or(0,0);
        for y in ys {
            data=row(g,faces,data,xs,y,z,lastY,lastZ);
            lastY=y;
        }
        lastZ=z;
    }
    return data;
}

// Project every face on each pair of axes. Parity depends only on the
// number of earlier crossings, so each column can be consumed unsorted.
record Projection { axis:u32,lo:r.Point,n:mesh.Dimensions,jitter:r.Point,h:f64, }
fn cycle(p:r.Point,axis:u32)->r.Point {
    if axis==0 { return r.point(p.y,p.z,p.x); }
    if axis==1 { return r.point(p.z,p.x,p.y); }
    return p;
}
fn rotate(n:mesh.Dimensions,axis:u32)->mesh.Dimensions {
    if axis==0 { return mesh.Dimensions{x:n.y,y:n.z,z:n.x}; }
    if axis==1 { return mesh.Dimensions{x:n.z,y:n.x,z:n.y}; }
    return n;
}
fn projection(g:Grid,axis:u32)->Projection {
    let jitter=cycle(r.point(0.000137f64,0.000291f64,0.000213f64),axis);
    return Projection{axis:axis,lo:cycle(g.lo,axis),n:rotate(g.n,axis),jitter:jitter,h:g.h};
}
fn crossing(f:Face,den:f64,x:f64,y:f64,values:List<f64>)->List<f64> {
    let s1=((x-f.a.x)*f.v.y-f.v.x*(y-f.a.y))/den;
    let s2=(f.u.x*(y-f.a.y)-(x-f.a.x)*f.u.y)/den;
    if s1<0f64 || s2<0f64 || s1+s2>1f64 { return values; }
    return values.concat([f.a.z+f.u.z*s1+f.v.z*s2]);
}
fn trace(p:Projection,f:Face,den:f64,xs:List<u32>,ys:List<u32>,initial:Buffer<List<f64>>)->Buffer<List<f64>> {
    var out:Buffer<List<f64>>=initial;
    for j in ys {
        let y=p.lo.y+(f64_from_u32(j)+p.jitter.y)*p.h;
        for i in xs {
            let x=p.lo.x+(f64_from_u32(i)+p.jitter.x)*p.h;
            let id=i+p.n.x*j;
            let values=crossing(f,den,x,y,out.at_or(id,[]));
            out=out.set(id,values);
        }
    }
    return out;
}
fn projectFace(p:Projection,source:Face,initial:Buffer<List<f64>>)->Buffer<List<f64>> {
    let f=face(cycle(source.a,p.axis),cycle(source.b,p.axis),cycle(source.c,p.axis));
    let den=f.u.x*f.v.y-f.v.x*f.u.y;
    if m.abs(den)<1e-14f64 { return initial; }
    let b=s.boxOf([f.a,f.b,f.c]);
    let xs=cover(b.min.x,b.max.x,p.lo.x,p.h,p.n.x,true);
    let ys=cover(b.min.y,b.max.y,p.lo.y,p.h,p.n.y,true);
    return trace(p,f,den,xs,ys,initial);
}
fn gridIndex(n:mesh.Dimensions,axis:u32,x:u32,y:u32,z:u32)->u32 {
    if axis==0 { return cellIndex(n,z,x,y); }
    if axis==1 { return cellIndex(n,y,z,x); }
    return cellIndex(n,x,y,z);
}
fn tally(n:mesh.Dimensions,p:Projection,x:u32,y:u32,zs:List<u32>,hits:List<f64>,initial:Buffer<u32>)->Buffer<u32> {
    if length(hits)==0 { return initial; }
    var out:Buffer<u32>=initial;
    for z in zs {
        let w=p.lo.z+(f64_from_u32(z)+p.jitter.z)*p.h;
        let odd=foldl(hits,false,fn(v)=>fn(b)=>b!=(v<w));
        if odd {
            let i=gridIndex(n,p.axis,x,y,z);
            let value=out.at_or(i,0)+1;
            out=out.set(i,value);
        }
    }
    return out;
}
fn votes(g:Grid,axis:u32,faces:List<Face>,initial:Buffer<u32>)->Buffer<u32> {
    let p=projection(g,axis);
    let blank:Buffer<List<f64>>=buffer_fill(p.n.x*p.n.y,[]);
    let columns=foldl(faces,blank,fn(f)=>fn(b)=>projectFace(p,f,b)).freeze();
    let zs=steps(p.n.z);
    var out:Buffer<u32>=initial;
    for y in steps(p.n.y) {
        for x in steps(p.n.x) {
            out=tally(g.n,p,x,y,zs,columns.at_or(x+p.n.x*y,[]),out);
        }
    }
    return out;
}
fn signed(v:Sample,votes:u32,thick:f64)->f64 {
    let d=sqrt(v.distance);
    let oriented=if votes>=2 { -d } else { d };
    let value=if thick>0f64 { r.min(oriented,d-thick/2f64) } else { oriented };
    return mesh.single(value);
}
record Field { open:Bool,thick:f64,distances:List<f64>,near:List<u32>, }
pub fn field(g:Grid,points:List<r.Point>,ids:List<u32>,explicit:Bool,amount:f64)->Field {
    let faces=triangles(points,ids);
    var samples:Buffer<Sample>=seed(g,faces);
    for i in 0..16 { samples=sweep(g,faces,samples,i); }
    let data=samples.freeze();
    let start:Buffer<u32>=buffer_fill(cellCount(g.n),0);
    let axes:List<u32>=[0,1,2];
    let tally=foldl(axes,start,fn(axis)=>fn(b)=>votes(g,axis,faces,b)).freeze();
    let open=mesh.openness(ids)>0.02f64;
    let thick=if explicit { amount } else { if open { 1.6f64*g.h } else { 0f64 } };
    let signedRows=data.map_indexed(fn(i)=>fn(v)=>signed(v,tally.at_or(i,0),thick));
    return Field{open:open,thick:thick,distances:signedRows,near:data.map(fn(v)=>v.source)};
}
