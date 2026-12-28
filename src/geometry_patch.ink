module StudioGeometryPatch;
import "std:binary64_decimal" as decimal;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "physics_terrain.ink" as terrain;
import "noise.ink" as noise;
import "js_math.ink" as math;

// A patch draw depends only on its serialized rectangle and the user seed.
// Passing the running hash between chunks keeps long UTF-16 keys bounded.
pub fn hash(units:List<u32>,seed:u32)->u32 {
    return foldl(units,seed,fn(unit)=>fn(h)=>(h^unit)*16777619);
}
pub fn hash01(value:u32)->f64 {return noise.fraction(terrain.finish(value));}

record UV { u:f64,v:f64, }
record Window { x0:f64,x1:f64,y0:f64,y1:f64, }
record Region { window:Window,ids:List<u32>, }
record Decision { children:List<Region>,blocked:Bool, }
record ErrorMeasure { extent:f64,offset:f64,bend:f64, }
fn uv(x:f64,y:f64)->UV {return UV{u:x,v:y};}
fn window(x0:f64,x1:f64,y0:f64,y1:f64)->Window {return Window{x0:x0,x1:x1,y0:y0,y1:y1};}
fn partition(a:f64,b:f64,i:u32,n:u32)->f64 {return a+(b-a)*f64_from_u32(i)/f64_from_u32(n);}
pub fn cell(w:Window,i:u32,j:u32,nx:u32,ny:u32)->Window {
    return window(partition(w.x0,w.x1,i,nx),partition(w.x0,w.x1,i+1,nx),
        partition(w.y0,w.y1,j,ny),partition(w.y0,w.y1,j+1,ny));
}
pub fn probes(w:Window)->List<UV> {
    let x=(w.x0+w.x1)/2f64;
    let y=(w.y0+w.y1)/2f64;
    return [uv(w.x0,y),uv(w.x1,y),uv(x,w.y0),uv(x,w.y1),uv(x,y)];
}
fn sagitta(a:r.Point,b:r.Point,mid:r.Point)->f64 {
    let line=r.sub(b,a);
    let length2=r.dot(line,line);
    if length2<1e-20f64 {return 0f64;}
    let offset=r.sub(mid,a);
    let bend=m.mad(offset,line,-r.dot(line,offset)/length2);
    return 8f64*m.len(bend)/length2;
}
fn at(points:List<r.Point>,i:u32)->r.Point {return points.at_or(i,r.zero());}
fn error(points:List<r.Point>,i:u32,j:u32,k:u32,curved:Bool)->ErrorMeasure {
    let a=at(points,k);
    let b=at(points,k+1);
    let mid=at(points,8);
    let chord=math.max(m.dist(at(points,0),at(points,i)),m.dist(at(points,j),at(points,2)));
    let span=math.max(2f64*m.dist(a,mid),2f64*m.dist(mid,b));
    return ErrorMeasure{extent:math.max(chord,span),offset:m.dist(mid,r.scale(r.add(a,b),0.5f64)),
        bend:if curved {sagitta(a,b,mid)} else {0f64}};
}
fn region(w:Window,ids:List<u32>)->Region {return Region{window:w,ids:ids};}
fn children(w:Window,x:f64,y:f64,horizontal:Bool)->List<Region> {
    if horizontal {
        return [region(window(w.x0,x,w.y0,w.y1),[0,6,7,3]),region(window(x,w.x1,w.y0,w.y1),[6,1,2,7])];
    }
    return [region(window(w.x0,w.x1,w.y0,y),[0,1,5,4]),region(window(w.x0,w.x1,y,w.y1),[4,5,2,3])];
}
pub fn decide(w:Window,points:List<r.Point>,spacing:f64,curvature:f64,depth:u32,maxDepth:u32)->Decision {
    let u=error(points,1,3,4,curvature!=0f64);
    let v=error(points,3,1,6,curvature!=0f64);
    let target=spacing/math.min(8f64,1f64+curvature*spacing*math.max(u.bend,v.bend));
    let splitU=u.extent>target||u.offset>spacing*0.12f64;
    let splitV=v.extent>target||v.offset>spacing*0.12f64;
    if !splitU && !splitV {return Decision{children:[],blocked:false};}
    let x=(w.x0+w.x1)/2f64;
    let y=(w.y0+w.y1)/2f64;
    let blocked=depth>=maxDepth || x==w.x0 || x==w.x1 || y==w.y0 || y==w.y1;
    let horizontal=splitU&&(!splitV||u.extent+u.offset>=v.extent+v.offset);
    return Decision{children:children(w,x,y,horizontal),blocked:blocked};
}
fn draw(seed:u32,i:u32)->f64 {return noise.fraction(noise.random_word(seed,i));}
pub fn jitter(w:Window,amount:f64,hash:u32)->UV {
    let seed=if hash==0 {1} else {hash};
    let x=(w.x0+w.x1)/2f64+(draw(seed,0)-0.5f64)*amount*(w.x1-w.x0);
    let y=(w.y0+w.y1)/2f64+(draw(seed,1)-0.5f64)*amount*(w.y1-w.y0);
    return uv(x,y);
}

record Patch {domain:Window,nx:u32,ny:u32,spacing:f64,curvature:f64,jitter:f64,seed:u32,maxDepth:u32,maxSamples:u32,}
record Sample {point:r.Point,u:f64,v:f64,}
record Tile {bounds:Window,depth:u32,corners:List<r.Point>,}
record Search {stack:List<Tile>,cell:u32,visits:u32,count:u32,pending:Option<Sample>,error:String,}
record Leaf {ready:Bool,uv:UV,mid:r.Point,}
pub fn patch(spacing:f64)->Patch {
    return Patch{domain:window(0f64,1f64,0f64,1f64),nx:1,ny:1,spacing:spacing,curvature:0f64,jitter:0f64,seed:0,maxDepth:24,maxSamples:1000000};
}
fn valid(p:Patch)->Bool {
    let w=p.domain;
    let finite=is_finite(w.x0)&&is_finite(w.x1)&&is_finite(w.y0)&&is_finite(w.y1);
    return finite&&w.x0<w.x1&&w.y0<w.y1&&p.nx>0&&p.nx<=4096&&p.ny>0&&p.ny<=4096&&
        is_finite(p.spacing)&&p.spacing>0f64&&p.curvature>=0f64&&p.curvature<=100f64&&p.jitter>=0f64&&p.jitter<=1f64&&
        p.maxDepth>=1&&p.maxDepth<=30&&p.maxSamples>0;
}
fn numberText(v:f64)->String {
    if v==0f64 {return "0";}
    return decimal.finite(v).fold(fn(s)=>s,fn(unit)=>"0");
}
fn pair(x:f64,y:f64)->String {return string_concat(numberText(x),string_concat(",",numberText(y)));}
fn tileSeed(w:Window,seed:u32)->u32 {
    let body=string_concat(pair(w.x0,w.x1),string_concat(",",pair(w.y0,w.y1)));
    let text=string_concat("[",string_concat(body,"]"));
    let units=buffer_fill(string_byte_len(text),0).freeze().map_indexed(fn(i)=>fn(v)=>string_byte_at(text,i).fold(fn(b)=>b,fn(unit)=>0));
    return hash(units,seed);
}
fn corners(w:Window)->List<UV> {return [uv(w.x0,w.y0),uv(w.x1,w.y0),uv(w.x1,w.y1),uv(w.x0,w.y1)];}
fn finite(p:r.Point)->Bool {return is_finite(p.x)&&is_finite(p.y)&&is_finite(p.z);}
fn nextCell(p:Patch,s:Search)->Search {
    if length(s.stack)>0 {return s;}
    let w=cell(p.domain,quot_or(s.cell,p.ny,0),rem_or(s.cell,p.ny,0),p.nx,p.ny);
    return Search{..s,stack:[Tile{bounds:w,depth:0,corners:[]}],cell:s.cell+1};
}
fn split(s:Search,tile:Tile,d:Decision,points:List<r.Point>)->Search {
    let next=d.children.map(fn(child)=>Tile{bounds:child.window,depth:tile.depth+1,corners:child.ids.map(fn(i)=>at(points,i))});
    return Search{..s,stack:next.concat(s.stack)};
}
record Visit {state:Search,leaf:Leaf,}
fn visited(p:Patch,stage:Search,tile:Tile,samples:List<r.Point>)->Visit {
    let s=Search{..stage,stack:stage.stack.drop(1),visits:stage.visits+1};
    let blank=Leaf{ready:false,uv:uv(0f64,0f64),mid:r.zero()};
    if !foldl(samples,true,fn(v)=>fn(ok)=>ok&&finite(v)) {return Visit{state:Search{..s,error:"Nonfinite sample"},leaf:blank};}
    let points=tile.corners.concat(samples);
    let w=tile.bounds;
    let d=decide(w,points,p.spacing,p.curvature,tile.depth,p.maxDepth);
    if d.blocked {return Visit{state:Search{..s,error:"Patch depth budget exceeded"},leaf:blank};}
    if length(d.children)>0 {return Visit{state:split(s,tile,d,points),leaf:blank};}
    let pos=if p.jitter==0f64 {uv((w.x0+w.x1)/2f64,(w.y0+w.y1)/2f64)} else {jitter(w,p.jitter,tileSeed(w,p.seed))};
    return Visit{state:s,leaf:Leaf{ready:true,uv:pos,mid:at(points,8)}};
}
fn emit(s:Search,coord:UV,point:r.Point)->Search {
    if !finite(point) {return Search{..s,error:"Nonfinite sample"};}
    return Search{..s,count:s.count+1,pending:Some(Sample{point:point,u:coord.u,v:coord.v})};
}
fn nextTile(s:Search)->Tile {return s.stack.at_or(0,Tile{bounds:window(0f64,0f64,0f64,0f64),depth:0,corners:[]});}
fn queries(tile:Tile)->List<UV> {
    let more=probes(tile.bounds);
    return if length(tile.corners)==0 {corners(tile.bounds).concat(more)} else {more};
}
fn visit(p:Patch,s:Search,surface:fn(f64,f64)->r.Point,accept:fn(f64,f64)->Bool)->Search {
    let tile=nextTile(s);
    let v=visited(p,s,tile,queries(tile).map(fn(q)=>surface(q.u,q.v)));
    let q=v.leaf.uv;
    if !v.leaf.ready||!accept(q.u,q.v) {return v.state;}
    if v.state.count>=p.maxSamples {return Search{..v.state,error:"Patch sample budget exceeded"};}
    return emit(v.state,q,if p.jitter==0f64 {v.leaf.mid} else {surface(q.u,q.v)});
}
fn done(s:Search,count:u32)->Bool {return s.error!=""||(length(s.stack)==0&&s.cell==count);}
record Batch {s:Search,out:Buffer<Sample>,}
fn recordPoint(out:Buffer<Sample>,next:Search)->Batch {
    let s=Search{..next,pending:None};
    if next.pending==None {return Batch{s:s,out:out};}
    let sample=next.pending.fold(fn(v)=>v,fn(unit)=>Sample{point:r.zero(),u:0f64,v:0f64});
    return Batch{s:s,out:out.push(sample)};
}
fn finalSamples(result:Batch,count:u32)->Result<List<Sample>,String> {
    if result.s.error!="" {return Err(result.s.error);}
    if !done(result.s,count) {return Err("Patch work budget exceeded");}
    return Ok(result.out.freeze());
}
fn begin()->Batch {
    let initial=Search{stack:[],cell:0,visits:0,count:0,pending:None,error:""};
    return Batch{s:initial,out:Buffer.empty()};
}
pub fn samplePatch(p:Patch,surface:fn(f64,f64)->r.Point,accept:fn(f64,f64)->Bool)->Result<List<Sample>,String> {
    if !valid(p) {return Err("Invalid parametric patch");}
    let budget:u32=if p.maxSamples>536870911 {4294967295} else {p.maxSamples*8};
    let count=p.nx*p.ny;
    let result=repeat_until(budget,begin(),fn(row)=>done(row.s,count),
        fn(i)=>fn(row)=>recordPoint(row.out,visit(p,nextCell(p,row.s),surface,accept)));
    return finalSamples(result,count);
}
