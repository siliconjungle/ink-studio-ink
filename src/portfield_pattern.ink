module StudioPortfieldPattern;
import "geometry_profile.ink" as g;
import "portfield_tiles.ink" as t;

record Pattern {patch:List<u32>,weight:u32,}
record Book {lookup:Map<u64,List<u32>>,rows:Buffer<Pattern>,size:u32,}
record Swatch {data:List<List<u32>>,width:u32,height:u32,size:u32,maximum:u32,symmetry:Bool,}
fn at(values:List<u32>,size:u32,x:u32,z:u32)->u32 {return values.at_or(z*size+x,0);}
fn sample(s:Swatch,x:u32,z:u32,i:u32)->u32 {
    let u=rem_or(x+rem_or(i,s.size,0),s.width,0);
    let v=rem_or(z+quot_or(i,s.size,0),s.height,0);
    return s.data.at_or(v,[]).at_or(u,0);
}
fn rotate(p:List<u32>,size:u32)->List<u32> {
    return g.indices(length(p)).map(fn(i)=>at(p,size,quot_or(i,size,0),size-1-rem_or(i,size,0)));
}
fn flip(p:List<u32>,size:u32)->List<u32> {
    return g.indices(length(p)).map(fn(i)=>at(p,size,size-1-rem_or(i,size,0),quot_or(i,size,0)));
}
fn equal(p:List<u32>,q:List<u32>)->Bool {
    return foldl(g.indices(length(p)),true,fn(i)=>fn(ok)=>ok && p.at_or(i,0)==q.at_or(i,0));
}
fn recordPatch(q:Book,p:List<u32>)->Book {
    let key=t.signature(p);
    let bucket=q.lookup.get_or(key,[]);
    let blank=Pattern{patch:[],weight:0};
    var found:u32=q.size;
    for id in bucket {
        if equal(q.rows.at_or(id,blank).patch,p) {found=id;}
    }
    if found<q.size {
        let old=q.rows.at_or(found,blank);
        return Book{..q,rows:q.rows.set(found,Pattern{..old,weight:old.weight+1})};
    }
    return Book{lookup:q.lookup.set(key,bucket.concat([q.size])),rows:q.rows.push(Pattern{patch:p,weight:1}),size:q.size+1};
}
fn read(q:Book,s:Swatch,i:u32,columns:u32)->Book {
    let x=rem_or(i,columns,0);
    let z=quot_or(i,columns,0);
    let patch=g.indices(s.size*s.size).map(fn(j)=>sample(s,x,z,j));
    if !s.symmetry {return recordPatch(q,patch);}
    var out:Book=q;
    var p:List<u32>=patch;
    for r in g.indices(4) {
        out=recordPatch(out,p);
        out=recordPatch(out,flip(p,s.size));
        p=rotate(p,s.size);
    }
    return out;
}
record Definition {patch:List<List<u32>>,weight:u32,sockets:List<List<u32>>,}
fn definition(row:Pattern,size:u32)->Definition {
    let ids=g.indices(size);
    let patch=ids.map(fn(z)=>ids.map(fn(x)=>at(row.patch,size,x,z)));
    let strip=g.indices(size*(size-1));
    let north=strip.map(fn(i)=>row.patch.at_or(i,0));
    let south=strip.map(fn(i)=>row.patch.at_or(i+size,0));
    let west=strip.map(fn(i)=>row.patch.at_or(i+quot_or(i,size-1,0),0));
    let east=strip.map(fn(i)=>row.patch.at_or(i+quot_or(i,size-1,0)+1,0));
    return Definition{patch:patch,weight:row.weight,sockets:[north,east,south,west]};
}
pub fn learn(s:Swatch,periodic:Bool)->List<Definition> {
    let cols=if periodic {s.width} else {s.width-s.size+1};
    let rows=if periodic {s.height} else {s.height-s.size+1};
    let initial=Book{lookup:Map.empty(),rows:Buffer.empty(),size:0};
    let book=repeat_until(cols*rows,initial,fn(q)=>q.size>s.maximum,fn(i)=>fn(q)=>read(q,s,i,cols));
    if book.size>s.maximum {return [];}
    return book.rows.freeze().map(fn(p)=>definition(p,s.size));
}
record Shape {width:u32,height:u32,}
record Anchor {x:u32,z:u32,tiles:List<u32>,}
record Pin {x:u32,z:u32,value:u32,}
pub fn extent(w:u32,h:u32,size:u32,x:Bool,z:Bool)->Shape {
    return Shape{width:if x {w} else {if w<size {0} else {w-size+1}},height:if z {h} else {if h<size {0} else {h-size+1}}};
}
fn clamp(i:u32,n:u32)->u32 {return if i<n {i} else {n-1};}
fn anchor(p:Pin,grid:Shape,rows:List<Definition>)->Anchor {
    let x=clamp(p.x,grid.width);
    let z=clamp(p.z,grid.height);
    var out:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for row in rows {
        if row.patch.at_or(p.z-z,[]).at_or(p.x-x,0)==p.value {out=out.push(i);}
        i=i+1;
    }
    return Anchor{x:x,z:z,tiles:out.freeze()};
}
pub fn anchors(pins:List<Pin>,grid:Shape,rows:List<Definition>)->List<Anchor> {
    return pins.map(fn(pin)=>anchor(pin,grid,rows));
}
fn value(x:u32,z:u32,grid:Shape,rows:List<Definition>,ids:List<u32>)->u32 {
    let a=clamp(x,grid.width);
    let b=clamp(z,grid.height);
    let id=ids.at_or(b*grid.width+a,0);
    let row=rows.at_or(id,Definition{patch:[],weight:0,sockets:[]});
    return row.patch.at_or(z-b,[]).at_or(x-a,0);
}
pub fn reconstruct(w:u32,h:u32,grid:Shape,rows:List<Definition>,ids:List<u32>)->List<u32> {
    return g.indices(w*h).map(fn(i)=>value(rem_or(i,w,0),quot_or(i,w,0),grid,rows,ids));
}
record Block {x:u32,z:u32,}
pub fn block(i:u32,width:u32)->Block {return Block{x:rem_or(i,width,0),z:quot_or(i,width,0)};}
pub fn fine(b:Block,size:u32)->List<Block> {
    return g.indices(size*size).map(fn(i)=>Block{x:b.x*size+rem_or(i,size,0),z:b.z*size+quot_or(i,size,0)});
}
pub fn parent(x:u32,z:u32,width:u32,size:u32)->u32 {return quot_or(z,size,0)*width+quot_or(x,size,0);}
pub fn expanded(width:u32,height:u32,size:u32)->Shape {return Shape{width:width*size,height:height*size};}
