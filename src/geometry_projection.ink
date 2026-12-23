module StudioGeometryProjection;
import "geometry_four.ink" as f;
import "geometry_polytopes.ink" as poly;
import "geometry_math.ink" as m;
import "js_math.ink" as math;

record World {points:List<List<f64>>,depths:List<f64>,valid:Bool,}
record Vertex {point:List<f64>,depth:f64,id:u32,edge:Bool,}
record Link {a:u32,b:u32,id:u32,}
record Image {points:List<Vertex>,edges:List<Link>,error:String,}
record Camera {plane:f.Frame,perspective:f64,near:f64,limit:f64,}
record Raster {points:Buffer<Vertex>,edges:Buffer<Link>,size:u32,valid:Bool,}
fn world(solid:poly.Solid,view:f.View)->World {
    let points=solid.vertices.map(fn(v)=>f.apply(view.turns,v));
    let valid=length(points.filter(fn(v)=>!f.finite(v)))==0;
    return World{points:points,depths:points.map(fn(v)=>f.depth(view.plane,v)),valid:valid};
}
fn interpolate(w:World,e:poly.Edge,t:f64)->List<f64> {
    let a=poly.vertex(w.points,e.a);
    let b=poly.vertex(w.points,e.b);
    return f.mad(a,f.sub(b,a),t);
}
fn add(camera:Camera,v:List<f64>,depth:f64,id:u32,clip:Bool,s:Raster)->Raster {
    let d=camera.perspective;
    let k=if d==0f64 {1f64} else {d/math.max(camera.near,d-depth)};
    let xyz=f.scale(f.project(camera.plane,v),k);
    let vertex=Vertex{point:xyz,depth:depth,id:id,edge:clip};
    return Raster{..s,points:s.points.push(vertex),size:s.size+1,valid:s.valid&&f.finite(xyz)};
}
fn edge(camera:Camera,w:World,ids:List<u32>,e:poly.Edge,id:u32,s:Raster)->Raster {
    let a=ids.at_or(e.a,0);
    let b=ids.at_or(e.b,0);
    if a==0&&b==0 {return s;}
    if a>0&&b>0 {return Raster{..s,edges:s.edges.push(Link{a:a-1,b:b-1,id:id})};}
    let z=f.at(w.depths,e.a);
    let t=(camera.limit-z)/(f.at(w.depths,e.b)-z);
    if t<=0f64||t>=1f64 {return s;}
    let link=Link{a:if a==0 {s.size} else {a-1},b:if b==0 {s.size} else {b-1},id:id};
    let clipped=add(camera,interpolate(w,e,t),camera.limit,id,true,s);
    return Raster{..clipped,edges:clipped.edges.push(link)};
}
pub fn project(solid:poly.Solid,view:f.View,perspective:f64,near:f64)->Image {
    let w=world(solid,view);
    if !w.valid {return Image{points:[],edges:[],error:"depth needs a finite XYZW point"};}
    let limit=if perspective==0f64 {f64_from_bits(9218868437227405312)} else {perspective-near};
    let camera=Camera{plane:view.plane,perspective:perspective,near:near,limit:limit};
    var s:Raster=Raster{points:Buffer.empty(),edges:Buffer.empty(),size:0,valid:true};
    var ids:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for v in w.points {
        let d=f.at(w.depths,i);
        if d<=limit {
            s=add(camera,v,d,i,false,s);
            ids=ids.push(s.size);
        } else {ids=ids.push(0);}
        i=i+1;
    }
    let slots=ids.freeze();
    var j:u32=0;
    for e in solid.edges {
        s=edge(camera,w,slots,e,j,s);
        j=j+1;
    }
    let error=if s.valid {""} else {"projection exceeds finite coordinates"};
    return Image{points:s.points.freeze(),edges:s.edges.freeze(),error:error};
}

record Cuts {points:List<Vertex>,vertices:List<u32>,edges:List<u32>,valid:Bool,}
fn crossing(w:World,ids:List<u32>,e:poly.Edge)->Bool {
    return ids.at_or(e.a,0)==0&&ids.at_or(e.b,0)==0&&(f.at(w.depths,e.a)<0f64)!=(f.at(w.depths,e.b)<0f64);
}
fn sectionPoint(w:World,plane:f.Frame,e:poly.Edge)->List<f64> {
    let a=f.at(w.depths,e.a);
    let t=a/(a-f.at(w.depths,e.b));
    return f.project(plane,interpolate(w,e,t));
}
fn cut(solid:poly.Solid,view:f.View,eps:f64)->Cuts {
    let w=world(solid,view);
    var points:Buffer<Vertex>=Buffer.empty();
    var vertices:Buffer<u32>=Buffer.empty();
    var size:u32=0;
    var i:u32=0;
    for v in w.points {
        if m.abs(f.at(w.depths,i))<=eps {
            size=size+1;
            points=points.push(Vertex{point:f.project(view.plane,v),id:i,edge:false,depth:0f64});
            vertices=vertices.push(size);
        } else {vertices=vertices.push(0);}
        i=i+1;
    }
    let ids=vertices.freeze();
    var j:u32=0;
    var edges:Buffer<u32>=Buffer.empty();
    for e in solid.edges {
        if crossing(w,ids,e) {
            size=size+1;
            points=points.push(Vertex{point:sectionPoint(w,view.plane,e),id:j,edge:true,depth:0f64});
            edges=edges.push(size);
        } else {edges=edges.push(0);}
        j=j+1;
    }
    return Cuts{points:points.freeze(),vertices:ids,edges:edges.freeze(),valid:w.valid};
}
