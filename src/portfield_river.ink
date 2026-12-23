module StudioPortfieldRiver;
import "geometry_profile.ink" as g;
import "geometry_math.ink" as v;
import "rig.ink" as r;
import "js_math.ink" as m;
import "js_number.ink" as n;

fn f(i:u32)->f64 {return f64_from_u32(i);}
fn at(ps:List<r.Point>,i:u32)->r.Point {return ps.at_or(i,r.point(0f64,0f64,0f64));}
fn len(a:r.Point,b:r.Point)->f64 {return m.hypot(b.x-a.x,b.z-a.z);}
fn pi()->f64 {return 3.141592653589793f64;}
fn clamp(x:f64,lo:f64,hi:f64)->f64 {return m.max(lo,m.min(hi,x));}
record Migration {spacing:f64,iterations:u32,gain:f64,smoothing:f64,amplitude:f64,wavelength:f64,maxShift:f64,len:f64,phase:f64,}
record Move {p:r.Point,check:Bool,}
pub fn phase(seed:u32,chars:List<u32>)->f64 {
    let h=foldl(chars,seed,fn(c)=>fn(a)=>(a^c)*16777619);
    return 2f64*pi()*f(h)/4294967296f64;
}
pub fn samples(distance:f64,spacing:f64)->List<f64> {
    let count=m.max(2f64,ceil(distance/spacing));
    if count>4096f64 {return [];}
    return g.indices(n.uint32(count)+1).map(fn(i)=>f(i)/count);
}
fn bend(c:Migration,a:r.Point,p:r.Point,b:r.Point,u:f64,w:f64)->f64 {
    let ax=(p.x-a.x)/u;
    let az=(p.z-a.z)/u;
    let bx=(b.x-p.x)/w;
    let bz=(b.z-p.z)/w;
    let k=m.atan2(ax*bz-az*bx,ax*bx+az*bz)*2f64/(u+w);
    return clamp(-c.gain*k,-c.spacing*0.45f64,c.spacing*0.45f64);
}
fn displace(c:Migration,base:r.Point,x:f64,z:f64)->Move {
    let d=m.hypot(x-base.x,z-base.z);
    let ratio=if d>c.maxShift {c.maxShift/d} else {1f64};
    return Move{check:true,p:r.point(base.x+(x-base.x)*ratio,base.y,base.z+(z-base.z)*ratio)};
}
fn propose(c:Migration,raw:List<r.Point>,ps:List<r.Point>,i:u32,first:Bool)->Move {
    let end=length(ps)-1;
    let p=at(ps,i);
    let same=Move{p:p,check:false};
    if i==0 || i==end || (first && c.amplitude==0f64) {return same;}
    let a=at(ps,i-1);
    let b=at(ps,i+1);
    let chord=len(a,b);
    if chord<=1e-8f64 {return same;}
    if first {
        let t=f(i)/f(end);
        let shift=c.amplitude*m.sin(pi()*t)*m.sin(c.phase+2f64*pi()*c.len*t/c.wavelength);
        return displace(c,p,p.x-shift*(b.z-a.z)/chord,p.z+shift*(b.x-a.x)/chord);
    }
    let u=len(a,p);
    let w=len(p,b);
    if m.min(u,w)<=1e-8f64 {return same;}
    let delta=bend(c,a,p,b,u,w);
    let dx=((a.x+b.x)/2f64-p.x)*c.smoothing;
    let dz=((a.z+b.z)/2f64-p.z)*c.smoothing;
    return displace(c,at(raw,i),p.x-delta*(b.z-a.z)/chord+dx,p.z+delta*(b.x-a.x)/chord+dz);
}
pub fn moves(c:Migration,raw:List<r.Point>,ps:List<r.Point>,first:Bool)->List<Move> {
    return g.indices(length(ps)).map(fn(i)=>propose(c,raw,ps,i,first));
}
pub fn accept(ps:List<r.Point>,moves:List<Move>,allowed:List<Bool>)->List<r.Point> {
    return moves.map_indexed(fn(i)=>fn(q)=>if allowed.at_or(i,true) {q.p} else {at(ps,i)});
}
pub fn migrate(c:Migration,raw:List<r.Point>)->List<r.Point> {
    return foldl(g.indices(c.iterations+1),raw,fn(i)=>fn(ps)=>moves(c,raw,ps,i==0).map(fn(q)=>q.p));
}
pub fn distinct(ps:List<r.Point>)->List<r.Point> {
    var out:Buffer<r.Point>=Buffer.empty();
    var count:u32=0;
    for i in g.indices(length(ps)) {
        let p=at(ps,i);
        if count==0 || v.dist(out.at_or(count-1,p),p)>1e-8f64 {
            out=out.push(p);
            count=count+1;
        } else {
            if i+1==length(ps) {out=out.set(count-1,p);}
        }
    }
    return out.freeze();
}
record Search {i:u32,j:u32,threshold:u32,best:f64,lo:u32,hi:u32,checked:u32,ask:Bool,mid:r.Point,distance:f64,}
pub fn start(spacing:f64,minLoop:f64,cut:f64,checked:u32)->Search {
    let threshold=n.uint32(m.min(4098f64,m.max(3f64,ceil(minLoop/spacing))));
    return Search{i:0,j:threshold,threshold:threshold,best:cut,lo:0,hi:0,checked:checked,ask:false,mid:r.point(0f64,0f64,0f64),distance:0f64};
}
fn advance(q:Search,count:u32,yes:Bool)->Search {
    let next=q.j+1==count;
    return Search{..q,i:if next {q.i+1} else {q.i},j:if next {q.i+1+q.threshold} else {q.j+1},ask:false,
        best:if yes {q.distance} else {q.best},lo:if yes {q.i} else {q.lo},hi:if yes {q.j} else {q.hi}};
}
fn check(ps:List<r.Point>,q:Search,ask:Bool,limit:u32)->Search {
    let a=at(ps,q.i);
    let b=at(ps,q.j);
    let d=len(a,b);
    let hit=d<q.best && q.checked<limit;
    let next=Search{..q,checked:q.checked+1,distance:d};
    if hit && ask {return Search{..next,ask:true,mid:r.scale(r.add(a,b),0.5f64)};}
    return advance(next,length(ps),hit);
}
pub fn scan(ps:List<r.Point>,state:Search,ask:Bool,yes:Bool,limit:u32)->Search {
    let init=if state.ask {advance(state,length(ps),yes)} else {state};
    return repeat_until(limit+1,init,fn(q)=>q.ask || q.j>=length(ps) || q.checked>limit,fn(i)=>fn(q)=>check(ps,q,ask,limit));
}
record Slice {cut:List<r.Point>,rest:List<r.Point>,}
pub fn split(ps:List<r.Point>,q:Search)->Slice {
    let ids=g.indices(length(ps));
    let cut=ids.filter(fn(i)=>i>=q.lo && i<=q.hi).map(fn(i)=>at(ps,i));
    let rest=ids.filter(fn(i)=>i<=q.lo || i>=q.hi).map(fn(i)=>at(ps,i));
    return Slice{cut:cut,rest:distinct(rest)};
}
record Bank {channelWidth:f64,floodWidth:f64,maxRise:f64,maxSlope:f64,leveeWidth:f64,leveeHeight:f64,step:f64,}
pub fn radius(c:Bank)->f64 {return m.max(c.floodWidth,c.channelWidth+c.leveeWidth);}
pub fn flatten(ps:List<r.Point>)->List<List<f64>> {return ps.map(fn(a)=>[a.x,0f64,a.z]);}
pub fn level(a:r.Point,b:r.Point,p:r.Point)->f64 {return a.y+(b.y-a.y)*(len(a,p)/len(a,b));}
pub fn probes(x:f64,z:f64,step:f64)->List<List<f64>> {return [[x,z],[x+step,z],[x-step,z],[x,z+step],[x,z-step]];}
fn fade(x:f64)->f64 {let u=clamp(x,0f64,1f64);return u*u*(3f64-2f64*u);}
record Sample {floodplain:f64,levee:f64,river:f64,distance:f64,slope:f64,valid:Bool,}
pub fn sample(c:Bank,river:f64,distance:f64,h:List<f64>)->Sample {
    let rise=h.at_or(0,0f64)-river;
    let dx=(h.at_or(1,0f64)-h.at_or(2,0f64))/(2f64*c.step);
    let dz=(h.at_or(3,0f64)-h.at_or(4,0f64))/(2f64*c.step);
    let grade=m.hypot(dx,dz);
    let usable=fade(1f64-grade/c.maxSlope)*fade(1f64-m.max(0f64,rise)/c.maxRise);
    let flood=usable*fade((c.floodWidth-distance)/(c.floodWidth-c.channelWidth));
    let b=(distance-c.channelWidth)/c.leveeWidth;
    let w=m.sin(pi()*b);
    let levee=if b>0f64 && b<1f64 {c.leveeHeight*usable*(w*w)} else {0f64};
    return Sample{floodplain:flood,levee:levee,river:river,distance:distance,slope:grade,valid:is_finite(grade) && is_finite(rise) && is_finite(river)};
}
pub fn height(ground:f64,levee:f64)->f64 {return ground+levee;}
