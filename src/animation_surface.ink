module StudioAnimationSurface;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "animation_deform.ink" as d;

record Grid {lo:r.Point,hi:r.Point,n:r.Point,}
record Weights {first:f64,second:f64,w:f64,}
record Axis {cell:f64,d:f64,w:f64,}
fn width(value:f64)->f64 {return if value==0f64 {1f64} else {value};}
fn blend_axis(x:f64,lo:f64,hi:f64,n:f64)->Axis {
    let s=m.clamp((x-lo)/width(hi-lo)*n,0f64,n-1e-6f64);
    let c=floor(s);
    let f=s-c-0.5f64;
    let dir=if f>0f64 {1f64} else {-1f64};
    let active=n>1f64&&c+dir>=0f64&&c+dir<n;
    return Axis{cell:c,d:dir,w:if active {m.abs(f)} else {0f64}};
}
// A point may share the most heavily crossed face, with a deterministic
// x, y, z tie break. No weight is assigned beyond the outside faces.
pub fn grid_weight(g:Grid,p:r.Point)->Weights {
    let x=blend_axis(p.x,g.lo.x,g.hi.x,g.n.x);
    let y=blend_axis(p.y,g.lo.y,g.hi.y,g.n.y);
    let z=blend_axis(p.z,g.lo.z,g.hi.z,g.n.z);
    let i=x.cell+g.n.x*(y.cell+g.n.y*z.cell);
    let best=r.max(x.w,r.max(y.w,z.w));
    if best==0f64 {return Weights{first:i,second:0f64,w:0f64};}
    let step=if x.w==best {x.d} else {if y.w==best {y.d*g.n.x} else {z.d*g.n.x*g.n.y}};
    return Weights{first:i,second:i+step,w:best};
}
fn position(lo:f64,hi:f64,n:f64,i:f64,centre:Bool)->f64 {
    if centre {return lo+(hi-lo)*(i+0.5f64)/n;}
    return lo+(hi-lo)*i/(n-1f64);
}
pub fn cell(g:Grid,i:f64,j:f64,k:f64,centre:Bool)->r.Point {
    return r.point(position(g.lo.x,g.hi.x,g.n.x,i,centre),position(g.lo.y,g.hi.y,g.n.y,j,centre),
        position(g.lo.z,g.hi.z,g.n.z,k,centre));
}
record Slabs {c:r.Point,axis:r.Point,lo:f64,hi:f64,n:f64,}
pub fn slabs(points:List<r.Point>,axis:r.Point,n:f64)->Slabs {
    var lo:f64=1e9f64;
    var hi:f64=-1e9f64;
    var sum:r.Point=r.zero();
    let a=m.unit(axis);
    for p in points {
        let s=r.dot(p,a);
        lo=r.min(lo,s);
        hi=r.max(hi,s);
        sum=r.add(sum,p);
    }
    let c=m.divide(sum,r.max(1f64,f64_from_u32(length(points))));
    return Slabs{c:c,axis:a,lo:lo,hi:hi,n:n};
}
pub fn slab(s:Slabs,i:f64)->r.Point {
    let at=position(s.lo,s.hi,s.n,i,true);
    return m.mad(s.c,s.axis,at-r.dot(s.c,s.axis));
}
pub fn slab_weight(s:Slabs,p:r.Point)->Weights {
    let u=(r.dot(p,s.axis)-s.lo)/width(s.hi-s.lo)*s.n-0.5f64;
    let i=floor(u);
    let f=u-i;
    let a=m.clamp(if f<0.5f64 {i} else {i+1f64},0f64,s.n-1f64);
    let b=m.clamp(if f<0.5f64 {i+1f64} else {i},0f64,s.n-1f64);
    let w=if f<0.5f64 {f} else {1f64-f};
    return Weights{first:a,second:b,w:if a==b {0f64} else {w}};
}
pub fn bone(p:r.Point,c:r.Point,j:r.Matrix,post:r.Transform,has:Bool)->r.Transform {
    if has {return r.pivot(r.multiply(post.axes,j),c,r.place(post,p));}
    return r.pivot(j,c,p);
}

record Linear {base:f64,f:f64,slope:f64,}
fn linear(v:f64,lo:f64,hi:f64,n:f64)->Linear {
    let factor=(n-1f64)/width(hi-lo);
    let x=m.clamp((v-lo)*factor,0f64,n-1f64);
    let i=r.min(n-2f64,floor(x));
    return Linear{base:i,f:x-i,slope:if v>=lo&&v<=hi {factor} else {0f64}};
}
record Cell {indices:List<u32>,f:r.Point,slope:r.Point,}
pub fn lattice_cell(g:Grid,p:r.Point)->Cell {
    let x=linear(p.x,g.lo.x,g.hi.x,g.n.x);
    let y=linear(p.y,g.lo.y,g.hi.y,g.n.y);
    let z=linear(p.z,g.lo.z,g.hi.z,g.n.z);
    var indices:Buffer<u32>=Buffer.empty();
    for i in 0..8 {
        let a=x.base+f64_from_u32(i&1);
        let b=y.base+f64_from_u32(wrapping_shr(i,1)&1);
        let c=z.base+f64_from_u32(wrapping_shr(i,2)&1);
        indices=indices.push(m.unsigned(3f64*(a+g.n.x*(b+g.n.y*c))));
    }
    return Cell{indices:indices.freeze(),f:r.point(x.f,y.f,z.f),slope:r.point(x.slope,y.slope,z.slope)};
}
record Sample {p:r.Point,j:r.Matrix,}
// Differentiate the same trilinear interpolant used to move the centre.
// Clamped coordinates retain their offset outside the cage, with zero slope.
pub fn lattice(p:r.Point,c:Cell,displacement:List<r.Point>)->Sample {
    var q:r.Point=p;
    var j:r.Matrix=r.identity();
    var i:u32=0;
    for v in displacement {
        let a=(i&1)!=0;
        let b=(i&2)!=0;
        let e=(i&4)!=0;
        let x=if a {c.f.x} else {1f64-c.f.x};
        let y=if b {c.f.y} else {1f64-c.f.y};
        let z=if e {c.f.z} else {1f64-c.f.z};
        q=m.mad(q,v,x*y*z);
        let dx=(if a {c.slope.x} else {-c.slope.x})*y*z;
        let dy=(if b {c.slope.y} else {-c.slope.y})*x*z;
        let dz=(if e {c.slope.z} else {-c.slope.z})*x*y;
        let gradient=r.point(dx,dy,dz);
        j=r.axes(m.mad(j.x,gradient,v.x),m.mad(j.y,gradient,v.y),m.mad(j.z,gradient,v.z));
        i=i+1;
    }
    return Sample{p:q,j:j};
}
pub fn shape(j:r.Matrix,a:r.Point,b:r.Point,u:r.Point,v:r.Point)->List<f64> {
    let cov=r.axes(a,r.point(a.y,b.x,b.y),r.point(a.z,b.y,b.z));
    let m0=r.multiply(j,cov);
    let x=r.apply(j,u);
    let y=r.apply(j,v);
    return [r.dot(m0.x,j.x),r.dot(m0.x,j.y),r.dot(m0.x,j.z),r.dot(m0.y,j.y),r.dot(m0.y,j.z),r.dot(m0.z,j.z),
        x.x,x.y,x.z,y.x,y.y,y.z];
}
