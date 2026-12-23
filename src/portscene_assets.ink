module StudioSceneAssets;
import "rig.ink" as r;
import "geometry_math.ink" as g;
import "geometry_spatial.ink" as s;
import "geometry_profile.ink" as profile;
import "js_math.ink" as m;

record Region {a:List<f64>,b:List<f64>,}
record Section {planes:List<List<f64>>,include:List<Region>,exclude:List<Region>,range:List<f64>,}
record Packed {counts:List<u32>,planes:List<f64>,a:List<f64>,b:List<f64>,depth:List<f64>,edge:List<f64>,}
pub fn pack(section:Section,color:List<f64>,width:f64)->Packed {
    let all=section.include.concat(section.exclude);
    let depth=if length(section.range)==0 {[-1e30f64,1e30f64]} else {section.range};
    let zero:List<f64>=[];
    return Packed{counts:[length(section.planes),length(section.include),length(all)],
        planes:foldl(section.planes,zero,fn(plane)=>fn(acc)=>acc.concat(plane)),
        a:foldl(all,zero,fn(row)=>fn(acc)=>acc.concat(row.a)),
        b:foldl(all,zero,fn(row)=>fn(acc)=>acc.concat(row.b)),depth:depth,edge:color.concat([width])};
}
fn vector(row:List<f64>)->r.Point {return r.point(row.at_or(0,0f64),row.at_or(1,0f64),row.at_or(2,0f64));}
fn minimum(p:r.Point)->f64 {return m.min(m.min(p.x,p.y),p.z);}
fn distance(row:Region,p:r.Point)->f64 {
    let a=vector(row.a);
    let radius=row.a.at_or(3,0f64);
    if radius>0f64 {return radius-g.dist(p,a);}
    return m.min(minimum(r.sub(p,a)),minimum(r.sub(vector(row.b),p)));
}
pub fn margin(section:Section,p:r.Point,depth:f64)->f64 {
    var d:f64=1e30f64;
    if length(section.range)!=0 {d=m.min(depth-section.range.at_or(0,0f64),section.range.at_or(1,0f64)-depth);}
    for plane in section.planes {d=m.min(d,r.dot(vector(plane),p)+plane.at_or(3,0f64));}
    if length(section.include)>0 {
        var best:f64= -1e30f64;
        for region in section.include {best=m.max(best,distance(region,p));}
        d=m.min(d,best);
    }
    for region in section.exclude {d=m.min(d,-distance(region,p));}
    return d;
}
pub fn edgeWeight(width:f64,strength:f64,d:f64)->f64 {
    if d>=width {return 0f64;}
    let t=m.max(0f64,d/width);
    return strength*(1f64-t*t*(3f64-2f64*t));
}

pub fn validBox(b:s.Box)->Bool {return b.min.x<b.max.x && b.min.y<b.max.y && b.min.z<b.max.z;}
record Guard {kind:String,bounds:s.Box,}
pub fn blocked(guards:List<Guard>,hull:s.Box,change:String)->u32 {
    var index:u32=0;
    var found:u32=length(guards);
    for guard in guards {
        let skip=(guard.kind=="wall" && change=="add") || (guard.kind=="opening" && change=="cut");
        if found==length(guards) && !skip && s.overlap(guard.bounds,hull) {found=index;}
        index=index+1;
    }
    return found;
}
pub fn affected(boxes:List<s.Box>,bounds:s.Box,cell:f64)->Bool {
    return foldl(boxes,false,fn(b)=>fn(hit)=>hit || s.overlap(s.expand(b,cell*2f64),bounds));
}
pub fn probes(bounds:s.Box)->List<r.Point> {
    let mid=r.scale(r.add(bounds.min,bounds.max),0.5f64);
    let a=[bounds.min.x,mid.x,bounds.max.x];
    let b=[bounds.min.y,mid.y,bounds.max.y];
    let c=[bounds.min.z,mid.z,bounds.max.z];
    return profile.indices(27).map(fn(i)=>r.point(a.at_or(quot_or(i,9,0),0f64),
        b.at_or(rem_or(quot_or(i,3,0),3,0),0f64),c.at_or(rem_or(i,3,0),0f64)));
}
pub fn crosses(wall:Bool,value:f64)->Bool {return if wall {value>=0f64} else {value<=0f64};}
pub fn changed(a:f64,b:f64)->Bool {return m.sign(a)!=m.sign(b);}
pub fn retained(matches:List<Bool>,n:u32)->Bool {
    return length(matches)==n && foldl(matches,true,fn(v)=>fn(ok)=>v && ok);
}
record Triangle {a:r.Point,b:r.Point,c:r.Point,}
fn triangle(points:List<r.Point>)->Triangle {
    return Triangle{a:points.at_or(0,r.zero()),b:points.at_or(1,r.zero()),c:points.at_or(2,r.zero())};
}
pub fn facing(points:List<r.Point>,direction:r.Point)->Bool {
    let t=triangle(points);
    return r.dot(r.cross(r.sub(t.b,t.a),r.sub(t.c,t.a)),direction)>0f64;
}
pub fn direction()->r.Point {return g.norm(r.point(1f64,0.491f64,0.261f64),r.zero());}
fn overlaps(t:Triangle,h:r.Point,n:r.Point)->Bool {
    let radius=r.dot(r.point(m.abs(n.x),m.abs(n.y),m.abs(n.z)),h);
    let a=r.dot(n,t.a);
    let b=r.dot(n,t.b);
    let c=r.dot(n,t.c);
    return m.min(m.min(a,b),c)<=radius && m.max(m.max(a,b),c)>= -radius;
}
fn edgeAxes(t:Triangle,h:r.Point,e:r.Point)->Bool {
    return overlaps(t,h,r.point(0f64,e.z,-e.y)) && overlaps(t,h,r.point(-e.z,0f64,e.x)) && overlaps(t,h,r.point(e.y,-e.x,0f64));
}
pub fn intersects(points:List<r.Point>,b:s.Box)->Bool {
    if !s.overlap(s.boxOf(points),b) {return false;}
    let center=g.lerp(b.min,b.max,0.5f64);
    let half=r.scale(r.sub(b.max,b.min),0.5f64);
    let t=triangle(points.map(fn(p)=>r.sub(p,center)));
    let u=r.sub(t.b,t.a);
    let v=r.sub(t.c,t.b);
    return overlaps(t,half,r.cross(u,v)) && edgeAxes(t,half,u) && edgeAxes(t,half,v) && edgeAxes(t,half,r.sub(t.a,t.c));
}
// Face labels are sorted by UTF-16 units, including negative signs and
// decimal exponents. Stable ordering also handles equal vertex strings.
fn less(a:List<u32>,b:List<u32>)->Bool {
    var i:u32=0;
    var decided:Bool=false;
    var first:Bool=length(a)<length(b);
    for v in a {
        let other=b.at_or(i,v);
        if !decided && v!=other {decided=true;first=v<other;}
        i=i+1;
    }
    return first;
}
fn mergeRuns(keys:List<List<u32>>,order:List<u32>,width:u32)->List<u32> {
    let n=length(order);
    if width>=n {return order;}
    var result:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    var j:u32=width;
    for k in profile.indices(n) {
        let local=rem_or(k,width*2,0);
        let mid=k-local+width;
        if local==0 {i=k;j=mid;}
        let a=order.at_or(i,0);
        let b=order.at_or(j,0);
        if i<mid && (j>=mid+width || j>=n || !less(keys.at_or(b,[]),keys.at_or(a,[]))) {
            result=result.push(a);
            i=i+1;
        } else {
            result=result.push(b);
            j=j+1;
        }
    }
    return result.freeze();
}
pub fn orderedKeys(keys:List<List<u32>>)->List<u32> {
    return repeat(31,profile.indices(length(keys)),fn(pass)=>fn(order)=>mergeRuns(keys,order,wrapping_shl(1,pass)));
}
pub fn faceIndices(index:f64)->List<f64> {return [3f64*index,3f64*index+3f64];}

pub fn budget(enabled:Bool,max:u32)->u32 {return if enabled {max} else {0};}
pub fn uvLength(n:f64)->f64 {return n/3f64*2f64;}
pub fn opaque(pixels:List<f64>)->Bool {
    var valid:Bool=true;
    var i:u32=0;
    for byte in pixels {
        if rem_or(i,4,0)==3 && byte!=255f64 {valid=false;}
        i=i+1;
    }
    return valid;
}
pub fn cover(points:List<r.Point>)->List<r.Point> {
    let t=triangle(points);
    let center=r.scale(r.add(r.add(t.a,t.b),t.c),1f64/3f64);
    return points.map(fn(p)=>g.mad(p,r.sub(p,center),0.02f64));
}
record Pigment {color:List<f64>,albedo:List<f64>,}
pub fn pigment(color:u32)->Pigment {
    let rgb=[f64_from_u32(wrapping_shr(color,16)),f64_from_u32(wrapping_shr(color,8)&255),f64_from_u32(color&255)];
    return Pigment{color:rgb,albedo:rgb.map(fn(n)=>n/255f64)};
}
pub fn collision(bounds:s.Box,p:r.Point,d:f64)->f64 {
    let a=r.sub(bounds.min,p);
    let b=r.sub(p,bounds.max);
    return m.max(m.max(m.max(a.x,b.x),m.max(a.y,b.y)),m.max(m.max(a.z,b.z),d));
}
pub fn directionLength(p:r.Point)->f64 {return g.len(p);}
pub fn unit(p:r.Point)->r.Point {return g.norm(p,r.zero());}
pub fn closer(distance:f64,previous:f64)->Bool {return distance<previous;}
pub fn radius(bounds:s.Box)->f64 {return m.max(1f64,g.dist(bounds.max,bounds.min));}
