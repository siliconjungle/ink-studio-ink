module Studio.GeometryRoutesProjected;
import "geometry_routes.ink" as r;
import "geometry_routes_stations.ink" as stations;
import "geometry_routes_paint.ink" as paint;
import "geometry_profile.ink" as p;
import "render_outputs.ink" as output;
import "rig.ink" as v;

// Strip and size references are indices into Options.images. Reusing an
// image index shares its budget, even across strips and attached sprites.
record Strip {id:String,paint:u32,across:p.UV,lift:p.UV,repeat:f64,scroll:f64,}
record Size {minPixels:f64,paint:u32,pivot:Option<p.UV>,native:Bool,}
record Prop {id:String,distance:f64,offset:f64,elevation:f64,height:f64,sizes:List<Size>,}
record Options {width:List<p.UV>,step:Option<f64>,images:List<paint.Image>,strips:List<Strip>,props:List<Prop>,}
record Vertex {point:v.Point,u:f64,v:f64,}
record Pair {left:Vertex,right:Vertex,}
record Ribbon {owner:u32,paint:u32,scroll:f64,edges:List<Pair>,}
record Dimensions {width:u32,height:u32,pivot:Option<p.UV>,}
record Cel {paint:u32,minPixels:f64,pivot:p.UV,native:Bool,}
record Attachment {id:String,owner:u32,point:v.Point,height:f64,cels:List<Cel>,}
record Model {length:f64,track:stations.Track,images:List<paint.Image>,ribbons:List<Ribbon>,
    attachments:List<Attachment>,owners:List<Option<output.Owner>>,}

pub fn strip(id:String,image:u32)->Strip {
    return Strip{id:id,paint:image,across:p.uv(-1f64,1f64),lift:p.uv(0f64,0f64),repeat:4f64,scroll:0f64};
}
pub fn size(image:u32)->Size {return Size{minPixels:0f64,paint:image,pivot:None,native:false};}
pub fn prop(id:String,distance:f64,sizes:List<Size>)->Prop {
    return Prop{id:id,distance:distance,offset:0f64,elevation:0f64,height:1f64,sizes:sizes};
}
pub fn constant(width:f64)->List<p.UV> {return [p.uv(0f64,width)];}
pub fn defaults(images:List<paint.Image>,strips:List<Strip>)->Options {
    return Options{width:constant(4f64),step:None,images:images,strips:strips,props:[]};
}
fn issue(reason:String)->String {return stations.issue(reason);}
fn emptyImage()->paint.Image {return paint.Image{width:0,height:0,pixels:[],pivot:None};}
fn finite(q:p.UV)->Bool {return is_finite(q.x) && is_finite(q.y);}
fn typed(id:String,kind:String)->Option<output.Owner> {return Some(output.Owner{id:id,kind:kind});}
fn owners(o:Options)->Result<List<Option<output.Owner>>,String> {
    if length(o.strips)<1 || length(o.strips)>24 || length(o.props)>1024 {
        return Err(issue("supply 1–24 strips and up to 1024 props"));
    }
    let background:List<Option<output.Owner>>=[None];
    let strips=o.strips.map(fn(row)=>typed(row.id,"strip"));
    let props=o.props.map(fn(row)=>typed(row.id,"prop"));
    let table=background.concat(strips).concat(props);
    if !output.names(table).fold(fn(names)=>true,fn(err)=>false) {
        return Err(issue("strips and props need distinct IDs"));
    }
    return Ok(table);
}
fn validStrip(s:Strip,total:f64)->Bool {
    return finite(s.across) && s.across.x>= -1f64 && s.across.y<=1f64 && s.across.x<s.across.y &&
        finite(s.lift) && is_finite(s.repeat) && s.repeat>0f64 && total/s.repeat<=9007199254740991f64 &&
        is_finite(s.scroll) && is_finite(s.scroll/s.repeat);
}
fn validProp(s:Prop,total:f64)->Bool {
    return is_finite(s.distance) && s.distance>=0f64 && s.distance<=total && is_finite(s.offset) && is_finite(s.elevation) &&
        is_finite(s.height) && s.height>0f64 && length(s.sizes)>=1 && length(s.sizes)<=32;
}
fn references(o:Options,total:f64)->Result<List<u32>,String> {
    if !foldl(o.strips,true,fn(s)=>fn(ok)=>ok && validStrip(s,total)) {
        return Err(issue("strip needs an increasing fraction across the width and a positive repeat distance"));
    }
    if !foldl(o.props,true,fn(s)=>fn(ok)=>ok && validProp(s,total)) {
        return Err(issue("props need an on-route distance, positive height and 1–32 painted sizes"));
    }
    var refs:Buffer<u32>=Buffer.empty();
    for s in o.strips {refs=refs.push(s.paint);}
    for s in o.props {for cel in s.sizes {refs=refs.push(cel.paint);}}
    return Ok(refs.freeze());
}
fn checkImages(images:List<paint.Image>,refs:List<u32>)->String {
    var seen:Map<u32,Bool>=Map.empty();
    var pixels:f64=0f64;
    var error:String="";
    for index in refs {
        if error=="" && !seen.get_or(index,false) {
            let image=images.at_or(index,emptyImage());
            let n=f64_from_u32(image.width)*f64_from_u32(image.height);
            pixels=pixels+n;
            if pixels>8388608f64 {error=issue("painted images exceed the route budget");}
            else {if n<1f64 || n!=f64_from_u32(length(image.pixels)) {error=issue("supply a painted image or an indexed cel");}}
            seen=seen.set(index,true);
        }
    }
    return error;
}
fn edge(row:stations.Section,s:Strip)->Pair {
    let left=stations.crossSection(row.point,row.edge,s.across.x,s.lift.x);
    let right=stations.crossSection(row.point,row.edge,s.across.y,s.lift.y);
    let along=row.distance/s.repeat;
    return Pair{left:Vertex{point:left,u:0f64,v:along},right:Vertex{point:right,u:1f64,v:along}};
}
fn ribbon(i:u32,s:Strip,path:stations.Track)->Ribbon {
    return Ribbon{owner:i+1,paint:s.paint,scroll:s.scroll/s.repeat,
        edges:path.rows.map(fn(row)=>edge(row,s))};
}
fn dimensions(texture:paint.Image)->Dimensions {
    return Dimensions{width:texture.width,height:texture.height,pivot:texture.pivot};
}
fn cel(s:Size,texture:Dimensions)->Cel {
    let base=texture.pivot.fold(fn(q)=>q,fn(u)=>p.uv(f64_from_u32(texture.width)/2f64,f64_from_u32(texture.height)));
    return Cel{paint:s.paint,minPixels:s.minPixels,pivot:s.pivot.fold(fn(q)=>q,fn(u)=>base),native:s.native};
}
fn validSizes(cels:List<Cel>)->Bool {
    var last:f64=-1f64;
    var valid:Bool=true;
    for row in cels {
        valid=valid && is_finite(row.minPixels) && row.minPixels>=0f64 && row.minPixels>last && finite(row.pivot);
        last=row.minPixels;
    }
    return valid;
}
fn attach(props:List<Prop>,images:List<Dimensions>,strips:u32,path:stations.Track)->Result<List<Attachment>,String> {
    var out:Buffer<Attachment>=Buffer.empty();
    var error:String="";
    for prop0 in props {
        if error=="" {
            let cels=prop0.sizes.map(fn(s)=>cel(s,images.at_or(s.paint,dimensions(emptyImage()))));
            let anchor=stations.sample(path,prop0.distance,prop0.offset,prop0.elevation);
            let id=strips+out.len()+1;
            let point=anchor.fold(fn(a)=>a.point,fn(e)=>v.zero());
            out=out.push(Attachment{id:prop0.id,owner:id,point:point,height:prop0.height,cels:cels});
            if !validSizes(cels) {error=issue("sprite sizes need increasing pixel thresholds and an XY pivot");}
            else {error=anchor.fold(fn(a)=>"",fn(e)=>e);}
        }
    }
    if error!="" {return Err(error);}
    return Ok(out.freeze());
}
pub fn createSampled(total:f64,points:Option<List<v.Point>>,o:Options,at:fn(f64)->v.Point)->Result<Model,String> {
    let path=stations.track(total,points,o.width,o.step,at)?;
    let table=owners(o)?;
    let refs=references(o,total)?;
    let error=checkImages(o.images,refs);
    if error!="" {return Err(error);}
    let strips=o.strips.map_indexed(fn(i)=>fn(s)=>ribbon(i,s,path));
    let props=attach(o.props,o.images.map(fn(texture)=>dimensions(texture)),length(strips),path)?;
    return Ok(Model{length:total,track:path,images:o.images,ribbons:strips,attachments:props,owners:table});
}
pub fn create(path:r.Route,o:Options)->Result<Model,String> {
    if path.error!=0 || length(path.sections)==0 {return Err(issue("supply a sampled path or XYZ points"));}
    return createSampled(path.length,Some(path.vertices),o,fn(x)=>r.sample(path,x).point);
}
pub fn fromPoints(points:List<v.Point>,o:Options)->Result<Model,String> {
    return create(r.polyline(points,r.upward()),o);
}
pub fn sample(route:Model,distance:f64,offset:f64,elevation:f64)->Result<stations.Sample,String> {
    return stations.sample(route.track,distance,offset,elevation);
}
