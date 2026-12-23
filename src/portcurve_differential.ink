module StudioDifferential;
import "rig.ink" as r;
import "js_math.ink" as m;

record Controls {tether:f64,smooth:f64,stiffness:f64,maxMove:f64,locked:f64,lo:r.Point,hi:r.Point,}
record Network {neighbors:List<List<Link>>,fixed:List<Bool>,anchors:List<r.Point>,lengths:List<f64>,}
record Link {target:u32,edge:u32,reverse:Bool,}
record Split {points:List<r.Point>,anchors:List<r.Point>,ids:List<u32>,lengths:List<f64>,nextId:u32,}
record State {points:List<r.Point>,valid:Bool,}
fn norm(p:r.Point)->f64 {return m.hypot_all([p.x,p.y,p.z]);}
fn middle(a:r.Point,b:r.Point)->r.Point {return r.add(a,r.scale(r.sub(b,a),0.5f64));}
fn at(points:List<r.Point>,i:u32)->r.Point {return points.at_or(i,r.zero());}
fn size(n:u32)->f64 {return f64_from_u32(n);}

pub fn grow(lengths:List<f64>,rate:f64)->List<f64> {
    return lengths.map(fn(v)=>v*(1f64+rate));
}

fn spring(a:r.Point,b:r.Point,link:Link,g:Network,count:f64,k:f64)->r.Point {
    let d=if link.reverse {r.sub(a,b)} else {r.sub(b,a)};
    let len=norm(d);
    if len<0.0000000001f64 {return r.zero();}
    let gain=k*(len-g.lengths.at_or(link.edge,0f64))/len;
    let divisor=if g.fixed.at_or(link.target,false) {count} else {count+1f64};
    return r.scale(d,(if link.reverse {0f64-gain} else {gain})/divisor);
}
fn displacement(points:List<r.Point>,g:Network,c:Controls,i:u32)->r.Point {
    let p=at(points,i);
    let links=g.neighbors.at_or(i,[]);
    let count=size(length(links));
    var force:r.Point=r.zero();
    var center:r.Point=r.zero();
    for link in links {
        let other=at(points,link.target);
        force=r.add(force,spring(p,other,link,g,count,c.stiffness));
        center=r.add(center,r.point(other.x/count,other.y/count,other.z/count));
    }
    if c.tether>0f64 {force=r.add(force,r.scale(r.sub(at(g.anchors,i),p),c.tether));}
    if c.smooth>0f64 && count>0f64 {force=r.add(force,r.scale(r.sub(center,p),c.smooth));}
    return r.point(if c.locked==0f64 {0f64} else {force.x},if c.locked==1f64 {0f64} else {force.y},if c.locked==2f64 {0f64} else {force.z});
}
fn clamp(x:f64,lo:f64,hi:f64)->f64 {return m.max(lo,m.min(hi,x));}
fn move(points:List<r.Point>,g:Network,c:Controls,i:u32,p:r.Point)->r.Point {
    if g.fixed.at_or(i,false) {return p;}
    let d=displacement(points,g,c,i);
    let amount=m.min(1f64,c.maxMove/m.max(0.0000000001f64,norm(d)));
    let q=r.add(p,r.scale(d,amount));
    let x=if c.locked==0f64 {p.x} else {clamp(q.x,c.lo.x,c.hi.x)};
    let y=if c.locked==1f64 {p.y} else {clamp(q.y,c.lo.y,c.hi.y)};
    let z=if c.locked==2f64 {p.z} else {clamp(q.z,c.lo.z,c.hi.z)};
    return r.point(x,y,z);
}
fn relaxOnce(points:List<r.Point>,g:Network,c:Controls)->State {
    let updated=points.map_indexed(fn(i)=>fn(p)=>move(points,g,c,i,p));
    var valid:Bool=true;
    for p in updated {
        valid=valid && m.abs(p.x)<=1000000f64 && m.abs(p.y)<=1000000f64 && m.abs(p.z)<=1000000f64;
    }
    return State{points:updated,valid:valid};
}
pub fn relax(points:List<r.Point>,g:Network,c:Controls,n:u32)->State {
    return repeat_until(n,State{points:points,valid:true},fn(s)=>!s.valid,fn(i)=>fn(s)=>relaxOnce(s.points,g,c));
}

fn shouldSplit(s:Split,i:u32,limit:f64)->Bool {
    let j=rem_or(i+1,length(s.points),0);
    return i<length(s.lengths) && norm(r.sub(at(s.points,i),at(s.points,j)))>limit;
}
fn midpoint(points:List<r.Point>,i:u32)->r.Point {
    return middle(at(points,i),at(points,rem_or(i+1,length(points),0)));
}
pub fn split(s:Split,limit:f64,budget:u32)->Split {
    var points:Buffer<r.Point>=Buffer.empty();
    var anchors:Buffer<r.Point>=Buffer.empty();
    var ids:Buffer<u32>=Buffer.empty();
    var lengths:Buffer<f64>=Buffer.empty();
    var id:u32=s.nextId;
    var i:u32=0;
    for p in s.points {
        points=points.push(p);
        anchors=anchors.push(at(s.anchors,i));
        ids=ids.push(s.ids.at_or(i,0));
        let len=s.lengths.at_or(i,0f64);
        if id<budget && shouldSplit(s,i,limit) {
            points=points.push(midpoint(s.points,i));
            anchors=anchors.push(midpoint(s.anchors,i));
            ids=ids.push(id);
            id=id+1;
            lengths=lengths.push(len/2f64);
            lengths=lengths.push(len/2f64);
        } else {
            if i<length(s.lengths) {lengths=lengths.push(len);}
        }
        i=i+1;
    }
    return Split{points:points.freeze(),anchors:anchors.freeze(),ids:ids.freeze(),lengths:lengths.freeze(),nextId:id};
}
