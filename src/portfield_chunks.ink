module StudioPortfieldChunks;
import "js_math.ink" as m;
import "geometry_profile.ink" as g;
import "rig.ink" as r;
import "js_number.ink" as n;
record Grid {origin:List<f64>,size:f64,}
record Box {min:List<f64>,max:List<f64>,}
fn at(p:List<f64>,i:u32)->f64 {return p.at_or(i,0f64);}
fn bound(c:Grid,i:u32,v:f64)->f64 {return at(c.origin,i)+v*c.size;}
fn locate(c:Grid,i:u32,v:f64)->f64 {
    let id=floor((v-at(c.origin,i))/c.size);
    if v<bound(c,i,id) {return id-1f64;}
    if v>=bound(c,i,id+1f64) {return id+1f64;}
    return if id==0f64 {0f64} else {id};
}
pub fn index(c:Grid,p:List<f64>)->List<f64> {
    let ids=p.map_indexed(fn(i)=>fn(v)=>locate(c,i,v));
    let ok=foldl(g.indices(length(p)),true,fn(i)=>fn(q)=>q && m.abs(at(ids,i))<=9007199254740991f64 && at(p,i)>=bound(c,i,at(ids,i)) && at(p,i)<bound(c,i,at(ids,i)+1f64));
    return if ok {ids} else {[]};
}
pub fn bounds(c:Grid,ids:List<f64>)->Box {
    return Box{min:ids.map_indexed(fn(i)=>fn(v)=>bound(c,i,v)),max:ids.map_indexed(fn(i)=>fn(v)=>bound(c,i,v+1f64))};
}
pub fn cover(c:Grid,first:List<f64>,end:List<f64>,hi:List<f64>,limit:f64)->List<List<f64>> {
    let sizes=end.map_indexed(fn(i)=>fn(v)=>v-at(first,i)+(if bound(c,i,v)==at(hi,i) {0f64} else {1f64}));
    let count=foldl(sizes,1f64,fn(v)=>fn(acc)=>acc*v);
    if count<1f64 || count>limit || count>4294967295f64 {return [];}
    let z=sizes.at_or(2,1f64);
    let yz=at(sizes,1)*z;
    return g.indices(n.uint32(count)).map(fn(i)=>first.map_indexed(fn(j)=>fn(v)=>v+n.remainder(floor(f64_from_u32(i)/(if j==0 {yz} else {if j==1 {z} else {1f64}})),at(sizes,j))));
}
record Camera {eye:r.Point,right:r.Point,up:r.Point,back:r.Point,tangent:f64,aspect:f64,ortho:Bool,near:f64,far:f64,pixelHeight:f64,}
fn unit(v:r.Point)->Bool {return m.abs(m.hypot_all([v.x,v.y,v.z])-1f64)<=1e-4f64;}
pub fn valid(c:Camera)->Bool {
    return unit(c.right) && unit(c.up) && unit(c.back) && m.abs(r.dot(c.right,c.up))<=1e-4f64 && m.abs(r.dot(c.right,c.back))<=1e-4f64 && m.abs(r.dot(c.up,c.back))<=1e-4f64;
}
fn plane(c:Camera,a:f64,b:f64,d:f64)->List<f64> {return if c.ortho {[a,b,0f64,d]} else {[a,b,d,0f64]};}
fn local(c:Camera,w:List<f64>)->List<List<f64>> {
    let x=c.tangent*c.aspect;
    let y=c.tangent;
    return [plane(c,1f64,0f64,-at(w,0)*x),plane(c,-1f64,0f64,at(w,1)*x),plane(c,0f64,1f64,-at(w,2)*y),plane(c,0f64,-1f64,at(w,3)*y),[0f64,0f64,1f64,-c.near],[0f64,0f64,-1f64,c.far]];
}
fn world(c:Camera,p:List<f64>)->List<f64> {
    let normal=r.add(r.add(r.scale(c.right,at(p,0)),r.scale(c.up,at(p,1))),r.scale(c.back,-at(p,2)));
    return [normal.x,normal.y,normal.z,at(p,3)-r.dot(normal,c.eye)];
}
record Entrance {normal:r.Point,origin:r.Point,}
pub fn frustum(c:Camera,w:List<f64>,doors:List<Entrance>)->List<List<f64>> {
    var out:Buffer<List<f64>>=Buffer.empty();
    for p in local(c,w) {out=out.push(world(c,p));}
    for d in doors {out=out.push([d.normal.x,d.normal.y,d.normal.z,-r.dot(d.normal,d.origin)]);}
    return out.freeze();
}
fn support(b:Box,p:List<f64>,conservative:Bool)->Bool {
    let v=foldl(g.indices(3),at(p,3),fn(i)=>fn(q)=>q+at(p,i)*at(if at(p,i)<0f64 {b.min} else {b.max},i));
    return v>= -1e-7f64 || (conservative && !is_finite(v));
}
pub fn visible(b:Box,ps:List<List<f64>>,conservative:Bool)->Bool {
    return foldl(ps,true,fn(p)=>fn(q)=>q && support(b,p,conservative));
}
pub fn distance(b:Box,p:List<f64>)->f64 {
    return m.hypot_all(p.map_indexed(fn(i)=>fn(x)=>m.max(0f64,m.max(at(b.min,i)-x,x-at(b.max,i)))));
}
record Interval {lo:f64,hi:f64,}
fn extent(b:Box,c:Camera,axis:r.Point)->Interval {
    let start=0f64-r.dot(axis,c.eye);
    let v=[axis.x,axis.y,axis.z];
    let lo=foldl(g.indices(3),start,fn(i)=>fn(q)=>q+at(v,i)*at(if at(v,i)<0f64 {b.max} else {b.min},i));
    let hi=foldl(g.indices(3),start,fn(i)=>fn(q)=>q+at(v,i)*at(if at(v,i)<0f64 {b.min} else {b.max},i));
    return Interval{lo:lo,hi:hi};
}
fn span(v:Interval,f:f64,d:Interval,base:f64,end:f64)->f64 {
    let a=v.lo*f/(if v.lo<0f64 {d.lo} else {d.hi});
    let b=v.hi*f/(if v.hi<0f64 {d.hi} else {d.lo});
    return m.max(0f64,m.min(b,end)-m.max(a,base));
}
record Projection {pixels:f64,scale:f64,}
fn size(v:Interval)->f64 {return m.max(m.abs(v.lo),m.abs(v.hi));}
pub fn projected(b:Box,c:Camera,w:List<f64>)->Projection {
    let x=extent(b,c,c.right);
    let y=extent(b,c,c.up);
    let z=extent(b,c,c.back);
    let near=m.max(c.near,-z.hi);
    let far=m.max(near,m.min(c.far,-z.lo));
    let f=c.pixelHeight/(2f64*c.tangent);
    let slope=m.hypot(size(x),size(y))/near;
    let scale=if c.ortho {f} else {f/near*m.hypot(1f64,slope)};
    let d=if c.ortho {Interval{lo:1f64,hi:1f64}} else {Interval{lo:near,hi:far}};
    let h=c.pixelHeight/2f64;
    let a=h*c.aspect;
    return Projection{scale:scale,pixels:span(x,f,d,at(w,0)*a,at(w,1)*a)*span(y,f,d,at(w,2)*h,at(w,3)*h)};
}
record Portal {origin:r.Point,normal:r.Point,right:r.Point,up:r.Point,w:f64,h:f64,}
fn corner(c:Camera,d:Portal,x:f64,y:f64)->r.Point {
    let u=r.add(d.origin,r.scale(d.right,x*d.w));
    let v=r.sub(r.add(u,r.scale(d.up,y*d.h)),c.eye);
    return r.Point{x:r.dot(v,c.right),y:r.dot(v,c.up),z:-r.dot(v,c.back)};
}
fn planeValue(p:List<f64>,a:r.Point)->f64 {return at(p,0)*a.x+at(p,1)*a.y+at(p,2)*a.z+at(p,3);}
fn clip(poly:List<r.Point>,p:List<f64>)->List<r.Point> {
    var out:Buffer<r.Point>=Buffer.empty();
    for i in g.indices(length(poly)) {
        let a=poly.at_or(i,r.Point{x:0f64,y:0f64,z:0f64});
        let b=poly.at_or(rem_or(i+1,length(poly),0),a);
        let v=planeValue(p,a);
        let w=planeValue(p,b);
        if v>=0f64 {out=out.push(a);}
        if (v>=0f64)!=(w>=0f64) {out=out.push(r.add(a,r.scale(r.sub(b,a),v/(v-w))));}
    }
    return out.freeze();
}
fn screen(c:Camera,v:r.Point)->g.UV {
    let s=c.tangent*(if c.ortho {1f64} else {v.z});
    return g.uv(v.x/(s*c.aspect),v.y/s);
}
record Opening {area:f64,window:List<f64>,}
pub fn aperture(c:Camera,d:Portal)->Opening {
    let none=Opening{area:0f64,window:[]};
    let front=r.dot(if c.ortho {c.back} else {r.sub(c.eye,d.origin)},d.normal);
    if front<=(if c.ortho {1e-7f64} else {1e-6f64}) {return none;}
    let corners=[corner(c,d,-1f64,-1f64),corner(c,d,1f64,-1f64),corner(c,d,1f64,1f64),corner(c,d,-1f64,1f64)];
    let poly=foldl(local(c,[-1f64,1f64,-1f64,1f64]),corners,fn(p)=>fn(q)=>clip(q,p));
    if length(poly)<3 {return none;}
    let q=poly.map(fn(v)=>screen(c,v));
    var sum:f64=0f64;
    var window:List<f64>=[2f64,-2f64,2f64,-2f64];
    for i in g.indices(length(q)) {
        let a=q.at_or(i,g.uv(0f64,0f64));
        let b=q.at_or(rem_or(i+1,length(q),0),a);
        sum=sum+a.x*b.y-a.y*b.x;
        window=[m.min(at(window,0),a.x),m.max(at(window,1),a.x),m.min(at(window,2),a.y),m.max(at(window,3),a.y)];
    }
    let area=m.abs(sum)/8f64;
    return if area<=1e-9f64 {none} else {Opening{area:area,window:window}};
}
