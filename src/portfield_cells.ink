module StudioPortfieldCells;
import "portfield_boundary.ink" as b;
import "geometry_profile.ink" as g;
import "js_math.ink" as m;
record Box {x:f64,y:f64,u:f64,v:f64,}
record Hole {box:Box,planes:List<b.Plane>,}
record Split {inside:List<g.UV>,outside:List<g.UV>,}
record Path {key:u32,poly:List<g.UV>,error:u32,}
record Fragments {rows:List<List<g.UV>>,used:u32,error:u32,}
record Cut {inside:List<g.UV>,parts:Buffer<List<g.UV>>,used:u32,}
record Piece {key:u32,polygon:List<List<f64>>,}
record Product {pieces:List<Piece>,error:u32,}
fn point(v:List<f64>)->g.UV {return g.uv(v.at_or(0,0f64),v.at_or(1,0f64));}
fn bounds(v:List<g.UV>)->Box {
    let first=b.at(v,0);
    return foldl(v,Box{x:first.x,y:first.y,u:first.x,v:first.y},fn(p)=>fn(q)=>Box{x:m.min(q.x,p.x),y:m.min(q.y,p.y),u:m.max(q.u,p.x),v:m.max(q.v,p.y)});
}
fn overlaps(a:Box,h:Box)->Bool {return a.x<h.u && a.u>h.x && a.y<h.v && a.v>h.y;}
pub fn convex(raw:List<List<f64>>)->b.Shape {return b.convex(raw);}
pub fn hole(s:b.Shape)->Hole {return Hole{box:bounds(s.vertices),planes:s.planes};}
pub fn inset(lo:List<f64>,hi:List<f64>)->List<g.UV> {
    let a=point(lo);
    let z=point(hi);
    return [a,g.uv(z.x,a.y),z,g.uv(a.x,z.y)];
}
fn split(p:List<g.UV>,s:b.Plane)->Split {
    let inside=b.cut(p,s);
    if length(inside)==0 {return Split{inside:[],outside:[]};}
    let reverse=b.Plane{a:s.a,dx:-s.dx,dy:-s.dy};
    let any=foldl(p,false,fn(q)=>fn(v)=>v || b.side(s,q)< -1e-8f64);
    return Split{inside:inside,outside:if any {b.cut(p,reverse)} else {[]}};
}
fn cut(q:Cut,s:b.Plane,limit:u32)->Cut {
    let used=q.used+length(q.inside);
    if used>limit {return Cut{..q,used:used};}
    let hit=split(q.inside,s);
    let parts=if length(hit.outside)>0 {q.parts.push(hit.outside)} else {q.parts};
    return Cut{inside:hit.inside,parts:parts,used:used};
}
fn subtract(p:List<g.UV>,h:Hole,used:u32,limit:u32)->Fragments {
    if !overlaps(bounds(p),h.box) {return Fragments{rows:[p],used:used,error:0};}
    var q:Cut=Cut{inside:p,parts:Buffer.empty(),used:used};
    for s in h.planes {
        if length(q.inside)>0 && q.used<=limit {q=cut(q,s,limit);}
    }
    let parts=q.parts.freeze();
    return Fragments{rows:if length(q.inside)==0 {[p]} else {parts},used:q.used,error:if q.used>limit {5} else {0}};
}
record Gather {used:u32,count:u32,error:u32,rows:Buffer<List<g.UV>>,}
fn collect(q:Gather,h:Hole,p:List<g.UV>,limit:u32,budget:u32)->Gather {
    if q.error!=0 {return q;}
    let part=subtract(p,h,q.used,limit);
    let count=q.count+length(part.rows);
    let err=if part.error==0 && count>budget {6} else {part.error};
    var rows:Buffer<List<g.UV>>=q.rows;
    for v in part.rows {rows=rows.push(v);}
    return Gather{rows:rows,count:count,used:part.used,error:err};
}
fn subtractAll(q:Fragments,h:Hole,limit:u32,budget:u32)->Fragments {
    let start=Gather{used:q.used,count:0,error:0,rows:Buffer.empty()};
    let out=foldl(q.rows,start,fn(p)=>fn(v)=>collect(v,h,p,limit,budget));
    return Fragments{rows:out.rows.freeze(),used:out.used,error:out.error};
}
fn fragments(raw:Path,planes:List<b.Plane>,holes:List<Hole>,prior:u32,limit:u32,budget:u32)->Fragments {
    var p:List<g.UV>=raw.poly;
    var used:u32=prior;
    for s in planes {
        if length(p)>0 && used<=limit {
            used=used+length(p);
            p=b.cut(p,s);
        }
    }
    if used>limit {return Fragments{rows:[],used:used,error:5};}
    if length(p)==0 {return Fragments{rows:[],used:used,error:0};}
    let box=bounds(p);
    var out:Fragments=Fragments{rows:[p],used:used,error:0};
    for h in holes {
        if length(out.rows)>0 && out.error==0 && overlaps(box,h.box) {out=subtractAll(out,h,limit,budget);}
    }
    return out;
}
record Plan {used:u32,count:u32,error:u32,pieces:Buffer<Piece>,}
fn add(q:Plan,p:Path,planes:List<b.Plane>,holes:List<Hole>,limit:u32,budget:u32)->Plan {
    if q.error!=0 {return q;}
    if p.error!=0 {return Plan{..q,error:p.error};}
    let cut=fragments(p,planes,holes,q.used,limit,budget-q.count);
    let count=q.count+length(cut.rows);
    let err=if cut.error==0 && count>budget {6} else {cut.error};
    var pieces:Buffer<Piece>=q.pieces;
    for v in cut.rows {pieces=pieces.push(Piece{key:p.key,polygon:v.map(fn(a)=>[a.x,a.y])});}
    return Plan{pieces:pieces,used:cut.used,count:count,error:err};
}
pub fn clip(paths:List<Path>,planes:List<b.Plane>,holes:List<Hole>,limit:u32,budget:u32)->Product {
    let start=Plan{used:0,count:0,error:0,pieces:Buffer.empty()};
    let out=foldl(paths,start,fn(p)=>fn(q)=>add(q,p,planes,holes,limit,budget));
    return Product{pieces:out.pieces.freeze(),error:out.error};
}
fn includes(raw:List<List<f64>>,p:g.UV)->Bool {
    let poly=raw.map(fn(x)=>point(x));
    var valid:Bool=true;
    for i in g.indices(length(poly)) {
        let a=b.at(poly,i);
        let z=b.at(poly,i+1);
        if b.cross(a,z,p)< -1e-8f64*m.hypot(z.x-a.x,z.y-a.y) {valid=false;}
    }
    return valid;
}
pub fn contains(polys:List<List<List<f64>>>,p:List<f64>)->Bool {
    return foldl(polys,false,fn(raw)=>fn(ok)=>ok || includes(raw,point(p)));
}
record Selection {indices:List<u32>,count:u32,}
pub fn exclude(counts:List<u32>,omit:List<Bool>)->Selection {
    let ids=g.indices(length(counts)).filter(fn(i)=>!omit.at_or(i,false));
    let zero:u32=0;
    return Selection{indices:ids,count:foldl(ids,zero,fn(i)=>fn(q)=>q+counts.at_or(i,0))};
}
