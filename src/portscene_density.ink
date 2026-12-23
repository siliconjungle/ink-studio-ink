module StudioSceneDensity;
import "rig.ink" as r;
import "geometry_math.ink" as geo;
import "geometry_profile.ink" as profile;
import "js_math.ink" as m;

record Box { min:r.Point,max:r.Point, }
fn splat(t:f64)->r.Point {return r.point(t,t,t);}
fn mul(a:r.Point,b:r.Point)->r.Point {return r.point(a.x*b.x,a.y*b.y,a.z*b.z);}
fn lower(a:r.Point,b:r.Point)->r.Point {return r.point(m.min(a.x,b.x),m.min(a.y,b.y),m.min(a.z,b.z));}
fn upper(a:r.Point,b:r.Point)->r.Point {return r.point(m.max(a.x,b.x),m.max(a.y,b.y),m.max(a.z,b.z));}
pub fn inside(b:Box,p:r.Point)->Bool {
    return !(p.x<b.min.x || p.x>b.max.x || p.y<b.min.y || p.y>b.max.y || p.z<b.min.z || p.z>b.max.z);
}
pub fn center(b:Box)->r.Point {return r.scale(r.add(b.min,b.max),0.5f64);}
pub fn expand(b:Box,t:f64)->Box {return Box{min:r.sub(b.min,splat(t)),max:r.add(b.max,splat(t))};}
pub fn above(value:f64,t:f64)->Bool {return value>=t;}
pub fn subtract(iso:f64,value:f64)->f64 {return iso-value;}
pub fn advect(x:f64,drift:f64,time:f64,wind:f64,influence:f64,local:Bool)->f64 {
    let delta=if local {drift*time+wind*influence} else {(drift+wind*influence)*time};
    return x-delta;
}
pub fn safeStep(d:f64)->f64 {return m.max(0f64,d);}
pub fn density(distance:f64,feather:f64,breakup:f64,noise:f64)->f64 {
    if distance>=0f64 {return 0f64;}
    let t=if feather==0f64 {1f64} else {m.max(0f64,m.min(1f64,-distance/feather))};
    let variation=m.max(0f64,m.min(1f64,noise));
    return t*t*(3f64-2f64*t)*(1f64-breakup+breakup*variation);
}

record Segment { a:r.Point,b:r.Point,d:r.Point,start:f64,size:f64, }
record Span { a:r.Point,d:r.Point,length2:f64,r0:f64,r1:f64,bounds:Box, }
record Route { bounds:Box,total:f64,segments:List<Span>, }
fn pad(a:r.Point,b:r.Point,t:f64,aspect:f64)->Box {
    let half=r.point(t,t*aspect,t);
    return Box{min:r.sub(lower(a,b),half),max:r.add(upper(a,b),half)};
}
fn span(s:Segment,total:f64,start:f64,end:f64,aspect:f64)->Span {
    let a=r.mix(start,end,s.start/total);
    let b=r.mix(start,end,(s.start+s.size)/total);
    return Span{a:s.a,d:s.d,length2:r.dot(s.d,s.d),r0:a,r1:b,bounds:pad(s.a,s.b,m.max(a,b),aspect)};
}
pub fn path(points:List<r.Point>,start:f64,end:f64,aspect:f64)->Route {
    var low:r.Point=points.at_or(0,r.zero());
    var high:r.Point=low;
    var a:r.Point=low;
    var total:f64=0f64;
    var segments:Buffer<Segment>=Buffer.empty();
    for b in points {
        low=lower(low,b);
        high=upper(high,b);
        let v=r.sub(b,a);
        let size=m.hypot_all([v.x,v.y,v.z]);
        if size>0f64 {
            let d=r.point(v.x,v.y/aspect,v.z);
            segments=segments.push(Segment{a:a,b:b,d:d,start:total,size:size});
            total=total+size;
        }
        a=b;
    }
    let distance=total;
    return Route{bounds:pad(low,high,m.max(start,end),aspect),total:total,
        segments:segments.freeze().map(fn(s)=>span(s,distance,start,end,aspect))};
}
fn closest(s:Span,p:r.Point,aspect:f64)->f64 {
    let v=r.sub(p,s.a);
    let q=r.point(v.x,v.y/aspect,v.z);
    let t=m.max(0f64,m.min(1f64,r.dot(q,s.d)/s.length2));
    let d=r.sub(q,r.scale(s.d,t));
    return m.hypot_all([d.x,d.y,d.z])-r.mix(s.r0,s.r1,t);
}
pub fn pathDistance(spans:List<Span>,p:r.Point,aspect:f64)->f64 {
    var distance:f64=0f64;
    for s in spans {
        if inside(s.bounds,p) {distance=m.min(distance,closest(s,p,aspect));}
    }
    return distance;
}
pub fn terrain(x:f64,z:f64,x0:f64,z0:f64,x1:f64,z1:f64,width:u32,rows:u32,values:List<f64>)->f64 {
    let u=(x-x0)/(x1-x0)*f64_from_u32(width-1);
    let v=(z-z0)/(z1-z0)*f64_from_u32(rows-1);
    let i=m.min(f64_from_u32(width-2),floor(u));
    let j=m.min(f64_from_u32(rows-2),floor(v));
    let first=geo.unsigned(j)*width+geo.unsigned(i);
    let second=first+width;
    let a=r.mix(values.at_or(first,0f64),values.at_or(first+1,0f64),u-i);
    let b=r.mix(values.at_or(second,0f64),values.at_or(second+1,0f64),u-i);
    return r.mix(a,b,v-j);
}
pub fn terrainDistance(p:r.Point,b:Box,height:f64,depth:f64,ceiling:f64)->f64 {
    let top=m.min(height+depth,ceiling);
    let s=m.max(height-p.y,p.y-top);
    let u=m.max(b.min.x-p.x,p.x-b.max.x);
    let v=m.max(b.min.z-p.z,p.z-b.max.z);
    return m.max(s,m.max(u,v));
}

record Grid { b:Box,dim:r.Point,step:r.Point,side:f64,bx:f64,by:f64,n:u32,capacity:u32, }
pub fn grid(b:Box,res:r.Point,side:f64)->Grid {
    let v=r.sub(b.max,b.min);
    return Grid{b:b,dim:res,side:side,step:r.point(v.x/res.x,v.y/res.y,v.z/res.z),
        bx:ceil(res.x/side),by:ceil(res.y/side),n:geo.unsigned(res.x*res.y*res.z),capacity:geo.unsigned(side*side*side)};
}
fn unpack(g:Grid,slot:u32)->r.Point {
    let nx=geo.unsigned(g.dim.x);
    let ny=geo.unsigned(g.dim.y);
    return r.point(f64_from_u32(rem_or(slot,nx,0)),f64_from_u32(rem_or(quot_or(slot,nx,0),ny,0)),f64_from_u32(quot_or(slot,nx*ny,0)));
}
pub fn sites(g:Grid,start:u32,n:u32)->List<r.Point> {
    return profile.indices(n).map(fn(i)=>r.add(g.b.min,mul(r.add(unpack(g,start+i),splat(0.5f64)),g.step)));
}
fn key(g:Grid,v:r.Point)->u32 {return geo.unsigned(v.x+g.bx*(v.y+g.by*v.z));}
fn brick(g:Grid,v:r.Point)->r.Point {return r.point(floor(v.x/g.side),floor(v.y/g.side),floor(v.z/g.side));}
record Address {id:u32,slot:u32,}
fn address(g:Grid,p:r.Point)->Address {
    let b=brick(g,p);
    let local=r.sub(p,r.scale(b,g.side));
    return Address{id:key(g,b),slot:geo.unsigned(local.x+g.side*(local.y+g.side*local.z))};
}
record Write {address:Address,neighbors:List<u32>,}
pub fn write(g:Grid,i:u32)->Write {
    let p=unpack(g,i);
    let lo=brick(g,upper(r.zero(),r.sub(p,splat(1f64))));
    let hi=brick(g,lower(r.sub(g.dim,splat(1f64)),r.add(p,splat(1f64))));
    var cells:Buffer<u32>=Buffer.empty();
    for z in profile.indices(geo.unsigned(hi.z-lo.z)+1) {
        for y in profile.indices(geo.unsigned(hi.y-lo.y)+1) {
            for x in profile.indices(geo.unsigned(hi.x-lo.x)+1) {
                cells=cells.push(key(g,r.add(lo,r.point(f64_from_u32(x),f64_from_u32(y),f64_from_u32(z)))));
            }
        }
    }
    return Write{address:address(g,p),neighbors:cells.freeze()};
}
fn localCoordinate(g:Grid,p:r.Point)->r.Point {
    let d=r.sub(p,g.b.min);
    return r.point(d.x/g.step.x,d.y/g.step.y,d.z/g.step.z);
}
fn whole(p:r.Point)->r.Point {return r.point(floor(p.x),floor(p.y),floor(p.z));}
fn limit(g:Grid,p:r.Point)->r.Point {return upper(r.zero(),lower(p,r.sub(g.dim,splat(1f64))));}
record Tap {address:Address,weight:f64,}
pub fn taps(g:Grid,p:r.Point)->List<Tap> {
    let q=limit(g,r.sub(localCoordinate(g,p),splat(0.5f64)));
    let base=whole(q);
    let a=r.sub(q,base);
    var out:Buffer<Tap>=Buffer.empty();
    for i in 0..8 {
        let x=i&1;
        let y=wrapping_shr(i,1)&1;
        let z=wrapping_shr(i,2);
        let w=(if x==1 {a.x} else {1f64-a.x})*(if y==1 {a.y} else {1f64-a.y})*(if z==1 {a.z} else {1f64-a.z});
        if w>0f64 {
            let offset=r.point(f64_from_u32(x),f64_from_u32(y),f64_from_u32(z));
            out=out.push(Tap{address:address(g,r.add(base,offset)),weight:w});
        }
    }
    return out.freeze();
}
pub fn interpolate(taps:List<Tap>,values:List<f64>)->f64 {
    var sum:f64=0f64;
    for i in profile.indices(length(taps)) {
        let tap=taps.at_or(i,Tap{address:Address{id:0,slot:0},weight:0f64});
        sum=sum+tap.weight*values.at_or(i,0f64);
    }
    return sum;
}
fn exit(lo:f64,hi:f64,step:f64,side:f64,block:f64,p:f64,d:f64)->f64 {
    if m.abs(d)<1e-9f64 {return m.infinity();}
    let face=if d>0f64 {m.min(hi,lo+(block+1f64)*step*side)} else {lo+block*step*side};
    return m.max(0f64,(face-p)/d);
}
record Skip {id:u32,distance:f64,}
pub fn skip(g:Grid,p:r.Point,d:r.Point)->Skip {
    let b=brick(g,limit(g,whole(localCoordinate(g,p))));
    let x=exit(g.b.min.x,g.b.max.x,g.step.x,g.side,b.x,p.x,d.x);
    let y=exit(g.b.min.y,g.b.max.y,g.step.y,g.side,b.y,p.y,d.y);
    let z=exit(g.b.min.z,g.b.max.z,g.step.z,g.side,b.z,p.z,d.z);
    return Skip{id:key(g,b),distance:m.max(0f64,m.min(x,m.min(y,z))-1e-7f64)};
}

record Work {cells:u32,vertices:u32,triangles:u32,}
pub fn remeshCounts(cells:u32,positions:u32,indices:u32)->Work {
    return Work{cells:cells,vertices:quot_or(positions,3,0),triangles:quot_or(indices,3,0)};
}
