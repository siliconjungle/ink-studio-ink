module Studio.GraphImageNormals;
import "graph_images.ink" as g;
import "graph_images_ports.ink" as ports;
import "portimages_core.ink" as k;
import "js_math.ink" as m;
import "geometry_math.ink" as geom;
import "rig.ink" as r;

fn flat()->r.Point {return r.point(0f64,0f64,1f64);}
fn space(d:g.Descriptor)->String {return g.get(d.normalSpace,"tangent");}
fn orientation(d:g.Descriptor)->String {return g.get(d.normalOrientation,"opengl");}
fn sign(d:g.Descriptor)->f64 {return if orientation(d)=="directx" {-1f64} else {1f64};}
fn convention(s:String)->Bool {return s=="opengl" || s=="directx";}
fn bounded(n:f64)->Bool {return is_finite(n) && m.abs(n)<=1e6f64;}
fn vector(v:r.Point)->Bool {return bounded(v.x) && bounded(v.y) && bounded(v.z);}
fn finite(v:r.Point)->Bool {return is_finite(v.x) && is_finite(v.y) && is_finite(v.z);}
fn plane(image:g.Image)->k.NormalPlane {
    let d=image.descriptor;
    return k.NormalPlane{data:image.raster.data,stride:image.raster.channels,scale:g.scale(d),sign:sign(d),
        premul:d.alpha=="premultiplied",alpha:d.alpha!="none"};
}

// Reader returns the unassociated OpenGL vector and the original fourth
// lane. A fourth data lane may be present even without alpha coverage.
pub fn reader(image:g.Image,p:u32)->Result<k.NormalPixel,String> {
    let source=g.requireImage(image,Some("normal"))?;
    if p>=source.raster.width*source.raster.height {return Err("Normal unassociation exceeds its numeric range");}
    let value=k.normalPixel(plane(source),p);
    if !finite(value.vector) {return Err("Normal unassociation exceeds its numeric range");}
    return Ok(value);
}
record Packed {samples:List<f64>,skip:Bool,issue:String,}
fn bad(message:String)->Packed {return Packed{samples:[],skip:false,issue:message};}
fn packed(d:g.Descriptor,v:r.Point,w:f64,policy:String)->Packed {
    let fourth=d.layout=="xyza";
    let associated=d.alpha=="premultiplied";
    let issue=if fourth {g.packIssue(w,d,d.alpha!="none",policy)} else {""};
    if issue!="" {return bad(issue);}
    let code=if fourth {g.encode(w,d,d.alpha!="none")} else {1f64};
    if associated && code==0f64 {return Packed{samples:[0f64,0f64,0f64,code],skip:true,issue:""};}
    let gain=if associated {w} else {1f64};
    let integer=g.maximum(d.precision)>0f64;
    var data:Buffer<f64>=Buffer.empty();
    var failure:String="";
    for n in [v.x,v.y*sign(d),v.z] {
        let value=k.normalWrite(n,gain,integer);
        if failure=="" {
            if policy=="error" && m.abs(n)>1f64 {failure="Normal component exceeds its signed unit range";}
            else {failure=g.packIssue(value,d,false,policy);}
        }
        data=data.push(g.encode(value,d,false));
    }
    if fourth {data=data.push(code);}
    return Packed{samples:data.freeze(),skip:false,issue:failure};
}
pub fn encode(target:g.Descriptor,data:List<f64>,p:u32,v:r.Point,fourth:f64,policy:String)->Result<List<f64>,String> {
    let stride=string_byte_len(target.layout);
    if target.intent!="normal" || !g.policy(policy) || p>=quot_or(length(data),stride,0) {
        return Err("Expected storage for a normal sample");
    }
    let value=packed(target,v,fourth,policy);
    if value.issue!="" {return Err(value.issue);}
    var out:Buffer<f64>=buffer(data);
    var i:u32=0;
    for x in value.samples {
        if !value.skip || i==3 {out=out.set(p*stride+i,x);}
        i=i+1;
    }
    return Ok(out.freeze());
}
fn finish(grid:g.Raster,target:g.Descriptor,values:List<f64>,stride:u32,policy:String)->Result<g.Image,String> {
    let data=buffer(values);
    var i:u32=0;
    var out:Buffer<f64>=Buffer.empty();
    var issue:String="";
    for p in k.seq(grid.width*grid.height) {
        let v=r.point(data.at_or(i,0f64),data.at_or(i+1,0f64),data.at_or(i+2,0f64));
        let a=if stride==4 {data.at_or(i+3,0f64)} else {1f64};
        if issue=="" && !finite(v) {issue="Normal unassociation exceeds its numeric range";}
        let pixel=packed(target,v,a,policy);
        if issue=="" {issue=pixel.issue;}
        for x in pixel.samples {out=out.push(x);}
        i=i+stride;
    }
    if issue!="" {return Err(issue);}
    let raster=g.Raster{..grid,channels:string_byte_len(target.layout),data:out.freeze()};
    return Ok(g.wrap(raster,target));
}
fn operation(op:u32,axis:r.Point,degrees:f64)->k.NormalOp {
    return k.NormalOp{op:op,axis:axis,degrees:degrees,method:0,amount:1f64};
}
fn transform(image:g.Image,d:g.Descriptor,precision:Option<String>,op:k.NormalOp,policy:String)->Result<g.Image,String> {
    let raw=image.raster;
    let target=g.retag(raw,d,precision)?;
    let src=plane(image);
    let values=k.normalBatch(src,src,op,[],raw.width*raw.height);
    return finish(raw,target,values,4,policy);
}
pub fn reencode(image:g.Image,precision:String,policy:String)->Result<g.Image,String> {
    let source=g.requireImage(image,Some("normal"))?;
    if !g.policy(policy) {return Err("Invalid image conversion target or range policy");}
    return transform(source,source.descriptor,Some(precision),operation(0,flat(),0f64),policy);
}

record Import {
    normalSpace:String,orientation:Option<String>,precision:Option<String>,
    tiling:g.Tiling,sampling:String,pixelPitchMm:Option<g.Pair>,alpha:Option<String>,
}
pub fn defaults()->Import {
    return Import{normalSpace:"tangent",orientation:None,precision:None,tiling:g.edges("clamp","clamp"),
        sampling:"nearest",pixelPitchMm:None,alpha:None};
}
pub fn normalDecode(source:g.Raster,options:Import)->Result<g.Image,String> {
    let raw=g.Raster{..source,colorSpace:None};
    let encoding=if raw.storage=="array" {"unorm8"} else {raw.storage};
    let tangent=options.normalSpace=="tangent";
    let direction:Option<String>=if tangent {Some(g.get(options.orientation,"opengl"))} else {options.orientation};
    let settings=g.Settings{..g.settings("normal"),normalSpace:Some(options.normalSpace),normalOrientation:direction,
        precision:Some(g.get(options.precision,encoding)),tiling:options.tiling,sampling:options.sampling,
        pixelPitchMm:options.pixelPitchMm,alpha:options.alpha};
    return g.declare(raw,settings);
}
pub fn normalNormalize(source:g.Image,fallback:r.Point,precision:Option<String>)->Result<g.Image,String> {
    let image=g.requireImage(source,Some("normal"))?;
    if !vector(fallback) || geom.len(fallback)<=1e-9f64 {return Err("Normal fallback needs a nonzero XYZ vector");}
    let op=operation(1,k.normalize(fallback,flat()),0f64);
    return transform(image,image.descriptor,precision,op,"clamp");
}
fn flips(axes:String)->Result<r.Point,String> {
    var x:f64=1f64;
    var y:f64=1f64;
    var z:f64=1f64;
    let n=string_byte_len(axes);
    var valid:Bool=n>0 && n<=3;
    for i in 0..3 {
        let code=string_byte_at(axes,i).fold(fn(c)=>c,fn(u)=>0);
        if i<n {
            if code==120 && x>0f64 {x=-1f64;}
            else {
                if code==121 && y>0f64 {y=-1f64;}
                else {if code==122 && z>0f64 {z=-1f64;} else {valid=false;}}
            }
        }
    }
    if !valid {return Err("Normal inversion needs distinct x, y or z axes");}
    return Ok(r.point(x,y,z));
}
pub fn normalInvert(source:g.Image,axes:String,precision:Option<String>)->Result<g.Image,String> {
    let image=g.requireImage(source,Some("normal"))?;
    let signs=flips(axes)?;
    return transform(image,image.descriptor,precision,operation(2,signs,0f64),"clamp");
}
pub fn normalRotate(source:g.Image,axis:r.Point,degrees:f64,precision:Option<String>)->Result<g.Image,String> {
    let image=g.requireImage(source,Some("normal"))?;
    if !vector(axis) || geom.len(axis)<=1e-9f64 || !bounded(degrees) {
        return Err("Normal rotation needs a nonzero XYZ axis and finite degrees");
    }
    let op=operation(3,k.normalize(axis,flat()),degrees);
    return transform(image,image.descriptor,precision,op,"clamp");
}
pub fn normalOrientation(source:g.Image,direction:String,precision:Option<String>)->Result<g.Image,String> {
    let image=g.requireImage(source,Some("normal"))?;
    if space(image.descriptor)!="tangent" || !convention(direction) {
        return Err("Normal orientation is OpenGL or DirectX and applies to tangent images");
    }
    let d=g.Descriptor{..image.descriptor,normalSpace:Some("tangent"),normalOrientation:Some(direction)};
    return transform(image,d,precision,operation(0,flat(),0f64),"clamp");
}

record Derivative {
    strength:f64,spacing:Option<g.Pair>,method:String,border:g.Border,orientation:String,precision:String,
}
pub fn derivative()->Derivative {
    return Derivative{strength:1f64,spacing:None,method:"sobel",border:g.inherit(),orientation:"opengl",precision:"float32"};
}
fn pitch(d:g.Descriptor,spacing:Option<g.Pair>)->g.Pair {
    let unit=g.pair(1f64,1f64);
    let natural=if d.units=="mm" {d.pixelPitchMm.fold(fn(p)=>p,fn(u)=>unit)} else {unit};
    return spacing.fold(fn(p)=>p,fn(u)=>natural);
}
fn method(name:String)->u32 {
    if name=="central" {return 0;}
    if name=="sobel" {return 1;}
    return if name=="scharr" {2} else {3};
}
pub fn heightToNormal(source:g.Image,options:Derivative)->Result<g.Image,String> {
    let image=g.requireImage(source,Some("height"))?;
    let d=image.descriptor;
    let spacing=pitch(d,options.spacing);
    let id=method(options.method);
    if !bounded(options.strength) || !g.finitePair(spacing) || spacing.x<=0f64 || spacing.y<=0f64 ||
        id==3 || !convention(options.orientation) {
        return Err("Height to normal needs finite strength, positive spacing, derivative method and tangent orientation");
    }
    let raw=image.raster;
    let edges=g.borders(options.border,d.tiling)?;
    let settings=g.Settings{..g.settings("normal"),precision:Some(options.precision),normalSpace:Some("tangent"),
        normalOrientation:Some(options.orientation),tiling:edges,sampling:d.sampling,
        pixelPitchMm:d.pixelPitchMm,materialSeed:d.materialSeed};
    let target=g.descriptor(g.Raster{..raw,channels:3},settings)?;
    let grid=g.grid(raw.width,raw.height,1,edges);
    let vectors=k.normals(raw.data,grid,id,spacing.x,spacing.y,options.strength);
    if !g.finite(vectors) {return Err("Height slope exceeds its normal range");}
    return finish(raw,target,vectors,3,"clamp");
}

fn readMask(primary:g.Image,mask:g.Image)->Result<List<f64>,String> {
    let input=g.requireImage(mask,None)?;
    if !g.aligned(primary,input,true) || !g.gray(input.descriptor) || input.descriptor.alpha!="none" {
        return Err("Height and normal masks need aligned unitless scalar images");
    }
    let divisor=g.scale(input.descriptor);
    let values=input.raster.data.map(fn(x)=>x/divisor);
    let valid=fold_until(values,true,fn(x)=>fn(ok)=>!ok,fn(x)=>fn(ok)=>ok && g.unit(x));
    if !valid {return Err("Height and normal mask samples must be in [0, 1]");}
    return Ok(values);
}
fn weights(primary:g.Image,mask:Option<g.Image>)->Result<List<f64>,String> {
    return mask.fold(fn(v)=>readMask(primary,v),fn(u)=>Ok([]));
}
fn mixId(method:String)->u32 {
    if method=="rnm" {return 0;}
    return if method=="whiteout" {1} else {2};
}
pub fn mixVectors(base:r.Point,detail:r.Point,method:String,weight:f64)->r.Point {
    return k.mixNormals(base,detail,mixId(method),weight);
}
record Combine {method:String,amount:f64,precision:Option<String>,}
pub fn combine()->Combine {return Combine{method:"rnm",amount:1f64,precision:None};}
fn sameSpace(base:g.Image,detail:g.Image)->Bool {
    return g.aligned(base,detail,true) && base.descriptor.units==detail.descriptor.units &&
        space(base.descriptor)==space(detail.descriptor);
}
pub fn normalCombine(base:g.Image,detail:g.Image,options:Combine,mask:Option<g.Image>)->Result<g.Image,String> {
    let a=g.requireImage(base,Some("normal"))?;
    let b=g.requireImage(detail,Some("normal"))?;
    let mode=options.method;
    if !sameSpace(a,b) || (mode!="lerp" && (mixId(mode)==2 || space(a.descriptor)!="tangent")) || !g.unit(options.amount) {
        return Err("Normal combine needs aligned maps in the same space, a valid method and amount in [0, 1]");
    }
    let gate=weights(a,mask)?;
    let target=g.retag(a.raster,a.descriptor,options.precision)?;
    let op=k.NormalOp{..operation(4,flat(),0f64),method:mixId(mode),amount:options.amount};
    let values=k.normalBatch(plane(a),plane(b),op,gate,a.raster.width*a.raster.height);
    return finish(a.raster,target,values,4,"clamp");
}

record Transition {mode:String,bias:f64,offset:f64,softness:f64,opacity:f64,precision:Option<String>,}
record Blended {value:g.Image,weight:g.Image,}
pub fn transition()->Transition {
    return Transition{mode:"height",bias:0f64,offset:0f64,softness:0f64,opacity:1f64,precision:None};
}
fn transitionValid(options:Transition)->Bool {
    return (options.mode=="height" || options.mode=="mix") && is_finite(options.bias) && is_finite(options.offset) &&
        is_finite(options.softness) && options.softness>=0f64 && g.unit(options.opacity);
}
fn blendSamples(a:g.Raster,b:g.Raster,o:Transition,gate:List<f64>,target:g.Descriptor,mask:g.Descriptor)->Result<Blended,String> {
    let values=buffer(k.heightBatch(a.data,b.data,gate,o.offset,o.bias,o.softness,o.opacity,o.mode=="mix"));
    var data:Buffer<f64>=Buffer.empty();
    var weight:Buffer<f64>=Buffer.empty();
    var issue:String="";
    for p in k.seq(a.width*a.height) {
        let x=values.at_or(3*p+2,0f64);
        if issue=="" {
            if !is_finite(values.at_or(3*p,0f64)) {issue="Height layer offset exceeds its numeric range";}
            else {issue=g.packIssue(x,target,false,"error");}
        }
        data=data.push(g.encode(x,target,false));
        weight=weight.push(values.at_or(3*p+1,0f64));
    }
    if issue!="" {return Err(issue);}
    return Ok(Blended{value:g.wrap(g.Raster{..a,data:data.freeze()},target),
        weight:g.wrap(g.Raster{..a,data:weight.freeze()},mask)});
}
pub fn heightBlend(base:g.Image,layer:g.Image,options:Transition,mask:Option<g.Image>)->Result<Blended,String> {
    let a=g.requireImage(base,Some("height"))?;
    let b=g.requireImage(layer,Some("height"))?;
    if !g.aligned(a,b,true) || a.descriptor.units!=b.descriptor.units || !transitionValid(options) {
        return Err("Height blend needs aligned heights with matching units and valid transition controls");
    }
    let target=g.retag(a.raster,a.descriptor,options.precision)?;
    let selection=g.Descriptor{..a.descriptor,intent:"mask",units:"unitless",precision:"float64",domain:"unit"};
    let gate=weights(a,mask)?;
    return blendSamples(a.raster,b.raster,options,gate,target,selection);
}

// Graph runners bind defaults and preserve named outputs.
pub fn runNormalDecode(source:g.Raster,options:Import)->Result<g.Value,String> {
    return ports.value(normalDecode(source,options));
}
pub fn runNormalNormalize(source:g.Image,fallback:Option<r.Point>,precision:Option<String>)->Result<g.Value,String> {
    let direction=fallback.fold(fn(v)=>v,fn(u)=>flat());
    return ports.value(normalNormalize(source,direction,precision));
}
pub fn runNormalInvert(source:g.Image,axes:Option<String>,precision:Option<String>)->Result<g.Value,String> {
    return ports.value(normalInvert(source,g.get(axes,"xy"),precision));
}
pub fn runNormalRotate(source:g.Image,axis:Option<r.Point>,degrees:f64,precision:Option<String>)->Result<g.Value,String> {
    return ports.value(normalRotate(source,axis.fold(fn(v)=>v,fn(u)=>flat()),degrees,precision));
}
pub fn runNormalOrientation(source:g.Image,direction:Option<String>,precision:Option<String>)->Result<g.Value,String> {
    return ports.value(normalOrientation(source,g.get(direction,"opengl"),precision));
}
pub fn runHeightToNormal(source:g.Image,options:Derivative)->Result<g.Value,String> {
    return ports.value(heightToNormal(source,options));
}
pub fn runNormalCombine(base:g.Image,detail:g.Image,mask:Option<g.Image>,options:Combine)->Result<g.Value,String> {
    return ports.value(normalCombine(base,detail,options,mask));
}
pub fn runHeightBlend(base:g.Image,layer:g.Image,mask:Option<g.Image>,options:Transition)->Result<Blended,String> {
    return heightBlend(base,layer,options,mask);
}

// The tangent and surface normal can come from a constant frame or a
// matched pair of maps. Handedness can vary independently at each texel.
record Frame {
    to:Option<String>,orientation:Option<String>,precision:Option<String>,
    normal:Option<r.Point>,tangent:Option<r.Point>,handedness:f64,
}
record Maps {surface:Option<g.Image>,tangent:Option<g.Image>,handedness:Option<g.Image>,}
pub fn frame()->Frame {
    return Frame{to:None,orientation:None,precision:None,normal:None,tangent:None,handedness:1f64};
}
pub fn maps()->Maps {return Maps{surface:None,tangent:None,handedness:None};}
fn frameTarget(d:g.Descriptor,f:Frame,inputs:Maps)->Result<g.Descriptor,String> {
    let from=space(d);
    let to=g.get(f.to,if from=="tangent" {"world"} else {"tangent"});
    let invalid=f.orientation.fold(fn(v)=>to!="tangent" || !convention(v),fn(u)=>false);
    let uniform=f.normal!=None || f.tangent!=None;
    if (to!="tangent" && to!="world") || invalid || (inputs.surface==None)!=(inputs.tangent==None) ||
        (inputs.surface!=None && uniform) {
        return Err("Normal conversion needs tangent or world space and a uniform frame or paired frame maps");
    }
    if f.normal.fold(fn(v)=>!vector(v),fn(u)=>false) || f.tangent.fold(fn(v)=>!vector(v),fn(u)=>false) ||
        m.abs(f.handedness)!=1f64 {
        return Err("Normal frame needs finite XYZ axes and a handedness of -1 or +1");
    }
    let direction=g.get(f.orientation,if from=="tangent" {orientation(d)} else {"opengl"});
    let tag:Option<String>=if to=="tangent" {Some(direction)} else {None};
    return Ok(g.Descriptor{..d,normalSpace:Some(to),normalOrientation:tag});
}
fn frameAxis(image:g.Image,source:g.Image,label:String)->Result<k.FrameAxis,String> {
    let input=g.requireImage(source,None)?;
    let d=input.descriptor;
    let world=d.intent=="normal" && space(d)=="world";
    let xyz=d.intent=="data" && input.raster.channels==3 && d.alpha=="none" && g.floating(d.precision);
    if !g.aligned(image,input,true) || d.units!="unitless" || !(world || xyz) {
        return Err(string_concat(label," needs an aligned world normal or float XYZ data map"));
    }
    return Ok(k.FrameAxis{plane:plane(input),raw:xyz,axis:flat()});
}
fn constantAxis(v:r.Point)->k.FrameAxis {
    let empty=k.NormalPlane{data:[],stride:3,scale:1f64,sign:1f64,premul:false,alpha:false};
    return k.FrameAxis{plane:empty,raw:false,axis:v};
}
fn signMap(image:g.Image,signs:g.Image,info:k.FrameInfo)->Result<k.FrameInfo,String> {
    let input=g.requireImage(signs,None)?;
    if !g.aligned(image,input,true) || !g.gray(input.descriptor) {
        return Err("Handedness needs an aligned scalar sign image");
    }
    return Ok(k.FrameInfo{..info,signs:input.raster.data,mask:input.descriptor.intent=="mask",scale:g.scale(input.descriptor)});
}
fn resolveFrame(image:g.Image,f:Frame,inputs:Maps,world:Bool)->Result<k.FrameInfo,String> {
    let normal=f.normal.fold(fn(v)=>v,fn(u)=>flat());
    let tangent=f.tangent.fold(fn(v)=>v,fn(u)=>r.point(1f64,0f64,0f64));
    let readN:Result<k.FrameAxis,String>=inputs.surface.fold(fn(v)=>frameAxis(image,v,"Surface normal"),fn(u)=>Ok(constantAxis(normal)));
    let readT:Result<k.FrameAxis,String>=inputs.tangent.fold(fn(v)=>frameAxis(image,v,"Surface tangent"),fn(u)=>Ok(constantAxis(tangent)));
    let n=readN?;
    let t=readT?;
    let info=k.FrameInfo{n:n,t:t,signs:[],hand:f.handedness,mask:false,scale:1f64,world:world};
    return inputs.handedness.fold(fn(layer)=>signMap(image,layer,info),fn(u)=>Ok(info));
}
fn frameError(code:u32)->String {
    return ["","Normal unassociation exceeds its numeric range",
        "Surface normal needs coverage at every visible sample","Surface normal components exceed the frame range",
        "Surface tangent needs coverage at every visible sample","Surface tangent components exceed the frame range",
        "Handedness data samples must be signed -1 or +1",
        "Tangent frame needs a nonzero normal and an independent tangent"].at_or(code,"Invalid tangent frame");
}
fn mapFrame(image:g.Image,info:k.FrameInfo,target:g.Descriptor)->Result<g.Image,String> {
    let grid=image.raster;
    let pixels=k.normalFrames(plane(image),info,grid.width*grid.height);
    var values:Buffer<f64>=Buffer.empty();
    var issue:u32=0;
    for p in pixels {
        if issue==0 {issue=p.error;}
        values=values.push(p.v.x).push(p.v.y).push(p.v.z).push(p.w);
    }
    if issue!=0 {return Err(frameError(issue));}
    return finish(grid,target,values.freeze(),4,"clamp");
}
pub fn normalSpace(source:g.Image,options:Frame,inputs:Maps)->Result<g.Image,String> {
    let image=g.requireImage(source,Some("normal"))?;
    let d=frameTarget(image.descriptor,options,inputs)?;
    if space(d)==space(image.descriptor) {
        return transform(image,d,options.precision,operation(0,flat(),0f64),"clamp");
    }
    let info=resolveFrame(image,options,inputs,space(d)=="world")?;
    let target=g.retag(image.raster,d,options.precision)?;
    return mapFrame(image,info,target);
}
pub fn runNormalSpace(source:g.Image,inputs:Maps,options:Frame)->Result<g.Value,String> {
    return ports.value(normalSpace(source,options,inputs));
}
