module StudioGeometryContacts;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "geometry_spatial.ink" as spatial;
import "geometry_profile.ink" as poly;
import "js_math.ink" as math;

// Pack long runs in bounded chunks. The arc accumulator is transferred
// exactly once at the chunk boundary, even if an entire chunk is degenerate.
record Line {curve:u32,index:u32,a:r.Point,b:r.Point,last:Bool,}
record Segment {curve:u32,index:u32,a:r.Point,delta:r.Point,size:f64,start:f64,bounds:spatial.Box,}
record Total {curve:u32,size:f64,}
record Node {bounds:spatial.Box,first:u32,skip:u32,leaf:Bool,}
record Index {segments:List<Segment>,nodes:List<Node>,totals:List<Total>,carry:f64,bounds:spatial.Box,}
fn eps()->f64 {return 1e-9f64;}
fn empty_box()->spatial.Box {return spatial.box(r.zero(),r.zero());}
fn empty_segment()->Segment {
    return Segment{curve:0,index:0,a:r.zero(),delta:r.zero(),size:0f64,start:0f64,bounds:empty_box()};
}
fn blank()->Node {return Node{bounds:empty_box(),first:0,skip:0,leaf:true};}
fn limits(a:r.Point,b:r.Point)->spatial.Box {
    return spatial.box(spatial.lo(a,b),spatial.hi(a,b));
}
fn leaf(segments:List<Segment>,start:u32)->Node {
    var box:spatial.Box=segments.at_or(start,empty_segment()).bounds;
    for i in 1..8 {
        if start+i<length(segments) {
            box=spatial.include(box,segments.at_or(start+i,empty_segment()).bounds);
        }
    }
    return Node{bounds:box,first:start,skip:0,leaf:true};
}
// Threaded tree over contiguous path spans. Left before right also means
// first-authored segment wins ties, independently of query or chunk size.
fn tree(segments:List<Segment>)->List<Node> {
    let n=length(segments);
    if n<24 {return [];}
    var count:u32=1;
    for i in 0..16 {if 8*count<n {count=count*2;}}
    let ids=poly.indices(count);
    var nodes:Buffer<Node>=buffer_fill(2*count,blank());
    for k in ids {nodes=nodes.set(k+count,leaf(segments,8*k));}
    for k in ids.drop(1) {
        let i=count-k;
        let a=nodes.at_or(2*i,blank());
        let b=nodes.at_or(2*i+1,blank());
        let box=if b.first>=n {a.bounds} else {spatial.include(a.bounds,b.bounds)};
        nodes=nodes.set(i,Node{bounds:box,first:a.first,skip:0,leaf:false});
    }
    for i in ids.drop(1) {
        let node=nodes.at_or(i,blank());
        let a=nodes.at_or(2*i,blank());
        let b=nodes.at_or(2*i+1,blank());
        nodes=nodes.set(2*i,Node{..a,skip:2*i+1});
        nodes=nodes.set(2*i+1,Node{..b,skip:node.skip});
    }
    return nodes.freeze();
}
pub fn assemble(lines:List<Line>,carry:f64)->Index {
    var out:Buffer<Segment>=Buffer.empty();
    var totals:Buffer<Total>=Buffer.empty();
    var arc:f64=carry;
    for line in lines {
        if line.index==0 {arc=0f64;}
        let delta=r.sub(line.b,line.a);
        let size=m.len(delta);
        if size>eps() {
            out=out.push(Segment{curve:line.curve,index:line.index,a:line.a,delta:delta,
                size:size,start:arc,bounds:limits(line.a,line.b)});
            arc=arc+size;
        }
        if line.last {totals=totals.push(Total{curve:line.curve,size:arc});}
    }
    let segments=out.freeze();
    let box=spatial.enclose(segments.map(fn(s)=>s.bounds));
    return Index{segments:segments,nodes:tree(segments),totals:totals.freeze(),carry:arc,bounds:box};
}
pub fn enclose(boxes:List<spatial.Box>)->spatial.Box {return spatial.enclose(boxes);}
fn lower(b:spatial.Box,p:r.Point)->f64 {
    let outside=spatial.hi(r.sub(b.min,p),r.sub(p,b.max));
    let v=spatial.hi(outside,r.zero());
    return r.dot(v,v);
}
record Best {square:f64,fraction:f64,line:Segment,found:Bool,}
fn check(s:Segment,p:r.Point,best:Best)->Best {
    if lower(s.bounds,p)>best.square {return best;}
    let t=r.sat(r.dot(r.sub(p,s.a),s.delta)/(s.size*s.size));
    let diff=r.sub(p,m.mad(s.a,s.delta,t));
    let d=r.dot(diff,diff);
    if d<best.square||(d==best.square&&!best.found) {
        return Best{square:d,fraction:t,line:s,found:true};
    }
    return best;
}
record Cursor {node:u32,best:Best,}
fn visit(index:Index,p:r.Point,state:Cursor)->Cursor {
    let node=index.nodes.at_or(state.node,blank());
    if node.first>=length(index.segments)||lower(node.bounds,p)>state.best.square {
        return Cursor{..state,node:node.skip};
    }
    if !node.leaf {return Cursor{..state,node:state.node*2};}
    var best:Best=state.best;
    for i in 0..8 {
        if node.first+i<length(index.segments) {
            best=check(index.segments.at_or(node.first+i,empty_segment()),p,best);
        }
    }
    return Cursor{node:node.skip,best:best};
}
fn nearest_in(index:Index,p:r.Point,limit:f64)->Best {
    let first=Best{square:limit,fraction:0f64,line:empty_segment(),found:false};
    if lower(index.bounds,p)>limit {return first;}
    if length(index.nodes)==0 {return foldl(index.segments,first,fn(s)=>fn(prior)=>check(s,p,prior));}
    return repeat_until(length(index.nodes),Cursor{node:1,best:first},fn(c)=>c.node==0,
        fn(i)=>fn(c)=>visit(index,p,c)).best;
}
record Hit {found:Bool,curve:u32,index:u32,distance:f64,square:f64,point:r.Point,tangent:r.Point,arc:f64,}
pub fn nearest(index:Index,p:r.Point,limit:f64)->Hit {
    let best=nearest_in(index,p,limit);
    let s=best.line;
    let tangent=if best.found {r.scale(s.delta,1f64/s.size)} else {r.zero()};
    return Hit{found:best.found,curve:s.curve,index:s.index,distance:sqrt(best.square),square:best.square,
        point:m.mad(s.a,s.delta,best.fraction),tangent:tangent,arc:s.start+best.fraction*s.size};
}
pub fn normalized(arc:f64,total:f64)->f64 {return arc/total;}
pub fn mask(distance:f64,inner:f64,outer:f64,weight:f64)->f64 {
    let t=r.sat((outer-distance)/(outer-inner));
    return t*t*(3f64-2f64*t)*r.sat(weight);
}
pub fn sdf(distance:f64,radius:f64)->f64 {return distance-radius;}

pub fn close(a:r.Point,b:r.Point)->Bool {return m.len(r.sub(a,b))<=eps();}
pub fn midpoint(a:r.Point,b:r.Point)->r.Point {return r.scale(r.add(a,b),0.5f64);}
pub fn divisions(size:f64,step:f64)->f64 {return math.max(1f64,ceil(size/step));}
pub fn subdivisions(a:r.Point,b:r.Point,step:f64)->f64 {return divisions(m.len(r.sub(b,a)),step);}
pub fn interpolate(a:r.Point,b:r.Point,i:f64,n:f64)->r.Point {
    if i==n {return b;}
    return m.mad(a,r.sub(b,a),i/n);
}
pub fn spaced(slot:f64,n:f64)->f64 {return (slot+0.5f64)/n;}
pub fn direction(p:r.Point)->r.Point {return m.unit(p);}
pub fn valid_direction(p:r.Point)->Bool {return m.len(p)>eps();}
record Next {point:r.Point,stride:f64,active:Bool,}
pub fn downstream(p:r.Point,normal:r.Point,gravity:r.Point,travelled:f64,distance:f64,step:f64)->Next {
    let delta=m.mad(gravity,normal,-r.dot(gravity,normal));
    let stride=math.min(step,distance-travelled);
    let active=travelled<distance-eps()&&m.len(delta)>=1e-7f64;
    return Next{point:m.mad(p,m.unit(delta),stride),stride:stride,active:active};
}
pub fn descends(from:r.Point,to:r.Point,gravity:r.Point)->Bool {
    return r.dot(r.sub(to,from),gravity)>eps();
}
