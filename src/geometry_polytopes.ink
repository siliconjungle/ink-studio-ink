module StudioGeometryPolytopes;
import "geometry_four.ink" as f;
import "geometry_profile.ink" as p;
import "geometry_math.ink" as m;
import "js_math.ink" as math;

record Raw {vertices:List<List<f64>>,edges:List<List<u32>>,cells:List<List<u32>>,}
record Edge {a:u32,b:u32,}
record Cell {vertices:List<u32>,edges:List<u32>,normal:List<f64>,origin:List<f64>,}
record Solid {vertices:List<List<f64>>,edges:List<Edge>,cells:List<Cell>,radius:f64,}
record Built {solid:Solid,error:String,}
fn vertex(points:List<List<f64>>,i:u32)->List<f64> {return points.at_or(i,[]);}
fn reject(message:String)->Built {
    return Built{solid:Solid{vertices:[],edges:[],cells:[],radius:0f64},error:message};
}
fn center(points:List<List<f64>>)->List<f64> {
    let weight=1f64/f64_from_u32(length(points));
    return foldl(points,f.zero(),fn(v)=>fn(c)=>f.mad(c,v,weight));
}
fn extent(points:List<List<f64>>,mid:List<f64>)->f64 {
    return foldl(points,0f64,fn(v)=>fn(size)=>math.max(size,math.hypot_all(f.sub(v,mid))));
}
fn duplicate(points:List<List<f64>>,i:u32)->Bool {
    let a=vertex(points,i);
    var repeated:Bool=false;
    for b in points.take(i) {
        if f.at(a,0)==f.at(b,0)&&f.at(a,1)==f.at(b,1)&&f.at(a,2)==f.at(b,2)&&f.at(a,3)==f.at(b,3) {repeated=true;}
    }
    return repeated;
}
record Links {edges:List<Edge>,error:String,}
fn links(raw:Raw)->Links {
    var edges:Buffer<Edge>=Buffer.empty();
    var seen:Map<u32,Bool>=Map.empty();
    var error:String="";
    for pair in raw.edges {
        if error=="" {
            let i=pair.at_or(0,0);
            let j=pair.at_or(1,0);
            let a=if i<j {i} else {j};
            let b=if i<j {j} else {i};
            let key=a*512+b;
            if length(pair)!=2||a==b||b>=length(raw.vertices) {error="edges need two distinct vertex indices";}
            else {if seen.get_or(key,false) {error="edges must be unique";}}
            seen=seen.set(key,true);
            edges=edges.push(Edge{a:a,b:b});
        }
    }
    return Links{edges:edges.freeze(),error:error};
}

fn normal(axes:List<List<f64>>,center:List<f64>,origin:List<f64>)->List<f64> {
    var candidate:List<f64>=[];
    var best:f64= -1f64;
    for v in f.unit() {
        let q=f.residual(v,axes);
        let size=math.hypot_all(q);
        if size>best {candidate=q;best=size;}
    }
    let n=f.scale(candidate,1f64/best);
    return if f.dot(f.sub(center,origin),n)>0f64 {f.scale(n,-1f64)} else {n};
}
fn equal(a:List<u32>,b:List<u32>)->Bool {
    if length(a)!=length(b) {return false;}
    return repeat_until(length(a),true,fn(valid)=>!valid,
        fn(i)=>fn(valid)=>a.at_or(i,0)==b.at_or(i,0));
}
fn valid(ids:List<u32>,n:u32)->Bool {
    if length(ids)<4||length(ids)>n {return false;}
    var before:u32=n;
    var ok:Bool=true;
    for i in ids {
        if i==before||i>=n {ok=false;}
        before=i;
    }
    return ok;
}
record Domain {points:List<List<f64>>,edges:List<Edge>,center:List<f64>,epsilon:f64,}
record Boundary {cells:List<Cell>,error:String,}
fn fail(s:Boundary,message:String)->Boundary {return Boundary{..s,error:message};}
fn boundary(domain:Domain,ids:List<u32>,n:List<f64>,origin:List<f64>,s:Boundary)->Boundary {
    var members:Map<u32,Bool>=Map.empty();
    for i in ids {members=members.set(i,true);}
    var valid:Bool=true;
    var j:u32=0;
    for v in domain.points {
        let distance=f.dot(f.sub(v,origin),n);
        let supported=if members.get_or(j,false) {m.abs(distance)<=domain.epsilon} else {distance< -domain.epsilon};
        if !supported {valid=false;}
        j=j+1;
    }
    if !valid {return fail(s,"a cell must list all vertices on its convex supporting plane");}
    var edges:Buffer<u32>=Buffer.empty();
    var id:u32=0;
    for e in domain.edges {
        if members.get_or(e.a,false)&&members.get_or(e.b,false) {edges=edges.push(id);}
        id=id+1;
    }
    let cell=Cell{vertices:ids,edges:edges.freeze(),normal:n,origin:origin};
    return Boundary{cells:s.cells.concat([cell]),error:""};
}
fn cell(domain:Domain,indices:List<u32>,s:Boundary)->Boundary {
    let ids=indices.sort();
    if !valid(ids,length(domain.points)) {return fail(s,"cells need distinct vertex indices");}
    if length(s.cells.filter(fn(c)=>equal(c.vertices,ids)))>0 {return fail(s,"cells must be unique");}
    let points=ids.map(fn(i)=>vertex(domain.points,i));
    let axes=f.span(points,domain.epsilon);
    if length(axes)!=3 {return fail(s,"each cell must span a 3D supporting hyperplane");}
    let origin=vertex(points,0);
    return boundary(domain,ids,normal(axes,domain.center,origin),origin,s);
}
fn incident(domain:Domain,cells:List<Cell>)->Bool {
    var points:Buffer<u32>=buffer_fill(length(domain.points),0);
    var edges:Buffer<u32>=buffer_fill(length(domain.edges),0);
    for c in cells {
        for i in c.vertices {
            let n=points.at_or(i,0);
            points=points.set(i,n+1);
        }
        for j in c.edges {
            let n=edges.at_or(j,0);
            edges=edges.set(j,n+1);
        }
    }
    let missing=points.freeze().filter(fn(n)=>n<4);
    let open=edges.freeze().filter(fn(n)=>n<3);
    return length(missing)==0&&length(domain.edges)>0&&length(open)==0;
}
pub fn polytope(raw:Raw,tolerance:f64,custom:Bool)->Built {
    let mid=center(raw.vertices);
    let radius=extent(raw.vertices,mid);
    let eps=if custom {tolerance} else {radius*1e-9f64};
    if !is_finite(eps)||eps<=0f64||length(f.span(raw.vertices,eps))!=4 {
        return reject("polytope vertices must span four dimensions at the supplied tolerance");
    }
    let overlap=repeat_until(length(raw.vertices),false,fn(hit)=>hit,fn(i)=>fn(hit)=>duplicate(raw.vertices,i));
    if overlap {return reject("polytope vertices must be distinct");}
    let pairs=links(raw);
    if pairs.error!="" {return reject(pairs.error);}
    let domain=Domain{points:raw.vertices,edges:pairs.edges,center:mid,epsilon:eps};
    let start=Boundary{cells:[],error:""};
    let sides=repeat_until(length(raw.cells),start,fn(s)=>s.error!="",
        fn(i)=>fn(s)=>cell(domain,raw.cells.at_or(i,[]),s));
    if sides.error!="" {return reject(sides.error);}
    if !incident(domain,sides.cells) {return reject("vertices and edges must belong to the boundary cells");}
    return Built{solid:Solid{vertices:raw.vertices,edges:pairs.edges,cells:sides.cells,radius:radius},error:""};
}
pub fn field(cells:List<Cell>,point:List<f64>)->f64 {
    let start= -f64_from_bits(9218868437227405312);
    return foldl(cells,start,fn(c)=>fn(distance)=>math.max(distance,f.dot(f.sub(point,c.origin),c.normal)));
}

record Plane {axis:List<f64>,depth:f64,}
fn signs(mask:u32)->List<f64> {
    let one:u32=1;
    return p.indices(4).map(fn(i)=>if (mask&wrapping_shl(one,i))!=0 {1f64} else {-1f64});
}
fn planes(diagonal:Bool)->List<Plane> {
    var out:Buffer<Plane>=Buffer.empty();
    for axis in f.unit() {
        out=out.push(Plane{axis:axis,depth:1f64});
        out=out.push(Plane{axis:f.scale(axis,-1f64),depth:1f64});
    }
    if diagonal {
        for i in 0..16 {out=out.push(Plane{axis:signs(i),depth:2f64});}
    }
    return out.freeze();
}
fn corners()->List<List<f64>> {
    let axes=f.unit();
    var points:Buffer<List<f64>>=Buffer.empty();
    for i in 0..4 {
        for j in 0..4 {
            if i<j {
                for a in [-1f64,1f64] {
                    for b in [-1f64,1f64] {
                        points=points.push(f.mad(f.scale(vertex(axes,i),a),vertex(axes,j),b));
                    }
                }
            }
        }
    }
    return points.freeze();
}
fn regularEdges(points:List<List<f64>>,squared:f64)->List<List<u32>> {
    let ids=p.indices(length(points));
    var pairs:Buffer<List<u32>>=Buffer.empty();
    for i in ids {
        for j in ids.drop(i+1) {
            let delta=f.sub(vertex(points,i),vertex(points,j));
            if f.dot(delta,delta)==squared {pairs=pairs.push([i,j]);}
        }
    }
    return pairs.freeze();
}
pub fn regular(radius:f64,diagonal:Bool)->Built {
    let points=if diagonal {corners()} else {p.indices(16).map(fn(i)=>signs(i))};
    let links=regularEdges(points,if diagonal {2f64} else {4f64});
    let ids=p.indices(length(points));
    let cells=planes(diagonal).map(fn(plane)=>ids.filter(fn(i)=>f.dot(vertex(points,i),plane.axis)==plane.depth));
    let factor=radius/(if diagonal {sqrt(2f64)} else {2f64});
    let raw=Raw{vertices:points.map(fn(v)=>f.scale(v,factor)),edges:links,cells:cells};
    return polytope(raw,0f64,false);
}
