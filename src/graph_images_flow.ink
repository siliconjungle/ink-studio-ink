module Studio.GraphImageFlow;
import "graph_images.ink" as g;
import "graph_images_filters.ink" as filters;
import "portimages_core.ink" as k;
import "js_math.ink" as m;

// Source, displacement, angular and intensity fields may have unrelated
// resolutions. All driver reads use their own dimensions and border policy.
record Field {grid:k.Grid,data:List<f64>,linear:Bool,}
enum Mode {Shift,Angular(Field),Vector,Slope(f64),}
record Path {
    map:Field,mode:Mode,intensity:Option<Field>,vectors:List<k.UV>,
    delta:k.UV,source:k.UV,
}
record Site {index:u32,weight:f64,}
fn sites(grid:k.Grid,p:k.UV,linear:Bool)->List<Site> {
    let taps=k.textureFootprint(grid.width,grid.height,p.x,p.y,linear,1f64);
    return taps.map(fn(t)=>Site{index:k.pixelIndex(grid,t.x,t.y,0),weight:t.w});
}
fn read(field:Field,p:k.UV)->k.UV {
    let taps=sites(field.grid,p,field.linear);
    let data=field.data;
    var x:f64=0f64;
    var y:f64=0f64;
    for tap in taps {
        // The out-of-bounds index of a transparent tap reads as zero.
        if tap.weight>0f64 {
            x=x+tap.weight*data.at_or(tap.index,0f64);
            if field.grid.channels==2 {y=y+tap.weight*data.at_or(tap.index+1,0f64);}
        }
    }
    return k.uv(x,y);
}
fn bounded(p:k.UV)->Bool {
    return is_finite(p.x) && is_finite(p.y) && m.abs(p.x)<=1e9f64 && m.abs(p.y)<=1e9f64;
}
fn advance(p:k.UV,d:k.UV,vector:k.UV,strength:f64)->k.UV {
    return k.uv(k.displace(p.x,strength,d.x,vector.x),k.displace(p.y,strength,d.y,vector.y));
}
fn gain(path:Path,p:k.UV)->f64 {
    return path.intensity.fold(fn(field)=>read(field,p).x,fn(u)=>1f64);
}
fn gradient(path:Path,p:k.UV)->k.UV {
    let field=path.map;
    let w=f64_from_u32(field.grid.width);
    let h=f64_from_u32(field.grid.height);
    let right=read(field,k.uv(p.x+1f64/w,p.y)).x;
    let left=read(field,k.uv(p.x-1f64/w,p.y)).x;
    let down=read(field,k.uv(p.x,p.y+1f64/h)).x;
    let up=read(field,k.uv(p.x,p.y-1f64/h)).x;
    return k.uv(k.gradient(right,left,w,path.source.x),k.gradient(down,up,h,path.source.y));
}
fn turn(path:Path,p:k.UV,field:Field)->k.UV {
    let heading=read(field,p);
    let len=m.hypot(heading.x,heading.y);
    if len<1e-10f64 {return p;}
    let unit=k.uv(heading.x/len,heading.y/len);
    return advance(p,path.delta,unit,gain(path,p)*read(path.map,p).x);
}
fn chain(path:Path,start:k.UV)->k.UV {
    var p:k.UV=start;
    for vector in path.vectors {
        if bounded(p) {
            let strength=gain(path,p)*read(path.map,p).x;
            p=advance(p,path.delta,vector,strength);
        }
    }
    return p;
}
fn mapped(path:Path,p:k.UV)->k.UV {
    return match path.mode {
        Mode.Shift=>chain(path,p),
        Mode.Vector=>advance(p,path.delta,read(path.map,p),gain(path,p)),
        Mode.Slope(sign)=>advance(p,path.delta,gradient(path,p),sign*gain(path,p)),
        Mode.Angular(field)=>turn(path,p,field),
    };
}

record Control {amount:f64,units:String,smooth:u32,mapBorder:g.Border,mapFilter:String,}
pub fn control()->Control {
    return Control{amount:1f64,units:"pixels",smooth:0,mapBorder:g.inherit(),mapFilter:"linear"};
}
record Spec {
    control:Control,kind:String,angle:f64,directionScale:f64,slope:String,yAxis:String,
    axes:u32,combine:String,encoding:Option<String>,center:Option<g.Pair>,
}
fn defaults(kind:String,control:Control)->Spec {
    return Spec{control:control,kind:kind,angle:0f64,directionScale:1f64,slope:"downhill",yAxis:"down",
        axes:2,combine:"chain",encoding:None,center:None};
}
fn limit(x:f64)->Bool {return is_finite(x) && m.abs(x)<=1e6f64;}
fn valid(o:Spec)->Bool {
    let c=o.control;
    return (c.units=="pixels" || c.units=="normalized") && limit(c.amount) && limit(o.angle) &&
        limit(o.directionScale) && c.smooth<=32 && g.sampling(c.mapFilter) && (o.slope=="downhill" || o.slope=="uphill") &&
        (o.yAxis=="down" || o.yAxis=="up") && (o.axes==1 || o.axes==2 || o.axes==4) &&
        (o.combine=="chain" || o.combine=="average" || o.combine=="min" || o.combine=="max");
}
fn imageView(source:g.Image,kind:String)->Result<g.Image,String> {
    let image=g.requireImage(source,None)?;
    let d=image.descriptor;
    let vector=kind=="vector";
    let slope=kind=="slope";
    let compatible=d.intent=="data" || (!vector && d.intent=="mask") || (slope && d.intent=="height");
    let channels:u32=if vector {2} else {1};
    if d.alpha!="none" || image.raster.channels!=channels || !compatible || (!slope && d.units!="unitless") {
        let type=if vector {"unitless RG data"} else {if slope {"scalar height, mask or data"} else {"unitless scalar mask or data"}};
        return Err(string_concat(string_concat(kind," driver needs an unassociated "),string_concat(type," image")));
    }
    return Ok(image);
}
fn components(source:g.Image,count:u32)->u32 {return source.raster.width*source.raster.height*count;}
fn auxiliary(source:Option<g.Image>,kind:String)->Result<u32,String> {
    let image=source.fold(fn(v)=>imageView(v,kind),fn(u)=>Err("Missing driver"));
    if source==None {return Ok(0);}
    let view=image?;
    return Ok(components(view,if kind=="angle" {2} else {1}));
}
fn budget(o:Spec,size:g.Extent,automatic:Bool,count:u32)->Bool {
    let paths:u32=if o.kind=="multi" {2*o.axes} else {if o.kind=="slope" {4} else {1}};
    let visits=paths*(if automatic {5} else {1});
    return count<=8000000 && size.width*size.height<=quot_or(120000000,visits,0);
}
record Inputs {map:g.Image,angle:Option<g.Image>,intensity:Option<g.Image>,}
fn validate(input:Inputs,o:Spec,size:g.Extent,automatic:Bool)->Result<Bool,String> {
    if !valid(o) {return Err("Invalid displacement amount, direction, smoothing or sampling options");}
    let kind=if o.kind=="vector" || o.kind=="slope" {o.kind} else {"displacement"};
    let map=imageView(input.map,kind)?;
    let angle=auxiliary(input.angle,"angle")?;
    let intensity=auxiliary(input.intensity,"intensity")?;
    if !budget(o,size,automatic,length(map.raster.data)+angle+intensity) {
        return Err("Image displacement exceeds its field or sample budget");
    }
    let border=g.borders(o.control.mapBorder,map.descriptor.tiling)?;
    return Ok(true);
}
record Encoding {center:g.Pair,unorm:Bool,vector:Bool,ySign:f64,}
fn encoding(o:Spec,d:g.Descriptor)->Result<Encoding,String> {
    let vector=o.kind=="vector";
    let name=g.get(o.encoding,if g.maximum(d.precision)>0f64 {"unorm"} else {"signed"});
    let unorm=vector && name=="unorm";
    let fallback=if unorm {0.5f64} else {0f64};
    let p=o.center.fold(fn(v)=>v,fn(u)=>g.pair(fallback,fallback));
    let compatible=if unorm {g.unit(p.x) && g.unit(p.y)} else {limit(p.x) && limit(p.y)};
    if !compatible || (vector && name!="unorm" && name!="signed") {
        return Err("Invalid displacement center or vector encoding");
    }
    return Ok(Encoding{center:p,unorm:unorm,vector:vector,ySign:if o.yAxis=="up" {-1f64} else {1f64}});
}
fn values(image:g.Image,e:Encoding)->Result<List<f64>,String> {
    let scale=g.scale(image.descriptor);
    let gain=if e.unorm {2f64} else {1f64};
    var valid:Bool=true;
    var out:Buffer<f64>=Buffer.empty();
    var second:Bool=false;
    for raw in image.raster.data {
        let x=raw/scale;
        valid=valid && (if e.unorm {g.unit(x)} else {limit(x)});
        let offset=if second {e.center.y} else {e.center.x};
        let sign=if second {e.ySign} else {1f64};
        out=out.push(k.driver(x,offset,gain)*sign);
        if e.vector {second= !second;}
    }
    if !valid {return Err("Displacement map sample is outside its encoding range");}
    return Ok(out.freeze());
}
fn angles(image:g.Image,o:Spec)->Result<List<f64>,String> {
    let scale=g.scale(image.descriptor);
    var valid:Bool=true;
    var out:Buffer<f64>=Buffer.empty();
    for raw in image.raster.data {
        let x=raw/scale;
        if !limit(x) {valid=false;}
        if valid {
            let v=k.heading(k.turns(x,o.directionScale,o.angle));
            out=out.push(v.x).push(v.y);
        }
    }
    if !valid {return Err("Invalid displacement angle in turns");}
    return Ok(out.freeze());
}
fn strengths(image:g.Image)->Result<List<f64>,String> {
    let data=k.decoded(image.raster.data,g.scale(image.descriptor));
    var valid:Bool=true;
    for n in data {valid=valid && g.unit(n);}
    if !valid {return Err("Displacement intensity samples must be within [0, 1]");}
    return Ok(data);
}
// All drivers share one smoothing kernel. Each keeps its own dimensions,
// number of components and inherited border when applying it.
fn smoothing(control:Control)->List<k.Plan> {
    if control.amount==0f64 || control.smooth==0 {return [];}
    return k.gaussianPlans(control.smooth,filters.standard(control.smooth));
}
fn field(image:g.Image,channels:u32,data:List<f64>,control:Control,plans:List<k.Plan>)->Result<Field,String> {
    let edges=g.borders(control.mapBorder,image.descriptor.tiling)?;
    let grid=g.grid(image.raster.width,image.raster.height,channels,edges);
    let linear=control.mapFilter=="linear";
    if length(plans)==0 {return Ok(Field{grid:grid,data:data,linear:linear});}
    let allowed=filters.checkWork(grid,"float64",filters.cost(plans),3)?;
    return Ok(Field{grid:grid,data:filters.passes(data,grid,plans),linear:linear});
}
fn extra(image:g.Image,o:Spec,angle:Bool,plans:List<k.Plan>)->Result<Option<Field>,String> {
    let decoded=if angle {angles(image,o)} else {strengths(image)};
    let data=decoded?;
    let driver=field(image,if angle {2} else {1},data,o.control,plans)?;
    return Ok(Some(driver));
}
fn directions(o:Spec)->List<k.UV> {
    if o.kind!="multi" {return [k.heading(o.angle)];}
    var out:Buffer<k.UV>=Buffer.empty();
    for i in k.seq(o.axes) {
        let v=k.heading(o.angle+f64_from_u32(i)*180f64/f64_from_u32(o.axes));
        out=out.push(v).push(k.uv(-v.x,-v.y));
    }
    return out.freeze();
}
fn path(width:u32,height:u32,o:Spec,map:Field,heading:Option<Field>,intensity:Option<Field>)->Path {
    let source=k.uv(f64_from_u32(width),f64_from_u32(height));
    let amount=o.control.amount;
    let distance=if o.kind=="multi" && o.combine!="chain" {m.abs(amount)} else {amount};
    let delta=if o.control.units=="pixels" {k.uv(distance/source.x,distance/source.y)} else {k.uv(distance,distance)};
    let sign=if o.slope=="uphill" {1f64} else {-1f64};
    let mode=if o.kind=="vector" {Mode.Vector} else {if o.kind=="slope" {Mode.Slope(sign)}
        else {heading.fold(fn(field)=>Mode.Angular(field),fn(u)=>Mode.Shift)}};
    return Path{map:map,mode:mode,intensity:intensity,vectors:directions(o),source:source,delta:delta};
}
fn primary(image:g.Image,o:Spec,plans:List<k.Plan>)->Result<Field,String> {
    let e=encoding(o,image.descriptor)?;
    let data=values(image,e)?;
    return field(image,image.raster.channels,data,o.control,plans);
}
fn assemble(width:u32,height:u32,o:Spec,base:Result<Field,String>,
    angle:Result<Option<Field>,String>,strength:Result<Option<Field>,String>)->Result<Path,String> {
    let map=base?;
    let heading=angle?;
    let intensity=strength?;
    return Ok(path(width,height,o,map,heading,intensity));
}
fn prepare(input:Inputs,o:Spec,width:u32,height:u32)->Result<Path,String> {
    let plans=smoothing(o.control);
    return assemble(width,height,o,primary(input.map,o,plans),
        input.angle.fold(fn(v)=>extra(v,o,true,plans),fn(u)=>Ok(None)),
        input.intensity.fold(fn(v)=>extra(v,o,false,plans),fn(u)=>Ok(None)));
}
