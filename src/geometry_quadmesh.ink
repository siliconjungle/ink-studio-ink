module StudioGeometryQuadMesh;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "geometry_quadrics.ink" as q;
import "geometry_paths.ink" as paths;

record Input {points:List<r.Point>,triangles:List<List<u32>>,uvs:List<List<List<f64>>>,groups:List<u32>,locked:List<u32>,}
record Options {goal:u32,preserveBoundary:Bool,preserveSeams:Bool,maxError:f64,minNormal:f64,maxPairs:u32,}
record Edge {a:u32,b:u32,}
record State {nodes:Buffer<q.Node>,faces:Buffer<q.Face>,center:r.Point,active:u32,}
record Start {state:State,edges:List<Edge>,error:String,}
record Setup {nodes:Buffer<q.Node>,faces:Buffer<q.Face>,edges:Buffer<Edge>,uses:Map<u64,u32>,seen:Map<u64,Bool>,error:String,}
fn eps()->f64 {return 1e-12f64;}
fn smallest(a:u32,b:u32)->u32 {return if a<b {a} else {b};}
fn largest(a:u32,b:u32)->u32 {return if a>b {a} else {b};}
fn edge(a:u32,b:u32)->Edge {return Edge{a:smallest(a,b),b:largest(a,b)};}
fn key(e:Edge)->u64 {return paths.key(e.a,e.b);}
fn id(ids:List<u32>,i:u32)->u32 {return ids.at_or(i,0);}
// The API caps indices below 2^18. All three sorted indices fit exactly
// into a single integer without rounding a binary64 key.
fn triplet(ids:List<u32>)->u64 {
    let a=id(ids,0);
    let b=id(ids,1);
    let c=id(ids,2);
    let lo=smallest(a,smallest(b,c));
    let hi=largest(a,largest(b,c));
    let mid=a+b+c-lo-hi;
    return (word_widen_u32_to_u64(lo)*262144+word_widen_u32_to_u64(mid))*262144+word_widen_u32_to_u64(hi);
}
fn valid(ids:List<u32>,n:u32)->Bool {
    let a=id(ids,0);
    let b=id(ids,1);
    let c=id(ids,2);
    return length(ids)==3&&a!=b&&b!=c&&c!=a&&a<n&&b<n&&c<n;
}
fn center(points:List<r.Point>)->r.Point {
    if length(points)==0 {return r.zero();}
    let total=foldl(points,r.zero(),fn(v)=>fn(sum)=>r.add(sum,v));
    return r.scale(total,1f64/f64_from_u32(length(points)));
}
fn init(points:List<r.Point>,center:r.Point)->Setup {
    let blank=q.missing();
    var nodes:Buffer<q.Node>=Buffer.empty();
    for v in points {nodes=nodes.push(q.Node{..blank,point:r.sub(v,center)});}
    return Setup{nodes:nodes,faces:Buffer.empty(),edges:Buffer.empty(),uses:Map.empty(),seen:Map.empty(),error:""};
}
record Support {mass:f64,q:List<f64>,face:u32,group:u32,collapsed:Bool,}
fn attach(n:q.Node,uv:List<f64>,plane:Support)->q.Node {
    let split=length(n.uv)>0&&!q.same(n.uv,uv);
    let seam=n.group>0&&plane.group!=n.group;
    return q.Node{..n,uv:if length(n.uv)>0 {n.uv} else {uv},faces:n.faces.concat([plane.face]),
        q:q.combine(n.q,plane.q),mass:n.mass+plane.mass,group:plane.group,locked:n.locked||plane.collapsed||split||seam};
}
fn includeFace(s:Setup,face:q.Face,plane:Support,tag:u64)->Setup {
    var nodes:Buffer<q.Node>=s.nodes;
    var edges:Buffer<Edge>=s.edges;
    var uses:Map<u64,u32>=s.uses;
    for j in 0..3 {
        let a=id(face.ids,j);
        let b=id(face.ids,rem_or(j+1,3,0));
        let n=nodes.at_or(a,q.missing());
        nodes=nodes.set(a,attach(n,face.uv.at_or(j,[]),plane));
        let e=edge(a,b);
        let k=key(e);
        let before=uses.get_or(k,0);
        if before==0 {edges=edges.push(e);}
        uses=uses.set(k,before+1);
    }
    return Setup{nodes:nodes,faces:s.faces.push(face),edges:edges,uses:uses,seen:s.seen.set(tag,true),error:""};
}
fn insert(raw:Input,options:Options,i:u32,s:Setup)->Setup {
    let ids=raw.triangles.at_or(i,[]);
    if !valid(ids,length(raw.points)) {return Setup{..s,error:"QEM triangles need distinct valid vertex indices"};}
    let tag=triplet(ids);
    if s.seen.get_or(tag,false) {return Setup{..s,error:"QEM input triangles cannot be duplicates"};}
    let a=s.nodes.at_or(id(ids,0),q.missing()).point;
    let b=s.nodes.at_or(id(ids,1),q.missing()).point;
    let c=s.nodes.at_or(id(ids,2),q.missing()).point;
    let cross=q.normal(a,b,c);
    let area=m.len(cross);
    if area<eps() {return Setup{..s,error:"QEM input triangles need nonzero area"};}
    let normal=r.scale(cross,1f64/area);
    let uv=raw.uvs.at_or(i,[]);
    let face=q.Face{ids:ids,uv:uv,normal:normal,alive:true};
    let group=if options.preserveSeams {raw.groups.at_or(i,0)+1} else {0};
    let plane=Support{mass:area,q:q.support(normal,a,area),face:i,group:group,
        collapsed:length(uv)>0&&m.abs(q.area(uv))<=1e-15f64};
    return includeFace(s,face,plane,tag);
}
fn lock(nodes:Buffer<q.Node>,i:u32)->Buffer<q.Node> {
    let n=nodes.at_or(i,q.missing());
    return nodes.set(i,q.Node{..n,locked:true});
}
fn begin(raw:Input,options:Options)->Start {
    let origin=center(raw.points);
    let first=init(raw.points,origin);
    let s=repeat_until(length(raw.triangles),first,fn(w)=>w.error!="",fn(i)=>fn(w)=>insert(raw,options,i,w));
    var nodes:Buffer<q.Node>=s.nodes;
    for i in raw.locked {nodes=lock(nodes,i);}
    let edges=s.edges.freeze();
    for e in edges {
        let uses=s.uses.get_or(key(e),0);
        if uses>2||(uses==1&&options.preserveBoundary) {
            nodes=lock(nodes,e.a);
            nodes=lock(nodes,e.b);
        }
    }
    let mesh=State{nodes:nodes,faces:s.faces,center:origin,active:length(raw.triangles)};
    return Start{state:mesh,edges:edges,error:s.error};
}

record Stats {pairs:u32,collapsed:u32,rejected:u32,maxError:f64,}
record Output {points:List<r.Point>,normals:List<r.Point>,triangles:List<List<u32>>,uvs:List<List<List<f64>>>,
    pointMap:List<u32>,sourceFaces:List<u32>,status:String,work:Stats,error:String,}
fn stats()->Stats {return Stats{pairs:0,collapsed:0,rejected:0,maxError:0f64};}
fn fail(message:String)->Output {
    return Output{points:[],normals:[],triangles:[],uvs:[],pointMap:[],sourceFaces:[],status:"",work:stats(),error:message};
}
record Vertices {points:List<r.Point>,normals:List<r.Point>,map:List<u32>,}
fn vertices(raw:Input,origin:r.Point,nodes:List<q.Node>,faces:List<q.Face>)->Vertices {
    var points:Buffer<r.Point>=Buffer.empty();
    var normals:Buffer<r.Point>=Buffer.empty();
    var ids:Buffer<u32>=Buffer.empty();
    var size:u32=0;
    var i:u32=0;
    for node in nodes {
        if node.parent==0 {
            ids=ids.push(size);
            size=size+1;
            let v=if node.locked {raw.points.at_or(i,r.zero())} else {r.add(node.point,origin)};
            points=points.push(v);
            let sum=foldl(node.faces,r.zero(),fn(j)=>fn(total)=>r.add(total,faces.at_or(j,q.blank()).normal));
            normals=normals.push(m.unit(sum));
        } else {
            // A collapse always keeps the lower vertex ID, so the final
            // index of our parent is already available in this same pass.
            let mapped=ids.at_or(node.parent-1,0);
            ids=ids.push(mapped);
        }
        i=i+1;
    }
    return Vertices{points:points.freeze(),normals:normals.freeze(),map:ids.freeze()};
}
fn finish(raw:Input,state:State,work:Stats,status:String)->Output {
    let faces=state.faces.freeze();
    let verts=vertices(raw,state.center,state.nodes.freeze(),faces);
    var ids:Buffer<u32>=Buffer.empty();
    var triangles:Buffer<List<u32>>=Buffer.empty();
    var uvs:Buffer<List<List<f64>>>=Buffer.empty();
    var i:u32=0;
    for face in faces {
        if face.alive {
            ids=ids.push(i);
            triangles=triangles.push(face.ids.map(fn(index)=>verts.map.at_or(index,0)));
            if length(face.uv)>0 {uvs=uvs.push(face.uv);}
        }
        i=i+1;
    }
    return Output{points:verts.points,normals:verts.normals,triangles:triangles.freeze(),uvs:uvs.freeze(),
        pointMap:verts.map,sourceFaces:ids.freeze(),status:status,work:work,error:""};
}
pub fn indexed(raw:Input,options:Options)->Output {
    let start=begin(raw,options);
    if start.error!="" {return fail(start.error);}
    return finish(raw,start.state,stats(),"ok");
}
