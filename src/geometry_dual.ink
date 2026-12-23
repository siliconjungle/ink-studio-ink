module StudioGeometryDual;

import "rig.ink" as r;
import "geometry_math.ink" as m;
import "geometry_hermite.ink" as h;
import "geometry_profile.ink" as poly;

record Axis {lo:f64,hi:f64,origin:f64,n:u32,step:f64,aligned:Bool,}
record Grid {
    x:Axis,y:Axis,z:Axis,width:u32,plane:u32,samples:u32,voxels:u32,epsilon:f64,tolerance:f64,valid:Bool,
}
pub fn scale(p:r.Point,cell:f64)->r.Point {return r.scale(p,cell);}
fn axis(lo:f64,hi:f64,origin:f64,end:f64,aligned:Bool,cell:f64)->Axis {
    let n=if aligned {end-origin} else {r.max(1f64,ceil((hi-lo)/cell))};
    let spacing=if aligned {cell} else {(hi-lo)/n};
    return Axis{lo:lo,hi:hi,origin:origin,n:m.unsigned(n),step:spacing,aligned:aligned};
}
pub fn grid(lo:r.Point,hi:r.Point,origin:r.Point,end:r.Point,aligned:Bool,cell:f64,maxCells:u32,maxSamples:u32)->Grid {
    let x=axis(lo.x,hi.x,origin.x,end.x,aligned,cell);
    let y=axis(lo.y,hi.y,origin.y,end.y,aligned,cell);
    let z=axis(lo.z,hi.z,origin.z,end.z,aligned,cell);
    let a=f64_from_u32(x.n);
    let b=f64_from_u32(y.n);
    let c=f64_from_u32(z.n);
    let cells=a*b*c;
    let samples=(a+1f64)*(b+1f64)*(c+1f64);
    let valid=cells>0f64&&cells<=f64_from_u32(maxCells)&&samples<=f64_from_u32(maxSamples);
    let quantum=r.min(x.step,r.min(y.step,z.step));
    return Grid{x:x,y:y,z:z,width:m.unsigned(a+1f64),plane:m.unsigned((a+1f64)*(b+1f64)),
        samples:m.unsigned(samples),voxels:m.unsigned(cells),epsilon:quantum*0.027f64,tolerance:quantum*1e-12f64,valid:valid};
}
fn value(a:Axis,i:u32)->f64 {
    if a.aligned {return (a.origin+f64_from_u32(i))*a.step;}
    if i==a.n {return a.hi;}
    return a.lo+f64_from_u32(i)*a.step;
}
pub fn coordinates(a:Axis,first:u32,size:u32)->List<f64> {
    return poly.indices(size).map(fn(i)=>value(a,first+i));
}
pub fn normalize(samples:List<f64>,tolerance:f64)->List<f64> {
    return samples.map(fn(v)=>if m.abs(v)<=tolerance {0f64} else {v});
}
record Site {x:u32,y:u32,z:u32,}
fn site(g:Grid,k:u32)->Site {
    return Site{x:rem_or(k,g.width,0),y:quot_or(rem_or(k,g.plane,0),g.width,0),z:quot_or(k,g.plane,0)};
}
fn world(g:Grid,p:Site)->r.Point {return r.point(value(g.x,p.x),value(g.y,p.y),value(g.z,p.z));}
fn slot(g:Grid,p:Site)->u32 {return p.x+g.x.n*(p.y+g.y.n*p.z);}
fn inside(g:Grid,p:Site)->Bool {return p.x<g.x.n&&p.y<g.y.n&&p.z<g.z.n;}
fn offset(g:Grid,i:u32)->u32 {
    return rem_or(i,2,0)+g.width*rem_or(quot_or(i,2,0),2,0)+g.plane*quot_or(i,4,0);
}
record Crossing {key:u32,axis:u32,inside:Bool,a:r.Point,b:r.Point,da:f64,db:f64,}
record Active {site:Site,slot:u32,lo:r.Point,hi:r.Point,edges:List<Crossing>,}
fn crossings(g:Grid,k:u32,values:List<f64>,edges:List<h.Edge>)->List<Crossing> {
    var out:Buffer<Crossing>=Buffer.empty();
    for edge in edges {
        let da=values.at_or(edge.from,0f64);
        let db=values.at_or(edge.to,0f64);
        if (da<0f64)!=(db<0f64) {
            let first=k+offset(g,edge.from);
            let a=world(g,site(g,first));
            let b=world(g,site(g,k+offset(g,edge.to)));
            out=out.push(Crossing{key:g.samples*edge.axis+first,axis:edge.axis,inside:da<0f64,a:a,b:b,da:da,db:db});
        }
    }
    return out.freeze();
}
fn corners(a:List<f64>,b:List<f64>,c:List<f64>,d:List<f64>,i:u32)->List<f64> {
    return [a.at_or(i,0f64),a.at_or(i+1,0f64),b.at_or(i,0f64),b.at_or(i+1,0f64),
        c.at_or(i,0f64),c.at_or(i+1,0f64),d.at_or(i,0f64),d.at_or(i+1,0f64)];
}
fn mixed(samples:List<f64>)->Bool {
    let first=samples.at_or(0,0f64)<0f64;
    var active:Bool=false;
    for sample in samples {if (sample<0f64)!=first {active=true;}}
    return active;
}
// Four overlapping runs cover all eight corners. Neither the transfer
// size nor the amount of temporary data depends on the lattice aspect ratio.
pub fn strip(g:Grid,first:u32,a:List<f64>,b:List<f64>,c:List<f64>,d:List<f64>)->List<Active> {
    if length(a)<2 {return [];}
    let edges=h.edges();
    var out:Buffer<Active>=Buffer.empty();
    for i in poly.indices(length(a)-1) {
        let k=first+i;
        let p=site(g,k);
        if inside(g,p) {
            let samples=corners(a,b,c,d,i);
            if mixed(samples) {
                let hi=world(g,Site{x:p.x+1,y:p.y+1,z:p.z+1});
                out=out.push(Active{site:p,slot:slot(g,p),lo:world(g,p),hi:hi,edges:crossings(g,k,samples,edges)});
            }
        }
    }
    return out.freeze();
}

record Key {key:u32,inside:Bool,}
record Face {index:u32,slots:List<u32>,id:List<f64>,}
fn owns(q:r.Point,lo:r.Point,hi:r.Point)->Bool {
    return q.x>=lo.x&&q.y>=lo.y&&q.z>=lo.z&&q.x<hi.x&&q.y<hi.y&&q.z<hi.z;
}
fn ring(g:Grid,p:Site,axis:u32,forward:Bool)->List<u32> {
    if !inside(g,p)||(axis!=0&&p.x==0)||(axis!=1&&p.y==0)||(axis!=2&&p.z==0) {return [];}
    let k=slot(g,p);
    let strides:List<u32>=[1,g.x.n,g.x.n*g.y.n];
    let u=strides.at_or(rem_or(axis+1,3,0),0);
    let v=strides.at_or(rem_or(axis+2,3,0),0);
    if forward {return [k-u-v,k-v,k,k-u];}
    return [k-u,k,k-v,k-u-v];
}
pub fn faces(g:Grid,keys:List<Key>,owned:Bool,lo:r.Point,hi:r.Point)->List<Face> {
    var i:u32=0;
    var out:Buffer<Face>=Buffer.empty();
    for entry in keys {
        let axis=quot_or(entry.key,g.samples,0);
        let p=site(g,rem_or(entry.key,g.samples,0));
        let q=r.point(g.x.origin+f64_from_u32(p.x),g.y.origin+f64_from_u32(p.y),g.z.origin+f64_from_u32(p.z));
        if !owned||owns(q,lo,hi) {
            let slots=ring(g,p,axis,entry.inside);
            if length(slots)==4 {
                out=out.push(Face{index:i,slots:slots,id:[f64_from_u32(axis),q.x,q.y,q.z]});
            }
        }
        i=i+1;
    }
    return out.freeze();
}
