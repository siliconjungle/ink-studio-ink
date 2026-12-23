module StudioPortfieldMapped;
import "portfield_maps.ink" as maps;
import "portfield_plane.ink" as p;
import "geometry_profile.ink" as g;
import "js_math.ink" as m;
import "js_number.ink" as n;

record Options {matrix:maps.Matrix,pole:List<f64>,uv:Bool,clamp:Bool,i:u32,j:u32,limit:f64,}
record Vertex {raw:List<f64>,dest:List<f64>,}
record Mesh {points:List<f64>,uvs:List<f64>,triangles:List<u32>,dropped:u32,}
fn bound(x:f64,a:f64,b:f64,c:f64)->Bool {return x>=m.min(a,m.min(b,c)) && x<=m.max(a,m.max(b,c));}
fn cross(q:List<f64>,a:List<f64>,b:List<f64>)->f64 {return p.cross(p.sub(b,a),p.sub(q,a));}
fn contains(q:List<f64>,u:List<f64>,v:List<f64>,w:List<f64>)->Bool {
    if length(q)==0 {return false;}
    if !bound(maps.x(q),maps.x(u),maps.x(v),maps.x(w)) || !bound(maps.y(q),maps.y(u),maps.y(v),maps.y(w)) {return false;}
    let i=cross(q,u,v);
    let j=cross(q,v,w);
    let k=cross(q,w,u);
    return (i>=0f64 && j>=0f64 && k>=0f64) || (i<=0f64 && j<=0f64 && k<=0f64);
}
fn valid(x:f64,c:Options)->Bool {return if c.uv {x>=0f64 && x<=1f64} else {m.abs(x)<=c.limit};}
fn vertex(c:Options,z:List<f64>,k:u32)->Vertex {
    let at=k*(if c.uv {2} else {3});
    let raw=[z.at_or(at+c.i,0f64),z.at_or(at+c.j,0f64)];
    let hit=maps.evaluate(c.matrix,raw);
    if c.clamp {return Vertex{raw:raw,dest:hit.map(fn(x)=>m.max(0f64,m.min(1f64,x)))};}
    return Vertex{raw:raw,dest:if valid(maps.x(hit),c) && valid(maps.y(hit),c) {hit} else {[]}};
}
fn value(row:Vertex,axis:u32,c:Options,original:f64)->f64 {
    if axis==c.i {return maps.x(row.dest);}
    return if axis==c.j {maps.y(row.dest)} else {original};
}
record Topology {active:List<u32>,tris:List<u32>,dropped:u32,}
fn reject(rows:List<Vertex>,u:u32,v:u32,w:u32,pole:List<f64>)->Bool {
        let empty=Vertex{raw:[],dest:[]};
        let x=rows.at_or(u,empty);
        let y=rows.at_or(v,empty);
        let z=rows.at_or(w,empty);
        return length(x.dest)*length(y.dest)*length(z.dest)==0 || contains(pole,x.raw,y.raw,z.raw);
}
fn topology(c:Options,rows:List<Vertex>,ids:List<u32>,count:u32,faces:u32)->Topology {
    let empty=Vertex{raw:[],dest:[]};
    var indices:Buffer<u32>=buffer_fill(count,count);
    var active:Buffer<u32>=Buffer.empty();
    var tris:Buffer<u32>=Buffer.empty();
    var size:u32=0;
    var dropped:u32=0;
    for j in g.indices(faces) {
        let i=j*3;
        let u=ids.at_or(i,0);
        let v=ids.at_or(i+1,0);
        let w=ids.at_or(i+2,0);
        if reject(rows,u,v,w,c.pole) {
            dropped=dropped+1;
        } else {
            for id in [u,v,w] {
                if indices.at_or(id,count)==count {
                    indices=indices.set(id,size);
                    active=active.push(id);
                    size=size+1;
                }
            }
            let flip=c.matrix.mirror && !c.uv;
            tris=tris.push(indices.at_or(u,0)).push(indices.at_or(if flip {w} else {v},0)).push(indices.at_or(if flip {v} else {w},0));
        }
    }
    return Topology{active:active.freeze(),tris:tris.freeze(),dropped:dropped};
}
pub fn mesh(c:Options,points:List<f64>,uvs:List<f64>,ids:List<u32>,count:u32,faces:u32)->Mesh {
    let input=if c.uv {uvs} else {points};
    let rows=g.indices(count).map(fn(i)=>vertex(c,input,i));
    let empty=Vertex{raw:[],dest:[]};
    let result=topology(c,rows,ids,count,faces);
    var xyz:Buffer<f64>=Buffer.empty();
    var tex:Buffer<f64>=Buffer.empty();
    for id in result.active {
        let row=rows.at_or(id,empty);
        for axis in g.indices(3) {
            let old=points.at_or(id*3+axis,0f64);
            xyz=xyz.push(if c.uv {old} else {value(row,axis,c,old)});
        }
        for axis in g.indices(2) {
            let old=uvs.at_or(id*2+axis,0f64);
            tex=tex.push(if c.uv {value(row,axis,c,old)} else {old});
        }
    }
    return Mesh{points:xyz.freeze(),uvs:tex.freeze(),triangles:result.tris,dropped:result.dropped};
}
record Box {lo:List<f64>,hi:List<f64>,w:f64,h:f64,}
pub fn scan(c:Box,row:f64)->List<List<f64>> {
    let size=p.sub(c.hi,c.lo);
    let y=maps.y(c.lo)+maps.y(size)*((row+0.5f64)/c.h);
    return g.indices(n.uint32(c.w)).map(fn(i)=>[maps.x(c.lo)+maps.x(size)*((f64_from_u32(i)+0.5f64)/c.w),y]);
}
record Tap {indices:List<u32>,fx:f64,fy:f64,}
fn tap(c:Box,pos:List<f64>,linear:Bool)->Tap {
    let size=p.sub(c.hi,c.lo);
    let u=(maps.x(pos)-maps.x(c.lo))/maps.x(size);
    let v=(maps.y(pos)-maps.y(c.lo))/maps.y(size);
    if length(pos)==0 || u<0f64 || v<0f64 || u>1f64 || v>1f64 {return Tap{indices:[],fx:0f64,fy:0f64};}
    let shift=if linear {0.5f64} else {0f64};
    let x=m.max(0f64,m.min(c.w-1f64,u*c.w-shift));
    let y=m.max(0f64,m.min(c.h-1f64,v*c.h-shift));
    let i=n.uint32(floor(x)+c.w*floor(y));
    let right:u32=if floor(x)+1f64<c.w {1} else {0};
    let down=if floor(y)+1f64<c.h {n.uint32(c.w)} else {0};
    return Tap{indices:if linear {[i,i+right,i+down,i+right+down]} else {[i]},fx:x-floor(x),fy:y-floor(y)};
}
pub fn taps(c:Box,coords:List<List<f64>>,linear:Bool)->List<Tap> {return coords.map(fn(q)=>tap(c,q,linear));}
fn sample(rows:List<List<f64>>,i:u32,k:u32)->f64 {return rows.at_or(i,[]).at_or(k,0f64);}
fn pixel(q:Tap,rows:List<List<f64>>,bg:List<f64>)->List<f64> {
    if length(rows)<4 {return rows.at_or(0,bg);}
    let a=sample(rows,0,3)*(1f64-q.fx)*(1f64-q.fy);
    let b=sample(rows,1,3)*q.fx*(1f64-q.fy);
    let c=sample(rows,2,3)*(1f64-q.fx)*q.fy;
    let d=sample(rows,3,3)*q.fx*q.fy;
    let total=a+b+c+d;
    let opacity=n.round(total);
    if opacity==0f64 {return [0f64,0f64,0f64,0f64];}
    return g.indices(4).map(fn(k)=>if k==3 {opacity} else {n.round((a*sample(rows,0,k)+b*sample(rows,1,k)+c*sample(rows,2,k)+d*sample(rows,3,k))/total)});
}
pub fn pixels(q:List<Tap>,rows:List<List<List<f64>>>,bg:List<f64>)->List<List<f64>> {
    return q.map_indexed(fn(i)=>fn(t)=>pixel(t,rows.at_or(i,[]),bg));
}
