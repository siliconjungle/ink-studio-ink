module StudioGeometryContours;
import "geometry_profile.ink" as poly;
import "js_math.ink" as math;

// The last grid coordinate is pinned to the authored end point. Both
// neighboring cells address shared crossings with the same ordered edge.
record Axis {lo:f64,hi:f64,n:u32,step:f64,}
record Grid {x:Axis,y:Axis,valid:Bool,}
fn axis(lo:f64,hi:f64,count:f64)->Axis {
    let n=u32_from_f64(count).fold(fn(v)=>v,fn(unit)=>0);
    return Axis{lo:lo,hi:hi,n:n,step:if n==0 {0f64} else {(hi-lo)/count}};
}
pub fn grid(x0:f64,y0:f64,x1:f64,y1:f64,size:f64,budget:u32)->Grid {
    let cols=ceil((x1-x0)/size);
    let rows=ceil((y1-y0)/size);
    let valid=cols*rows<=f64_from_u32(budget)&&cols<=500000f64&&rows<=500000f64;
    return Grid{x:axis(x0,x1,cols),y:axis(y0,y1,rows),valid:valid};
}
fn position(a:Axis,index:u32)->f64 {
    if index==a.n {return a.hi;}
    return a.lo+f64_from_u32(index)*a.step;
}
pub fn coordinates(a:Axis,first:u32,count:u32)->List<f64> {
    return poly.indices(count).map(fn(i)=>position(a,first+i));
}
record Crossing {key:u32,x:f64,y:f64,}
record Cell {points:List<Crossing>,pairs:List<u32>,}
record Value {relative:f64,valid:Bool,}
fn empty()->Value {return Value{relative:0f64,valid:false};}
fn slot(a:u32,b:u32,fa:f64,fb:f64)->u32 {
    if fa==0f64 {return 3*a;}
    if fb==0f64 {return 3*b;}
    return 3*a+(if a+1==b {1} else {2});
}
fn cross(g:Grid,a:u32,b:u32,fa:f64,fb:f64)->Crossing {
    let t=if fa==0f64 {0f64} else {if fb==0f64 {1f64} else {1f64/(1f64+math.abs(fb/fa))}};
    let stride=g.x.n+1;
    let x=position(g.x,rem_or(a,stride,0));
    let y=position(g.y,quot_or(a,stride,0));
    let u=position(g.x,rem_or(b,stride,0));
    let v=position(g.y,quot_or(b,stride,0));
    return Crossing{key:slot(a,b,fa,fb),x:x+t*(u-x),y:y+t*(v-y)};
}
fn include(points:List<Crossing>,g:Grid,a:u32,b:u32,fa:f64,fb:f64)->List<Crossing> {
    if (fa<0f64)==(fb<0f64) {return points;}
    return points.concat([cross(g,a,b,fa,fb)]);
}
fn pairs(a:f64,b:f64,d:f64,e:f64,n:u32)->List<u32> {
    if n==2 {return [0,1];}
    if n!=4 {return [];}
    // Normalize all values by one common magnitude before deciding which
    // branches of a bilinear saddle to connect. Products cannot overflow.
    let s=math.max(math.max(math.abs(a),math.abs(b)),math.max(math.abs(d),math.abs(e)));
    let det=(a/s)*(e/s)-(b/s)*(d/s);
    if det>=0f64 {return [0,1,2,3];}
    return [0,3,1,2];
}
fn match_cell(g:Grid,index:u32,va:Value,vb:Value,vd:Value,ve:Value)->Cell {
    if !va.valid||!vb.valid||!vd.valid||!ve.valid {return Cell{points:[],pairs:[]};}
    let d=index+g.x.n+1;
    let top=include([],g,index,index+1,va.relative,vb.relative);
    let right=include(top,g,index+1,d+1,vb.relative,ve.relative);
    let bottom=include(right,g,d,d+1,vd.relative,ve.relative);
    let points=include(bottom,g,index,d,va.relative,vd.relative);
    return Cell{points:points,pairs:pairs(va.relative,vb.relative,vd.relative,ve.relative,length(points))};
}
pub fn strip(g:Grid,first:u32,top:List<Value>,bottom:List<Value>)->List<Cell> {
    if length(top)<2||length(top)!=length(bottom) {return [];}
    var cells:Buffer<Cell>=Buffer.empty();
    var i:u32=0;
    for b in top.drop(1) {
        if rem_or(first+i,g.x.n+1,0)<g.x.n {
            let cell=match_cell(g,first+i,top.at_or(i,empty()),b,bottom.at_or(i,empty()),bottom.at_or(i+1,empty()));
            if length(cell.points)!=0 {cells=cells.push(cell);}
        }
        i=i+1;
    }
    return cells.freeze();
}

// A marked edge is consumed once. At a junction every unused incident edge
// starts a new open path. Only degree-two vertices continue the same path.
record Link {a:u32,b:u32,}
record Neighbor {node:u32,edge:u32,}
record Graph {links:List<Link>,rows:List<List<Neighbor>>,}
fn none()->List<Neighbor> {return [];}
fn graph(count:u32,links:List<Link>)->Graph {
    var rows:Buffer<List<Neighbor>>=buffer_fill(count,none());
    var clean:Buffer<Link>=Buffer.empty();
    var index:u32=0;
    for edge in links {
        let a=rows.at_or(edge.a,none());
        let b=rows.at_or(edge.b,none());
        let duplicate=foldl(a,false,fn(entry)=>fn(seen)=>seen||entry.node==edge.b);
        if edge.a<count&&edge.b<count&&edge.a!=edge.b&&!duplicate {
            clean=clean.push(edge);
            rows=rows.set(edge.a,a.concat([Neighbor{node:edge.b,edge:index}]));
            rows=rows.set(edge.b,b.concat([Neighbor{node:edge.a,edge:index}]));
            index=index+1;
        }
    }
    return Graph{links:clean.freeze(),rows:rows.freeze()};
}
record Path {indices:List<u32>,closed:Bool,}
record Walk {node:u32,edge:u32,indices:Buffer<u32>,used:Buffer<Bool>,}
record Paths {paths:Buffer<Path>,used:Buffer<Bool>,}
fn next_edge(row:List<Neighbor>,prior:u32,end:u32)->u32 {
    if length(row)!=2 {return end;}
    let first=row.at_or(0,Neighbor{node:0,edge:end});
    return if first.edge==prior {row.at_or(1,first).edge} else {first.edge};
}
fn advance(g:Graph,walk:Walk)->Walk {
    let link=g.links.at_or(walk.edge,Link{a:0,b:0});
    let node=if walk.node==link.a {link.b} else {link.a};
    let next=next_edge(g.rows.at_or(node,none()),walk.edge,length(g.links));
    return Walk{node:node,edge:next,indices:walk.indices.push(node),used:walk.used.set(walk.edge,true)};
}
fn walk(g:Graph,prior:Paths,start:u32,edge:u32)->Paths {
    if prior.used.at_or(edge,true) {return prior;}
    let first=Walk{node:start,edge:edge,indices:buffer([start]),used:prior.used};
    let last=repeat_until(length(g.links),first,fn(w)=>w.used.at_or(w.edge,true),fn(i)=>fn(w)=>advance(g,w));
    let path=Path{indices:last.indices.freeze(),closed:last.node==start};
    return Paths{paths:prior.paths.push(path),used:last.used};
}
pub fn stitch(count:u32,links:List<Link>)->List<Path> {
    let g=graph(count,links);
    var result:Paths=Paths{paths:Buffer.empty(),used:buffer_fill(length(g.links),false)};
    var i:u32=0;
    for row in g.rows {
        if length(row)!=2 {
            for item in row {result=walk(g,result,i,item.edge);}
        }
        i=i+1;
    }
    var j:u32=0;
    for edge in g.links {
        result=walk(g,result,edge.a,j);
        j=j+1;
    }
    return result.paths.freeze();
}
