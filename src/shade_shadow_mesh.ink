module Studio.ShadeShadowMesh;

import "rig.ink" as r;
import "geometry_math.ink" as geom;
import "geometry_profile.ink" as ranges;
import "js_math.ink" as math;
import "portlook_core.ink" as address;
import "render_shadow_art.ink" as art;
import "shade_pbr.ink" as pbr;
import "shade_depth.ink" as depth;
import "shade_shadow_map.ink" as projection;

record UV {x:f64,y:f64,}
record Vertex {p:r.Point,uv:UV,}
record Image {width:u32,height:u32,alpha:List<u32>,}
record Mapping {x:f64,y:f64,width:f64,height:f64,}
record Region {x:u32,y:u32,width:u32,height:u32,}
record Change {first:u32,end:u32,scale:UV,offset:UV,region:Region,}
record Chart {first:u32,end:u32,value:pbr.Chart,}
record Material {first:u32,end:u32,alphaMode:String,alphaCutoff:f64,}
record Axis {start:f64,size:f64,scale:f64,phase:f64,mode:u32,}
record Wrap {first:u32,end:u32,u:Axis,v:Axis,}
record Layer {
    sceneMesh:Bool,brickField:Bool,vertices:List<f32>,pixels:List<u32>,width:u32,height:u32,
    charts:List<Chart>,changes:List<Change>,materials:List<Material>,wraps:List<Wrap>,
}
fn layer(vertices:List<f32>,pixels:List<u32>,width:u32,height:u32)->Layer {
    return Layer{sceneMesh:true,brickField:false,vertices:vertices,pixels:pixels,width:width,height:height,
        charts:[],changes:[],materials:[],wraps:[]};
}
fn uv(x:f64,y:f64)->UV {return UV{x:x,y:y};}
fn position(data:List<f32>,at:u32)->f64 {return f64_from_f32(data.at_or(at,0.0));}
fn vertex(data:List<f32>,first:u32)->Vertex {
    let at=first*5;
    let p=r.point(position(data,at),position(data,at+1),position(data,at+2));
    return Vertex{p:p,uv:uv(position(data,at+3),position(data,at+4))};
}
fn chart(items:List<Chart>,first:u32)->Option<pbr.Chart> {
    var result:Option<pbr.Chart>=None;
    for item in items {
        if result==None && item.first<=first && item.end>first {result=Some(item.value);}
    }
    return result;
}
fn accepts(layer0:Layer,first:u32,cast:Option<art.Mask>)->Bool {
    let target=pbr.subject(chart(layer0.charts,first));
    return art.allows(cast,target);
}
fn slip(items:List<Change>,first:u32,end:u32)->Option<Change> {
    var result:Option<Change>=None;
    for item in items {
        if result==None && item.first<end && item.end>first {result=Some(item);}
    }
    return result;
}
fn tile(items:List<Wrap>,first:u32)->Option<Wrap> {
    var result:Option<Wrap>=None;
    for item in items {
        if result==None && item.first<=first && item.end>first {result=Some(item);}
    }
    return result;
}
fn material(items:List<Material>,first:u32)->Material {
    var result:Material=Material{first:0,end:0,alphaMode:"",alphaCutoff:0.5f64};
    for item in items {
        if result.end==0 && item.first<=first && item.end>first {result=item;}
    }
    return result;
}
fn channel(pixels:List<u32>,width:u32,x:u32,y:u32)->u32 {
    return pixels.at_or((y*width+x)*4+3,0);
}
fn image(layer0:Layer,region:Region)->Image {
    let w=region.width;
    let n=w*region.height;
    let values=ranges.indices(n).map(fn(i)=>channel(layer0.pixels,layer0.width,region.x+rem_or(i,w,0),region.y+quot_or(i,w,0)));
    return Image{width:w,height:region.height,alpha:values};
}
fn clamped(x:f64,size:u32)->u32 {
    return geom.unsigned(r.min(f64_from_u32(size)-1f64,r.max(0f64,floor(x))));
}
fn coordinate(value:f64,axis:Axis)->u32 {
    let p=axis.start+(value-axis.start-0.5f64)*axis.scale+axis.phase;
    let cell=floor(p)-axis.start;
    let side=axis.size;
    let k=if axis.mode==3 {address.mirrorIndex(address.wrapIndex(cell,side*2f64),side)}
        else {if axis.mode==2 {address.wrapIndex(cell,side)} else {address.clampIndex(side,cell)}};
    return geom.unsigned(axis.start+k);
}
fn moved(value:UV,change:Change)->UV {
    let region=change.region;
    let x=f64_from_u32(region.x);
    let y=f64_from_u32(region.y);
    let right=f64_from_u32(region.x+region.width-1)+0.99999f64;
    let bottom=f64_from_u32(region.y+region.height-1)+0.99999f64;
    return uv(geom.clamp(value.x*change.scale.x+change.offset.x,x,right),
        geom.clamp(value.y*change.scale.y+change.offset.y,y,bottom));
}
record Texture {
    image:Image,change:Option<Change>,wrap:Option<Wrap>,mapping:Option<Mapping>,cutoff:f64,opaque:Bool,
}
record Triangle {a:Vertex,b:Vertex,c:Vertex,texture:Texture,}
fn texture(image0:Image,layer0:Layer,first:u32)->Texture {
    let m=material(layer0.materials,first);
    return Texture{image:image0,change:slip(layer0.changes,first,first+1),wrap:tile(layer0.wraps,first),mapping:None,
        cutoff:if m.alphaMode=="mask" {m.alphaCutoff} else {0.5f64},opaque:m.alphaMode=="opaque"};
}
fn clampedPixel(img:Image,uv0:UV)->u32 {
    return clamped(uv0.y,img.height)*img.width+clamped(uv0.x,img.width);
}
fn sample(t:Texture,value:UV)->Bool {
    if t.opaque {return true;}
    let img=t.image;
    let point=t.change.fold(fn(change)=>moved(value,change),fn(e)=>value);
    let mapped=t.mapping.fold(fn(q)=>uv(q.x+point.x*q.width,q.y+point.y*q.height),fn(unit)=>point);
    let i=t.wrap.fold(fn(wrap)=>coordinate(mapped.y,wrap.v)*img.width+coordinate(mapped.x,wrap.u),
        fn(e)=>clampedPixel(img,mapped));
    let alpha=f64_from_u32(img.alpha.at_or(i,0));
    if t.mapping!=None {return alpha>=t.cutoff;}
    return alpha/255f64>=t.cutoff;
}
fn triangles(layers:List<Layer>,cast:Option<art.Mask>)->List<Triangle> {
    var faces:Buffer<Triangle>=Buffer.empty();
    for item in layers {
        if item.sceneMesh || item.brickField {
            let region=Region{x:0,y:0,width:item.width,height:item.height};
            let img=image(item,region);
            for k in ranges.indices(quot_or(length(item.vertices),15,0)) {
                let first=k*3;
                if accepts(item,first,cast) {
                    let a=vertex(item.vertices,first);
                    let b=vertex(item.vertices,first+1);
                    let c=vertex(item.vertices,first+2);
                    faces=faces.push(Triangle{a:a,b:b,c:c,texture:texture(img,item,first)});
                }
            }
        }
    }
    return faces.freeze();
}
fn projected(v:Vertex,axes:r.Matrix)->Vertex {return Vertex{..v,p:r.apply(axes,v.p)};}
fn project(t:Triangle,axes:r.Matrix)->Triangle {
    return Triangle{..t,a:projected(t.a,axes),b:projected(t.b,axes),c:projected(t.c,axes)};
}
fn box(t:Triangle)->projection.Bounds {return projection.enclose([t.a.p,t.b.p,t.c.p]);}
fn edge(p:r.Point,q:r.Point,x:f64,y:f64)->f64 {
    return (q.x-p.x)*(y-p.y)-(q.y-p.y)*(x-p.x);
}
fn texel(t:Triangle,w0:f64,w1:f64,w2:f64)->UV {
    return uv(t.a.uv.x*w0+t.b.uv.x*w1+t.c.uv.x*w2,t.a.uv.y*w0+t.b.uv.y*w1+t.c.uv.y*w2);
}
fn hit(map:Buffer<f32>,t:Triangle,i:u32,u:f64,v:f64,area:f64)->Buffer<f32> {
    let w0=edge(t.b.p,t.c.p,u,v)/area;
    let w1=edge(t.c.p,t.a.p,u,v)/area;
    let w2=1f64-w0-w1;
    if r.min(w0,r.min(w1,w2))< -1e-7f64 {return map;}
    let z=t.a.p.z*w0+t.b.p.z*w1+t.c.p.z*w2;
    if z<=f64_from_f32(map.at_or(i,depth.empty())) {return map;}
    if !sample(t.texture,texel(t,w0,w1,w2)) {return map;}
    return map.set(i,f32_from_f64(z));
}
fn raster(before:Buffer<f32>,g:depth.Grid,t:Triangle)->Buffer<f32> {
    let area=edge(t.a.p,t.b.p,t.c.p.x,t.c.p.y);
    if math.abs(area)<1e-12f64 {return before;}
    let rect=projection.bounds(g,box(t));
    var map:Buffer<f32>=before;
    var y:u32=rect.y0;
    while y<rect.y1 limit 1024 {
        let v=projection.center(g.minV,y,g.texel);
        var x:u32=rect.x0;
        while x<rect.x1 limit 1024 {
            let u=projection.center(g.minU,x,g.texel);
            map=hit(map,t,y*g.width+x,u,v,area);
            x=x+1;
        }
        y=y+1;
    }
    return map;
}
