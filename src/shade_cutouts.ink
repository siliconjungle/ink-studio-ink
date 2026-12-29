module Studio.ShadeCutouts;

import "rig.ink" as r;
import "geometry_math.ink" as geom;
import "geometry_profile.ink" as ranges;
import "js_math.ink" as math;
import "render_shadow_art.ink" as art;
import "shade_shadow_mesh.ink" as mesh;
import "shade_shadow_shell.ink" as shell;
import "splats_ribbon.ink" as cards;

record Face {first:u32,region:mesh.Region,subdivisions:u32,shell:Option<shell.Shell>,}
record Surface {atlas:mesh.Layer,faces:List<Face>,}
// Scenery is supplied for the selected animation frame, with the alpha
// of each sampled depth band in its cell's coordinate system.
record Band {depth:f64,bounds:Option<mesh.Region>,alpha:List<u32>,}
record Placement {
    id:String,castsShadow:Bool,visible:Bool,opacity:f64,anchor:r.Point,scale:f64,yaw:f64,pitch:f64,
    rect:mesh.Region,pivot:mesh.UV,unitsPerPixel:f64,bands:List<Band>,shell:Option<shell.Shell>,
}
record Source {surfaces:List<Surface>,sprites:List<Placement>,enabled:Bool,shells:Bool,scenery:Bool,}
fn empty()->Source {return Source{surfaces:[],sprites:[],enabled:true,shells:true,scenery:true};}
record Geometry {triangles:List<mesh.Triangle>,shells:List<shell.Caster>,}
record Collection {planes:List<shell.Plane>,pixels:u32,}
record Quad {a:mesh.Vertex,b:mesh.Vertex,c:mesh.Vertex,}
fn visible(img:mesh.Image)->Bool {return foldl(img.alpha,false,fn(v)=>fn(any)=>any || v>=128);}
fn plane(origin:r.Point,right:r.Point,down:r.Point,image:mesh.Image,mapping:mesh.Mapping,
        cutoff:f64,thickness:Option<shell.Shell>,scale:f64)->Result<shell.Plane,String> {
    let raw=r.cross(right,down);
    let area=geom.len(raw);
    if !(area>1e-10f64) || !is_finite(area) {return Err("A painted shadow caster needs a nondegenerate plane");}
    let n=geom.divide(raw,area);
    let u=geom.divide(r.cross(down,n),area);
    let v=geom.divide(r.cross(n,right),area);
    return Ok(shell.Plane{origin:origin,normal:n,u:u,v:v,image:image,mapping:mapping,cutoff:cutoff,
        shell:thickness,shellScale:scale});
}
fn emit(before:Collection,p:shell.Plane,shared:Bool)->Result<Collection,String> {
    let n=if shared {0} else {p.image.width*p.image.height};
    if length(before.planes)>=16 || before.pixels+n>1048576 {
        return Err("Painted shadows support up to 16 cutout planes and 1,048,576 mask pixels");
    }
    return Ok(Collection{planes:before.planes.concat([p]),pixels:before.pixels+n});
}
fn near(a:f64,b:f64)->Bool {
    return math.abs(a-b)<=2e-6f64*r.max(1f64,r.max(math.abs(a),math.abs(b)));
}
fn same(p:mesh.Vertex,q:mesh.Vertex)->Bool {
    return near(p.p.x,q.p.x) && near(p.p.y,q.p.y) && near(p.p.z,q.p.z) && near(p.uv.x,q.uv.x) && near(p.uv.y,q.uv.y);
}
fn opposite(a:mesh.Vertex,b:mesh.Vertex,c:mesh.Vertex)->mesh.Vertex {
    return mesh.Vertex{p:r.sub(r.add(b.p,c.p),a.p),uv:mesh.uv(b.uv.x+c.uv.x-a.uv.x,b.uv.y+c.uv.y-a.uv.y)};
}
fn quad(vertices:List<f32>,first:u32,n:u32)->Result<Quad,String> {
    if rem_or(first,3,1)!=0 || n<1 || n>16 || first>quot_or(length(vertices),5,0) {
        return Err("Invalid painted shadow face vertex range");
    }
    let span=3*n*n;
    if first+2*span>quot_or(length(vertices),5,0) {return Err("Invalid painted shadow face vertex range");}
    let at=first+(n-1)*6+1;
    let a=mesh.vertex(vertices,first);
    let b=mesh.vertex(vertices,at);
    let c=mesh.vertex(vertices,first+span-1);
    let corner=mesh.vertex(vertices,first+2*span-1);
    let continuous=same(b,mesh.vertex(vertices,at+span)) && same(c,mesh.vertex(vertices,first+span));
    if !continuous || !same(opposite(a,b,c),corner) || !near(a.uv.x,c.uv.x) || !near(a.uv.y,b.uv.y) {
        return Err("A painted shadow face must stay a single planar, UV-aligned quad");
    }
    return Ok(Quad{a:a,b:b,c:c});
}
record Seen {region:mesh.Region,thickness:Option<shell.Shell>,}
record State {collection:Collection,seen:List<Seen>,}
fn transform(q:Quad,b:mesh.Region,change:Option<mesh.Change>)->mesh.Mapping {
    let scale=change.fold(fn(v)=>v.scale,fn(e)=>mesh.uv(1f64,1f64));
    let offset=change.fold(fn(v)=>v.offset,fn(e)=>mesh.uv(0f64,0f64));
    return mesh.Mapping{x:q.a.uv.x*scale.x+offset.x-f64_from_u32(b.x),y:q.a.uv.y*scale.y+offset.y-f64_from_u32(b.y),
        width:(q.b.uv.x-q.a.uv.x)*scale.x,height:(q.c.uv.y-q.a.uv.y)*scale.y};
}
fn valid(b:mesh.Region,w:u32,h:u32)->Bool {
    return b.x<=w && b.y<=h && b.width<=w-b.x && b.height<=h-b.y;
}
fn face(state:State,atlas:mesh.Layer,item:Face,shells:Bool)->Result<State,String> {
    let q=quad(atlas.vertices,item.first,item.subdivisions)?;
    let end=item.first+6*item.subdivisions*item.subdivisions;
    let change=mesh.slip(atlas.changes,item.first,end);
    if change.fold(fn(v)=>v.first>item.first || v.end<end,fn(e)=>false) {
        return Err("UV slip must move the whole painted shadow face");
    }
    let b=change.fold(fn(v)=>v.region,fn(e)=>item.region);
    if !valid(b,atlas.width,atlas.height) {return Err("Painted shadow face UV bounds are outside its atlas");}
    if !shell.size(b.width,b.height) {return Err("A shadow cutout mask must be from 1 to 1024 pixels on each axis");}
    let img=mesh.image(atlas,b);
    if !visible(img) {return Ok(state);}
    let authored:Option<shell.Shell>=if shells {item.shell} else {None};
    let thickness:Option<shell.Shell>=authored.map(fn(v)=>shell.fit(v,b.width,b.height));
    let key=Seen{region:b,thickness:authored};
    let cached=foldl(state.seen,false,fn(entry)=>fn(hit)=>hit || entry==key);
    let mapping=transform(q,b,change);
    let p=plane(q.a.p,r.sub(q.b.p,q.a.p),r.sub(q.c.p,q.a.p),img,mapping,128f64,thickness,1f64)?;
    let collection=emit(state.collection,p,cached)?;
    return Ok(State{collection:collection,seen:if cached {state.seen} else {state.seen.concat([key])}});
}
fn surface(before:Collection,input:Surface,shells:Bool,cast:Option<art.Mask>)->Result<Collection,String> {
    let atlas=input.atlas;
    if length(input.faces)==0 {return Ok(before);}
    if length(input.faces)>16 || length(atlas.pixels)!=atlas.width*atlas.height*4 {
        return Err("Invalid painted shadow faces in a sprite surface atlas");
    }
    var state:State=State{collection:before,seen:[]};
    var error:String="";
    for item in input.faces {
        if error=="" && mesh.accepts(atlas,item.first,cast) {
            let output=face(state,atlas,item,shells);
            state=output.fold(fn(row)=>row,fn(e)=>state);
            error=output.fold(fn(row)=>"",fn(e)=>e);
        }
    }
    if error!="" {return Err(error);}
    return Ok(state.collection);
}

fn lesser(a:u32,b:u32)->u32 {return if a<b {a} else {b};}
fn greater(a:u32,b:u32)->u32 {return if a>b {a} else {b};}
fn overlap(a:mesh.Region,b:mesh.Region)->mesh.Region {
    let x=greater(a.x,b.x);
    let y=greater(a.y,b.y);
    let x1=lesser(a.x+a.width,b.x+b.width);
    let y1=lesser(a.y+a.height,b.y+b.height);
    return mesh.Region{x:x,y:y,width:if x1>x {x1-x} else {0},height:if y1>y {y1-y} else {0}};
}
fn bandImage(alpha:List<u32>,rect:mesh.Region,b:mesh.Region)->mesh.Image {
    let x=b.x-rect.x;
    let y=b.y-rect.y;
    let pixels=ranges.indices(b.width*b.height).map(fn(i)=>alpha.at_or(
        (y+quot_or(i,b.width,0))*rect.width+x+rem_or(i,b.width,0),0));
    return mesh.Image{width:b.width,height:b.height,alpha:pixels};
}
fn sceneryPlane(p:Placement,depth:f64,b:mesh.Region,img:mesh.Image,shape:Option<shell.Shell>)->Result<shell.Plane,String> {
    let axes=cards.basis(p.yaw,p.pitch);
    let units=p.unitsPerPixel*p.scale;
    let x=f64_from_u32(b.x-p.rect.x)-p.pivot.x;
    let y=p.pivot.y-f64_from_u32(b.y-p.rect.y);
    let offset=r.scale(r.add(r.scale(axes.x,x),r.scale(axes.y,y)),units);
    let origin=r.sub(r.add(p.anchor,offset),r.scale(axes.z,depth*p.scale));
    let w=f64_from_u32(b.width);
    let h=f64_from_u32(b.height);
    let cols=r.scale(r.scale(axes.x,w),units);
    let rows=r.scale(r.scale(axes.y,-h),units);
    let mapping=mesh.Mapping{x:0f64,y:0f64,width:w,height:h};
    return plane(origin,cols,rows,img,mapping,ceil(128f64/p.opacity),shape,p.scale);
}
fn sceneryBand(state:Result<Collection,String>,p:Placement,band:Band,shells:Bool)->Result<Collection,String> {
    let before=state?;
    let b=band.bounds.fold(fn(c)=>overlap(p.rect,c),fn(e)=>p.rect);
    if b.width==0 || b.height==0 {return Ok(before);}
    if !shell.size(b.width,b.height) {return Err("A shadow cutout mask must be from 1 to 1024 pixels on each axis");}
    let img=bandImage(band.alpha,p.rect,b);
    if !visible(img) {return Ok(before);}
    let shape:Option<shell.Shell>=if shells {p.shell.map(fn(v)=>shell.crop(v,b))} else {None};
    let row=sceneryPlane(p,band.depth,b,img,shape)?;
    return emit(before,row,false);
}
fn scenery(before:Collection,p:Placement,shells:Bool,cast:Option<art.Mask>)->Result<Collection,String> {
    if (!p.castsShadow && p.shell==None) || !p.visible || p.opacity<128f64/255f64 {return Ok(before);}
    let id=art.Label.Text(p.id);
    if !art.allows(cast,art.Target{..art.target(),object:id,entity:id}) {return Ok(before);}
    var result:Result<Collection,String>=Ok(before);
    for band in p.bands {result=sceneryBand(result,p,band,shells);}
    return result;
}
fn prepare(input:Source,cast:Option<art.Mask>)->Result<List<shell.Plane>,String> {
    if !input.enabled {return Ok([]);}
    var state:Result<Collection,String>=Ok(Collection{planes:[],pixels:0});
    for item in input.surfaces {
        state=state.fold(fn(before)=>surface(before,item,input.shells,cast),fn(e)=>Err(e));
    }
    if input.scenery {
        for sprite in input.sprites {
            state=state.fold(fn(before)=>scenery(before,sprite,input.shells,cast),fn(e)=>Err(e));
        }
    }
    let result=state?;
    return Ok(result.planes);
}

fn point(p:shell.Plane,u:r.Point,v:r.Point,x:f64,y:f64)->mesh.Vertex {
    let width=geom.divide(r.scale(u,x),r.dot(u,p.u));
    let height=geom.divide(r.scale(v,y),r.dot(v,p.v));
    return mesh.Vertex{p:r.add(r.add(p.origin,width),height),uv:mesh.uv(x,y)};
}
fn extrude(vertices:List<mesh.Vertex>,p:shell.Plane,z:f64)->List<r.Point> {
    let axis=r.scale(p.normal,z*p.shellScale);
    return vertices.map(fn(item)=>r.sub(item.p,axis));
}
fn geometry(planes:List<shell.Plane>)->Geometry {
    var triangles:Buffer<mesh.Triangle>=Buffer.empty();
    var shells:Buffer<shell.Caster>=Buffer.empty();
    for p in planes {
        let u=r.cross(p.v,p.normal);
        let v=r.cross(p.normal,p.u);
        let a=point(p,u,v,0f64,0f64);
        let b=point(p,u,v,1f64,0f64);
        let c=point(p,u,v,0f64,1f64);
        let d=point(p,u,v,1f64,1f64);
        if p.shell!=None {
            let vertices=[a,b,c,d];
            shells=p.shell.fold(fn(s)=>shells.push(shell.Caster{plane:p,shell:s,
                points:extrude(vertices,p,s.min).concat(extrude(vertices,p,s.max))}),fn(e)=>shells);
        } else {
            let t=mesh.Texture{image:p.image,change:None,wrap:None,mapping:Some(p.mapping),cutoff:p.cutoff,opaque:false};
            triangles=triangles.push(mesh.Triangle{a:a,b:b,c:c,texture:t}).push(mesh.Triangle{a:c,b:b,c:d,texture:t});
        }
    }
    return Geometry{triangles:triangles.freeze(),shells:shells.freeze()};
}
