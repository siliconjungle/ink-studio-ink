module StudioPortfieldColumns;
import "portfield_wet_math.ink" as wet;
import "geometry_profile.ink" as g;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "portfield_sample.ink" as s;
record Grid {min:List<f64>,max:List<f64>,dx:f64,dz:f64,nx:u32,nz:u32,}
record Column {bed:f64,surface:f64,current:List<f64>,}
record Body {grid:Grid,cells:List<Column>,water:List<u32>,}
record Particle {position:List<f64>,current:List<f64>,}
fn at(xs:List<f64>,i:u32)->f64 {return xs.at_or(i,0f64);}
fn f(x:u32)->f64 {return f64_from_u32(x);}
fn empty()->Column {return Column{bed:0f64,surface:0f64,current:[0f64,0f64]};}
pub fn grid(lo:List<f64>,hi:List<f64>,nx:u32,nz:u32)->Grid {
    let a=lo.map(fn(x)=>m.fround(x));
    let b=hi.map(fn(x)=>m.fround(x));
    return Grid{min:a,max:b,nx:nx,nz:nz,dx:m.fround((at(b,0)-at(a,0))/f(nx)),dz:m.fround((at(b,1)-at(a,1))/f(nz))};
}
fn pack(raw:Column)->Column {
    let a=m.fround(raw.bed);
    let b=m.fround(raw.surface);
    return if b>a {Column{bed:a,surface:b,current:raw.current.map(fn(x)=>m.fround(x))}} else {empty()};
}
pub fn body(c:Grid,raw:List<Column>)->Body {
    let cells=raw.map(fn(q)=>pack(q));
    return Body{grid:c,cells:cells,water:g.indices(length(cells)).filter(fn(i)=>cells.at_or(i,empty()).surface>cells.at_or(i,empty()).bed)};
}
pub fn index(c:Grid,x:f64,z:f64)->u32 {
    if x<at(c.min,0) || x>=at(c.max,0) || z<at(c.min,1) || z>=at(c.max,1) {return c.nx*c.nz;}
    let col=m.min(f(c.nx-1),floor((x-at(c.min,0))/c.dx));
    let row=m.min(f(c.nz-1),floor((z-at(c.min,1))/c.dz));
    return n.uint32(row)*c.nx+n.uint32(col);
}
record Query {bed:f64,surface:f64,current:List<f64>,depth:f64,}
pub fn column(c:Column)->Query {
    return Query{bed:c.bed,surface:c.surface,current:[at(c.current,0),0f64,at(c.current,1)],depth:c.surface-c.bed};
}
fn has(b:Body,x:f64,z:f64)->Bool {
    let c=b.grid;
    if x<0f64 || z<0f64 || x>=f(c.nx) || z>=f(c.nz) {return false;}
    let row=b.cells.at_or(n.uint32(z)*c.nx+n.uint32(x),empty());
    return row.surface>row.bed;
}
pub fn shoreline(b:Body)->List<List<List<f64>>> {
    let c=b.grid;
    var edges:Buffer<List<List<f64>>>=Buffer.empty();
    for i in b.water {
        let x=f(rem_or(i,c.nx,0));
        let z=floor(f(i)/f(c.nx));
        let y=b.cells.at_or(i,empty()).surface;
        if !has(b,x-1f64,z) {edges=edges.push(wet.edge(x,z+1f64,x,z,y,c.min,c.max,c.dx,c.dz));}
        if !has(b,x+1f64,z) {edges=edges.push(wet.edge(x+1f64,z,x+1f64,z+1f64,y,c.min,c.max,c.dx,c.dz));}
        if !has(b,x,z-1f64) {edges=edges.push(wet.edge(x,z,x+1f64,z,y,c.min,c.max,c.dx,c.dz));}
        if !has(b,x,z+1f64) {edges=edges.push(wet.edge(x+1f64,z+1f64,x,z+1f64,y,c.min,c.max,c.dx,c.dz));}
    }
    return edges.freeze();
}
fn particle(b:Body,key:u32,k:u32)->Particle {
    let c=b.grid;
    let i=b.water.at_or(n.uint32(floor(s.random(key,k)*f(length(b.water)))),0);
    let cell=b.cells.at_or(i,empty());
    let x=at(c.min,0)+(f(rem_or(i,c.nx,0))+0.1f64+0.8f64*s.random(key,k+1))*c.dx;
    let z=at(c.min,1)+(floor(f(i)/f(c.nx))+0.1f64+0.8f64*s.random(key,k+2))*c.dz;
    let y=cell.bed+(cell.surface-cell.bed)*(0.1f64+0.8f64*s.random(key,k+3));
    return Particle{position:[x,y,z],current:column(cell).current};
}
pub fn particles(b:Body,chars:List<u32>,seed:u32,count:u32)->List<Particle> {
    let key=s.seed(chars,seed);
    if length(b.water)==0 {return [];}
    return g.indices(count).map(fn(i)=>particle(b,key,4*i));
}
pub fn wetDepth(depth:f64)->Bool {return depth>0f64;}
record Group {physical:List<u32>,pockets:List<u32>,}
pub fn combine(inputs:List<Group>)->Group {
    var bodies:Buffer<u32>=Buffer.empty();
    var pockets:Buffer<u32>=Buffer.empty();
    for q in inputs {
        for i in q.physical {bodies=bodies.push(i);}
        for i in q.pockets {pockets=pockets.push(i);}
    }
    return Group{physical:bodies.freeze(),pockets:pockets.freeze()};
}
record Extent {min:List<f64>,max:List<f64>,layered:Bool,}
record Scene {physical:List<u32>,left:u32,right:u32,}
fn overlap(a:Extent,b:Extent)->Bool {
    return foldl(g.indices(3),true,fn(i)=>fn(ok)=>ok && at(a.min,i)<at(b.max,i) && at(a.max,i)>at(b.min,i));
}
pub fn scene(boxes:List<Extent>)->Scene {
    let blank=Extent{min:[],max:[],layered:false};
    let physical=g.indices(length(boxes)).filter(fn(i)=>boxes.at_or(i,blank).layered || at(boxes.at_or(i,blank).min,1)<at(boxes.at_or(i,blank).max,1));
    var left:u32=0;
    var right:u32=0;
    for i in physical {
        for j in physical {
            if i<j && left==right && overlap(boxes.at_or(i,blank),boxes.at_or(j,blank)) {left=i;right=j;}
        }
    }
    return Scene{physical:physical,left:left,right:right};
}

record Layer {top:f64,kind:u32,label:u32,}
record Hit {index:u32,distance:f64,top:f64,}
pub fn probe(rows:List<Layer>,y:f64,kind:u32,label:u32)->Hit {
    var result:Hit=Hit{index:length(rows),distance:1f64,top:0f64};
    var extend:Bool=false;
    for i in g.indices(length(rows)) {
        let row=rows.at_or(i,Layer{top:0f64,kind:0,label:0});
        if result.index==length(rows) && y<row.top {
            let inside=row.kind==kind && row.label==label;
            result=Hit{index:i,distance:if inside {-1f64} else {1f64},top:row.top};
            extend=true;
        } else {
            if extend {
                extend=row.kind==1;
                if extend {result=Hit{..result,top:row.top};}
            }
        }
    }
    return result;
}
