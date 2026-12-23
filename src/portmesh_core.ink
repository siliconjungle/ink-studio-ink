module StudioMeshSurface;
import "geometry_profile.ink" as profile;
import "js_math.ink" as numeric;
import "js_number.ink" as number;
import "js_vectors.ink" as vectors;
import "rig.ink" as r;
import "geometry_math.ink" as m;

record UV { x:f64, y:f64, }
record Tri { a:UV, b:UV, c:UV, }
record Box { l:f64, t:f64, h:f64, b:f64, }
pub fn coordinate(x:f64)->Bool { return m.abs(x)<=1000000f64; }
pub fn index(i:f64,n:f64)->Bool { return i>=0f64 && i<n && floor(i)==i; }
pub fn area(a:UV,b:UV,c:UV)->f64 {
    return (b.x-a.x)*(c.y-a.y)-(b.y-a.y)*(c.x-a.x);
}
fn same(a:UV,b:UV)->Bool { return m.abs(a.x-b.x)<=1e-7f64 && m.abs(a.y-b.y)<=1e-7f64; }
pub fn seam(n:f64,mapped:Bool,cut:Bool,a:UV,b:UV,c:UV,d:UV)->u32 {
    if n==1f64 { return 0; }
    if n>2f64 { return 1; }
    if !mapped { return 2; }
    if !cut && same(a,c) && same(b,d) { return 3; }
    return 4;
}
pub fn box(t:Tri)->Box {
    return Box{l:r.min(t.a.x,r.min(t.b.x,t.c.x)),t:r.min(t.a.y,r.min(t.b.y,t.c.y)),
        h:r.max(t.a.x,r.max(t.b.x,t.c.x)),b:r.max(t.a.y,r.max(t.b.y,t.c.y))};
}
pub fn sweep(a:Box,b:Box,pad:f64)->u32 {
    if b.l>a.h+pad { return 0; }
    if b.t<=a.b+pad && b.b>=a.t-pad { return 2; }
    return 1;
}
fn inside(a:UV,b:UV,t:Tri,s:f64,e:f64)->Bool {
    return s*area(a,b,t.a)>e || s*area(a,b,t.b)>e || s*area(a,b,t.c)>e;
}
fn axes(u:Tri,t:Tri,e:f64)->Bool {
    let det=area(u.a,u.b,u.c);
    let s=if det>0f64 {1f64} else {if det<0f64 {-1f64} else {0f64}};
    return inside(u.a,u.b,t,s,e) && inside(u.b,u.c,t,s,e) && inside(u.c,u.a,t,s,e);
}
pub fn overlaps(a:Tri,b:Tri,e:f64)->Bool { return axes(a,b,e) && axes(b,a,e); }
fn distance(p:UV,a:UV,b:UV)->f64 {
    let x=b.x-a.x;
    let y=b.y-a.y;
    let dx=p.x-a.x;
    let dy=p.y-a.y;
    let len=x*x+y*y;
    let t=if len>0f64 { r.sat((dx*x+dy*y)/len) } else {0f64};
    return m.len(r.point(dx-x*t,dy-y*t,0f64));
}
pub fn gap(a:UV,b:UV,c:UV,d:UV)->f64 {
    if area(a,b,c)*area(a,b,d)<0f64 && area(c,d,a)*area(c,d,b)<0f64 { return 0f64; }
    return r.min(r.min(distance(a,c,d),distance(b,c,d)),r.min(distance(c,a,b),distance(d,a,b)));
}
record Metric { worldArea:f64, uvArea:f64, mirrored:Bool, state:u32, density:f64, stretch:f64, }
pub fn metrics(a:r.Point,b:r.Point,c:r.Point,t:Tri,mapped:Bool)->Metric {
    let u=r.sub(b,a);
    let v=r.sub(c,a);
    let norm=m.len(u);
    let world=m.len(r.cross(u,v));
    let signed=area(t.a,t.b,t.c);
    let uv=m.abs(signed);
    if !mapped || world<=1e-12f64 || uv<=1e-12f64 {
        let state:u32=if !mapped {0} else {if world<=1e-12f64 {1} else {2}};
        return Metric{worldArea:world/2f64,uvArea:uv/2f64,mirrored:signed<0f64,state:state,density:0f64,stretch:0f64};
    }
    let along=r.dot(u,v)/norm;
    let across=world/norm;
    let x=(t.b.x-t.a.x)/norm;
    let y=(t.c.x-t.a.x-x*along)/across;
    let z=(t.b.y-t.a.y)/norm;
    let w=(t.c.y-t.a.y-z*along)/across;
    let trace=x*x+y*y+z*z+w*w;
    let det=uv/world;
    return Metric{worldArea:world/2f64,uvArea:uv/2f64,mirrored:signed<0f64,state:3,density:sqrt(det),
        stretch:r.max(1f64,(trace+sqrt(r.max(0f64,trace*trace-4f64*det*det)))/(2f64*det))};
}
pub fn texel(p:UV,w:f64,h:f64)->UV { return UV{x:p.x*w,y:p.y*h}; }
pub fn border(b:Box,w:f64,h:f64)->f64 { return r.min(r.min(b.l,b.t),r.min(w-b.h,h-b.b)); }
pub fn density(uv:f64,world:f64)->f64 { return sqrt(uv/world); }

// Raster rows use closed center samples or half-open texel cells.
record Span { lo:f64, hi:f64, included:Bool, }
fn span(lo:f64,hi:f64,inc:Bool)->Span { return Span{lo:lo,hi:hi,included:inc}; }
pub fn rows(t:Tri,c:Box,sampled:Bool)->Span {
    let b=box(t);
    if sampled && (b.h<c.l || b.l>=c.l+c.h) { return span(1f64,0f64,false); }
    let lo=if sampled {floor(b.t)} else {ceil(b.t-1e-8f64)};
    let hi=if sampled {floor(b.b)} else {floor(b.b+1e-8f64)};
    return span(r.max(c.t,lo),r.min(c.t+c.b-1f64,hi),false);
}
fn hit(s:Span,x:f64,inc:Bool)->Span {
    let right=if x>s.hi {inc} else {s.included || (x==s.hi && inc)};
    return span(r.min(s.lo,x),r.max(s.hi,x),right);
}
fn line(s:Span,a:UV,b:UV,y:f64,inc:Bool)->Span {
    if y>r.min(a.y,b.y) && y<r.max(a.y,b.y) {
        return hit(s,a.x+(b.x-a.x)*(y-a.y)/(b.y-a.y),inc);
    }
    return s;
}
fn edge(s:Span,a:UV,b:UV,y:f64,sampled:Bool)->Span {
    if sampled {
        let t=if a.y>=y && a.y<=y+1f64 { hit(s,a.x,a.y<y+1f64) } else {s};
        return line(line(t,a,b,y,true),a,b,y+1f64,false);
    }
    if y<r.min(a.y,b.y)-1e-8f64 || y>r.max(a.y,b.y)+1e-8f64 { return s; }
    if m.abs(b.y-a.y)<=1e-8f64 { return hit(hit(s,a.x,true),b.x,true); }
    return hit(s,a.x+(b.x-a.x)*r.sat((y-a.y)/(b.y-a.y)),true);
}
pub fn scan(t:Tri,y:f64,c:Box,sampled:Bool)->Span {
    let a=edge(span(1e308f64,-1e308f64,false),t.a,t.b,y,sampled);
    let s=edge(edge(a,t.b,t.c,y,sampled),t.c,t.a,y,sampled);
    let lo=if sampled {floor(s.lo)} else {ceil(s.lo-1e-8f64)};
    let hi=if sampled {if s.included {floor(s.hi)} else {ceil(s.hi)-1f64}} else {floor(s.hi+1e-8f64)};
    return span(r.max(0f64,lo-c.l),r.min(c.h-1f64,hi-c.l),true);
}

pub fn weights(w:r.Point)->Bool { return m.abs(w.x+w.y+w.z-1f64)<=1e-6f64; }
pub fn blend(a:f64,b:f64,c:f64,w:r.Point)->f64 { return a*w.x+b*w.y+c*w.z; }
pub fn extent(a:f64,b:f64)->Bool { return b-a>=1e-8f64; }
record Clip { keep:Bool, split:Bool, fraction:f64, }
pub fn clip(a:f64,b:f64,limit:f64,sign:f64)->Clip {
    let x=(a-limit)*sign;
    let y=(b-limit)*sign;
    let split=(x<0f64)!=(y<0f64) && x!=0f64 && y!=0f64;
    return Clip{keep:x>=0f64,split:split,fraction:if split {x/(x-y)} else {0f64}};
}
pub fn mix(a:f64,b:f64,t:f64)->f64 { return a+(b-a)*t; }
pub fn texture(x:f64,a:f64,b:f64)->f64 { return r.sat((x-a)/(b-a)); }
pub fn center(a:f64,b:f64,c:f64)->f64 { return (a+b+c)/3f64; }
pub fn atlas(x:f64,width:f64,u:f64)->f64 { return x+0.5f64+(width-1f64)*u; }
pub fn rgb(x:f64,y:f64,z:f64)->f64 { return x*65536f64+y*256f64+z; }
pub fn clamp(x:f64)->f64 { return r.sat(x); }
pub fn unit(x:f64)->Bool { return x>=0f64 && x<=1f64; }
pub fn byte(x:f64)->f64 { return x/255f64; }
pub fn matches(x:f64,y:f64,t:f64)->Bool {
    return m.abs(x-y)<=t+(if t!=0f64 {2.220446049250313e-16f64} else {0f64});
}
pub fn indexed(p:f64,i:f64,n:f64,u:f64,w:f64,f:f64)->Bool {
    let vertices=p/3f64;
    let faces=i/3f64;
    return floor(vertices)==vertices && floor(faces)==faces && faces<=250000f64 &&
        (faces==0f64 || vertices>0f64) && (n<0f64 || n==p) && (u<0f64 || u==vertices*2f64) &&
        (w<0f64 || w==vertices) && (f<0f64 || f==faces);
}
pub fn triangles(corners:f64)->f64 { return corners-2f64; }
pub fn positionCount(n:f64)->Bool { return n>0f64 && floor(n/3f64)*3f64==n && n<=2250000f64; }
pub fn influence(total:f64,weight:f64,axis:r.Point,p:r.Point,offset:f64)->f64 {
    return total+weight*(r.dot(axis,p)+offset);
}
pub fn normalized(x:f64,sum:f64)->f64 { return x/sum; }
fn normal(v:r.Point)->r.Point {
    let len=m.len(v);
    return if len>0f64 {m.divide(v,len)} else {r.zero()};
}
record Frame { u:r.Point, v:r.Point, n:r.Point, }
pub fn frame(a:r.Point,b:r.Point,c:r.Point)->Frame {
    let u=r.sub(b,a);
    let v=r.sub(c,a);
    return Frame{u:u,v:v,n:normal(r.cross(u,v))};
}
// Dual basis for transporting authored corner normals through a pose.
pub fn transport(a:Frame,b:Frame,v:r.Point)->r.Point {
    let x=r.scale(r.cross(b.v,b.n),r.dot(v,a.u));
    let y=r.scale(r.cross(b.n,b.u),r.dot(v,a.v));
    let z=r.scale(r.cross(b.u,b.v),r.dot(v,a.n));
    return normal(r.add(r.add(x,y),z));
}
pub fn lower(a:r.Point,b:r.Point)->r.Point {
    return r.point(r.min(a.x,b.x),r.min(a.y,b.y),r.min(a.z,b.z));
}
pub fn upper(a:r.Point,b:r.Point)->r.Point {
    return r.point(r.max(a.x,b.x),r.max(a.y,b.y),r.max(a.z,b.z));
}
// Keep vector callbacks supplied by the host, including custom ray spaces.
pub fn parallel(det:f64,ab:f64,ac:f64,front:Bool)->Bool {
    let epsilon=1e-12f64*ab*ac;
    return if front { det<=epsilon } else { m.abs(det)<=epsilon };
}
pub fn rejectV(v:f64)->Bool { return v< -1e-7f64 || v>1.0000001f64; }
pub fn rejectW(v:f64,w:f64)->Bool { return w< -1e-7f64 || 1f64-v-w< -1e-7f64; }
pub fn blocked(d:f64,stop:f64,slot:f64,previous:f64)->Bool {
    return d<=0f64 || d>stop || (d==stop && slot>=previous);
}
pub fn invisible(alpha:f64,blendMode:Bool,opaque:Bool,cutoff:f64)->Bool {
    return if blendMode { alpha==0f64 } else { !opaque && alpha<cutoff };
}

record Side { a:f64, b:f64, }
pub fn ring(ids:List<f64>,last:f64)->List<Side> {
    var sides:Buffer<Side>=Buffer.empty();
    var previous:f64=last;
    for current in ids {
        sides=sides.push(Side{a:r.min(previous,current),b:r.max(previous,current)});
        previous=current;
    }
    return sides.freeze();
}
record Run { active:f64, values:List<f64>, }
pub fn prefix(deltas:List<f64>,start:f64)->Run {
    var active:f64=start;
    var values:Buffer<f64>=Buffer.empty();
    for delta in deltas {
        active=active+delta;
        values=values.push(active);
    }
    return Run{active:active,values:values.freeze()};
}
pub fn facing(cosine:f64,minimum:f64)->Bool { return cosine>0f64 && cosine>=minimum; }
pub fn outside(lo:f64,hi:f64,size:f64)->Bool { return lo>size*0.5f64 || hi< -size*0.5f64; }

record Anchor { inside:Bool, weights:r.Point, }
pub fn anchor(p:UV,a:UV,u:UV,v:UV,det:f64)->Anchor {
    let x=p.x-a.x;
    let y=p.y-a.y;
    let b=(x*v.y-y*v.x)/det;
    let c=(u.x*y-u.y*x)/det;
    let first=1f64-b-c;
    let w=r.point(r.max(0f64,first),r.max(0f64,b),r.max(0f64,c));
    return Anchor{inside:first>= -1e-7f64 && b>= -1e-7f64 && c>= -1e-7f64,weights:m.divide(w,w.x+w.y+w.z)};
}
pub fn collapsed(area:f64,ab:f64,ac:f64)->Bool {
    return area<=1e-12f64*r.max(1e-6f64,ab*ac);
}

pub fn weightTotal(values:List<f64>)->f64 { return foldl(values,0f64,fn(x)=>fn(total)=>total+x); }
pub fn remaining(total:f64)->f64 { return r.max(0f64,1f64-total); }
pub fn pin(target:f64,locked:f64)->f64 { return r.min(target,remaining(locked)); }
pub fn scaleWeights(values:List<f64>,filled:Bool,budget:f64)->List<f64> {
    let total=weightTotal(values);
    let scale=if !filled && m.abs(total-budget)<=1e-10f64 {1f64} else {budget/total};
    var out:Buffer<f64>=Buffer.empty();
    if budget>0f64 && total>0f64 {
        for x in values { out=out.push(r.min(1f64,x*scale)); }
    }
    return out.freeze();
}
pub fn separation(a:r.Point,b:r.Point)->f64 { return m.len(r.sub(a,b)); }
pub fn mirror(x:f64,origin:f64)->f64 { return 2f64*origin-x; }
pub fn opacity(distance:f64,strength:f64,hard:Bool,linear:Bool)->f64 {
    if distance>1f64 { return 0f64; }
    let t=1f64-distance;
    return strength*(if hard {1f64} else {if linear {t} else {t*t*(3f64-2f64*t)}});
}
pub fn linear(values:List<UV>,total:f64)->f64 {
    return foldl(values,0f64,fn(p)=>fn(v)=>v+p.x*p.y)/total;
}

pub fn direction(v:r.Point)->r.Point {
    let length=m.len(v);
    return if length>0f64 {r.scale(v,1f64/length)} else {r.zero()};
}
pub fn polygon(points:List<r.Point>,origin:r.Point)->r.Point {
    var last:r.Point=r.zero();
    var total:r.Point=r.zero();
    for p in points {
        let next=r.sub(p,origin);
        total=r.add(total,r.cross(last,next));
        last=next;
    }
    return total;
}
record Corner { cosine:f64, reflex:Bool, }
pub fn corner(prev:r.Point,p:r.Point,next:r.Point,n:r.Point)->Corner {
    let a=direction(r.sub(prev,p));
    let b=direction(r.sub(next,p));
    return Corner{cosine:m.clamp(r.dot(a,b),-1f64,1f64),reflex:r.dot(r.cross(b,a),n)<0f64};
}
pub fn weighted(n:r.Point,v:r.Point,angle:f64,reflex:Bool,byArea:Bool,byAngle:Bool)->r.Point {
    let scale=if byArea {m.len(v)} else {1f64};
    let interior=if reflex {6.283185307179586f64-angle} else {angle};
    return r.scale(n,scale*(if byAngle {interior} else {1f64}));
}
pub fn combine(rows:List<r.Point>)->r.Point {
    return direction(foldl(rows,r.zero(),fn(row)=>fn(total)=>r.add(total,row)));
}
record Projection { points:List<UV>, reverse:Bool, }
pub fn project(points:List<r.Point>,origin:r.Point)->Projection {
    var scale:f64=0f64;
    for p in points { scale=r.max(scale,m.largest(r.sub(p,origin))); }
    var local:Buffer<r.Point>=Buffer.empty();
    for p in points { local=local.push(m.divide(r.sub(p,origin),scale)); }
    let rows=local.freeze();
    let n=polygon(rows,r.zero());
    let z=m.abs(n.z)>r.max(m.abs(n.x),m.abs(n.y));
    let y=m.abs(n.y)>m.abs(n.x);
    let axis=if z {n.z} else {if y {n.y} else {n.x}};
    var out:Buffer<UV>=Buffer.empty();
    for p in rows {
        let uv=if z {UV{x:p.x,y:p.y}} else {if y {UV{x:p.z,y:p.x}} else {UV{x:p.y,y:p.z}}};
        out=out.push(uv);
    }
    return Projection{points:out.freeze(),reverse:axis<0f64};
}
pub fn tint(rgb:r.Point,base:r.Point,coverage:f64,alpha:f64,replace:Bool)->r.Point {
    if replace { return r.scale(rgb,coverage*alpha); }
    if coverage==1f64 { return rgb; }
    return r.add(base,r.scale(r.sub(rgb,base),coverage));
}

// Shelf packing runs on at most 64 used materials, tallest first.
pub fn atlasWidth(tiles:List<UV>)->f64 {
    var width:f64=foldl(tiles,1f64,fn(tile)=>fn(w)=>r.max(w,tile.x));
    var done:Bool=false;
    for candidate in buffer_fill(11,false).freeze() {
      if !done && width<2048f64 {
        var x:f64=0f64;
        var y:f64=0f64;
        var shelf:f64=0f64;
        for tile in tiles {
            if x+tile.x>width {x=0f64; y=y+shelf; shelf=0f64;}
            x=x+tile.x;
            shelf=r.max(shelf,tile.y);
        }
        done=y+shelf<=2048f64;
        if !done {width=r.min(2048f64,width*2f64);}
      }
    }
    return width;
}
pub fn unitNormal(p:r.Point)->r.Point { return normal(p); }
pub fn faceNormal(points:List<r.Point>,origin:r.Point)->r.Point {
    var scale:f64=0f64;
    for p in points { scale=r.max(scale,m.largest(r.sub(p,origin))); }
    var local:Buffer<r.Point>=Buffer.empty();
    for p in points { local=local.push(m.divide(r.sub(p,origin),scale)); }
    return normal(polygon(local.freeze(),r.zero()));
}
pub fn crease(a:r.Point,b:r.Point,lo:f64,hi:f64)->Bool {
    let angle=m.acos(r.dot(a,b))*180f64/3.141592653589793f64;
    return angle+1e-8f64>=lo && angle-1e-8f64<=hi;
}
pub fn sceneSize(rows:List<r.Point>)->Bool {
    var faces:f64=0f64;
    var texels:f64=0f64;
    for row in rows {
        faces=faces+row.x;
        texels=texels+row.y*row.z;
    }
    return faces<=500000f64 && texels<=16777216f64;
}


// Bipartite traversal visits each connector once. Queue order preserves the
// input seed order and native incidence order, including open rims.
record Visit { queue:Buffer<u32>, seen:Buffer<Bool>, used:Buffer<Bool>, count:u32, cursor:u32, stop:u32, depth:u32, }
fn step(state:Visit,via:List<List<u32>>,rows:List<List<u32>>,allowed:List<Bool>)->Visit {
    let node=state.queue.at_or(state.cursor,0);
    var queue:Buffer<u32>=state.queue;
    var seen:Buffer<Bool>=state.seen;
    var used:Buffer<Bool>=state.used;
    var count:u32=state.count;
    for edge in via.at_or(node,[]) {
        if !used.at_or(edge,true) {
            used=used.set(edge,true);
            for next in rows.at_or(edge,[]) {
                if !seen.at_or(next,true) && allowed.at_or(next,false) {
                    seen=seen.set(next,true);
                    queue=queue.push(next);
                    count=count+1;
                }
            }
        }
    }
    let cursor=state.cursor+1;
    let complete=cursor==state.stop;
    return Visit{queue:queue,seen:seen,used:used,count:count,cursor:cursor,
        stop:if complete {count} else {state.stop},depth:if complete {state.depth+1} else {state.depth}};
}
pub fn traverse(via:List<List<u32>>,rows:List<List<u32>>,seeds:List<u32>,allowed:List<Bool>,levels:u32)->List<u32> {
    var seen:Buffer<Bool>=buffer_fill(length(via),false);
    for seed in seeds { seen=seen.set(seed,true); }
    let start=Visit{queue:buffer(seeds),seen:seen,used:buffer_fill(length(rows),false),
        count:length(seeds),cursor:0,stop:length(seeds),depth:0};
    let end=repeat_until(length(via),start,fn(v)=>v.cursor==v.count || v.depth>=levels,
        fn(i)=>fn(v)=>step(v,via,rows,allowed));
    return end.queue.freeze();
}
pub fn opposite(a:f64,b:f64,c:f64,d:f64,uses:f64)->Bool {
    return uses<=2f64 && c!=a && c!=b && d!=a && d!=b;
}


record Contribution { slot:u32, weight:f64, factor:f64, }
pub fn stencil(count:u32,terms:List<Contribution>)->List<f64> {
    var values:Buffer<f64>=buffer_fill(count,0f64);
    for t in terms {
        let old=values.at_or(t.slot,0f64);
        values=values.set(t.slot,old+t.weight*t.factor);
    }
    return values.freeze();
}
record Sample { p:r.Point, weight:f64, }
pub fn weightedPoint(samples:List<Sample>)->r.Point {
    return foldl(samples,r.zero(),fn(s)=>fn(v)=>r.add(v,r.scale(s.p,s.weight)));
}
pub fn channel(samples:List<UV>,total:f64)->f64 {
    if total==0f64 {return 0f64;}
    return foldl(samples,0f64,fn(s)=>fn(v)=>v+s.x*s.y/total);
}
pub fn distanceToPlane(p:r.Point,origin:r.Point,axis:r.Point)->f64 {return r.dot(r.sub(p,origin),axis);}
pub fn reflected(p:r.Point,axis:r.Point,reverse:Bool)->r.Point {
    return r.scale(r.add(p,r.scale(axis,-2f64*r.dot(p,axis))),if reverse {1f64} else {-1f64});
}
pub fn convex(first:r.Point,second:r.Point,a:r.Point,b:r.Point)->Bool {
    let fallback=r.point(0f64,1f64,0f64);
    let axis=m.norm(r.sub(b,a),fallback);
    return r.dot(m.norm(first,fallback),r.cross(axis,m.norm(second,fallback)))< -1e-6f64;
}


record Revision { first:u32, second:u32, }
pub fn revisionChunk(codes:List<u32>,start:Revision)->Revision {
    return foldl(codes,start,fn(c)=>fn(h)=>Revision{
        first:(h.first^c)*16777619,second:(h.second^c)*16777619});
}

pub fn registration(codes:List<u32>,start:u32)->u32 {
    return foldl(codes,start,fn(code)=>fn(h)=>(h^code)*16777619);
}


// Retained faces are validated in coordinates relative to their first vertex.
// Keep winding and diagonal order when converting to render triangles.
fn segmentSign(x:f64)->f64 {
    return if m.abs(x)<=1e-10f64 {0f64} else {if x<0f64 {-1f64} else {1f64}};
}
fn contained(a:UV,b:UV,p:UV)->Bool {
    return p.x>=r.min(a.x,b.x)-1e-10f64 && p.x<=r.max(a.x,b.x)+1e-10f64 &&
           p.y>=r.min(a.y,b.y)-1e-10f64 && p.y<=r.max(a.y,b.y)+1e-10f64;
}
fn segmentsMeet(a:UV,b:UV,c:UV,d:UV)->Bool {
    let x=segmentSign(area(a,b,c));
    let y=segmentSign(area(a,b,d));
    let z=segmentSign(area(c,d,a));
    let w=segmentSign(area(c,d,b));
    return (x*y<0f64 && z*w<0f64) || (x==0f64 && contained(a,b,c)) ||
        (y==0f64 && contained(a,b,d)) || (z==0f64 && contained(c,d,a)) || (w==0f64 && contained(c,d,b));
}
fn nextSlot(i:u32,n:u32)->u32 { return if i+1==n {0} else {i+1}; }
fn uvAt(rows:List<UV>,i:u32)->UV { return rows.at_or(i,UV{x:0f64,y:0f64}); }
fn simple(rows:List<UV>)->Bool {
    let n=length(rows);
    let ids=profile.indices(n);
    var valid:Bool=true;
    for i in ids {
        let j=nextSlot(i,n);
        let a=uvAt(rows,i);
        let b=uvAt(rows,j);
        if m.abs(a.x-b.x)<=1e-10f64 && m.abs(a.y-b.y)<=1e-10f64 { valid=false; }
        for k in ids {
            let l=nextSlot(k,n);
            if valid && k>=i+2 && l!=i && segmentsMeet(a,b,uvAt(rows,k),uvAt(rows,l)) { valid=false; }
        }
    }
    return valid;
}
fn capError(code:u32)->profile.Cap {return profile.Cap{error:code,faces:[]};}
pub fn tessellate(points:List<r.Point>,diagonal:u32)->profile.Cap {
    let origin=points.at_or(0,r.zero());
    var scale:f64=0f64;
    for p in points { scale=r.max(scale,m.largest(r.sub(p,origin))); }
    if scale==0f64 {return capError(3);}
    var local:Buffer<r.Point>=Buffer.empty();
    for p in points {local=local.push(m.divide(r.sub(p,origin),scale));}
    let axis=polygon(local.freeze(),r.zero());
    if m.largest(axis)<1e-10f64 {return capError(3);}
    if length(points)==3 {return profile.Cap{error:0,faces:[profile.Face{a:0,b:1,c:2}]};}
    let projection=project(points,origin);
    let rows=projection.points;
    if !simple(rows) {return capError(3);}
    if diagonal<4 {
        let a=diagonal;
        let b=nextSlot(a,4);
        let c=nextSlot(b,4);
        let d=nextSlot(c,4);
        let sign=if projection.reverse {-1f64} else {1f64};
        if area(uvAt(rows,a),uvAt(rows,b),uvAt(rows,c))*sign<=1e-10f64 ||
           area(uvAt(rows,a),uvAt(rows,c),uvAt(rows,d))*sign<=1e-10f64 {return capError(4);}
        return profile.Cap{error:0,faces:[profile.Face{a:a,b:b,c:c},profile.Face{a:a,b:c,c:d}]};
    }
    let cap=profile.triangulate(rows.map(fn(p)=>profile.UV{x:p.x,y:p.y}),true);
    if !projection.reverse {return cap;}
    return profile.Cap{error:cap.error,faces:cap.faces.map(fn(t)=>profile.Face{a:t.c,b:t.b,c:t.a})};
}

record EdgeUse {face:u32,first:u32,last:u32,}
record Incidence {keys:List<u32>,uses:List<List<EdgeUse>>,triangles:u32,}
// Keys refer to interned vertex pairs. Separate authored names from incidence
// so arbitrary IDs and lone UTF-16 surrogates need no string conversion.
// Count and scatter incoming references once. Repeatedly concatenating a
// list per destination would be quadratic for a fan with one central vertex.
record Incoming {keys:List<u32>,rows:List<List<EdgeUse>>,}
fn incoming(rings:List<List<u32>>,count:u32)->Incoming {
    var keys:Buffer<u32>=Buffer.empty();
    var counts:Buffer<u32>=buffer_fill(count,0);
    for ids in rings {
        for id in ids {
            let n=counts.at_or(id,0);
            if n==0 {keys=keys.push(id);}
            counts=counts.set(id,n+1);
        }
    }
    return Incoming{keys:keys.freeze(),rows:scatter(rings,counts.freeze())};
}
fn scatter(rings:List<List<u32>>,sizes:List<u32>)->List<List<EdgeUse>> {
    var offsets:Buffer<u32>=Buffer.empty();
    var total:u32=0;
    for size in sizes {
        offsets=offsets.push(total);
        total=total+size;
    }
    let empty=EdgeUse{face:0,first:0,last:0};
    var flat:Buffer<EdgeUse>=buffer_fill(total,empty);
    var face:u32=0;
    for ids in rings {
        var i:u32=0;
        for id in ids {
            let index=offsets.at_or(id,0);
            flat=flat.set(index,EdgeUse{face:face,first:i,last:nextSlot(i,length(ids))});
            offsets=offsets.set(id,index+1);
            i=i+1;
        }
        face=face+1;
    }
    let values=flat.freeze();
    let ends=offsets.freeze();
    let rows=sizes.map_indexed(fn(i)=>fn(n)=>profile.indices(n).map(fn(j)=>values.at_or(ends.at_or(i,0)-n+j,empty)));
    return rows;
}
pub fn incidence(rings:List<List<u32>>,count:u32)->Incidence {
    let group=incoming(rings,count);
    let initial:u32=0;
    let triangles=foldl(rings,initial,fn(row)=>fn(sum)=>sum+length(row)-2);
    return Incidence{keys:group.keys,uses:group.rows,triangles:triangles};
}
pub fn cornerUnit(p:r.Point)->r.Point {
    let len=m.len(p);
    return if m.abs(1f64-len)<1e-12f64 {p} else {m.divide(p,len)};
}


// Selection slots are dense, per-domain indices in document order.
// Domain 0 = vertex, 1 = edge, 2 = face.
record Relations {ve:List<List<u32>>,vf:List<List<u32>>,ev:List<List<u32>>,ef:List<List<u32>>,fv:List<List<u32>>,fe:List<List<u32>>,}
record SelectionQuery {domain:u32,target:u32,mode:u32,operation:u32,grow:u32,shrink:u32,all:Bool,
    before:Bool,angle:f64,base:List<Bool>,seed:List<Bool>,}
record ComponentFilter {visible:List<Bool>,groups:List<Bool>,materials:List<Bool>,direction:r.Point,cosine:f64,
    facing:Bool,crease:Bool,lo:f64,hi:f64,seams:u32,}
record UVSide {a:UV,b:UV,flip:Bool,}
record SelectionEdge {seam:Bool,sides:List<UVSide>,}
pub fn inverseLinks(rows:List<List<u32>>,count:u32)->List<List<u32>> {
    return incoming(rows,count).rows.map(fn(row)=>row.map(fn(item)=>item.face));
}
fn links(g:Relations,a:u32,b:u32)->List<List<u32>> {
    if a==0 {return if b==1 {g.ve} else {g.vf};}
    if a==1 {return if b==0 {g.ev} else {g.ef};}
    return if b==0 {g.fv} else {g.fe};
}
fn sizeOf(g:Relations,d:u32)->u32 {
    if d==0 {return length(g.ve);}
    return if d==1 {length(g.ef)} else {length(g.fv)};
}
fn nearby(rows:List<List<u32>>,i:u32)->List<u32> {return rows.at_or(i,[]);}
fn hasSlot(slots:List<u32>,i:u32)->Bool {return foldl(slots,false,fn(s)=>fn(b)=>b || s==i);}
fn enabled(mask:List<Bool>,i:u32)->Bool {return mask.at_or(i,false);}
fn anySlot(rows:List<u32>,mask:List<Bool>)->Bool {return foldl(rows,false,fn(i)=>fn(b)=>b || enabled(mask,i));}
fn allSlots(rows:List<u32>,mask:List<Bool>)->Bool {return foldl(rows,true,fn(i)=>fn(b)=>b && enabled(mask,i));}
fn maskOf(rows:List<u32>,n:u32)->List<Bool> {
    var out:Buffer<Bool>=buffer_fill(n,false);
    for i in rows { out=out.set(i,true); }
    return out.freeze();
}
fn slotsOf(mask:List<Bool>)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for b in mask { if b {out=out.push(i);} i=i+1; }
    return out.freeze();
}
fn combined(a:List<Bool>,b:List<Bool>,op:u32)->List<Bool> {
    if op==0 {return b;}
    return b.map_indexed(fn(i)=>fn(v)=>if op==1 {v || enabled(a,i)} else {
        if op==2 {enabled(a,i) && !v} else {v && !enabled(a,i)}});
}
fn converted(g:Relations,mask:List<Bool>,a:u32,b:u32,all:Bool)->List<Bool> {
    if a==b {return mask;}
    return links(g,b,a).map(fn(row)=>if all {length(row)>0 && allSlots(row,mask)} else {anySlot(row,mask)});
}
fn openEdge(g:Relations,e:u32)->Bool {return length(nearby(g.ef,e))==1;}
fn manifold(g:Relations,e:u32)->Bool {return length(nearby(g.ef,e))<=2;}
fn ringNext(g:Relations,e:u32)->List<u32> {
    if !manifold(g,e) {return [];}
    let ends=nearby(g.ev,e);
    var out:Buffer<u32>=Buffer.empty();
    for face in nearby(g.ef,e) {
        let row=nearby(g.fe,face);
        if length(row)==4 {
            for id in row {
                let vertices=nearby(g.ev,id);
                if manifold(g,id) && !hasSlot(ends,vertices.at_or(0,0)) && !hasSlot(ends,vertices.at_or(1,0)) {
                    out=out.push(id);
                }
            }
        }
    }
    return out.freeze();
}
fn rimNext(g:Relations,e:u32,v:u32)->List<u32> {
    let edges=nearby(g.ve,v);
    if openEdge(g,e) {
        if !foldl(edges,true,fn(id)=>fn(ok)=>ok && manifold(g,id)) {return [];}
        let open=edges.filter(fn(id)=>id!=e && openEdge(g,id));
        return if length(open)==1 {open} else {[]};
    }
    if length(edges)!=4 || !foldl(edges,true,fn(id)=>fn(ok)=>ok && length(nearby(g.ef,id))==2) ||
        !foldl(nearby(g.vf,v),true,fn(f)=>fn(ok)=>ok && length(nearby(g.fv,f))==4) {return [];}
    let oppositeRows=edges.filter(fn(id)=>!foldl(nearby(g.ef,e),false,fn(f)=>fn(hit)=>hit || hasSlot(nearby(g.fe,f),id)));
    return if length(oppositeRows)==1 {oppositeRows} else {[]};
}
fn loopNext(g:Relations,e:u32,boundary:Bool)->List<u32> {
    if !manifold(g,e) || (boundary && !openEdge(g,e)) {return [];}
    let ends=nearby(g.ev,e);
    return rimNext(g,e,ends.at_or(0,0)).concat(rimNext(g,e,ends.at_or(1,0)));
}
fn floodRows(g:Relations,d:u32,seeds:List<Bool>,allow:List<Bool>,steps:u32)->List<Bool> {
    let via:u32=if d==1 {0} else {1};
    let ids=traverse(links(g,d,via),links(g,via,d),slotsOf(seeds),allow,steps);
    return maskOf(ids,length(seeds));
}
fn borderSlot(g:Relations,d:u32,i:u32,via:u32,inside:List<Bool>)->Bool {
    let edges=if d==1 {[i]} else {nearby(links(g,d,1),i)};
    if length(edges)==0 || foldl(edges,false,fn(e)=>fn(hit)=>hit || openEdge(g,e)) {return true;}
    return !allSlots(nearby(links(g,d,via),i),inside);
}
fn resized(g:Relations,d:u32,seed:List<Bool>,grow:u32,shrink:u32)->List<Bool> {
    let mask=if grow==0 {seed} else {floodRows(g,d,seed,buffer_fill(length(seed),true).freeze(),grow)};
    if shrink==0 {return mask;}
    let via:u32=if d==1 {0} else {1};
    let inside=links(g,via,d).map(fn(row)=>allSlots(row,mask));
    let border=mask.map_indexed(fn(i)=>fn(active)=>active && borderSlot(g,d,i,via,inside));
    return combined(mask,floodRows(g,d,border,mask,shrink-1),2);
}
fn seamDifferent(a:UV,b:UV)->Bool {return m.abs(a.x-b.x)>1e-6f64 || m.abs(a.y-b.y)>1e-6f64;}
fn uvSeam(edge:SelectionEdge)->Bool {
    if edge.seam {return true;}
    if length(edge.sides)<2 {return false;}
    let zero=UV{x:0f64,y:0f64};
    let first=edge.sides.at_or(0,UVSide{a:zero,b:zero,flip:false});
    return foldl(edge.sides,false,fn(s)=>fn(hit)=>hit ||
        seamDifferent(first.a,if first.flip==s.flip {s.a} else {s.b}) ||
        seamDifferent(first.b,if first.flip==s.flip {s.b} else {s.a}));
}
fn edgePass(g:Relations,normals:List<r.Point>,e:u32,edge:SelectionEdge,f:ComponentFilter)->Bool {
    if f.seams!=0 && uvSeam(edge)!=(f.seams==2) {return false;}
    let uses=nearby(g.ef,e);
    return !f.crease || (length(uses)==2 && crease(normals.at_or(uses.at_or(0,0),r.zero()),
        normals.at_or(uses.at_or(1,0),r.zero()),f.lo,f.hi));
}
fn pass(g:Relations,d:u32,i:u32,f:ComponentFilter,normals:List<r.Point>,edges:List<Bool>)->Bool {
    if !f.visible.at_or(i,true) || !f.groups.at_or(i,true) {return false;}
    if f.facing && !nearAxis(r.dot(f.direction,normals.at_or(i,r.zero())),f.cosine) {return false;}
    if length(f.materials)>0 && !(if d==2 {enabled(f.materials,i)} else {anySlot(nearby(links(g,d,2),i),f.materials)}) {return false;}
    if f.seams==0 && !f.crease {return true;}
    return if d==1 {enabled(edges,i)} else {anySlot(nearby(links(g,d,1),i),edges)};
}
fn patchFaces(g:Relations,seed:List<Bool>,normals:List<r.Point>,cosine:f64)->List<Bool> {
    var result:List<Bool>=seed;
    let ids=slotsOf(seed);
    if length(ids)==length(seed) {return seed;}
    // Flood all seeds sharing an axis together. Each group still sees
    // the original adjacency, even when a prior flood reached its seeds.
    var pending:List<Bool>=seed;
    var complete:Bool=false;
    for id in ids {
        if !complete && enabled(pending,id) {
            let axis=normals.at_or(id,r.zero());
            let group=normals.map_indexed(fn(i)=>fn(n)=>enabled(pending,i) &&
                axis.x==n.x && axis.y==n.y && axis.z==n.z);
            pending=combined(pending,group,2);
            let allowed=normals.map(fn(n)=>nearAxis(r.dot(axis,n),cosine));
            let patch=floodRows(g,2,group,allowed,length(seed));
            result=combined(result,patch,1);
            complete=foldl(result,true,fn(hit)=>fn(ok)=>ok && hit);
        }
    }
    return result;
}
fn expanded(g:Relations,domain:u32,seed:List<Bool>,mode:u32,normals:List<r.Point>,angle:f64)->List<Bool> {
    let n=length(seed);
    if mode==0 {return seed;}
    let allow=buffer_fill(n,true).freeze();
    if mode==4 {return floodRows(g,domain,seed,allow,n);}
    if mode==5 {
        let open=seed.map_indexed(fn(i)=>fn(b)=>openEdge(g,i));
        return floodRows(g,domain,seed.map_indexed(fn(i)=>fn(b)=>b && enabled(open,i)),open,n);
    }
    if mode==6 {return patchFaces(g,seed,normals,axisCos(angle));}
    if mode==3 && domain==2 {
        return g.ef.map(fn(row)=>anySlot(row,seed) && (length(row)==1 || !allSlots(row,seed)));
    }
    let ids=profile.indices(n);
    let neighbors=ids.map(fn(i)=>if mode==2 {ringNext(g,i)} else {loopNext(g,i,mode==3)});
    let selected=slotsOf(seed).filter(fn(i)=>mode!=3 || openEdge(g,i));
    return maskOf(traverse(ids.map(fn(i)=>[i]),neighbors,selected,allow,n),n);
}
pub fn selectComponents(g:Relations,q:SelectionQuery,f:ComponentFilter,normals:List<r.Point>,edges:List<SelectionEdge>)->List<u32> {
    let d:u32=if q.mode==3 && q.domain==2 {1} else {q.domain};
    let domain=if q.before {q.domain} else {if f.facing && d==2 {d} else {q.target}};
    let edgeMask=edges.map_indexed(fn(i)=>fn(e)=>edgePass(g,normals,i,e,f));
    let accepted=profile.indices(sizeOf(g,domain)).map(fn(i)=>pass(g,domain,i,f,normals,edgeMask));
    let seeds=if q.before {combined(q.base,q.seed.map_indexed(fn(i)=>fn(v)=>v && enabled(accepted,i)),q.operation)} else {q.seed};
    let grown=resized(g,d,expanded(g,q.domain,seeds,q.mode,normals,q.angle),q.grow,q.shrink);
    let source=if !q.before && f.facing && d==2 {grown.map_indexed(fn(i)=>fn(v)=>v && enabled(accepted,i))} else {grown};
    let target=converted(g,source,d,q.target,q.all);
    return slotsOf(if q.before || (f.facing && d==2) {target} else {target.map_indexed(fn(i)=>fn(v)=>v && enabled(accepted,i))});
}
pub fn relations(vertexCount:u32,ev:List<List<u32>>,fv:List<List<u32>>,ef:List<List<u32>>)->Relations {
    return Relations{ev:ev,fv:fv,ef:ef,ve:inverseLinks(ev,vertexCount),vf:inverseLinks(fv,vertexCount),fe:inverseLinks(ef,length(fv))};
}


// Stable, descending weights. Input slots already follow joint (or tile) order.
fn ranked(ids:List<u32>,values:List<f64>)->List<u32> {
    var out:Buffer<u32>=buffer_fill(length(ids),0);
    for i in ids {
        let x=values.at_or(i,0f64);
        var rank:u32=0;
        for j in ids {
            let y=values.at_or(j,0f64);
            if y>x || (y==x && j<i) { rank=rank+1; }
        }
        out=out.set(rank,i);
    }
    return out.freeze();
}
record SkinResult {problem:u32,slots:List<u32>,weights:List<f64>,fallback:u32,clipped:Bool,dropped:List<u32>,}
fn skinError(problem:u32)->SkinResult {
    return SkinResult{problem:problem,slots:[],weights:[],fallback:0,clipped:false,dropped:[]};
}
pub fn solveSkin(raw:List<f64>,desired:List<f64>,locked:List<Bool>,fallback:u32,pinned:u32,target:f64)->SkinResult {
    let n=length(raw);
    let ids=profile.indices(n);
    let fixed=ids.filter(fn(i)=>enabled(locked,i) && raw.at_or(i,0f64)>0f64);
    let lockedWeights=fixed.map(fn(i)=>raw.at_or(i,0f64));
    let total=weightTotal(lockedWeights);
    if total>1.0000000001f64 || length(fixed)>4 {return skinError(1);}
    let value=pin(target,total);
    if value>0f64 && length(fixed)==4 {return skinError(2);}
    let kept=if value>0f64 {fixed.concat([pinned])} else {fixed};
    let values=if value>0f64 {lockedWeights.concat([value])} else {lockedWeights};
    let available=4-length(kept);
    let budget=remaining(weightTotal(values));
    let writable=ids.filter(fn(i)=>!enabled(locked,i) && i!=pinned);
    let order=ranked(writable.filter(fn(i)=>desired.at_or(i,0f64)>0f64),desired);
    let useFallback=length(order)==0 && budget>1e-10f64 && available>0 && length(writable)>0;
    let fill=if hasSlot(writable,fallback) {fallback} else {writable.at_or(0,n)};
    let chosen=if useFallback {[fill]} else {order.take(available)};
    if budget>1e-10f64 && length(chosen)==0 {return skinError(3);}
    let selected=if useFallback {[1f64]} else {chosen.map(fn(i)=>desired.at_or(i,0f64))};
    let scaled=scaleWeights(selected,useFallback,budget);
    let used=kept.concat(chosen.take(length(scaled)));
    let weights=values.concat(scaled);
    let sequence=profile.indices(length(used));
    let sorted=ranked(sequence,used.map(fn(i)=>-f64_from_u32(i)));
    return SkinResult{problem:0,slots:sorted.map(fn(j)=>used.at_or(j,0)),weights:sorted.map(fn(j)=>weights.at_or(j,0f64)),
        fallback:if useFallback {fill} else {n},clipped:value<target-1e-10f64,dropped:order.filter(fn(i)=>!hasSlot(used,i))};
}
record EditOrder {error:u32,order:List<u32>,}
pub fn editOrder(count:u32,changed:List<u32>,removed:List<u32>)->EditOrder {
    let missing=count+length(changed);
    var order:Buffer<u32>=buffer(profile.indices(count));
    var append:Buffer<u32>=Buffer.empty();
    var i:u32=count;
    for slot in changed {
        if slot<count {order=order.set(slot,i);} else {append=append.push(i);}
        i=i+1;
    }
    var error:u32=0;
    var j:u32=1;
    for slot in removed {
        if error==0 {
            if order.at_or(slot,missing)>=count {error=j;} else {order=order.set(slot,missing);}
        }
        j=j+1;
    }
    return EditOrder{error:error,order:order.freeze().filter(fn(k)=>k!=missing).concat(append.freeze())};
}
pub fn keepEdges(authored:List<u32>,live:List<u32>)->List<u32> {
    let mask=maskOf(live,length(authored));
    return authored.filter(fn(i)=>enabled(mask,i));
}


// Stable counting sort by material. Original face indices remain addressable
// for anchors and picking even when drawing in a different order.
record Tile {width:f64,height:f64,mips:Bool,}
record DrawGroup {material:u32,start:u32,end:u32,}
record DrawPlan {tiles:List<u32>,groups:List<DrawGroup>,draw:List<u32>,source:List<u32>,
    width:f64,area:f64,mips:f64,}
fn slotCounts(n:u32,slots:List<u32>)->List<u32> {
    var counts:Buffer<u32>=buffer_fill(n,0);
    for id in slots {
        let count=counts.at_or(id,0);
        counts=counts.set(id,count+1);
    }
    return counts.freeze();
}
pub fn drawPlan(materials:List<Tile>,slots:List<u32>)->DrawPlan {
    let sizes=slotCounts(length(materials),slots);
    let used=profile.indices(length(sizes)).filter(fn(i)=>sizes.at_or(i,0)>0);
    let tiles=ranked(used,materials.map(fn(t)=>t.height));
    let empty=Tile{width:0f64,height:0f64,mips:false};
    let active=tiles.map(fn(i)=>materials.at_or(i,empty));
    let packed=active.map(fn(t)=>UV{x:t.width,y:t.height});
    let order=drawOrder(sizes,used,slots);
    let budgets=active.map(fn(t)=>budget(t.width,t.height,t.mips));
    return DrawPlan{tiles:tiles,groups:order.groups,draw:order.draw,source:order.source,
        width:atlasWidth(packed),area:weightTotal(budgets.map(fn(b)=>b.area)),mips:weightTotal(budgets.map(fn(b)=>b.mips))};
}
record DrawOrder {groups:List<DrawGroup>,draw:List<u32>,source:List<u32>,}
fn drawOrder(sizes:List<u32>,used:List<u32>,slots:List<u32>)->DrawOrder {
    let n=length(sizes);
    var groups:Buffer<DrawGroup>=Buffer.empty();
    var cursor:Buffer<u32>=buffer_fill(n,0);
    var offset:u32=0;
    for i in used {
        cursor=cursor.set(i,offset);
        let end=offset+sizes.at_or(i,0);
        groups=groups.push(DrawGroup{material:i,start:3*offset,end:3*end});
        offset=end;
    }
    var draw:Buffer<u32>=buffer_fill(length(slots),0);
    var source:Buffer<u32>=Buffer.empty();
    var face:u32=0;
    for id in slots {
        let i=cursor.at_or(id,0);
        cursor=cursor.set(id,i+1);
        draw=draw.set(i,face);
        source=source.push(i);
        face=face+1;
    }
    return DrawOrder{groups:groups.freeze(),draw:draw.freeze(),source:source.freeze()};
}
record PoseBox {min:r.Point,max:r.Point,}
pub fn poseBounds(points:List<r.Point>,prior:PoseBox)->PoseBox {
    var a:r.Point=prior.min;
    var b:r.Point=prior.max;
    for p in points {
        a=r.point(numeric.min(a.x,p.x),numeric.min(a.y,p.y),numeric.min(a.z,p.z));
        b=r.point(numeric.max(b.x,p.x),numeric.max(b.y,p.y),numeric.max(b.z,p.z));
    }
    return PoseBox{min:a,max:b};
}
record PoseState {bounds:PoseBox,revision:f64,}
pub fn nextPose(box:PoseBox,revision:f64)->PoseState {
    return PoseState{bounds:box,revision:revision+1f64};
}
record BoneWeight {bone:f64,weight:f64,}
record SkinRow {influences:List<BoneWeight>,last:f64,valid:Bool,}
pub fn bindWeights(pairs:List<UV>,previous:f64)->SkinRow {
    let total=weightTotal(pairs.map(fn(p)=>p.y));
    let last=foldl(pairs,previous,fn(p)=>fn(v)=>r.max(v,p.x));
    let items=pairs.map(fn(p)=>BoneWeight{bone:p.x*12f64,weight:p.y/total});
    return SkinRow{influences:items,last:last,valid:total>0f64};
}
record MatrixSample {axes:r.Matrix,offset:r.Point,weight:f64,}
pub fn deform(p:r.Point,samples:List<MatrixSample>)->r.Point {
    return foldl(samples,r.zero(),fn(s)=>fn(v)=>r.add(v,r.scale(r.add(r.apply(s.axes,p),s.offset),s.weight)));
}
record ShaderPixel {ink:f64,visible:Bool,color:r.Point,}
pub fn shadeTexel(pixel:r.Point,alpha:f64,tint:r.Point,blendMode:Bool,opaque:Bool,cutoff:f64)->ShaderPixel {
    let c=r.point(colorProduct(pixel.x,tint.x),colorProduct(pixel.y,tint.y),colorProduct(pixel.z,tint.z));
    return ShaderPixel{ink:rgb(c.x,c.y,c.z),visible:!invisible(byte(alpha),blendMode,opaque,cutoff),color:c};
}


record BrushStroke {at:r.Point,move:r.Point,radius:f64,}
record Sculpt {delta:r.Point,gradient:r.Matrix,touched:Bool,}
fn stroke(p:r.Point,s:BrushStroke,b:Sculpt)->Sculpt {
    let d=r.sub(p,s.at);
    let squared=s.radius*s.radius;
    let inside=1f64-r.dot(d,d)/squared;
    if inside<=0f64 || m.largest(s.move)==0f64 {return b;}
    let change=r.scale(s.move,-4f64*inside/squared);
    let g=b.gradient;
    return Sculpt{delta:r.add(b.delta,r.scale(s.move,inside*inside)),touched:true,
        gradient:r.axes(r.add(g.x,r.scale(d,change.x)),r.add(g.y,r.scale(d,change.y)),r.add(g.z,r.scale(d,change.z)))};
}
pub fn sculpt(p:r.Point,strokes:List<BrushStroke>)->Sculpt {
    let start=Sculpt{delta:r.zero(),gradient:r.axes(r.zero(),r.zero(),r.zero()),touched:false};
    return foldl(strokes,start,fn(s)=>fn(b)=>stroke(p,s,b));
}
pub fn positiveGradient(change:r.Matrix)->Bool {
    let identity=r.identity();
    let gradient=r.axes(r.add(identity.x,change.x),r.add(identity.y,change.y),r.add(identity.z,change.z));
    return m.det(gradient)>1e-4f64;
}
pub fn shapeDelta(a:r.Point,b:r.Point)->r.Point {return r.add(a,b);}
pub fn skinInvertible(basis:r.Matrix)->Bool {return m.abs(m.det(basis))>1e-9f64;}
pub fn unpose(basis:r.Matrix,v:r.Point)->r.Point {return r.apply(m.inv(basis),v);}
pub fn restPoint(matrix:r.Matrix,offset:r.Point,p:r.Point)->r.Point {return r.add(r.apply(matrix,p),offset);}
pub fn rotationValid(matrix:r.Matrix)->Bool {
    if m.abs(m.det(matrix)-1f64)>0.001f64 {return false;}
    let gram=r.multiply(r.transpose(matrix),matrix);
    let id=r.identity();
    return m.largest(r.sub(gram.x,id.x))<0.001f64 && m.largest(r.sub(gram.y,id.y))<0.001f64 && m.largest(r.sub(gram.z,id.z))<0.001f64;
}
record Driver {pose:List<f64>,target:List<f64>,degrees:f64,}
fn driverDistance(d:Driver)->f64 {
    var dot:f64=0f64;
    for i in 0..9 {dot=dot+d.pose.at_or(i,0f64)*d.target.at_or(i,0f64);}
    let ratio=numeric.acos(m.clamp((dot-1f64)*0.5f64,-1f64,1f64))/(d.degrees*3.141592653589793f64/180f64);
    return ratio*ratio;
}
pub fn driverWeight(drivers:List<Driver>)->f64 {
    let t=1f64-r.min(1f64,sqrt(weightTotal(drivers.map(fn(d)=>driverDistance(d)))));
    return t*t*(3f64-2f64*t);
}
record MorphSample {p:r.Point,base:r.Point,slot:u32,weight:f64,}
record MorphEdit {delta:r.Point,weight:f64,}
pub fn accumulateShape(count:u32,rows:List<MorphSample>)->List<MorphEdit> {
    let zero=MorphEdit{delta:r.zero(),weight:0f64};
    var sums:Buffer<MorphEdit>=buffer_fill(count,zero);
    for row in rows {
        let prev=sums.at_or(row.slot,zero);
        sums=sums.set(row.slot,MorphEdit{delta:r.add(prev.delta,r.sub(row.p,row.base)),weight:prev.weight+row.weight});
    }
    return sums.freeze();
}
pub fn morphPoint(rest:r.Point,change:MorphEdit,matrix:r.Matrix,transformed:Bool)->r.Point {
    let d=if transformed {r.apply(matrix,change.delta)} else {change.delta};
    return r.add(rest,m.divide(d,r.max(1f64,change.weight)));
}
pub fn keyStatus(n:u32,current:String,saved:String)->u32 {
    if n>32 {return 0;}
    return if current==saved {1} else {2};
}


// A disjoint-set forest groups UV islands and welded corners. The label
// is the smallest ID slot (JS packs strings in UTF-16 lexical order).
record Root {parent:u32,size:u32,label:u32,}
record Join {a:u32,b:u32,}
fn singleton(i:u32)->Root {return Root{parent:i,size:1,label:i};}
fn mergeSets(f:Map<u32,Root>,link:Join)->Map<u32,Root> {
    var a:Root=f.get_or(link.a,singleton(link.a));
    var b:Root=f.get_or(link.b,singleton(link.b));
    for k in 0..32 {
        a=f.get_or(a.parent,a);
        b=f.get_or(b.parent,b);
    }
    if a.parent==b.parent {return f;}
    let first=if a.size>=b.size {a.parent} else {b.parent};
    let other=if a.size>=b.size {b.parent} else {a.parent};
    let root=Root{parent:first,size:a.size+b.size,label:if a.label<b.label {a.label} else {b.label}};
    return f.set(other,root).set(first,root);
}
pub fn partition(n:u32,links:List<Join>)->List<u32> {
    let initial:Map<u32,Root>=Map.empty();
    let f=foldl(links,initial,fn(row)=>fn(state)=>mergeSets(state,row));
    var labels:Buffer<u32>=Buffer.empty();
    for i in profile.indices(n) {
        var root:Root=f.get_or(i,singleton(i));
        for k in 0..32 {root=f.get_or(root.parent,root);}
        labels=labels.push(root.label);
    }
    return labels.freeze();
}
record LayoutSide {face:u32,a:u32,b:u32,}
record LayoutEdge {authored:Bool,sides:List<LayoutSide>,}
record Layout {faces:List<u32>,corners:List<u32>,kinds:List<u32>,}
fn layoutKind(e:LayoutEdge,materials:List<u32>,uvs:List<UV>)->u32 {
    if length(e.sides)==1 {return 0;}
    if length(e.sides)!=2 {return 1;}
    let a=e.sides.at_or(0,LayoutSide{face:0,a:0,b:0});
    let b=e.sides.at_or(1,a);
    if materials.at_or(a.face,0)!=materials.at_or(b.face,0) {return 2;}
    if e.authored || !same(uvAt(uvs,a.a),uvAt(uvs,b.a)) || !same(uvAt(uvs,a.b),uvAt(uvs,b.b)) {return 3;}
    return 4;
}
pub fn layoutGraph(materials:List<u32>,uvs:List<UV>,edges:List<LayoutEdge>)->Layout {
    var faces:Buffer<Join>=Buffer.empty();
    var corners:Buffer<Join>=Buffer.empty();
    var kinds:Buffer<u32>=Buffer.empty();
    for e in edges {
        let kind=layoutKind(e,materials,uvs);
        kinds=kinds.push(kind);
        if kind==4 {
            let a=e.sides.at_or(0,LayoutSide{face:0,a:0,b:0});
            let b=e.sides.at_or(1,a);
            faces=faces.push(Join{a:a.face,b:b.face});
            corners=corners.push(Join{a:a.a,b:b.a}).push(Join{a:a.b,b:b.b});
        }
    }
    return Layout{faces:partition(length(materials),faces.freeze()),corners:partition(length(uvs),corners.freeze()),kinds:kinds.freeze()};
}
pub fn layoutBounds(points:List<UV>)->Box {
    let a=uvAt(points,0);
    let box=Box{l:a.x,t:a.y,h:a.x,b:a.y};
    return foldl(points,box,fn(p)=>fn(v)=>Box{l:numeric.min(v.l,p.x),t:numeric.min(v.t,p.y),h:numeric.max(v.h,p.x),b:numeric.max(v.b,p.y)});
}
pub fn segmentDistance(p:r.Point,a:r.Point,b:r.Point)->f64 {
    let v=r.sub(b,a);
    let d=r.sub(p,a);
    let l=r.dot(v,v);
    let t=if l>0f64 {r.sat(r.dot(d,v)/l)} else {0f64};
    return m.len(r.sub(d,r.scale(v,t)));
}
pub fn insideLayout(p:UV,a:UV,b:UV,c:UV,thin:Bool)->Bool {
    let total=area(a,b,c);
    if m.abs(total)<=1e-12f64 {
        return thin && (distance(p,a,b)<=1e-7f64 || distance(p,b,c)<=1e-7f64 || distance(p,c,a)<=1e-7f64);
    }
    return area(a,b,p)/total>= -1e-8f64 && area(b,c,p)/total>= -1e-8f64 && area(c,a,p)/total>= -1e-8f64;
}
pub fn closestRows(values:List<f64>,reach:f64)->List<u32> {
    let closest=foldl(values,reach+1f64,fn(x)=>fn(d)=>r.min(x,d));
    if closest>reach {return [];}
    return profile.indices(length(values)).filter(fn(i)=>values.at_or(i,0f64)<=closest+1e-7f64);
}
pub fn atlasLocation(p:UV,w:f64,h:f64)->UV {return UV{x:p.x*(w-1f64),y:p.y*(h-1f64)};}
pub fn drawIndex(primitive:f64,triangle:f64)->f64 {return primitive/3f64+triangle;}


record LayoutTable {vertexCount:u32,island:List<u32>,owner:List<u32>,vertex:List<u32>,edges:List<LayoutEdge>,}
record LayoutChoice {islands:List<u32>,faces:List<u32>,corners:List<u32>,vertices:List<u32>,edges:List<u32>,}
fn sideTaken(s:LayoutSide,faces:List<Bool>,corners:List<Bool>,byCorner:Bool)->Bool {
    return if byCorner {enabled(corners,s.a) || enabled(corners,s.b)} else {enabled(faces,s.face)};
}
fn faceChoice(t:LayoutTable,mode:u32,ids:List<u32>,sides:List<LayoutSide>)->List<Bool> {
    let n=length(t.island);
    if mode==0 {
        let mask=maskOf(ids,n);
        return t.island.map(fn(i)=>enabled(mask,i));
    }
    if mode==1 {return maskOf(ids,n);}
    if mode==2 {return maskOf(sides.map(fn(s)=>s.face),n);}
    return maskOf(ids.map(fn(i)=>t.owner.at_or(i,0)),n);
}
fn cornerChoice(t:LayoutTable,mode:u32,ids:List<u32>,sides:List<LayoutSide>,faces:List<Bool>)->List<Bool> {
    let n=length(t.owner);
    if mode==3 {return maskOf(ids,n);}
    if mode==2 {return maskOf(sides.map(fn(s)=>s.a).concat(sides.map(fn(s)=>s.b)),n);}
    return t.owner.map(fn(i)=>enabled(faces,i));
}
pub fn layoutChoice(t:LayoutTable,mode:u32,ids:List<u32>,sides:List<LayoutSide>)->LayoutChoice {
    let faces=faceChoice(t,mode,ids,sides);
    let corners=cornerChoice(t,mode,ids,sides,faces);
    let chosen=slotsOf(corners);
    let selected=slotsOf(faces);
    let islands=maskOf(selected.map(fn(i)=>t.island.at_or(i,0)),length(t.island));
    let vertices=maskOf(chosen.map(fn(i)=>t.vertex.at_or(i,0)),t.vertexCount);
    let edges=if mode==2 {ids} else {slotsOf(t.edges.map(fn(e)=>foldl(e.sides,false,
        fn(s)=>fn(found)=>found || sideTaken(s,faces,corners,mode==3))))};
    return LayoutChoice{islands:slotsOf(islands),faces:selected,corners:chosen,vertices:slotsOf(vertices),edges:edges};
}
pub fn pickStatus(count:u32,welded:Bool,split:Bool,sides:u32)->u32 {
    if count==0 {return 0;}
    if (count==1 || welded) && !(split && sides>1) {return 1;}
    return 2;
}


// Sparse subdivision weights. The first encounter of a vertex fixes the
// order of subsequent sums, including across semi-sharp edge transitions.
record Term {slot:u32,weight:f64,}
record Row {terms:List<Term>,factor:f64,}
fn basisTerm(i:u32)->List<Term> {return [Term{slot:i,weight:1f64}];}
fn combineRows(rows:List<Row>)->List<Term> {
    var slots:Buffer<u32>=Buffer.empty();
    var values:Map<u32,f64>=Map.empty();
    for row in rows {
        if row.factor!=0f64 {
            for term in row.terms {
                let prior=values.get_or(term.slot,-1f64);
                if prior<0f64 {slots=slots.push(term.slot);}
                values=values.set(term.slot,r.max(0f64,prior)+term.weight*row.factor);
            }
        }
    }
    return slots.freeze().map(fn(i)=>Term{slot:i,weight:values.get_or(i,0f64)});
}
fn averageRows(rows:List<List<Term>>)->List<Term> {
    let factor=1f64/f64_from_u32(length(rows));
    return combineRows(rows.map(fn(row)=>Row{terms:row,factor:factor}));
}
pub fn centerMask(ids:List<u32>)->List<Term> {
    return averageRows(ids.map(fn(i)=>basisTerm(i)));
}
pub fn edgeMask(a:u32,b:u32,faces:List<List<Term>>,sharp:f64)->List<Term> {
    let ends=[basisTerm(a),basisTerm(b)];
    let mid=averageRows(ends);
    let smooth=if length(faces)==2 {averageRows(ends.concat(faces))} else {mid};
    return combineRows([Row{terms:smooth,factor:1f64-sharp},Row{terms:mid,factor:sharp}]);
}
record Neighbor {other:u32,sharp:f64,a:u32,b:u32,}
fn smoothPoint(i:u32,neighbors:List<Neighbor>,faces:List<List<Term>>)->List<Term> {
    if length(neighbors)<3 {return basisTerm(i);}
    let weights=smoothMask(f64_from_u32(length(neighbors)));
    let mid=neighbors.map(fn(e)=>centerMask([e.a,e.b]));
    return combineRows([Row{terms:averageRows(faces),factor:weights.face},
        Row{terms:averageRows(mid),factor:weights.neighbors},Row{terms:basisTerm(i),factor:weights.center}]);
}
fn strongest(edges:List<Neighbor>,skip:u32,skip2:u32)->u32 {
    let n=length(edges);
    let blank=Neighbor{other:0,sharp:0f64,a:0,b:0};
    var best:u32=n;
    var i:u32=0;
    for e in edges {
        if i!=skip && i!=skip2 && e.sharp>edges.at_or(best,blank).sharp {best=i;}
        i=i+1;
    }
    return best;
}
pub fn vertexMask(i:u32,edges:List<Neighbor>,faces:List<List<Term>>)->List<Term> {
    let smooth=smoothPoint(i,edges,faces);
    let stop=length(edges);
    let a=strongest(edges,stop,stop);
    let b=strongest(edges,a,stop);
    if b==stop {return smooth;}
    let blank=Neighbor{other:0,sharp:0f64,a:0,b:0};
    let first=edges.at_or(a,blank);
    let second=edges.at_or(b,blank);
    let third=edges.at_or(strongest(edges,a,b),blank);
    let sharp=sharpMask(second.sharp,third.sharp);
    let ridge=[Term{slot:i,weight:0.75f64},Term{slot:first.other,weight:0.125f64},Term{slot:second.other,weight:0.125f64}];
    return combineRows([Row{terms:smooth,factor:sharp.smooth},Row{terms:ridge,factor:sharp.crease},
        Row{terms:basisTerm(i),factor:sharp.corner}]);
}
pub fn quadSamples(i:u32,n:u32)->List<List<Term>> {
    let prev=if i==0 {n-1} else {i-1};
    return [basisTerm(i),centerMask([i,nextSlot(i,n)]),centerMask(profile.indices(n)),centerMask([prev,i])];
}
pub fn refineBudget(counts:List<u32>)->Bool {
    return foldl(counts,0f64,fn(n)=>fn(total)=>total+2f64*f64_from_u32(n))<=250000f64;
}


// Quad limit queries use the same dense incidence as selection. A missing
// 4x4 neighborhood selects the extraordinary/boundary vertex rule.
record Cage {g:Relations,p:List<r.Point>,crease:List<f64>,}
fn sharpness(c:Cage,e:u32)->f64 {
    return if openEdge(c.g,e) {1f64} else {c.crease.at_or(e,0f64)};
}
fn control(c:Cage,i:u32)->r.Point {return c.p.at_or(i,r.zero());}
fn otherEnd(ids:List<u32>,i:u32)->u32 {
    return if ids.at_or(0,0)==i {ids.at_or(1,0)} else {ids.at_or(0,0)};
}
fn wrapQuad(i:u32)->u32 {return if i>=4 {i-4} else {i};}
fn aroundQuad(ids:List<u32>,i:u32,offset:u32)->u32 {
    var at:u32=0;
    for j in 0..4 {if ids.at_or(j,0)==i {at=j;}}
    return ids.at_or(wrapQuad(at+offset),0);
}
fn allQuads(g:Relations,faces:List<u32>)->Bool {
    return foldl(faces,true,fn(f)=>fn(ok)=>ok && length(nearby(g.fv,f))==4);
}
fn vertexLimit(c:Cage,i:u32)->r.Point {
    let edges=nearby(c.g.ve,i);
    let faces=nearby(c.g.vf,i);
    let p=control(c,i);
    let n=f64_from_u32(length(edges));
    var fractional:Bool=false;
    var hard:u32=0;
    var crease:r.Point=r.scale(p,2f64/3f64);
    var sum:r.Point=r.scale(p,n*n);
    for e in edges {
        let weight=sharpness(c,e);
        let other=control(c,otherEnd(nearby(c.g.ev,e),i));
        if weight>0f64 && weight<1f64 {fractional=true;}
        if weight==1f64 {
            hard=hard+1;
            crease=m.mad(crease,other,1f64/6f64);
        }
        sum=m.mad(sum,other,4f64);
    }
    if fractional {return p;}
    if hard==2 {return crease;}
    if hard>0 || n<3f64 || length(faces)!=length(edges) || !allQuads(c.g,faces) {return p;}
    for face in faces {sum=r.add(sum,control(c,aroundQuad(nearby(c.g.fv,face),i,2)));}
    return r.scale(sum,1f64/(n*(n+5f64)));
}
record Strip {valid:Bool,adjacent:u32,inner:u32,a:u32,b:u32,}
fn strip(c:Cage,face:u32,i:u32)->Strip {
    let g=c.g;
    let ids=nearby(g.fv,face);
    let a=ids.at_or(i,0);
    let b=ids.at_or(wrapQuad(i+1),0);
    let faces=nearby(g.vf,a);
    let edges=nearby(g.ve,a);
    let edge=foldl(edges,edges.at_or(0,0),fn(e)=>fn(prev)=>if hasSlot(nearby(g.ev,e),b) {e} else {prev});
    let adjacent=otherEnd(nearby(g.ef,edge),face);
    let row=nearby(g.fv,adjacent);
    let smooth=foldl(edges,true,fn(e)=>fn(ok)=>ok && sharpness(c,e)==0f64);
    let valid=length(faces)==4 && length(edges)==4 && allQuads(g,faces) && smooth && aroundQuad(row,b,1)==a;
    return Strip{valid:valid,adjacent:adjacent,inner:a,a:aroundQuad(row,b,2),b:aroundQuad(row,b,3)};
}
fn outsideCorner(g:Relations,face:u32,current:Strip,prev:Strip)->u32 {
    let a=current.inner;
    let missing=length(g.fv);
    let f=foldl(nearby(g.vf,a),missing,fn(id)=>fn(old)=>if old==missing && id!=face &&
        id!=current.adjacent && id!=prev.adjacent {id} else {old});
    let row=nearby(g.fv,f);
    let neighbors=[aroundQuad(row,a,1),aroundQuad(row,a,3)];
    if f==missing || !hasSlot(neighbors,current.a) || !hasSlot(neighbors,prev.b) {return length(g.ve);}
    return aroundQuad(row,a,2);
}
fn regularGrid(c:Cage,face:u32)->List<u32> {
    let a=strip(c,face,0);
    let b=strip(c,face,1);
    let d=strip(c,face,2);
    let e=strip(c,face,3);
    if !a.valid || !b.valid || !d.valid || !e.valid {return [];}
    let grid=[outsideCorner(c.g,face,a,e),a.a,a.b,outsideCorner(c.g,face,b,a),
        e.b,a.inner,b.inner,b.a,e.a,e.inner,d.inner,b.b,
        outsideCorner(c.g,face,e,d),d.b,d.a,outsideCorner(c.g,face,d,b)];
    return if hasSlot(grid,length(c.p)) {[]} else {grid};
}
record LimitFrame {position:r.Point,normal:r.Point,}
fn surfaceLimitFrame(p:r.Point,t:r.Point,b:r.Point)->LimitFrame {
    let v=r.cross(t,b);
    let size=m.len(v);
    return LimitFrame{position:p,normal:if size>0f64 {r.scale(v,1f64/size)} else {r.zero()}};
}
fn estimateLimit(cage:Cage,face:u32,u:f64,v:f64)->LimitFrame {
    let ids=nearby(cage.g.fv,face);
    let a=vertexLimit(cage,ids.at_or(0,0));
    let b=vertexLimit(cage,ids.at_or(1,0));
    let c=vertexLimit(cage,ids.at_or(2,0));
    let d=vertexLimit(cage,ids.at_or(3,0));
    return surfaceLimitFrame(m.lerp(m.lerp(a,b,u),m.lerp(d,c,u),v),
        m.lerp(r.sub(b,a),r.sub(c,d),v),m.lerp(r.sub(d,a),r.sub(c,b),u));
}
fn splineBasis(t:f64)->List<f64> {return [spline0(t),spline1(t),spline2(t),spline3(t)];}
fn derivativeBasis(t:f64)->List<f64> {return [derivative0(t),derivative1(t),derivative2(t),derivative3(t)];}
fn cubicLimit(c:Cage,grid:List<u32>,u:f64,v:f64)->LimitFrame {
    let x=splineBasis(u);
    let y=splineBasis(v);
    let dx=derivativeBasis(u);
    let dy=derivativeBasis(v);
    var p:r.Point=r.zero();
    var t:r.Point=r.zero();
    var b:r.Point=r.zero();
    for j in profile.indices(4) {
        for i in profile.indices(4) {
            let q=control(c,grid.at_or(j*4+i,0));
            p=m.mad(p,q,x.at_or(i,0f64)*y.at_or(j,0f64));
            t=m.mad(t,q,dx.at_or(i,0f64)*y.at_or(j,0f64));
            b=m.mad(b,q,x.at_or(i,0f64)*dy.at_or(j,0f64));
        }
    }
    return surfaceLimitFrame(p,t,b);
}
record Child {index:u32,uv:UV,}
fn childAt(u:f64,v:f64)->Child {
    if v<=0.5f64 {
        if u<=0.5f64 {return Child{index:0,uv:UV{x:2f64*u,y:2f64*v}};}
        return Child{index:1,uv:UV{x:2f64*v,y:2f64*(1f64-u)}};
    }
    if u>0.5f64 {return Child{index:2,uv:UV{x:2f64*(1f64-u),y:2f64*(1f64-v)}};}
    return Child{index:3,uv:UV{x:2f64*(1f64-v),y:2f64*u}};
}
record LimitQuery {face:u32,uv:UV,prior:LimitFrame,}
record LimitResult {value:LimitFrame,regular:Bool,normal:Bool,positionDelta:f64,normalDelta:f64,converged:Bool,child:Child,}
fn sampleLimit(c:Cage,q:LimitQuery,first:Bool,pt:f64,nt:f64)->LimitResult {
    let grid=regularGrid(c,q.face);
    let regular=length(grid)==16;
    let v=if regular {cubicLimit(c,grid,q.uv.x,q.uv.y)} else {estimateLimit(c,q.face,q.uv.x,q.uv.y)};
    let normal=m.len(v.normal)>0f64;
    let pd=if regular || first {-1f64} else {m.len(r.sub(v.position,q.prior.position))};
    let nd=if regular || !normal || m.len(q.prior.normal)==0f64 {-1f64} else {
        numeric.acos(m.clamp(r.dot(v.normal,q.prior.normal),-1f64,1f64))*180f64/3.141592653589793f64};
    return LimitResult{value:v,regular:regular,normal:normal,positionDelta:pd,normalDelta:nd,
        converged:(regular && normal) || (pd>=0f64 && pd<=pt && nd>=0f64 && nd<=nt),child:childAt(q.uv.x,q.uv.y)};
}
pub fn sampleLimits(c:Cage,queries:List<LimitQuery>,first:Bool,pt:f64,nt:f64)->List<LimitResult> {
    return queries.map(fn(q)=>sampleLimit(c,q,first,pt,nt));
}


// Mesh health operates on the exact binary32 positions submitted for drawing.
// The contact test clips in both directions and exempts only authored seams.
record HealthPlane {points:List<r.Point>,ids:List<u32>,edges:List<u32>,normal:r.Point,inward:List<r.Point>,area:f64,quality:f64,}
fn hp(points:List<r.Point>,i:u32)->r.Point {return points.at_or(i,r.zero());}
fn signedDistance(p:r.Point,o:r.Point,n:r.Point)->f64 {return r.dot(r.sub(p,o),n);}
pub fn healthPlane(points:List<r.Point>,ids:List<u32>,edges:List<u32>)->HealthPlane {
    let a=hp(points,0);
    let raw=r.cross(r.sub(hp(points,1),a),r.sub(hp(points,2),a));
    let size=m.len(raw);
    let axis=if size>0f64 {r.scale(raw,1f64/size)} else {r.zero()};
    let sides=points.map_indexed(fn(i)=>fn(p)=>r.sub(hp(points,nextSlot(i,3)),p));
    let inward=sides.map(fn(d)=>if size>0f64 {r.cross(axis,r.scale(d,1f64/m.len(d)))} else {r.zero()});
    let total=foldl(sides,0f64,fn(d)=>fn(s)=>s+numeric.pow(m.len(d),2f64));
    return HealthPlane{points:points,ids:ids,edges:edges,normal:axis,inward:inward,area:size,
        quality:if total>0f64 {triangleQuality(size,total)} else {1f64}};
}
fn sideOffset(t:HealthPlane,p:r.Point,i:u32)->f64 {
    return signedDistance(p,hp(t.points,i),hp(t.inward,i));
}
fn clipHealth(a:r.Point,b:r.Point,t:HealthPlane,pad:f64)->List<r.Point> {
    var lo:f64=0f64;
    var hi:f64=1f64;
    for i in 0..3 {
        if lo<=hi {
            let u=sideOffset(t,a,i);
            let v=sideOffset(t,b,i);
            if u < -pad && v < -pad {hi= -1f64;}
            else {
                if u < -pad {lo=r.max(lo,(-pad-u)/(v-u));}
                if v < -pad {hi=r.min(hi,(-pad-u)/(v-u));}
            }
        }
    }
    return if lo>hi {[]} else {[m.lerp(a,b,lo),m.lerp(a,b,hi)]};
}
fn contacts(a:HealthPlane,b:HealthPlane,eps:f64,pad:f64)->List<r.Point> {
    let ds=a.points.map(fn(p)=>signedDistance(p,hp(b.points,0),b.normal));
    var hits:List<r.Point>=[];
    for i in 0..3 {
        let j=nextSlot(i,3);
        let p=hp(a.points,i);
        let q=hp(a.points,j);
        let u=ds.at_or(i,0f64);
        let v=ds.at_or(j,0f64);
        if m.abs(u)<=eps && m.abs(v)<=eps {hits=hits.concat(clipHealth(p,q,b,pad));}
        else {
            if u*v<=0f64 || m.abs(u)<=eps || m.abs(v)<=eps {
                let hit=m.lerp(p,q,r.sat(u/(u-v)));
                if sideOffset(b,hit,0)>= -pad && sideOffset(b,hit,1)>= -pad && sideOffset(b,hit,2)>= -pad {
                    hits=hits.concat([hit]);
                }
            }
        }
    }
    return hits;
}
fn closeSegment(p:r.Point,a:r.Point,b:r.Point,tolerance:f64)->Bool {
    let d=r.sub(b,a);
    let t=r.sat(r.dot(r.sub(p,a),d)/r.dot(d,d));
    return m.len(r.sub(p,m.mad(a,d,t)))<=tolerance;
}
// Triangle membership is a fixed three-way test in this inner loop.
fn includes3(ids:List<u32>,id:u32)->Bool {
    return ids.at_or(0,0)==id || ids.at_or(1,0)==id || ids.at_or(2,0)==id;
}
fn onBoundary(p:r.Point,a:HealthPlane,b:HealthPlane,tolerance:f64)->Bool {
    var ok:Bool=false;
    for i in 0..3 {
        let u=hp(a.points,i);
        if !ok && includes3(b.ids,a.ids.at_or(i,0)) && m.len(r.sub(p,u))<=tolerance {ok=true;}
        let edge=a.edges.at_or(i,0);
        if !ok && edge!=0 && includes3(b.edges,edge) && closeSegment(p,u,hp(a.points,nextSlot(i,3)),tolerance) {ok=true;}
    }
    return ok;
}
record Contact {kind:u32,point:r.Point,}
pub fn crossing(a:HealthPlane,b:HealthPlane,eps:f64)->Contact {
    let none=Contact{kind:0,point:r.zero()};
    if a.area==0f64 || b.area==0f64 {return none;}
    let shared=includes3(b.ids,a.ids.at_or(0,0)) || includes3(b.ids,a.ids.at_or(1,0)) ||
        includes3(b.ids,a.ids.at_or(2,0));
    let pad=if shared {eps*0.001f64} else {eps};
    let hits=contacts(a,b,eps,pad).concat(contacts(b,a,eps,pad));
    if length(hits)==0 {return none;}
    let flat=m.abs(r.dot(a.normal,b.normal))>=1f64-1e-10f64 && foldl(b.points,true,
        fn(p)=>fn(ok)=>ok && m.abs(signedDistance(p,hp(a.points,0),a.normal))<=eps);
    let probes=if flat && length(hits)>2 {hits.concat([r.scale(foldl(hits,r.zero(),
        fn(p)=>fn(sum)=>r.add(sum,p)),1f64/f64_from_u32(length(hits)))])} else {hits};
    var result:Contact=none;
    for p in probes {
        if result.kind==0 && !onBoundary(p,a,b,4f64*eps) {
            result=Contact{kind:if flat {1} else {2},point:p};
        }
    }
    return result;
}
pub fn pairState(first:u32,second:u32,inScope:Bool,sameFace:Bool,count:u32,cap:u32)->u32 {
    if sameFace || first==second || (first>=second && inScope) {return 0;}
    return if count>=cap {2} else {1};
}
pub fn duplicateDistance(a:r.Point,b:r.Point,tolerance:f64)->f64 {
    let distance=m.len(r.sub(a,b));
    return if distance<=tolerance {distance} else {-1f64};
}
record EdgeCheck {vertices:List<u32>,faces:List<u32>,directions:List<Bool>,}
fn edgeIssue(edge:EdgeCheck)->u32 {
    if length(edge.faces)>2 {return 1;}
    if length(edge.faces)==2 && edge.directions.at_or(0,false)==edge.directions.at_or(1,false) {return 2;}
    return 0;
}
pub fn edgeIssues(edges:List<EdgeCheck>,domain:u32,scope:List<Bool>)->List<u32> {
    return edges.map_indexed(fn(i)=>fn(e)=>if domain==3 || (domain==0 && anySlot(e.vertices,scope)) ||
        (domain==1 && enabled(scope,i)) || (domain==2 && anySlot(e.faces,scope)) {edgeIssue(e)} else {0});
}


// Imported meshes arrive before document validation, with invalid positions,
// sparse attribute dictionaries and protected source IDs. Keys are interned
// by the ABI without rounding binary64 coordinates or joint weights.
pub fn priority(held:List<Bool>)->List<u32> {
    return slotsOf(held).concat(slotsOf(held.map(fn(b)=>!b)));
}
record Alias {index:u32,kept:u32,}
pub fn weldPlan(keys:List<u32>,held:List<Bool>,valid:List<Bool>,weld:Bool)->List<Alias> {
    let n=length(keys);
    var exact:Buffer<u32>=buffer_fill(n,n);
    var rows:Buffer<Alias>=Buffer.empty();
    for i in priority(held) {
        let key=keys.at_or(i,0);
        let prior=exact.at_or(key,n);
        let keeper=if !enabled(valid,i) {n} else {if weld && !enabled(held,i) && prior<n {prior} else {i}};
        if prior==n && keeper<n {exact=exact.set(key,i);}
        rows=rows.push(Alias{index:i,kept:keeper});
    }
    return rows.freeze();
}
record ImportedFace {indices:List<u32>,validMaterial:Bool,}
record FaceDecision {ids:List<u32>,error:u32,}
fn inspectImport(row:ImportedFace,aliases:List<u32>,points:List<r.Point>)->FaceDecision {
    let n=length(aliases);
    let ids=row.indices.map(fn(i)=>aliases.at_or(i,n));
    if hasSlot(ids,n) {return FaceDecision{ids:ids,error:1};}
    let a=ids.at_or(0,n);
    let b=ids.at_or(1,n);
    let c=ids.at_or(2,n);
    if a==b || b==c || a==c {return FaceDecision{ids:ids,error:2};}
    let u=r.sub(hp(points,b),hp(points,a));
    let v=r.sub(hp(points,c),hp(points,a));
    let scale=r.max(m.largest(u),m.largest(v));
    if scale==0f64 || m.largest(r.cross(r.scale(u,1f64/scale),r.scale(v,1f64/scale)))<1e-10f64 {
        return FaceDecision{ids:ids,error:3};
    }
    return FaceDecision{ids:ids,error:if row.validMaterial {0} else {4}};
}
pub fn importFaces(rows:List<ImportedFace>,aliases:List<u32>,points:List<r.Point>)->List<FaceDecision> {
    return rows.map(fn(row)=>inspectImport(row,aliases,points));
}
record FaceKey {shape:u32,signature:u32,}
record Duplicate {first:u32,action:u32,}
pub fn duplicateFaces(keys:List<FaceKey>)->List<Duplicate> {
    let n=length(keys);
    var prior:Buffer<u32>=buffer_fill(n,n);
    var out:Buffer<Duplicate>=Buffer.empty();
    var i:u32=0;
    for key in keys {
        let first=prior.at_or(key.shape,n);
        if first==n {prior=prior.set(key.shape,i);}
        let same=keys.at_or(first,key).signature==key.signature;
        out=out.push(Duplicate{first:first,action:if first==n {0} else {if same {1} else {2}}});
        i=i+1;
    }
    return out.freeze();
}
pub fn unusedVertices(ids:List<u32>,held:List<Bool>,faces:List<List<u32>>)->List<u32> {
    var used:Buffer<Bool>=buffer(held);
    for face in faces {for id in face {used=used.set(id,true);}}
    let keep=used.freeze();
    return ids.filter(fn(id)=>!enabled(keep,id));
}

// Each iteration either seeds a new component or visits a queued face.
// Components keep the first face fixed on a tie and otherwise flip the
// smaller side. Contradictions are reported once, in first discovery order.
record Orientation {queue:Buffer<u32>,signs:Buffer<u32>,cursor:u32,end:u32,seed:u32,
    start:u32,reversed:u32,conflicts:Buffer<u32>,flagged:Buffer<Bool>,}
fn seedOrientation(s:Orientation)->Orientation {
    let add=s.signs.at_or(s.seed,1)==0;
    let queue=if add {s.queue.push(s.seed)} else {s.queue};
    let signs=if add {s.signs.set(s.seed,1)} else {s.signs};
    return Orientation{queue:queue,signs:signs,cursor:s.cursor,end:if add {s.end+1} else {s.end},
        seed:s.seed+1,start:s.cursor,reversed:0,conflicts:s.conflicts,flagged:s.flagged};
}
fn visitOrientation(s:Orientation,links:List<List<u32>>,edges:List<EdgeCheck>,minimize:Bool)->Orientation {
    let face=s.queue.at_or(s.cursor,0);
    let sign=s.signs.at_or(face,1);
    var queue:Buffer<u32>=s.queue;
    var signs:Buffer<u32>=s.signs;
    var end:u32=s.end;
    var flagged:Buffer<Bool>=s.flagged;
    var conflicts:Buffer<u32>=s.conflicts;
    for i in nearby(links,face) {
        let edge=edges.at_or(i,EdgeCheck{vertices:[],faces:[],directions:[]});
        if length(edge.faces)==2 {
            let other=otherEnd(edge.faces,face);
            let wanted=if edgeIssue(edge)==2 {3-sign} else {sign};
            let found=signs.at_or(other,0);
            if found==0 {
                signs=signs.set(other,wanted);
                queue=queue.push(other);
                end=end+1;
            } else {
                if found!=wanted && !flagged.at_or(i,true) {
                    flagged=flagged.set(i,true);
                    conflicts=conflicts.push(i);
                }
            }
        }
    }
    let reversed=s.reversed+(sign-1);
    if minimize && s.cursor+1==end && reversed*2>end-s.start {
        for offset in profile.indices(end-s.start) {
            let id=queue.at_or(s.start+offset,0);
            let old=signs.at_or(id,1);
            signs=signs.set(id,3-old);
        }
    }
    return Orientation{queue:queue,signs:signs,cursor:s.cursor+1,end:end,seed:s.seed,start:s.start,
        reversed:reversed,conflicts:conflicts,flagged:flagged};
}
record OrientationPlan {flipped:List<u32>,conflicts:List<u32>,nonManifold:List<u32>,}
pub fn orientFaces(n:u32,edges:List<EdgeCheck>)->OrientationPlan {
    let links=inverseLinks(edges.map(fn(e)=>e.faces),n);
    let initial=Orientation{queue:Buffer.empty(),signs:buffer_fill(n,0),cursor:0,end:0,seed:0,
        start:0,reversed:0,conflicts:Buffer.empty(),flagged:buffer_fill(length(edges),false)};
    let plan=repeat_until(n+n,initial,fn(s)=>s.cursor==n,fn(i)=>fn(s)=>
        if s.cursor==s.end {seedOrientation(s)} else {visitOrientation(s,links,edges,true)});
    return OrientationPlan{flipped:slotsOf(plan.signs.freeze().map(fn(sign)=>sign==2)),
        conflicts:plan.conflicts.freeze(),nonManifold:slotsOf(edges.map(fn(e)=>edgeIssue(e)==1))};
}


pub fn orientFrom(n:u32,edges:List<EdgeCheck>,anchor:u32)->OrientationPlan {
    let links=inverseLinks(edges.map(fn(e)=>e.faces),n);
    let initial=Orientation{queue:buffer([anchor]),signs:buffer_fill(n,n-n).set(anchor,1),cursor:0,end:1,seed:0,
        start:0,reversed:0,conflicts:Buffer.empty(),flagged:buffer_fill(length(edges),false)};
    let plan=repeat_until(n,initial,fn(s)=>s.cursor==s.end,fn(i)=>fn(s)=>visitOrientation(s,links,edges,false));
    return OrientationPlan{flipped:slotsOf(plan.signs.freeze().map(fn(sign)=>sign==2)),
        conflicts:plan.conflicts.freeze(),nonManifold:[]};
}
pub fn repairSeam(sides:List<UVSide>)->Bool {return uvSeam(SelectionEdge{seam:false,sides:sides});}
pub fn sameRepairUV(a:UV,b:UV)->Bool {return !seamDifferent(a,b);}
record RingEdit {changed:Bool,collapsed:Bool,keep:List<u32>,merged:List<Join>,}
fn weldRing(ids:List<u32>,removed:List<Bool>,keeper:u32)->RingEdit {
    if !anySlot(ids,removed) {return RingEdit{changed:false,collapsed:false,keep:[],merged:[]};}
    let ring=ids.map(fn(i)=>if enabled(removed,i) {keeper} else {i});
    let count=length(ring.filter(fn(i)=>i!=keeper))+1;
    var kept:Buffer<u32>=Buffer.empty();
    var merged:Buffer<Join>=Buffer.empty();
    var last:u32=0;
    var size:u32=0;
    for i in profile.indices(length(ids)) {
        if i>0 && ring.at_or(last,0)==ring.at_or(i,0) {merged=merged.push(Join{a:i,b:last});}
        else {kept=kept.push(i); last=i; size=size+1;}
    }
    let ends=size>1 && ring.at_or(0,0)==ring.at_or(last,0);
    if ends {merged=merged.push(Join{a:last,b:0});}
    return RingEdit{changed:true,collapsed:count<3,keep:kept.freeze().filter(fn(i)=>!ends || i!=last),merged:merged.freeze()};
}
pub fn weldRings(rows:List<List<u32>>,removed:List<Bool>,keeper:u32)->List<RingEdit> {
    return rows.map(fn(ids)=>weldRing(ids,removed,keeper));
}
pub fn weightAverage(values:List<f64>)->f64 {return weightTotal(values)/f64_from_u32(length(values));}
pub fn reverseRing(n:u32)->List<u32> {return profile.indices(n).map(fn(i)=>if i==0 {0} else {n-i});}
pub fn diagonalOrder(a:List<u32>,b:List<u32>)->List<u32> {
    return profile.indices(4).filter(fn(i)=>!hasSlot(a,i) || !hasSlot(b,i));
}
pub fn sharedCorners(a:List<u32>,b:List<u32>)->List<u32> {return a.filter(fn(i)=>hasSlot(b,i));}
pub fn guideNormal(origin:r.Point,end:r.Point,axis:r.Point)->r.Point {
    let along=direction(r.sub(end,origin));
    let normal=m.mad(axis,along,-r.dot(axis,along));
    return if m.len(normal)<=1e-8f64*m.len(axis) {r.zero()} else {normal};
}
record Movement {after:r.Point,delta:r.Point,distanceBefore:f64,distanceAfter:f64,moved:Bool,}
pub fn straighten(p:r.Point,origin:r.Point,axis:r.Point,pinned:Bool)->Movement {
    let d=distanceToPlane(p,origin,axis);
    let tolerance=32f64*2.220446049250313e-16f64*m.len(r.sub(p,origin));
    let q=if pinned || m.abs(d)<=tolerance {p} else {m.mad(p,axis,-d)};
    return Movement{after:q,delta:r.sub(q,p),distanceBefore:d,distanceAfter:distanceToPlane(q,origin,axis),moved:q.x!=p.x || q.y!=p.y || q.z!=p.z};
}
pub fn maxDeviation(ds:List<f64>)->f64 {return foldl(ds,0f64,fn(d)=>fn(v)=>r.max(v,m.abs(d)));}
pub fn bendDegrees(a:r.Point,b:r.Point)->f64 {return numeric.acos(m.clamp(r.dot(a,b),-1f64,1f64))*180f64/3.141592653589793f64;}

pub fn diagonalMidpoint(a:r.Point,b:r.Point)->r.Point {return m.lerp(a,b,0.5f64);}
pub fn uvMidpoint(a:UV,b:UV)->UV {return UV{x:(a.x+b.x)*0.5f64,y:(a.y+b.y)*0.5f64};}


record ChartFrame {origin:r.Point,u:r.Point,v:r.Point,axis:r.Point,size:f64,}
record Coordinate {x:f64,y:f64,distance:f64,}
pub fn chartFrame(a:r.Point,b:r.Point,c:r.Point)->ChartFrame {
    let u=r.sub(b,a);
    let v=r.sub(c,a);
    let raw=r.cross(u,v);
    return ChartFrame{origin:a,u:u,v:v,axis:direction(raw),size:m.len(raw)};
}
pub fn coordinates(f:ChartFrame,p:r.Point)->Coordinate {
    let d=r.sub(p,f.origin);
    return Coordinate{x:r.dot(r.cross(d,f.v),f.axis)/f.size,y:r.dot(r.cross(f.u,d),f.axis)/f.size,distance:r.dot(d,f.axis)};
}
pub fn chartSpan(f:ChartFrame,ps:List<r.Point>)->f64 {
    return foldl(ps,0f64,fn(p)=>fn(v)=>r.max(v,m.len(r.sub(f.origin,p))));
}
pub fn chartBlend(a:List<f64>,b:List<f64>,c:List<f64>,x:f64,y:f64)->List<f64> {
    return a.map_indexed(fn(i)=>fn(v)=>repairAffine(v,b.at_or(i,0f64),c.at_or(i,0f64),x,y));
}
pub fn deviation(a:List<f64>,b:List<f64>)->f64 {
    return maxDeviation(a.map_indexed(fn(i)=>fn(v)=>v-b.at_or(i,0f64)));
}
pub fn deviates(a:List<f64>,b:List<f64>,c:List<f64>,actual:List<f64>,x:f64,y:f64)->Bool {
    let ds=a.map_indexed(fn(i)=>fn(s)=>actual.at_or(i,0f64)-s-x*(b.at_or(i,0f64)-s)-y*(c.at_or(i,0f64)-s));
    return maxDeviation(ds)>1e-6f64;
}
pub fn rotateRing(n:u32,start:u32)->List<u32> {
    return profile.indices(n).map(fn(i)=>if i+start<n {i+start} else {i+start-n});
}
pub fn uvDelta(a:UV,b:UV)->List<f64> {return [a.x-b.x,a.y-b.y];}


// Keep first-use ordering for corner patches, even if vertex storage is reordered.
record JoinJob {vertex:u32,edges:List<u32>,faces:List<u32>,}
record BevelJobs {allowed:Bool,joins:List<JoinJob>,}
pub fn bevelJobs(n:u32,ends:List<List<u32>>,passes:List<u32>,rings:List<List<u32>>,patch:Bool)->BevelJobs {
    let total=foldl(passes,0f64,fn(v)=>fn(sum)=>sum+f64_from_u32(v));
    let ok=!overBevelBudget(total,f64_from_u32(length(rings)));
    if !ok || !patch {return BevelJobs{allowed:ok,joins:[]};}
    let edges=inverseLinks(ends,n);
    let faces=inverseLinks(rings,n);
    var seen:Buffer<Bool>=buffer_fill(n,false);
    var jobs:Buffer<JoinJob>=Buffer.empty();
    for pair in ends {
        for v in pair {
            let uses=nearby(edges,v);
            if length(uses)>=2 && !seen.at_or(v,false) {
                jobs=jobs.push(JoinJob{vertex:v,edges:uses,faces:nearby(faces,v)});
                seen=seen.set(v,true);
            }
        }
    }
    return BevelJobs{allowed:true,joins:jobs.freeze()};
}
record TrimFace {ring:List<u32>,anchors:List<u32>,seed:Bool,sameEdge:Bool,feature:Bool,}
record TrimSet {ids:List<u32>,invalid:List<u32>,}
pub fn trimRegion(faces:List<TrimFace>,offsets:List<f64>,anchors:List<u32>,corner:Bool)->TrimSet {
    let held=maskOf(anchors,length(offsets));
    let via=faces.map(fn(f)=>f.ring.filter(fn(v)=>offsets.at_or(v,0f64)>0f64));
    let local=faces.map(fn(f)=>anySlot(f.anchors,held));
    let seeds=slotsOf(faces.map_indexed(fn(i)=>fn(f)=>length(nearby(via,i))>0 &&
        (f.seed || f.sameEdge || (corner && f.feature && enabled(local,i)))));
    let picked=traverse(via,inverseLinks(via,length(offsets)),seeds,faces.map(fn(f)=>true),length(faces));
    return TrimSet{ids:picked,invalid:picked.filter(fn(i)=>!enabled(local,i))};
}


// Sorted vertex slots make the lowest component label the first group member.
pub fn motionGroups(selected:List<Bool>,weights:List<f64>,joins:List<List<u32>>,assembly:Bool)->List<List<u32>> {
    let n=length(selected);
    if assembly {return [profile.indices(n).filter(fn(i)=>enabled(selected,i) || weights.at_or(i,0f64)>0f64)];}
    var links:Buffer<Join>=Buffer.empty();
    for ids in joins {
        let a=ids.at_or(0,0);
        for i in ids.drop(1) {links=links.push(Join{a:a,b:i});}
    }
    let labels=partition(n,links.freeze());
    return inverseLinks(labels.map_indexed(fn(i)=>fn(v)=>if enabled(selected,i) {[v]} else {[]}),n).filter(fn(row)=>length(row)>0);
}
record WeldPlan {distancesOk:Bool,weightsOk:Bool,averages:List<f64>,ids:List<u32>,edges:List<List<u32>>,}
pub fn planWeldEdit(ps:List<r.Point>,removed:List<Bool>,keep:u32,maxDistance:f64,signatures:List<u32>,
    values:List<List<f64>>,edges:List<List<u32>>)->WeldPlan {
    let origin=ps.at_or(keep,r.zero());
    let target=signatures.at_or(keep,0);
    let dropped=slotsOf(removed);
    let distancesOk=foldl(dropped,true,fn(i)=>fn(ok)=>ok && duplicateDistance(ps.at_or(i,origin),origin,maxDistance)>=0f64);
    let weightsOk=foldl(dropped,true,fn(i)=>fn(ok)=>ok && signatures.at_or(i,0)==target);
    let ids=profile.indices(length(ps)).map(fn(i)=>if enabled(removed,i) {keep} else {i});
    let renamed=edges.map(fn(e)=>if anySlot(e,removed) {e.map(fn(i)=>ids.at_or(i,0))} else {[]});
    return WeldPlan{distancesOk:distancesOk,weightsOk:weightsOk,averages:values.map(fn(row)=>weightAverage(row)),ids:ids,edges:renamed};
}

// BEGIN raised mesh expressions
// Generated by scripts/raising/portmesh.mjs
pub fn validDegrees(web_local_0:f64)->Bool {
return (((is_finite(web_local_0))&&(web_local_0>=f64_from_bits(0)))&&(web_local_0<=f64_from_bits(4640537203540230144)));
}
pub fn positiveValue(web_local_0:f64)->Bool {
return ((is_finite(web_local_0))&&(web_local_0>f64_from_bits(0)));
}
pub fn validCount(web_local_0:f64,web_local_1:f64)->Bool {
return (((is_finite(web_local_0)&&trunc(web_local_0)==web_local_0&&numeric.abs(web_local_0)<=9007199254740991f64)&&(web_local_0>=f64_from_bits(4607182418800017408)))&&(web_local_0<=web_local_1));
}
pub fn copyLimit(web_local_0:f64,web_local_1:f64,web_local_2:f64)->Bool {
return ((number.multiply(web_local_0,web_local_2)>f64_from_bits(4687829947429945344))||(number.multiply(web_local_1,web_local_2)>f64_from_bits(4694689663036686336)));
}
pub fn cellIndex(web_local_0:f64,web_local_1:f64,web_local_2:f64,web_local_3:f64)->f64 {
return number.add(number.round(number.multiply(web_local_0,number.subtract(web_local_2,f64_from_bits(4607182418800017408)))),number.multiply(number.round(number.multiply(web_local_1,number.subtract(web_local_3,f64_from_bits(4607182418800017408)))),web_local_2));
}
pub fn nearAxis(web_local_0:f64,web_local_1:f64)->Bool {
return (web_local_0>=number.subtract(web_local_1,number.multiply(f64_from_bits(4625196817309499392),f64_from_bits(4372995238176751616))));
}
pub fn separated(web_local_0:f64,web_local_1:f64)->Bool {
return (numeric.abs(number.subtract(web_local_0,web_local_1))>f64_from_bits(4517329193108106637));
}
pub fn inRect(web_local_0:f64,web_local_1:f64,web_local_2:f64,web_local_3:f64,web_local_4:f64,web_local_5:f64)->Bool {
return !(((((((web_local_0<f64_from_bits(0))||(web_local_1<f64_from_bits(0)))||(web_local_2<f64_from_bits(4607182418800017408)))||(web_local_3<f64_from_bits(4607182418800017408)))||(web_local_2>number.subtract(web_local_4,web_local_0)))||(web_local_3>number.subtract(web_local_5,web_local_1))));
}
pub fn advance(web_local_0:List<f64>,web_local_1:List<f64>,web_local_2:f64)->List<f64> {
return [number.add(vectors.atNumber(web_local_0,0),number.multiply(vectors.atNumber(web_local_1,0),web_local_2)),number.add(vectors.atNumber(web_local_0,1),number.multiply(vectors.atNumber(web_local_1,1),web_local_2)),number.add(vectors.atNumber(web_local_0,2),number.multiply(vectors.atNumber(web_local_1,2),web_local_2))];
}
pub fn axisDot(web_local_0:List<f64>,web_local_1:List<f64>)->f64 {
return number.add(number.add(number.multiply(vectors.atNumber(web_local_0,0),vectors.atNumber(web_local_1,0)),number.multiply(vectors.atNumber(web_local_0,1),vectors.atNumber(web_local_1,1))),number.multiply(vectors.atNumber(web_local_0,2),vectors.atNumber(web_local_1,2)));
}
pub fn axisCos(web_local_0:f64)->f64 {
return numeric.cos(number.divide(number.multiply(web_local_0,f64_from_bits(4614256656552045848)),f64_from_bits(4640537203540230144)));
}
pub fn colorProduct(web_local_0:f64,web_local_1:f64)->f64 {
return number.round(number.divide(number.multiply(web_local_0,web_local_1),f64_from_bits(4643176031446892544)));
}
record Shape_budget_0 {area:f64,mips:f64,}
pub fn budget(web_local_0:f64,web_local_1:f64,web_local_2:Bool)->Shape_budget_0 {
return Shape_budget_0{area:number.multiply(web_local_0,web_local_1),mips:choose(web_local_2,number.multiply(web_local_0,web_local_1),f64_from_bits(0))};
}
record Shape_validSize_0 {width:f64,height:f64,}
pub fn validSize(web_local_0:Shape_validSize_0)->Bool {
return (((((web_local_0).width>=f64_from_bits(4607182418800017408))&&((web_local_0).height>=f64_from_bits(4607182418800017408)))&&((web_local_0).width<=f64_from_bits(4656722014701092864)))&&((web_local_0).height<=f64_from_bits(4656722014701092864)));
}
pub fn validView(web_local_0:f64,web_local_1:f64)->Bool {
return (((web_local_0>f64_from_bits(0))&&(web_local_1>f64_from_bits(0)))&&(number.multiply(web_local_0,web_local_1)<=f64_from_bits(4705844345939427328)));
}
pub fn withinRange(web_local_0:f64,web_local_1:f64)->Bool {
return ((web_local_0>=f64_from_bits(0))&&(web_local_0<web_local_1));
}
pub fn projectEpsilon(web_local_0:f64)->f64 {
return numeric.min(f64_from_bits(4517329193108106637),number.multiply(web_local_0,f64_from_bits(4547007122018943789)));
}
record Shape_smoothMask_0 {face:f64,neighbors:f64,center:f64,}
pub fn smoothMask(web_local_0:f64)->Shape_smoothMask_0 {
return Shape_smoothMask_0{face:number.divide(f64_from_bits(4607182418800017408),web_local_0),neighbors:number.divide(f64_from_bits(4611686018427387904),web_local_0),center:number.divide(number.subtract(web_local_0,f64_from_bits(4613937818241073152)),web_local_0)};
}
record Shape_sharpMask_0 {smooth:f64,crease:f64,corner:f64,}
pub fn sharpMask(web_local_0:f64,web_local_1:f64)->Shape_sharpMask_0 {
return Shape_sharpMask_0{smooth:number.subtract(f64_from_bits(4607182418800017408),web_local_0),crease:number.subtract(web_local_0,web_local_1),corner:web_local_1};
}
pub fn coverageFactor(web_local_0:f64,web_local_1:f64,web_local_2:f64)->f64 {
return number.multiply(number.multiply(web_local_0,web_local_1),web_local_2);
}
record Shape_scanSettings_0 {daylight:Bool,appearance:f64,}
pub fn scanSettings(web_local_0:Bool,web_local_1:f64)->Shape_scanSettings_0 {
return Shape_scanSettings_0{daylight:web_local_0,appearance:web_local_1};
}
pub fn finishByte(web_local_0:f64)->f64 {
return number.round(number.multiply(web_local_0,f64_from_bits(4643176031446892544)));
}
pub fn normalByte(web_local_0:f64,web_local_1:f64)->f64 {
return number.add(f64_from_bits(4638707616191610880),number.round(number.divide(number.multiply(f64_from_bits(4638637247447433216),web_local_0),web_local_1)));
}
record Shape_tile_0 {start:f64,size:f64,scale:f64,phase:f64,}
pub fn tile(web_local_0:f64,web_local_1:f64,web_local_2:f64,web_local_3:f64)->Shape_tile_0 {
return Shape_tile_0{start:web_local_0,size:web_local_1,scale:choose((web_local_1==f64_from_bits(4607182418800017408)),f64_from_bits(0),number.divide(number.multiply(web_local_1,web_local_2),number.subtract(web_local_1,f64_from_bits(4607182418800017408)))),phase:number.multiply(web_local_1,web_local_3)};
}
record Shape_wrapFits_0 {x:f64,y:f64,width:f64,height:f64,}
pub fn wrapFits(web_local_0:Shape_wrapFits_0,web_local_1:f64,web_local_2:f64)->Bool {
return ((number.add((web_local_0).x,(web_local_0).width)<=web_local_1)&&(number.add((web_local_0).y,(web_local_0).height)<=web_local_2));
}
pub fn sampleTile(web_local_0:f64,web_local_1:f64,web_local_2:f64,web_local_3:f64,web_local_4:f64,web_local_5:f64)->f64 {
let web_local_6:f64=number.subtract(floor(number.add(number.add(web_local_1,number.multiply(number.subtract(number.subtract(web_local_0,web_local_1),f64_from_bits(4602678819172646912)),web_local_3)),web_local_4)),web_local_1);
if (web_local_5==f64_from_bits(0)) {
return number.add(web_local_1,numeric.min(number.subtract(web_local_2,f64_from_bits(4607182418800017408)),numeric.max(f64_from_bits(0),web_local_6)));
}
let web_local_7:f64=choose((web_local_5==f64_from_bits(4611686018427387904)),web_local_2,number.multiply(f64_from_bits(4611686018427387904),web_local_2));
let web_local_8:f64=number.remainder(number.add(number.remainder(web_local_6,web_local_7),web_local_7),web_local_7);
return number.add(web_local_1,choose((web_local_8<web_local_2),web_local_8,number.subtract(number.subtract(web_local_7,f64_from_bits(4607182418800017408)),web_local_8)));
}
pub fn overBevelBudget(web_local_0:f64,web_local_1:f64)->Bool {
return ((web_local_0>f64_from_bits(4647714815446351872))||(number.multiply(web_local_0,web_local_1)>f64_from_bits(4710347945566797824)));
}
record Shape_bevelWidth_0 {width:f64,tolerance:f64,}
record Shape_bevelWidth_1 {width:f64,skip:Bool,}
pub fn bevelWidth(web_local_0:Shape_bevelWidth_0,web_local_1:f64)->Shape_bevelWidth_1 {
let web_local_2:f64=number.multiply((web_local_0).width,web_local_1);
return Shape_bevelWidth_1{width:web_local_2,skip:(web_local_2<=(web_local_0).tolerance)};
}
pub fn triangleQuality(web_local_0:f64,web_local_1:f64)->f64 {
return numeric.min(f64_from_bits(4607182418800017408),number.divide(number.multiply(number.multiply(f64_from_bits(4611686018427387904),sqrt(f64_from_bits(4613937818241073152))),web_local_0),web_local_1));
}
pub fn repairAffine(web_local_0:f64,web_local_1:f64,web_local_2:f64,web_local_3:f64,web_local_4:f64)->f64 {
return number.add(number.add(web_local_0,number.multiply(web_local_3,number.subtract(web_local_1,web_local_0))),number.multiply(web_local_4,number.subtract(web_local_2,web_local_0)));
}
pub fn spline0(web_local_0:f64)->f64 {
return number.divide(numeric.pow(number.subtract(f64_from_bits(4607182418800017408),web_local_0),f64_from_bits(4613937818241073152)),f64_from_bits(4618441417868443648));
}
pub fn spline1(web_local_0:f64)->f64 {
return number.divide(number.add(number.subtract(number.multiply(f64_from_bits(4613937818241073152),numeric.pow(web_local_0,f64_from_bits(4613937818241073152))),number.multiply(f64_from_bits(4618441417868443648),numeric.pow(web_local_0,f64_from_bits(4611686018427387904)))),f64_from_bits(4616189618054758400)),f64_from_bits(4618441417868443648));
}
pub fn spline2(web_local_0:f64)->f64 {
return number.divide(number.add(number.add(number.add(number.multiply(number.negate(f64_from_bits(4613937818241073152)),numeric.pow(web_local_0,f64_from_bits(4613937818241073152))),number.multiply(f64_from_bits(4613937818241073152),numeric.pow(web_local_0,f64_from_bits(4611686018427387904)))),number.multiply(f64_from_bits(4613937818241073152),web_local_0)),f64_from_bits(4607182418800017408)),f64_from_bits(4618441417868443648));
}
pub fn spline3(web_local_0:f64)->f64 {
return number.divide(numeric.pow(web_local_0,f64_from_bits(4613937818241073152)),f64_from_bits(4618441417868443648));
}
pub fn derivative0(web_local_0:f64)->f64 {
return number.divide(number.negate(numeric.pow(number.subtract(f64_from_bits(4607182418800017408),web_local_0),f64_from_bits(4611686018427387904))),f64_from_bits(4611686018427387904));
}
pub fn derivative1(web_local_0:f64)->f64 {
return number.divide(number.subtract(number.multiply(f64_from_bits(4621256167635550208),numeric.pow(web_local_0,f64_from_bits(4611686018427387904))),number.multiply(f64_from_bits(4622945017495814144),web_local_0)),f64_from_bits(4618441417868443648));
}
pub fn derivative2(web_local_0:f64)->f64 {
return number.divide(number.add(number.add(number.multiply(number.negate(f64_from_bits(4621256167635550208)),numeric.pow(web_local_0,f64_from_bits(4611686018427387904))),number.multiply(f64_from_bits(4618441417868443648),web_local_0)),f64_from_bits(4613937818241073152)),f64_from_bits(4618441417868443648));
}
pub fn derivative3(web_local_0:f64)->f64 {
return number.divide(numeric.pow(web_local_0,f64_from_bits(4611686018427387904)),f64_from_bits(4611686018427387904));
}
