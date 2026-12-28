module Studio.AuthorUVPages;
import "portmesh_core.ink" as k;
import "portauthor_topology.ink" as t;
import "portauthor_uv.ink" as u;
import "portauthor_uv_solve.ink" as s;
import "geometry_profile.ink" as p;
import "rig.ink" as r;

// p04zi-uv-texel-budget.js. A subtraction creates overlapping free
// rectangles. Prune contained rectangles but keep both crossing strips.
record Chart {checks:u32,id:String,material:String,faces:List<String>,method:String,points:List<s.Change>,width:f64,height:f64,bounds:k.Box,}
record Tile {material:String,sourceMaterial:String,column:u32,row:u32,size:u.Atlas,faces:List<String>,}
record Placement {id:String,at:k.UV,}
record Page {tile:Tile,placed:List<Placement>,}
record Space {free:List<k.Box>,work:u32,}
record Batch {pages:List<Page>,work:u32,error:String,}
record Settings {atlas:u.Atlas,gutter:u32,maxTiles:u32,columns:u32,reserved:List<String>,}
fn pieces(a:k.Box,b:k.Box)->List<k.Box> {
    if b.l>=a.h||b.t>=a.b||b.h<=a.l||b.b<=a.t {return [a];}
    var out:List<k.Box>=[];
    if b.l>a.l {out=out.concat([k.Box{..a,h:b.l}]);}
    if b.h<a.h {out=out.concat([k.Box{..a,l:b.h}]);}
    if b.t>a.t {out=out.concat([k.Box{..a,b:b.t}]);}
    if b.b<a.b {out=out.concat([k.Box{..a,t:b.b}]);}
    return out;
}
fn inside(a:k.Box,b:k.Box)->Bool {return a!=b&&a.l>=b.l&&a.t>=b.t&&a.h<=b.h&&a.b<=b.b;}
fn subtract(pool:Space,b:k.Box)->Space {
    var rows:List<k.Box>=[];
    for rect in pool.free {
        for q in pieces(rect,b) {
            if !foldl(rows,false,fn(other)=>fn(found)=>found||q==other) {rows=rows.concat([q]);}
        }
    }
    let work=pool.work+length(rows)*length(rows);
    if length(rows)>1536||work>16000000 {return Space{free:[],work:16000001};}
    let all=rows;
    return Space{free:all.filter(fn(q)=>!foldl(all,false,fn(other)=>fn(found)=>found||inside(q,other))),work:work};
}
fn ordered(rows:List<Chart>)->List<Chart> {
    if length(rows)==0 {return [];}
    var sorted:Buffer<Chart>=buffer_fill(length(rows),rows.at_or(0,blank()));
    for q in rows {
        let area=q.width*q.height;
        let rank=length(rows.filter(fn(other)=>other.width*other.height>area||
            (other.width*other.height==area&&t.before(other.id,q.id))));
        sorted=sorted.set(rank,q);
    }
    return sorted.freeze();
}
fn blank()->Chart {
    return Chart{checks:0,id:"",material:"",faces:[],method:"",points:[],width:0f64,height:0f64,bounds:k.layoutBounds([])};
}
fn best(space:Space,q:Chart)->Option<k.UV> {
    var score:f64=1e30f64;
    var at:k.UV=s.zero();
    for box in space.free {
        let w=box.h-box.l;
        let h=box.b-box.t;
        let room=w*h-q.width*q.height;
        if w>=q.width&&h>=q.height&&(room<score||(room==score&&(box.t<at.y||(box.t==at.y&&box.l<at.x)))) {
            at=s.xy(box.l,box.t);
            score=room;
        }
    }
    return if score==1e30f64 {None} else {Some(at)};
}
record Placed {work:u32,placements:List<Placement>,}
fn place(space:Space,rows:List<Chart>,gutter:f64)->Placed {
    var pool:Space=space;
    var out:Buffer<Placement>=Buffer.empty();
    for q in ordered(rows) {
        let start=best(pool,q);
        if start!=None {
            let a=start.fold(fn(v)=>v,fn(n)=>s.zero());
            out=out.push(Placement{id:q.id,at:s.xy(a.x+gutter,a.y+gutter)});
            pool=subtract(pool,k.Box{l:a.x,t:a.y,h:a.x+q.width,b:a.y+q.height});
        }
    }
    return Placed{work:pool.work,placements:out.freeze()};
}
fn space(a:u.Atlas,gutter:f64,held:List<Chart>,work:u32)->Space {
    let box=k.Box{l:0f64,t:0f64,h:f64_from_u32(a.width-1),b:f64_from_u32(a.height-1)};
    var pool:Space=Space{free:[box],work:work};
    for q in held {
        let b=q.bounds;
        pool=subtract(pool,k.Box{l:floor(b.l)-gutter,t:floor(b.t)-gutter,h:ceil(b.h)+gutter,b:ceil(b.b)+gutter});
    }
    return pool;
}
fn pageName(i:u32,reserved:List<String>)->String {
    let base=u.name("uv-page-",i+1);
    if !t.contains(reserved,base) {return base;}
    let prefix=string_concat(base,"-");
    return repeat_until(length(reserved)+1,base,fn(id)=>!t.contains(reserved,id),fn(n)=>fn(id)=>u.name(prefix,n+1));
}
fn tile(id:String,base:String,i:u32,o:Settings,rows:List<Chart>)->Tile {
    var faces:List<String>=[];
    for q in rows {faces=faces.concat(q.faces);}
    return Tile{material:id,sourceMaterial:base,column:rem_or(i,o.columns,0),row:quot_or(i,o.columns,0),size:o.atlas,faces:t.ordered(faces)};
}
fn group(batch:Batch,base:String,rows:List<Chart>,o:Settings)->Batch {
    var pending:List<Chart>=rows;
    var pages:List<Page>=batch.pages;
    var work:u32=batch.work;
    let g=f64_from_u32(o.gutter);
    while length(pending)>0&&length(pages)<o.maxTiles&&work<=16000000 limit 32 {
        let held=pending.filter(fn(q)=>q.method=="held");
        let pool=space(o.atlas,g,held,work);
        let next=place(pool,pending.filter(fn(q)=>q.method!="held"),g);
        let ids=held.map(fn(q)=>q.id).concat(next.placements.map(fn(q)=>q.id));
        let name=if length(pages)==length(batch.pages) {base} else {pageName(length(pages),o.reserved.concat(pages.map(fn(q)=>q.tile.material)))};
        let sheet=tile(name,base,length(pages),o,pending.filter(fn(q)=>t.contains(ids,q.id)));
        work=next.work;
        pages=pages.concat([Page{tile:sheet,placed:next.placements}]);
        pending=pending.filter(fn(q)=>!t.contains(ids,q.id));
    }
    return Batch{pages:pages,work:work,error:if work>16000000 {"packing-budget"} else {if length(pending)>0 {"tile-budget"} else {""}}};
}
fn pack(rows:List<Chart>,o:Settings)->Batch {
    let materials=u.unique(rows.map(fn(q)=>q.material));
    let spec=Settings{..o,reserved:o.reserved.concat(materials)};
    var batch:Batch=Batch{pages:[],work:0,error:""};
    for id in materials {
        if batch.error=="" {batch=group(batch,id,rows.filter(fn(q)=>q.material==id),spec);}
    }
    return batch;
}
