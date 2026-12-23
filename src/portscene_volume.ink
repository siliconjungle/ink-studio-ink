module StudioSceneVolume;
import "rig.ink" as r;
import "geometry_profile.ink" as profile;
import "geometry_math.ink" as geo;
import "js_math.ink" as math;

record Grid {
    width:u32,height:u32,depth:u32,threshold:u32,mask:List<List<u32>>,rgba:List<List<u32>>,
    spacing:r.Point,center:r.Point,axis:String,edge:r.Point,tinted:Bool,front:Bool,
}
record Cell {x:u32,y:u32,z:u32,}
record Vertex {p:r.Point,u:f64,v:f64,}
record Mesh {vertices:List<Vertex>,indices:List<u32>,materials:List<u32>,}
record VolumeMesh {value:Mesh,front:Mesh,colors:List<r.Point>,solid:u32,lo:r.Point,hi:r.Point,error:String,}
record Vertices {ids:Map<u32,u32>,items:Buffer<Vertex>,size:u32,lo:r.Point,hi:r.Point,error:String,}
record Palette {ids:Map<u32,u32>,colors:Buffer<r.Point>,size:u32,}
record Faces {tri:Buffer<u32>,slots:Buffer<u32>,size:u32,}
record State {vertices:Vertices,front:Vertices,colors:Palette,faces:Faces,cover:Faces,solid:u32,error:String,}

fn emptyVertices()->Vertices {
    return Vertices{ids:Map.empty(),items:Buffer.empty(),size:0,error:"",
        lo:r.point(1e9f64,1e9f64,1e9f64),hi:r.point(-1e9f64,-1e9f64,-1e9f64)};
}
fn emptyFaces()->Faces {return Faces{tri:Buffer.empty(),slots:Buffer.empty(),size:0};}
fn cell(g:Grid,i:u32)->Cell {
    return Cell{x:rem_or(i,g.width,0),y:rem_or(quot_or(i,g.width,0),g.height,0),z:quot_or(i,g.width*g.height,0)};
}
fn pixel(g:Grid,c:Cell)->u32 {return (g.height-1-c.y)*g.width+c.x;}
fn filled(g:Grid,c:Cell)->Bool {
    if c.x>=g.width || c.y>=g.height || c.z>=g.depth {return false;}
    return g.mask.at_or(c.z,[]).at_or(pixel(g,c),0)>=g.threshold;
}
fn exposed(g:Grid,c:Cell,side:u32)->Bool {
    if side==0 {return !filled(g,Cell{..c,x:c.x+1});}
    if side==1 {return c.x==0 || !filled(g,Cell{..c,x:c.x-1});}
    if side==2 {return !filled(g,Cell{..c,y:c.y+1});}
    if side==3 {return c.y==0 || !filled(g,Cell{..c,y:c.y-1});}
    if side==4 {return !filled(g,Cell{..c,z:c.z+1});}
    return c.z==0 || !filled(g,Cell{..c,z:c.z-1});
}
fn corners(side:u32)->List<u32> {
    if side==0 {return [1,3,7,5];}
    if side==1 {return [0,4,6,2];}
    if side==2 {return [2,6,7,3];}
    if side==3 {return [0,1,5,4];}
    if side==4 {return [4,5,7,6];}
    return [0,2,3,1];
}
fn bit(index:u32)->u32 {return wrapping_shl(1,index);}
fn octant(i:u32)->Cell {return Cell{x:i&1,y:wrapping_shr(i,1)&1,z:wrapping_shr(i,2)&1};}
// Connect only face-adjacent octants. Edge and point contacts must not weld.
// The bit masks select each low/high half of the 2x2x2 neighborhood.
fn spread(mask:u32,seed:u32)->u32 {
    let x=wrapping_shl(seed&85,1)|wrapping_shr(seed&170,1);
    let y=wrapping_shl(seed&51,2)|wrapping_shr(seed&204,2);
    let z=wrapping_shl(seed&15,4)|wrapping_shr(seed&240,4);
    return (seed|x|y|z)&mask;
}
fn component(g:Grid,c:Cell,k:u32)->u32 {
    var mask:u32=0;
    for i in 0..8 {
        let o=octant(i);
        if c.x>=o.x && c.y>=o.y && c.z>=o.z {
            if filled(g,Cell{x:c.x-o.x,y:c.y-o.y,z:c.z-o.z}) {mask=mask|bit(i);}
        }
    }
    var group:u32=bit(k);
    for j in 0..7 {group=spread(mask,group);}
    return group;
}
fn corner(c:Cell,k:u32)->Cell {
    let d=octant(k);
    return Cell{x:c.x+d.x,y:c.y+d.y,z:c.z+d.z};
}
fn key(g:Grid,c:Cell,k:u32)->u32 {
    return ((c.z*(g.height+1)+c.y)*(g.width+1)+c.x)*256+component(g,c,k);
}
fn vertex(g:Grid,c:Cell)->Vertex {
    let a=f64_from_u32(c.x);
    let b=f64_from_u32(c.y);
    let w=f64_from_u32(g.width);
    let h=f64_from_u32(g.height);
    let x=(a-w*0.5f64)*g.spacing.x;
    let y=(b-h*0.5f64)*g.spacing.y;
    let z=(f64_from_u32(c.z)-f64_from_u32(g.depth)*0.5f64)*g.spacing.z;
    let q=if g.axis=="x" {r.point(z,y,-x)} else {if g.axis=="y" {r.point(x,z,-y)} else {r.point(x,y,z)}};
    return Vertex{p:r.add(q,g.center),u:a/w,v:1f64-b/h};
}
fn addVertex(state:Vertices,g:Grid,c:Cell,id:u32)->Vertices {
    if state.error!="" || state.ids.get_or(id,state.size)!=state.size {return state;}
    if state.size>=250000 {return Vertices{..state,error:"Slice mesh exceeds the vertex budget"};}
    let v=vertex(g,c);
    if math.abs(v.p.x)>1e6f64 || math.abs(v.p.y)>1e6f64 || math.abs(v.p.z)>1e6f64 {
        return Vertices{..state,error:"Slice geometry exceeds the coordinate budget"};
    }
    let p=r.point(math.fround(v.p.x),math.fround(v.p.y),math.fround(v.p.z));
    let lo=r.point(math.min(p.x,state.lo.x),math.min(p.y,state.lo.y),math.min(p.z,state.lo.z));
    let hi=r.point(math.max(p.x,state.hi.x),math.max(p.y,state.hi.y),math.max(p.z,state.hi.z));
    return Vertices{ids:state.ids.set(id,state.size),size:state.size+1,items:state.items.push(v),lo:lo,hi:hi,error:""};
}
fn color(g:Grid,c:Cell)->r.Point {
    let data=g.rgba.at_or(c.z,[]);
    let i=pixel(g,c)*4;
    return r.point(f64_from_u32(data.at_or(i,0))/255f64,f64_from_u32(data.at_or(i+1,0))/255f64,f64_from_u32(data.at_or(i+2,0))/255f64);
}
fn byte(n:f64)->f64 {
    let x=n*255f64;
    let low=floor(x);
    return if x-low>=0.5f64 {low+1f64} else {low};
}
pub fn bytes(rgb:r.Point)->r.Point {
    return r.point(byte(rgb.x),byte(rgb.y),byte(rgb.z));
}
fn triangles(f:Faces,a:u32,b:u32,c:u32,d:u32,mat:u32)->Faces {
    return Faces{tri:f.tri.push(a).push(b).push(c).push(a).push(c).push(d),
        slots:f.slots.push(mat).push(mat),size:f.size+2};
}
record Faced {v:Vertices,f:Faces,}
fn appendFace(g:Grid,c:Cell,side:u32,keys:List<u32>,vertices:Vertices,faces:Faces,mat:u32)->Faced {
    let ids=corners(side);
    let v=foldl(ids,vertices,fn(i)=>fn(s)=>addVertex(s,g,corner(c,i),keys.at_or(i,0)));
    let slots=ids.map(fn(i)=>v.ids.get_or(keys.at_or(i,0),0));
    let f=triangles(faces,slots.at_or(0,0),slots.at_or(1,0),slots.at_or(2,0),slots.at_or(3,0),mat);
    return Faced{v:v,f:f};
}
fn addSide(s:State,g:Grid,c:Cell,keys:List<u32>,side:u32,rgb:r.Point)->State {
    if s.error!="" {return s;}
    if s.faces.size>=500000 {return State{..s,error:"Slice mesh exceeds the triangle budget"};}
    let tint=if g.tinted && side<4 {g.edge} else {rgb};
    let b=bytes(tint);
    let id=geo.unsigned(b.x*65536f64+b.y*256f64+b.z);
    let mat=s.colors.ids.get_or(id,s.colors.size);
    let main=appendFace(g,c,side,keys,s.vertices,s.faces,mat);
    let front=if g.front && side==4 {appendFace(g,c,side,keys,s.front,s.cover,mat)} else {Faced{v:s.front,f:s.cover}};
    let error=if main.v.error!="" {main.v.error} else {if mat>=65535 {"Slice mesh exceeds 65,535 materials"} else {""}};
    let palette=if mat==s.colors.size {
        Palette{ids:s.colors.ids.set(id,mat),colors:s.colors.colors.push(tint),size:mat+1}
    } else {s.colors};
    return State{vertices:main.v,faces:main.f,front:front.v,cover:front.f,solid:s.solid,colors:palette,error:error};
}
fn addCell(s:State,g:Grid,i:u32)->State {
    let c=cell(g,i);
    if s.error!="" || !filled(g,c) {return s;}
    let start=State{..s,solid:s.solid+1};
    let sides=profile.indices(6).filter(fn(side)=>exposed(g,c,side));
    if length(sides)==0 {return start;}
    let rgb=color(g,c);
    let keys=profile.indices(8).map(fn(k)=>key(g,corner(c,k),k));
    return foldl(sides,start,fn(side)=>fn(state)=>addSide(state,g,c,keys,side,rgb));
}
fn mesh(v:Vertices,f:Faces)->Mesh {
    return Mesh{vertices:v.items.freeze(),indices:f.tri.freeze(),materials:f.slots.freeze()};
}
pub fn build(g:Grid)->VolumeMesh {
    let palette=Palette{ids:Map.empty(),colors:Buffer.empty(),size:0};
    let start=State{vertices:emptyVertices(),front:emptyVertices(),colors:palette,faces:emptyFaces(),cover:emptyFaces(),solid:0,error:""};
    let s=foldl(profile.indices(g.width*g.height*g.depth),start,fn(i)=>fn(state)=>addCell(state,g,i));
    let error=if s.solid==0 {"No raster cells meet the slice threshold"} else {s.error};
    let lo=s.vertices.lo;
    let hi=s.vertices.hi;
    return VolumeMesh{value:mesh(s.vertices,s.faces),front:mesh(s.front,s.cover),colors:s.colors.colors.freeze(),
        solid:s.solid,lo:lo,hi:hi,error:error};
}
