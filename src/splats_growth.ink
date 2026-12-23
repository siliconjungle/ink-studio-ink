module StudioStrandGrowth;
import "rig.ink" as r;
import "geometry_math.ink" as m;
record Frame {p:r.Point,n:r.Point,b:r.Point,u:f64,}
fn local(f:Frame,x:f64,y:f64)->r.Point {return m.mad(m.mad(f.p,f.n,x),f.b,y);}
fn ring(s:f64,count:f64)->f64 {
    if count<2f64 {return 0f64;}
    return s/(2f64*m.sin(3.141592653589793f64/count));
}
fn twist(f:Frame,index:f64,count:f64,turns:f64,phase:f64,radius:f64)->r.Point {
    let a=r.tau()*(index/count+turns*f.u)+phase;
    return local(f,radius*m.cos(a),radius*m.sin(a));
}
pub fn cable(frames:List<Frame>,index:f64,count:f64,turns:f64,phase:f64,separation:f64)->List<r.Point> {
    let radius=ring(separation,count);
    return frames.map(fn(f)=>twist(f,index,count,turns,phase,radius));
}
record Fiber {closed:Bool,separation:f64,tightness:f64,frizz:f64,center:f64,spread:f64,angle:f64,radius:f64,drift:f64,}
fn hairPoint(f:Frame,b:Fiber)->r.Point {
    let sine=m.sin(3.141592653589793f64*f.u);
    let gather=if b.closed {sine*sine} else {f.u*f.u*(3f64-2f64*f.u)};
    let radius=b.radius*(1f64-b.tightness*gather);
    let a=b.angle+0.48f64*gather;
    let wiggle=b.separation*b.frizz*gather*(1f64-0.65f64*b.tightness*gather);
    let x=b.spread*m.cos(b.center)+radius*m.cos(a)+wiggle*m.sin(3f64*r.tau()*f.u+b.drift);
    let y=b.spread*m.sin(b.center)+radius*m.sin(a)+wiggle*m.cos(2f64*r.tau()*f.u+b.drift);
    return local(f,x,y);
}
pub fn hair(frames:List<Frame>,index:f64,count:f64,clumps:f64,phase:f64,separation:f64,
            closed:Bool,tightness:f64,frizz:f64,angle:f64,drift:f64)->List<r.Point> {
    let inGroup=floor(index/clumps);
    let group=index-inGroup*clumps;
    let b=Fiber{closed:closed,separation:separation,tightness:tightness,frizz:frizz,
      center:r.tau()*group/clumps+phase,spread:ring(separation*(0.65f64+sqrt(count/clumps)),clumps),
      angle:inGroup*2.399963229728653f64+r.tau()*angle,radius:separation*0.56f64*sqrt(1f64+inGroup),drift:r.tau()*drift};
    return frames.map(fn(f)=>hairPoint(f,b));
}
fn fringePoint(f:Frame,tangent:r.Point,t:f64,size:f64,width:f64,a:f64,tilt:f64,fan:f64)->r.Point {
    let wave=width*t*t;
    let along=m.mad(f.p,tangent,tilt*wave+0.48f64*wave*m.sin(a+r.tau()*t));
    return m.mad(m.mad(along,f.n,size*t),f.b,fan*t*t+wave*m.cos(a+r.tau()*t));
}
pub fn fringe(f:Frame,tangent:r.Point,samples:u32,size:f64,separation:f64,frizz:f64,curl:f64,tilt:f64,fan:f64)->List<r.Point> {
    let out=(2f64*fan-1f64)*0.32f64*size*r.min(1f64,frizz);
    let empty:Buffer<r.Point>=Buffer.empty();
    return repeat_until(samples+1,empty,fn(acc)=>false,fn(i)=>fn(acc)=>acc.push(
        fringePoint(f,tangent,f64_from_u32(i)/f64_from_u32(samples),size,separation*frizz,r.tau()*curl,2f64*tilt-1f64,out))).freeze();
}
pub fn trim(points:List<r.Point>,end:f64)->List<r.Point> {
    var result:Buffer<r.Point>=Buffer.empty();
    var prev:r.Point=points.at_or(0,r.zero());
    var distance:f64=0f64;
    var first:Bool=true;
    var done:Bool=false;
    for p in points {
        if !done {
            let d=m.dist(prev,p);
            if !first&&distance+d>=end {
                let remaining=end-distance;
                if remaining>0f64 {result=result.push(m.lerp(prev,p,r.min(1f64,remaining/d)));}
                done=true;
            } else {result=result.push(p);}
            distance=distance+d;
            first=false;
            prev=p;
        }
    }
    return result.freeze();
}
pub fn scatter(lo:f64,hi:f64,index:f64,cells:f64,jitter:f64,noise:f64)->f64 {
    return lo+(hi-lo)*(index+0.5f64+jitter*(noise-0.5f64))/cells;
}
record Growth {offset:f64,lean:f64,bend:f64,height:f64,heading:f64,lift:f64,bridge:Bool,}
fn site(a:Frame,tangent:r.Point,b:Frame,g:Growth,u:f64)->r.Point {
    let base=m.mad(a.p,a.n,g.offset);
    if g.bridge {
        let tip=m.mad(b.p,b.n,g.offset);
        if u==0f64 {return base;}
        if u==1f64 {return tip;}
        let normal=m.norm(m.lerp(a.n,b.n,u),a.n);
        return m.mad(m.lerp(base,tip,u),normal,g.lift*m.sin(3.141592653589793f64*u));
    }
    let heading=g.heading+g.bend*u;
    let direction=r.add(r.scale(tangent,m.cos(heading)),r.scale(a.b,m.sin(heading)));
    return m.mad(m.mad(base,a.n,g.height*u),direction,g.height*g.lean*u*u);
}
pub fn grow(a:Frame,tangent:r.Point,b:Frame,g:Growth,segments:u32)->List<r.Point> {
    let empty:Buffer<r.Point>=Buffer.empty();
    return repeat_until(segments+1,empty,fn(out)=>false,fn(i)=>fn(out)=>out.push(
        site(a,tangent,b,g,f64_from_u32(i)/f64_from_u32(segments)))).freeze();
}
pub fn remap(points:List<r.Point>,start:r.Point,end:r.Point,segments:f64)->List<r.Point> {
    return points.map_indexed(fn(i)=>fn(p)=>r.add(p,m.lerp(start,end,f64_from_u32(i)/segments)));
}
record Station {at:f64,u:f64,}
record Merge {next:u32,knot:u32,previous:f64,stations:Buffer<Station>,}
fn mergeOne(state:Merge,knots:List<f64>,samples:u32,total:f64)->Merge {
    let uniform=f64_from_u32(state.next)*total/f64_from_u32(samples);
    let knot=knots.at_or(state.knot,uniform);
    let useKnot=state.knot<length(knots)&&(state.next>samples||knot<=uniform);
    let at=if useKnot {knot} else {uniform};
    var stations:Buffer<Station>=state.stations;
    if state.previous<0f64||at-state.previous>total*1e-11f64 {
        stations=stations.push(Station{at:at,u:at/total});
    }
    return Merge{next:if useKnot {state.next} else {state.next+1},knot:if useKnot {state.knot+1} else {state.knot},
        previous:at,stations:stations};
}
// Both station sequences are already monotone. Merge them in linear time.
pub fn stations(points:List<r.Point>,samples:u32,total:f64)->List<Station> {
    var knots:Buffer<f64>=Buffer.empty();
    var previous:r.Point=points.at_or(0,r.zero());
    var distance:f64=0f64;
    for p in points {
        distance=distance+m.dist(previous,p);
        knots=knots.push(distance);
        previous=p;
    }
    let path=knots.freeze();
    let initial=Merge{next:0,knot:0,previous:-1f64,stations:Buffer.empty()};
    let result=repeat_until(length(path)+samples+1,initial,fn(s)=>false,fn(i)=>fn(s)=>mergeOne(s,path,samples,total));
    return result.stations.freeze();
}
pub fn braidWord(count:u32,hand:f64)->List<f64> {
    let sign=if hand<0.5f64 {-1f64} else {1f64};
    return buffer_fill(count-1,0).freeze().map_indexed(fn(i)=>fn(k)=>sign*f64_from_u32(i+1)*(if (i&1)==1 {-1f64} else {1f64}));
}
pub fn phase(draw:f64)->f64 {return r.tau()*draw;}
pub fn fringeRoot(total:f64,spacing:f64,count:f64,i:f64)->f64 {
    return (total-spacing*(count-1f64))/2f64+i*spacing;
}
record Strand {actual:f64,shortened:Bool,closed:Bool,}
pub fn strand(points:List<r.Point>,variation:f64,draw:f64,closed:Bool)->Strand {
    var previous:r.Point=points.at_or(0,r.zero());
    var distance:f64=0f64;
    for p in points {distance=distance+m.dist(previous,p);previous=p;}
    let fraction=1f64-variation*draw;
    return Strand{actual:distance*fraction,shortened:fraction<1f64,closed:closed&&fraction==1f64};
}
