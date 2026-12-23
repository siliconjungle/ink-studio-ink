module StudioPortfieldTerrain;
import "geometry_profile.ink" as g;
import "js_math.ink" as m;
import "js_number.ink" as n;
fn at(xs:List<f64>,i:u32)->f64 {return xs.at_or(i,0f64);}
record Grid {origin:List<f64>,cell:f64,tileCells:u32,size:List<u32>,}
record Layout {max:List<f64>,count:u32,tileLength:u32,}
pub fn layout(c:Grid)->Layout {
    let hi=c.origin.map_indexed(fn(i)=>fn(x)=>x+f64_from_u32(c.tileCells*c.size.at_or(i,0))*c.cell);
    return Layout{max:hi,count:c.size.at_or(0,0)*c.size.at_or(1,0),tileLength:(c.tileCells+1)*(c.tileCells+1)};
}
pub fn order(width:u32,addresses:List<List<u32>>)->List<u32> {
    var out:Buffer<u32>=buffer_fill(length(addresses),0);
    for i in g.indices(length(addresses)) {
        let p=addresses.at_or(i,[]);
        out=out.set(p.at_or(1,0)*width+p.at_or(0,0),i);
    }
    return out.freeze();
}
record Digest {a:u32,b:u32,}
pub fn digest(chars:List<u32>)->Digest {
    return foldl(chars,Digest{a:2166136261,b:2654435769},fn(ch)=>fn(v)=>Digest{a:(v.a^ch)*16777619,b:(v.b^ch)*16777619});
}
record Item {id:u32,ref:u32,}
record Route {item:Item,points:List<Item>,}
record Document {routes:List<Route>,masks:List<Item>,replacements:List<Item>,error:u32,}
record Edit {op:String,item:Item,route:u32,after:u32,points:List<Item>,valid:Bool,}
fn index(items:List<Item>,id:u32)->u32 {
    return foldl(g.indices(length(items)),length(items),fn(i)=>fn(j)=>if items.at_or(i,Item{id:0,ref:0}).id==id {mindex(i,j)} else {j});
}
fn mindex(i:u32,j:u32)->u32 {return if i<j {i} else {j};}
fn patch(items:List<Item>,i:u32,item:Item,remove:Bool,insert:Bool)->List<Item> {
    var out:Buffer<Item>=Buffer.empty();
    for j in g.indices(length(items)) {
        if i==j && !remove {out=out.push(item);}
        if i!=j || insert {out=out.push(items.at_or(j,item));}
    }
    if i==length(items) && !remove {out=out.push(item);}
    return out.freeze();
}
fn replace(d:Document,i:u32,r:Route)->Document {
    var out:Buffer<Route>=Buffer.empty();
    for j in g.indices(length(d.routes)) {
        out=out.push(if i==j {r} else {d.routes.at_or(j,r)});
    }
    if i==length(d.routes) {out=out.push(r);}
    return Document{..d,routes:out.freeze()};
}
fn fail(d:Document,error:u32)->Document {return Document{..d,error:error};}
fn apply(d:Document,e:Edit)->Document {
    if d.error!=0 {return d;}
    let op=e.op;
    let item=e.item;
    if op=="clear-replacement" || op=="set-replacement" {
        let k=index(d.replacements,item.id);
        let clear=op=="clear-replacement";
        if clear && (!e.valid || k==length(d.replacements)) {return fail(d,1);}
        if !e.valid {return fail(d,2);}
        return Document{..d,replacements:patch(d.replacements,k,item,clear,false)};
    }
    if op=="set-mask" {
        if !e.valid {return fail(d,3);}
        return Document{..d,masks:patch(d.masks,index(d.masks,item.id),item,false,false)};
    }
    let i=index(d.routes.map(fn(v)=>v.item),e.route);
    let row=Route{item:item,points:e.points};
    if op=="set-route" {
        if !e.valid {return fail(d,4);}
        return replace(d,i,row);
    }
    let route=d.routes.at_or(i,row);
    let j=index(route.points,item.id);
    let found=i<length(d.routes) && j<length(route.points);
    if op=="insert-point" {
        if !e.valid || found || i==length(d.routes) {return fail(d,5);}
        let prior=index(route.points,e.after);
        if prior==length(route.points) {return fail(d,6);}
        return replace(d,i,Route{..route,points:patch(route.points,prior+1,item,false,true)});
    }
    if op=="move-point" && (!found || !e.valid) {return fail(d,7);}
    if op=="remove-point" && (!found || !e.valid) {return fail(d,8);}
    if op!="move-point" && op!="remove-point" {return fail(d,9);}
    return replace(d,i,Route{..route,points:patch(route.points,j,item,op=="remove-point",false)});
}
pub fn edit(d:Document,changes:List<Edit>)->Document {
    return foldl(changes,d,fn(e)=>fn(q)=>apply(q,e));
}
record Geometry {points:List<List<f64>>,faces:List<List<u32>>,uvs:List<f64>,}
pub fn mesh(origin:List<f64>,address:List<f64>,cell:f64,side:u32,heights:List<f64>)->Geometry {
    let stride=f64_from_u32(side-1);
    var points:Buffer<List<f64>>=Buffer.empty();
    var faces:Buffer<List<u32>>=Buffer.empty();
    var uvs:Buffer<f64>=Buffer.empty();
    for i in g.indices(length(heights)) {
        let x=f64_from_u32(rem_or(i,side,0));
        let z=floor(f64_from_u32(i)/f64_from_u32(side));
        let px=at(origin,0)+(at(address,0)*stride+x)*cell;
        let pz=at(origin,1)+(at(address,1)*stride+z)*cell;
        points=points.push([px,at(heights,i),pz]);
        uvs=uvs.push(x/stride).push(z/stride);
        if x<stride && z<stride {faces=faces.push([i,i+side,i+1]).push([i+1,i+side,i+side+1]);}
    }
    return Geometry{points:points.freeze(),faces:faces.freeze(),uvs:uvs.freeze()};
}
record Level {distance:f64,level:u32,}
pub fn lod(x:f64,z:f64,u:f64,v:f64,thresholds:List<f64>)->Level {
    let distance=m.hypot(x-u,z-v);
    let count=repeat_until(length(thresholds),n.uint32(0f64),fn(i)=>distance<at(thresholds,i),fn(j)=>fn(i)=>i+1);
    return Level{distance:distance,level:if count==0 {0} else {count-1}};
}
