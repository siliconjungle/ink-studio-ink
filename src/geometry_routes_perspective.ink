module Studio.GeometryRoutesPerspective;
import "geometry_routes.ink" as r;
import "geometry_routes_projected.ink" as model;
import "geometry_routes_paint.ink" as paint;
import "geometry_routes_camera.ink" as camera;
import "geometry_routes_raster.ink" as raster;
import "geometry_profile.ink" as p;
import "geometry_math.ink" as m;
import "geometry_planes.ink" as planes;
import "portcurve_transport.ink" as kernel;
import "render_outputs.ink" as output;
import "rig.ink" as v;
import "js_math.ink" as js;
import "js_number.ink" as number;

record Frame {output:output.Frame,placements:List<raster.Placement>,}
record Sprite {id:String,owner:u32,texture:paint.Image,index:u32,pixels:f64,z:f64,left:f64,top:f64,w:f64,h:f64,}
fn threshold(cels:List<model.Cel>,pixels:f64)->u32 {
    var chosen:u32=0;
    for cel in cels {if cel.minPixels<=pixels {chosen=chosen+1;}}
    return chosen;
}
fn sprite(view:camera.View,prop:model.Attachment,position:v.Point,pixels:f64,index:u32,images:List<paint.Image>)->Sprite {
    let cel=prop.cels.at_or(index,model.cel(model.size(0),model.dimensions(model.emptyImage())));
    let texture=images.at_or(cel.paint,model.emptyImage());
    let tw=f64_from_u32(texture.width);
    let th=f64_from_u32(texture.height);
    let ratio=if cel.native {1f64} else {pixels/th};
    let w=js.max(1f64,number.round(tw*ratio));
    let h=js.max(1f64,number.round(th*ratio));
    let x=view.camera.cx+view.camera.sx*position.x/position.z;
    let y=view.camera.cy-view.camera.sy*position.y/position.z;
    return Sprite{id:prop.id,owner:prop.owner,texture:texture,index:index,pixels:pixels,z:position.z,
        w:w,h:h,left:number.round(x-cel.pivot.x*w/tw),top:number.round(y-cel.pivot.y*h/th)};
}
fn bounded(value:f64,limit:u32)->u32 {
    return m.unsigned(js.max(0f64,js.min(f64_from_u32(limit),value)));
}
fn drawSprite(view:camera.View,s:Sprite,state:raster.Canvas)->raster.Canvas {
    if !is_finite(s.left) || !is_finite(s.top) || !is_finite(s.w) || !is_finite(s.h) {
        return raster.failed(state,"prop exceeds the finite screen range");
    }
    let box=raster.Rect{left:bounded(s.left,view.width),right:bounded(s.left+s.w,view.width),
        top:bounded(s.top,view.height),bottom:bounded(s.top+s.h,view.height)};
    if box.right<=box.left || box.bottom<=box.top {return state;}
    let before=state.writes;
    var frame:raster.Canvas=raster.charge(state,box);
    if frame.issue!="" || frame.ids.len()==0 {return frame;}
    let surface=raster.Surface{texture:s.texture,owner:s.owner,shift:0f64};
    let info=raster.scan(view.width,box,s.texture);
    for i in p.indices(box.bottom-box.top) {
        let line=kernel.spriteRow(info,box.top+i,s.left,s.top,s.w,s.h);
        frame=raster.write(frame,line,surface,s.z);
    }
    let placed=raster.Placement{id:s.id,cel:s.index,projectedPixels:s.pixels,
        rect:[s.left,s.top,s.w,s.h],visiblePixels:frame.writes-before};
    return raster.Canvas{..frame,placements:frame.placements.push(placed)};
}
fn place(view:camera.View,prop:model.Attachment,position:v.Point,images:List<paint.Image>,state:raster.Canvas)->raster.Canvas {
    if position.z<view.near || position.z>view.far {return state;}
    let pixels=view.camera.sy*prop.height/position.z;
    if !is_finite(pixels) || pixels<0.5f64 {return state;}
    let n=threshold(prop.cels,pixels);
    if n==0 {return state;}
    return drawSprite(view,sprite(view,prop,position,pixels,n-1,images),state);
}
// Keep authored order for tied depths. A nearer prop claims its visible
// pixels before farther props are counted.
fn props(view:camera.View,items:List<model.Attachment>,images:List<paint.Image>,state:raster.Canvas)->raster.Canvas {
    let positions=items.map(fn(row)=>camera.local(view.camera,row.point));
    if !foldl(positions,true,fn(q)=>fn(ok)=>ok && r.finite(q)) {
        return raster.failed(state,"geometry exceeds the finite camera range");
    }
    let blank=model.Attachment{id:"",owner:0,point:v.zero(),height:0f64,cels:[]};
    var frame:raster.Canvas=state;
    for i in planes.order(positions.map(fn(q)=>q.z)) {
        if frame.issue=="" {frame=place(view,items.at_or(i,blank),positions.at_or(i,v.zero()),images,frame);}
    }
    return frame;
}
// Match RenderOutputs.create while the planes are still random-access
// buffers. Indexing the immutable output lists for every pixel is quadratic.
fn consistent(id:u32,owners:u32,z:f64,u:f64,w:f64,color:u32)->Bool {
    if id>=owners || !is_finite(u) || !is_finite(w) {return false;}
    if id==0 {return z==js.infinity();}
    return z>=0f64 && is_finite(z) && wrapping_shr(color,24)>0;
}
fn finish(data:output.Inputs,placements:List<raster.Placement>,valid:Bool)->Result<Frame,String> {
    if !output.aligned(data) {return Err("Render outputs: expected aligned RGBA, depth, ID, and UV buffers");}
    let names=output.names(data.owners)?;
    if !valid {return Err("Render outputs: surface IDs, depth, UVs, and alpha must agree per pixel");}
    if !data.camera.fold(fn(c)=>output.calibration(c),fn(u)=>true) {
        return Err("Render outputs: invalid camera calibration or orthonormal basis");
    }
    return Ok(Frame{output:output.Frame{source:data,names:names},placements:placements});
}
fn resolve(view:camera.View,path:model.Model,frame:raster.Canvas)->Result<Frame,String> {
    if frame.issue!="" {return Err(frame.issue);}
    let owners=length(path.owners);
    var valid:Bool=true;
    for i in p.indices(frame.ids.len()) {
        valid=valid && consistent(frame.ids.at_or(i,0),owners,frame.depth.at_or(i,0f64),
            frame.uv.at_or(i*2,0f64),frame.uv.at_or(i*2+1,0f64),frame.rgba.at_or(i,0));
    }
    let data=output.Inputs{width:view.width,height:view.height,rgba:frame.rgba.freeze(),depth:frame.depth.freeze(),
        ids:frame.ids.freeze(),uv:frame.uv.freeze(),owners:path.owners,camera:Some(view.camera)};
    return finish(data,frame.placements.freeze(),valid);
}
fn draw(path:model.Model,view:camera.View,size:u32)->raster.Canvas {
    var canvas:raster.Canvas=raster.blank(size);
    for strip in path.ribbons {
        if canvas.issue=="" {canvas=raster.strip(view,strip,path.images.at_or(strip.paint,model.emptyImage()),canvas);}
    }
    if canvas.issue!="" {return canvas;}
    return props(view,path.attachments,path.images,canvas);
}
// A clipped triangle fans into at most three triangles. If this bound
// could exceed the frame budget, run the same clipping and charge logic
// with zero-sized planes to reject oversize work before scanning pixels.
fn preflight(path:model.Model,view:camera.View)->String {
    let faces=foldl(path.ribbons,length(path.attachments),fn(s)=>fn(n)=>n+6*(length(s.edges)-1));
    if f64_from_u32(faces)*f64_from_u32(view.width*view.height)<=50331648f64 {return "";}
    let probe=draw(path,view,0);
    return probe.issue;
}
pub fn render(path:model.Model,width:u32,height:u32,options:camera.Options,time:f64)->Result<Frame,String> {
    let view=camera.prepare(path,width,height,options,time)?;
    let issue=preflight(path,view);
    if issue!="" {return Err(issue);}
    return resolve(view,path,draw(path,view,width*height));
}
