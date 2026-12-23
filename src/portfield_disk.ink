module StudioPortfieldDisk;
import "portfield_plane.ink" as p;
import "geometry_profile.ink" as g;
import "js_math.ink" as m;
import "js_number.ink" as n;
record Frame {shift:List<f64>,turn:List<f64>,mirror:Bool,}
record Config {p:u32,q:u32,depth:u32,center:List<f64>,radius:f64,rotation:f64,minEdge:f64,edgeSegments:u32,maxTiles:u32,}
record Side {reflect:Frame,line:List<List<f64>>,}
record Plan {vertices:List<List<f64>>,sides:List<Side>,rotation:List<f64>,cfg:Config,}
fn zero()->List<f64> {return [0f64,0f64];}
fn eye()->Frame {return Frame{shift:zero(),turn:[1f64,0f64],mirror:false};}
fn x(a:List<f64>)->f64 {return a.at_or(0,0f64);}
fn y(a:List<f64>)->f64 {return a.at_or(1,0f64);}
fn len(a:List<f64>)->f64 {return m.hypot(x(a),y(a));}
fn angle(a:List<f64>)->f64 {return m.atan2(y(a),x(a));}
fn rotate(f:Frame,a:List<f64>)->List<f64> {return p.mul(f.turn,if f.mirror {p.conjugate(a)} else {a});}
fn mapped(f:Frame,a:List<f64>)->List<f64> {
    let z=rotate(f,a);
    return p.divide(p.add(z,f.shift),p.denominator(f.shift,z));
}
fn follow(f:Frame,b:Frame)->Frame {
    let center=rotate(f,b.shift);
    let d=p.denominator(f.shift,center);
    let phase=p.divide(rotate(f,b.turn),p.mul(d,d));
    return Frame{shift:p.divide(p.add(center,f.shift),d),turn:p.scale(phase,1f64/len(phase)),mirror:!f.mirror};
}
fn side(v:List<List<f64>>,i:u32,a:f64,d:f64,steps:u32)->Side {
    let reflect=Frame{shift:p.scale(p.unit(a),d),turn:p.scale(p.unit(2f64*a),-1f64),mirror:true};
    let c=p.scale(p.unit(a),1f64/d);
    let r=sqrt(len(c)*len(c)-1f64);
    let start=angle(p.sub(v.at_or(i,zero()),c));
    let delta=angle(p.sub(v.at_or(rem_or(i+1,length(v),0),zero()),c))-start;
    let sweep=m.atan2(m.sin(delta),m.cos(delta));
    let line=g.indices(steps-1).map(fn(j)=>p.add(c,p.scale(p.unit(start+sweep*f64_from_u32(j+1)/f64_from_u32(steps)),r)));
    return Side{reflect:reflect,line:line};
}
fn plan(c:Config)->Plan {
    let alpha=3.141592653589793f64/f64_from_u32(c.p);
    let beta=3.141592653589793f64/f64_from_u32(c.q);
    let hyp=1f64/(m.tan(alpha)*m.tan(beta));
    let radius=sqrt((hyp-1f64)/(hyp+1f64));
    let h=m.cos(beta)/m.sin(alpha);
    let d=sqrt(1f64-1f64/(h*h));
    let v=g.indices(c.p).map(fn(i)=>p.scale(p.unit(6.283185307179586f64*f64_from_u32(i)/f64_from_u32(c.p)),radius));
    let sides=g.indices(c.p).map(fn(i)=>side(v,i,f64_from_u32(2*i+1)*alpha,d,c.edgeSegments));
    return Plan{vertices:v,sides:sides,rotation:p.unit(c.rotation),cfg:c};
}
record Cell {frame:Frame,address:List<u32>,via:u32,ring:List<List<f64>>,}
record Queue {cells:Buffer<Cell>,seen:Map<u64,List<f64>>,size:u32,limited:Bool,done:Bool,}
fn key(a:f64,b:f64)->u64 {
    return word_widen_u32_to_u64(n.uint32(a))*4294967296+word_widen_u32_to_u64(n.uint32(b));
}
fn inside(a:List<f64>)->Bool {return x(a)*x(a)+y(a)*y(a)<1f64;}
fn valid(ring:List<List<f64>>,min:f64)->Bool {
    var ok:Bool=true;
    var i:u32=0;
    for a in ring {
        i=i+1;
        let b=ring.at_or(i,ring.at_or(0,zero()));
        ok=ok && inside(a) && len(p.sub(a,b))>=min;
    }
    return ok;
}
fn insert(q:Queue,planData:Plan,f:Frame,address:List<u32>,via:u32)->Queue {
    let epsilon=5e-9f64;
    let a=x(f.shift);
    let b=y(f.shift);
    if q.limited || !inside(f.shift) {return q;}
    let ix=floor(a/epsilon);
    let iy=floor(b/epsilon);
    var duplicate:Bool=false;
    for i in g.indices(9) {
        let id=key(ix+f64_from_u32(rem_or(i,3,0))-1f64,iy+f64_from_u32(quot_or(i,3,0))-1f64);
        let at=q.seen.get_or(id,[]);
        if length(at)>0 && m.abs(x(at)-a)<epsilon && m.abs(y(at)-b)<epsilon {duplicate=true;}
    }
    if duplicate {return q;}
    let ring=planData.vertices.map(fn(v)=>mapped(f,v));
    if !valid(ring,if length(address)==0 {0f64} else {planData.cfg.minEdge}) {return q;}
    if q.size>=planData.cfg.maxTiles {return Queue{..q,limited:true};}
    let cell=Cell{frame:f,address:address,via:via,ring:ring};
    return Queue{..q,cells:q.cells.push(cell),size:q.size+1,seen:q.seen.set(key(ix,iy),f.shift)};
}
fn expand(q:Queue,planData:Plan,i:u32)->Queue {
    let cell=q.cells.at_or(i,Cell{frame:eye(),address:[],via:0,ring:[]});
    if i>=q.size || length(cell.address)>=planData.cfg.depth {return Queue{..q,done:true};}
    var result:Queue=q;
    var j:u32=0;
    for row in planData.sides {
        if j!=cell.via && !result.limited {
            result=insert(result,planData,follow(cell.frame,row.reflect),cell.address.concat([j]),j);
        }
        j=j+1;
    }
    return result;
}
record Tile {address:List<u32>,depth:u32,center:List<f64>,vertices:List<List<f64>>,outline:List<List<f64>>,}
record Disk {tiles:List<Tile>,limited:Bool,}
fn world(v:List<f64>,c:Plan)->List<f64> {return p.add(c.cfg.center,p.scale(p.mul(v,c.rotation),c.cfg.radius));}
fn orient(rows:List<List<f64>>,mirror:Bool,c:Plan)->List<List<f64>> {
    return g.indices(length(rows)).map(fn(i)=>world(rows.at_or(if mirror && i!=0 {length(rows)-i} else {i},zero()),c));
}
fn tile(row:Cell,c:Plan)->Tile {
    var outline:Buffer<List<f64>>=Buffer.empty();
    var i:u32=0;
    for edge in c.sides {
        outline=outline.push(row.ring.at_or(i,zero()));
        for v in edge.line {outline=outline.push(mapped(row.frame,v));}
        i=i+1;
    }
    return Tile{address:row.address,depth:length(row.address),center:world(row.frame.shift,c),
        vertices:orient(row.ring,row.frame.mirror,c),outline:orient(outline.freeze(),row.frame.mirror,c)};
}
pub fn disk(c:Config)->Disk {
    let data=plan(c);
    let init=Queue{cells:Buffer.empty(),seen:Map.empty(),size:0,limited:false,done:false};
    let root=insert(init,data,eye(),[],c.p);
    let end=repeat_until(c.maxTiles,root,fn(q)=>q.done || q.limited,fn(i)=>fn(q)=>expand(q,data,i));
    return Disk{tiles:end.cells.freeze().map(fn(row)=>tile(row,data)),limited:end.limited};
}
