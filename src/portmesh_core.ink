module StudioMeshSurface;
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
