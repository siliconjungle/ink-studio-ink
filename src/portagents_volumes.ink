module StudioContactVolumes;
import "rig.ink" as r;
import "geometry_spatial.ink" as b;
import "geometry_math.ink" as v;
import "js_math.ink" as m;

fn eps()->f64 {return 1e-8f64;}
fn up()->r.Point {return r.point(0f64,1f64,0f64);}
fn zeroBox()->b.Box {return b.box(r.zero(),r.zero());}
record Solid {center:r.Point,half:r.Point,axes:List<r.Point>,edges:List<r.Point>,bounds:b.Box,
    vertices:List<r.Point>,bottom:f64,top:f64,sloped:Bool,error:String,}
fn invalid(message:String)->Solid {
    return Solid{center:r.zero(),half:r.zero(),axes:[],edges:[],bounds:zeroBox(),vertices:[],
        bottom:0f64,top:0f64,sloped:false,error:message};
}
fn finite(p:r.Point)->Bool {return is_finite(p.x)&&is_finite(p.y)&&is_finite(p.z);}
fn extent(row:r.Point,half:r.Point)->f64 {
    return 0f64+m.abs(row.x)*half.x+m.abs(row.y)*half.y+m.abs(row.z)*half.z;
}
pub fn orientedBox(center:r.Point,half:r.Point,frame:r.Matrix)->Solid {
    let t=r.transpose(frame);
    let axes=[t.x,t.y,t.z];
    let valid=foldl(axes,true,fn(axis)=>fn(ok)=>ok&&m.abs(r.dot(axis,axis)-1f64)<=eps());
    if !valid||m.abs(r.dot(t.x,t.y))>eps()||m.abs(r.dot(t.x,t.z))>eps()||m.abs(r.dot(t.y,t.z))>eps() {
        return invalid("An oriented box needs an orthonormal frame");
    }
    let size=r.point(extent(frame.x,half),extent(frame.y,half),extent(frame.z,half));
    let bounds=b.box(r.sub(center,size),r.add(center,size));
    if !finite(bounds.min)||!finite(bounds.max) {return invalid("An oriented box needs finite world bounds");}
    return Solid{center:center,half:half,axes:axes,edges:axes,bounds:bounds,vertices:[],bottom:0f64,top:0f64,sloped:false,error:""};
}
fn turn(a:r.Point,p:r.Point,q:r.Point)->f64 {
    return (p.x-a.x)*(q.z-a.z)-(p.z-a.z)*(q.x-a.x);
}
fn area(points:List<r.Point>)->f64 {
    let a=points.at_or(0,r.zero());
    var previous:r.Point=points.at_or(1,r.zero());
    var sum:f64=0f64;
    for p in points.drop(2) {sum=sum+turn(a,previous,p);previous=p;}
    return sum/2f64;
}
fn next(points:List<r.Point>,i:u32)->r.Point {return points.at_or(rem_or(i+1,length(points),0),r.zero());}
fn checkSide(points:List<r.Point>,a:r.Point,i:u32)->String {
    let duplicate=foldl(points.take(i),false,fn(p)=>fn(found)=>found||(p.x==a.x&&p.z==a.z));
    if duplicate {return "Surface cell polygons need distinct vertices";}
    let d=r.sub(next(points,i),a);
    let size=m.hypot(d.x,d.z);
    if size<=eps() {return "Surface cell polygons need nonzero edges";}
    let dx=d.x/size;
    let dz=d.z/size;
    let outside=foldl(points,false,fn(p)=>fn(any)=>any||dx*(p.z-a.z)-dz*(p.x-a.x)< -1e-8f64);
    return if outside {"Surface cell clip polygons must be convex"} else {""};
}
fn side(p:r.Point)->r.Point {return r.point(p.z,0f64,-p.x);}
fn rise(p:r.Point,g:r.Point)->f64 {return g.x*p.x+g.z*p.z;}
fn cap(p:r.Point,g:r.Point)->r.Point {return v.unit(r.point(p.x,rise(p,g),p.z));}
fn buildPrism(points:List<r.Point>,bottom:f64,top:f64,origin:r.Point,g:r.Point)->Solid {
    let sloped=g.x!=0f64||g.z!=0f64;
    let vertices=points.map(fn(p)=>r.point(p.x,if sloped {rise(r.sub(p,origin),g)} else {0f64},p.z));
    let box=b.boxOf(vertices);
    let bounds=b.box(r.point(box.min.x,bottom+box.min.y,box.min.z),r.point(box.max.x,top+box.max.y,box.max.z));
    let flat=foldl(vertices,false,fn(p)=>fn(bad)=>bad||p.y+top<=p.y+bottom);
    if flat||!finite(bounds.min)||!finite(bounds.max)||!is_finite(m.hypot(g.x,g.z)) {
        return invalid("Prism bands need finite, ordered bounds");
    }
    let edges=points.map_indexed(fn(i)=>fn(p)=>v.unit(r.sub(next(points,i),p)));
    let normal=if sloped {v.unit(r.point(-g.x,1f64,-g.z))} else {up()};
    let caps=if sloped {edges.map(fn(p)=>cap(p,g))} else {edges};
    return Solid{center:r.zero(),half:r.zero(),bounds:bounds,axes:[normal].concat(edges.map(fn(p)=>side(p))),
        edges:[up()].concat(caps),vertices:vertices,bottom:bottom,top:top,sloped:sloped,error:""};
}
pub fn verticalPrism(raw:List<r.Point>,bottom:f64,top:f64,origin:r.Point,gradient:r.Point)->Solid {
    let signed=area(raw);
    if m.abs(signed)<=eps()*eps() {return invalid("Surface cells need a nonzero polygon area");}
    let points=if signed<0f64 {raw.map_indexed(fn(i)=>fn(p)=>raw.at_or(length(raw)-1-i,r.zero()))} else {raw};
    var error:String="";
    var i:u32=0;
    for p in points {
        if error=="" {error=checkSide(points,p,i);}
        i=i+1;
    }
    if error!="" {return invalid(error);}
    return buildPrism(points,bottom,top,origin,gradient);
}
pub fn containsPlan(s:Solid,x:f64,z:f64)->Bool {
    var valid:Bool=true;
    var i:u32=1;
    for p in s.vertices {
        let axis=s.axes.at_or(i,r.zero());
        valid=valid&&axis.x*(x-p.x)+axis.z*(z-p.z)<=eps();
        i=i+1;
    }
    return valid;
}
fn overlaps(a:b.Box,other:b.Box,pad:f64)->Bool {
    let d=r.point(pad,pad,pad);
    let e=r.point(eps(),eps(),eps());
    return b.overlap(b.box(r.sub(r.sub(a.min,d),e),a.max),b.box(r.sub(r.sub(other.min,d),e),other.max));
}
fn term(s:Solid,i:u32,half:f64,axis:r.Point)->f64 {return half*m.abs(r.dot(s.axes.at_or(i,r.zero()),axis));}
fn radius(s:Solid,axis:r.Point,base:f64)->f64 {
    return base+term(s,0,s.half.x,axis)+term(s,1,s.half.y,axis)+term(s,2,s.half.z,axis);
}
record Projection {low:f64,high:f64,}
fn project(s:Solid,axis:r.Point,origin:r.Point)->Projection {
    if length(s.vertices)==0 {
        let middle=r.dot(r.sub(s.center,origin),axis);
        let width=radius(s,axis,0f64);
        return Projection{low:middle-width,high:middle+width};
    }
    var low:f64=f64_from_bits(9218868437227405312);
    var high:f64= -low;
    for p in s.vertices {
        let t=axis.x*(p.x-origin.x)+axis.z*(p.z-origin.z)+axis.y*p.y;
        low=m.min(low,t);
        high=m.max(high,t);
    }
    let y0=axis.y*(s.bottom-origin.y);
    let y1=axis.y*(s.top-origin.y);
    return Projection{low:low+m.min(y0,y1),high:high+m.max(y0,y1)};
}
fn separated(a:Solid,other:Solid,axis:r.Point,tolerance:f64)->Bool {
    if length(a.vertices)==0&&length(other.vertices)==0 {
        let cells=radius(other,axis,radius(a,axis,0f64));
        return m.abs(r.dot(r.sub(other.center,a.center),axis))>cells+tolerance+eps();
    }
    let left=project(a,axis,a.bounds.min);
    let right=project(other,axis,a.bounds.min);
    let pad=tolerance+eps();
    return left.low-pad>right.high||right.low-pad>left.high;
}
pub fn contact(a:Solid,other:Solid,tolerance:f64)->Bool {
    if !overlaps(a.bounds,other.bounds,tolerance) {return false;}
    var hit:Bool=true;
    for axis in a.axes.concat(other.axes) {
        if hit&&separated(a,other,axis,tolerance) {hit=false;}
    }
    if !hit||(length(a.vertices)>0&&length(other.vertices)>0&&!a.sloped&&!other.sloped) {return hit;}
    for x in a.edges {
        for y in other.edges {
            if hit {
                let axis=r.cross(x,y);
                let size=v.len(axis);
                if size>eps()&&separated(a,other,r.scale(axis,1f64/size),tolerance) {hit=false;}
            }
        }
    }
    return hit;
}

record Node {bounds:b.Box,size:u32,left:u32,right:u32,items:List<u32>,}
record Build {nodes:Buffer<Node>,level:List<List<u32>>,next:u32,}
fn layer(bounds:List<b.Box>,s:Build)->Build {
    var nodes:Buffer<Node>=s.nodes;
    var nextIndex:u32=s.next;
    var children:Buffer<List<u32>>=Buffer.empty();
    for items in s.level {
        let rows=items.map_indexed(fn(i)=>fn(key)=>b.Row{bounds:bounds.at_or(key,zeroBox()),rank:f64_from_u32(i)});
        let branch=b.branch(rows,false);
        let size=length(items);
        if size<=8 {
            nodes=nodes.push(Node{bounds:branch.bounds,size:size,left:0,right:0,items:items});
        } else {
            let left=branch.left.map(fn(i)=>items.at_or(i,0));
            let right=branch.right.map(fn(i)=>items.at_or(i,0));
            children=children.push(left).push(right);
            nodes=nodes.push(Node{bounds:branch.bounds,size:size,left:nextIndex,right:nextIndex+1,items:[]});
            nextIndex=nextIndex+2;
        }
    }
    return Build{nodes:nodes,level:children.freeze(),next:nextIndex};
}
pub fn tree(bounds:List<b.Box>)->List<Node> {
    if length(bounds)==0 {return [];}
    let indices=bounds.map_indexed(fn(i)=>fn(box)=>i);
    let first=Build{nodes:Buffer.empty(),level:[indices],next:1};
    return repeat_until(16,first,fn(s)=>length(s.level)==0,fn(i)=>fn(s)=>layer(bounds,s)).nodes.freeze();
}
record SetData {nodes:List<Node>,solids:List<Solid>,}
record Pair {a:u32,other:u32,}
record Visit {stack:List<Pair>,found:Bool,}
fn leaf(a:SetData,other:SetData,x:Node,y:Node,tolerance:f64)->Bool {
    var found:Bool=false;
    for i in x.items {
        for j in y.items {
            if !found {found=contact(a.solids.at_or(i,invalid("")),other.solids.at_or(j,invalid("")),tolerance);}
        }
    }
    return found;
}
fn node(s:SetData,i:u32)->Node {
    return s.nodes.at_or(i,Node{bounds:zeroBox(),size:0,left:0,right:0,items:[]});
}
fn visit(a:SetData,other:SetData,tolerance:f64,s:Visit)->Visit {
    let pair=s.stack.at_or(0,Pair{a:0,other:0});
    let rest=s.stack.drop(1);
    let x=node(a,pair.a);
    let y=node(other,pair.other);
    if !overlaps(x.bounds,y.bounds,tolerance) {return Visit{stack:rest,found:false};}
    if x.left==0&&y.left==0 {return Visit{stack:rest,found:leaf(a,other,x,y,tolerance)};}
    let nextPairs=if y.left==0||(x.left!=0&&x.size>=y.size) {
        [Pair{a:x.left,other:pair.other},Pair{a:x.right,other:pair.other}]
    } else {
        [Pair{a:pair.a,other:y.left},Pair{a:pair.a,other:y.right}]
    };
    return Visit{stack:nextPairs.concat(rest),found:false};
}
pub fn meet(a:SetData,other:SetData,tolerance:f64)->Bool {
    let start=Visit{stack:[Pair{a:0,other:0}],found:false};
    let budget=length(a.nodes)*length(other.nodes);
    return repeat_until(budget,start,fn(s)=>s.found||length(s.stack)==0,fn(i)=>fn(s)=>visit(a,other,tolerance,s)).found;
}
