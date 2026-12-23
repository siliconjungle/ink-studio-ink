module StudioPortfieldBvh;
import "rig.ink" as r;
import "geometry_profile.ink" as g;
import "geometry_spatial.ink" as b;
import "geometry_mesh.ink" as mesh;
import "portfield_attributes.ink" as a;
import "portfield_topology.ink" as t;
import "portfield_search.ink" as k;

record Item {id:u32,face:u32,box:b.Box,normal:r.Point,a:r.Point,b:r.Point,c:r.Point,}
record Node {bounds:b.Box,left:u32,right:u32,items:List<Item>,}
record Build {nodes:Buffer<Node>,level:List<List<Item>>,next:u32,}
fn entries(points:List<r.Point>,triangles:List<t.Triangle>)->List<Item> {
    var items:Buffer<Item>=Buffer.empty();
    var id:u32=0;
    for tri in triangles {
        let vertices=tri.vertices.map(fn(i)=>points.at_or(i,r.zero()));
        let x=vertices.at_or(0,r.zero());
        let y=vertices.at_or(1,r.zero());
        let z=vertices.at_or(2,r.zero());
        let cross=r.cross(r.sub(y,x),r.sub(z,x));
        let len=a.length3(cross);
        if len>=1e-10f64 {
            items=items.push(Item{id:id,face:tri.f,box:b.boxOf(vertices),normal:r.scale(cross,1f64/len),a:x,b:y,c:z});
        }
        id=id+1;
    }
    return items.freeze();
}
fn axis(bounds:b.Box)->u32 {
    let d=r.sub(bounds.max,bounds.min);
    return if d.x>=d.y && d.x>=d.z {0} else {if d.y>=d.z {1} else {2}};
}
fn key(row:Item,i:u32)->u64 {return k.key(k.component(row.box.min,i)+k.component(row.box.max,i));}
record Pair {left:List<Item>,right:List<Item>,}
fn split(items:List<Item>,i:u32)->Pair {
    let keys=items.map(fn(row)=>key(row,i)).sort();
    let h=quot_or(length(items),2,0);
    let pivot=keys.at_or(h,k.key(0f64));
    var count:u32=0;
    for x in keys {if x<pivot {count=count+1;}}
    var left:Buffer<Item>=Buffer.empty();
    var right:Buffer<Item>=Buffer.empty();
    for row in items {
        let x=key(row,i);
        if x<pivot || (x==pivot && count<h) {
            left=left.push(row);
            if x==pivot {count=count+1;}
        } else {right=right.push(row);}
    }
    return Pair{left:left.freeze(),right:right.freeze()};
}
fn layer(q:Build)->Build {
    var nodes:Buffer<Node>=q.nodes;
    var children:Buffer<List<Item>>=Buffer.empty();
    var next:u32=q.next;
    for rows in q.level {
        let bounds=b.enclose(rows.map(fn(row)=>row.box));
        if length(rows)<=8 {nodes=nodes.push(Node{bounds:bounds,left:0,right:0,items:rows});}
        else {
            let pair=split(rows,axis(bounds));
            children=children.push(pair.left).push(pair.right);
            nodes=nodes.push(Node{bounds:bounds,left:next,right:next+1,items:[]});
            next=next+2;
        }
    }
    return Build{nodes:nodes,level:children.freeze(),next:next};
}
pub fn build(points:List<r.Point>,triangles:List<t.Triangle>)->List<Node> {
    let rows=entries(points,triangles);
    let init=Build{nodes:Buffer.empty(),level:[rows],next:1};
    return repeat_until(32,init,fn(q)=>length(q.level)==0,fn(i)=>fn(q)=>layer(q)).nodes.freeze();
}
record Hit {valid:Bool,id:u32,face:u32,d:f64,point:r.Point,weights:r.Point,normal:r.Point,}
record Address {p:r.Point,face:u32,edge:u32,faces:List<List<u32>>,}
fn allowed(query:Address,f:u32)->Bool {
    if query.face!=0 && query.face!=f+1 {return false;}
    if query.edge==0 {return true;}
    return foldl(query.faces.at_or(f,[]),false,fn(i)=>fn(found)=>found || i+1==query.edge);
}
fn test(q:Hit,row:Item,query:Address)->Hit {
    if !allowed(query,row.face) {return q;}
    let p=mesh.closest(query.p,row.a,row.b,row.c,r.sub(row.b,row.a),r.sub(row.c,row.a));
    let d=a.distance(query.p,p.at);
    let score=d*d;
    if score<q.d || (score==q.d && (!q.valid || row.face<q.face)) {
        return Hit{valid:true,id:row.id,face:row.face,d:score,point:p.at,weights:p.weights,normal:row.normal};
    }
    return q;
}
record Branch {index:u32,d:f64,}
record State {stack:Buffer<Branch>,size:u32,hit:Hit,}
fn node(tree:List<Node>,i:u32)->Node {
    return tree.at_or(i,Node{bounds:b.box(r.zero(),r.zero()),left:0,right:0,items:[]});
}
fn branch(tree:List<Node>,i:u32,p:r.Point)->Branch {
    let box=node(tree,i).bounds;
    return Branch{index:i,d:a.box(p,box.min,box.max)};
}
fn step(q:State,tree:List<Node>,query:Address)->State {
    let top=q.stack.at_or(q.size-1,Branch{index:0,d:0f64});
    if top.d>q.hit.d {return State{..q,size:q.size-1};}
    let row=node(tree,top.index);
    if row.left==0 {
        let hit=foldl(row.items,q.hit,fn(item)=>fn(prev)=>test(prev,item,query));
        return State{..q,size:q.size-1,hit:hit};
    }
    let left=branch(tree,row.left,query.p);
    let right=branch(tree,row.right,query.p);
    let near=left.d<=right.d;
    let stack=q.stack.set(q.size-1,if near {right} else {left}).set(q.size,if near {left} else {right});
    return State{..q,size:q.size+1,stack:stack};
}
pub fn closest(tree:List<Node>,query:Address,limit:f64)->Hit {
    let blank=Hit{valid:false,id:0,face:0,d:limit*limit,point:r.zero(),weights:r.zero(),normal:r.zero()};
    let init=State{stack:buffer_fill(33,branch(tree,0,query.p)),size:1,hit:blank};
    let hit=repeat_until(length(tree),init,fn(q)=>q.size==0,fn(i)=>fn(q)=>step(q,tree,query)).hit;
    return Hit{..hit,d:sqrt(hit.d)};
}
