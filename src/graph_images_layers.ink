module Studio.GraphImageLayers;
import "graph_images.ink" as g;
import "graph_images_maps.ink" as maps;
import "graph_images_adjust.ink" as adjust;
import "graph_images_color.ink" as color;
import "graph_images_normals.ink" as normals;
import "graph_images_blend.ink" as blend;
import "portimages_core.ink" as k;
import "rig.ink" as r;
import "std:json" as j;

// Ordered channel records retain arbitrary metadata. Layering returns a
// patch, leaving unchanged maps and existing metadata with the caller.
record Channel {name:String,raster:g.Image,metadata:List<j.Member>,}
record Output {name:String,raster:g.Image,}
record Details {name:String,metadata:List<j.Member>,}
record Patch {maps:List<Output>,metadata:List<Details>,}
record Rule {name:String,mode:Option<String>,opacity:f64,}
record Height {bias:f64,offset:f64,softness:f64,}
record Sampling {filter:Option<String>,border:g.Border,}
record Options {
    opacity:f64,defaultMode:String,channels:List<Rule>,transform:maps.Affine,
    sampling:Sampling,maskSpace:String,height:Option<Height>,
}
pub fn channel(name:String,image:g.Image)->Channel {return Channel{name:name,raster:image,metadata:[]};}
pub fn rule(name:String,mode:String,opacity:f64)->Rule {return Rule{name:name,mode:Some(mode),opacity:opacity};}
pub fn height()->Height {return Height{bias:0f64,offset:0f64,softness:0f64};}
pub fn sampling()->Sampling {return Sampling{filter:None,border:g.inherit()};}
pub fn options()->Options {
    return Options{opacity:1f64,defaultMode:"blend",channels:[],transform:maps.Affine{..maps.transform(),units:"normalized"},
        sampling:sampling(),maskSpace:"layer",height:None};
}
fn find(rows:List<Channel>,name:String)->Option<Channel> {
    var hit:Option<Channel>=None;
    for row in rows {if row.name==name {hit=Some(row);}}
    return hit;
}
fn unique(names:List<String>)->Bool {
    var ok:Bool=true;
    for name in names {ok=ok && length(names.filter(fn(n)=>n==name))==1;}
    return ok;
}
fn coordinate(meta:List<j.Member>)->Option<j.Json> {return j.lookup(meta,"texCoord");}
// JSON preserves number spellings. UV indices 1 and 1.0 compare as
// numbers in the original material packet.
fn numeric(value:j.Json)->Option<f64> {
    return j.as_number(value).fold(fn(s)=>f64_from_decimal(s),fn(e)=>None);
}
fn sameUV(base:Channel,front:Channel)->Bool {
    let a=coordinate(base.metadata);
    let b=coordinate(front.metadata);
    if a==None || b==None || a==b {return true;}
    let left:Option<f64>=a.fold(fn(v)=>numeric(v),fn(u)=>None);
    return left!=None && left==b.fold(fn(v)=>numeric(v),fn(u)=>None);
}
fn typed(image:g.Image,name:String)->Result<g.Image,String> {
    if !g.valid(image,None) {
        return Err(string_concat(string_concat("Material layer map ",name)," needs a typed image. Use image.declare."));
    }
    return Ok(image);
}
record Transform {matrix:r.Matrix,flow:List<f64>,normal:List<f64>,}
fn geometry(o:Options)->Result<Transform,String> {
    if !g.unit(o.opacity) || (o.defaultMode!="blend" && o.defaultMode!="keep") ||
        (o.maskSpace!="base" && o.maskSpace!="layer") {
        return Err("Invalid material layer opacity, channel rules, mask space or UV transform");
    }
    if !g.sampling(g.get(o.sampling.filter,"nearest")) {return Err("Material layer filter must be nearest or linear");}
    let checked=g.borders(o.sampling.border,g.edges("clamp","clamp"))?;
    let t=maps.forward(g.raster(1,1,1,[0f64]),maps.Affine{..o.transform,units:"normalized"})?;
    let matrix=k.inverse(t);
    if k.singular(t.x,matrix) {return Err("Image transform matrix must be invertible");}
    let det=k.determinant(t.x.x,t.x.y,t.y.x,t.y.y);
    if !is_finite(det) || det==0f64 {return Err("Degenerate material UV transform");}
    return Ok(Transform{matrix:matrix,flow:[t.x.x,t.x.y,t.y.x,t.y.y],
        normal:k.inverseLinear(t.x.x,t.x.y,t.y.x,t.y.y,det)});
}
fn kind(name:String,d:g.Descriptor)->u32 {
    if d.intent=="color" {return 5;}
    if name=="normal" {return if normals.space(d)=="world" {4} else {3};}
    if name=="flow" {return 2;}
    return if name=="height" || name=="emission" || name=="baseColor" {0} else {1};
}
fn neutral(name:String)->f64 {return if name=="roughness" || name=="ao" || name=="opacity" {1f64} else {0f64};}
fn mode(choice:Rule,d:g.Descriptor,keep:Bool)->Result<String,String> {
    let normal=choice.name=="normal";
    let world=normals.space(d)=="world";
    let normalDefault=if world {"lerp"} else {"rnm"};
    let fallback=if keep {"keep"} else {if normal {normalDefault} else {"copy"}};
    let mode=g.get(choice.mode,fallback);
    let allowed=if normal {mode=="lerp" || (!world && (mode=="whiteout" || mode=="rnm"))}
        else {mode!="switch" && blend.modeId(mode)<19};
    if (mode!="keep" && !allowed) || !g.unit(choice.opacity) {
        return Err(string_concat("Invalid material blend mode or opacity for ",choice.name));
    }
    return Ok(mode);
}
fn validateNames(base:List<Channel>,layer:List<Channel>,rules:List<Rule>)->Result<Bool,String> {
    if !unique(base.map(fn(c)=>c.name)) || !unique(layer.map(fn(c)=>c.name)) || !unique(rules.map(fn(c)=>c.name)) {
        return Err("Material layer channel and rule names must be unique");
    }
    var problem:String="";
    for rule in rules {
        if problem=="" && find(layer,rule.name)==None {
            let primary=find(base,rule.name);
            problem=primary.fold(fn(c)=>mode(rule,c.raster.descriptor,false).fold(fn(m)=>"",fn(e)=>e),
                fn(u)=>string_concat("Material rule names an unknown map ",rule.name));
        }
    }
    if problem!="" {return Err(problem);}
    return Ok(true);
}
fn ruleFor(name:String,d:g.Descriptor,o:Options)->Result<Rule,String> {
    let rules=o.channels.filter(fn(c)=>c.name==name);
    let choice=rules.at_or(0,Rule{name:name,mode:None,opacity:1f64});
    let mode=mode(choice,d,length(rules)==0 && o.defaultMode=="keep")?;
    return Ok(Rule{..choice,mode:Some(mode)});
}

fn empty()->k.MaterialPlane {
    let samples=k.NormalPlane{data:[],stride:1,scale:1f64,sign:1f64,premul:false,alpha:false};
    return k.MaterialPlane{grid:g.grid(0,0,1,g.edges("clamp","clamp")),samples:samples,kind:0,linear:false};
}
fn colorPlane(image:g.Image,space:String)->Result<k.NormalPlane,String> {
    let pixels=color.colors(image,space,1f64,"preserve")?;
    return Ok(k.NormalPlane{data:color.flatten(pixels,true),stride:4,scale:1f64,sign:1f64,premul:false,alpha:true});
}
fn plane(image:g.Image,name:String,space:String,o:Sampling)->Result<k.MaterialPlane,String> {
    let d=image.descriptor;
    let kind=kind(name,d);
    if ((kind==1 || kind==2) && (d.units!="unitless" || d.alpha!="none")) ||
        (kind==2 && !g.floating(d.precision)) {
        return Err(string_concat(string_concat("Material layer ",name)," needs unitless data with the expected encoding"));
    }
    if name=="normal" && d.intent!="normal" {return Err("Material layer normal needs a typed normal image");}
    let edges=g.borders(o.border,d.tiling)?;
    let linear=g.get(o.filter,d.sampling)=="linear";
    let data=if kind==5 {colorPlane(image,space)} else {Ok(normals.plane(image))};
    let samples=data?;
    let grid=g.grid(image.raster.width,image.raster.height,samples.stride,edges);
    return Ok(k.MaterialPlane{grid:grid,samples:samples,kind:kind,linear:linear});
}
fn maskPlane(mask:g.Image,o:Options)->Result<k.MaterialPlane,String> {
    if !g.validGray(mask) || mask.descriptor.alpha!="none" {return Err("Material layer mask needs a typed unitless grayscale image");}
    return plane(mask,"mask.layer","",if o.maskSpace=="layer" {o.sampling} else {sampling()});
}
record Gate {below:k.MaterialPlane,above:k.MaterialPlane,options:Height,}
fn gate(base:List<Channel>,layer:List<Channel>,s:Sampling,o:Height)->Result<Gate,String> {
    if !is_finite(o.bias) || !is_finite(o.offset) || !is_finite(o.softness) || o.softness<0f64 {
        return Err("Material height needs finite bias and offset and nonnegative softness");
    }
    let back=find(base,"height").fold(fn(c)=>typed(c.raster,"base height"),
        fn(u)=>Err("Material layer map base height needs a typed image. Use image.declare."))?;
    let front=find(layer,"height").fold(fn(c)=>typed(c.raster,"layer height"),
        fn(u)=>Err("Material layer map layer height needs a typed image. Use image.declare."))?;
    if back.descriptor.units!=front.descriptor.units {return Err("Material heights must use matching units");}
    let below=plane(back,"height","",Sampling{..sampling(),border:g.border("clamp")})?;
    let above=plane(front,"height","",s)?;
    return Ok(Gate{below:below,above:above,options:o});
}
record Context {geometry:Transform,mask:k.MaterialPlane,heights:Gate,settings:Options,}
fn context(base:List<Channel>,layer:List<Channel>,o:Options,mask:Option<g.Image>)->Result<Context,String> {
    let transform=geometry(o)?;
    let known=validateNames(base,layer,o.channels)?;
    let coverage=mask.fold(fn(m)=>maskPlane(m,o),fn(u)=>Ok(empty()))?;
    let heights=o.height.fold(fn(h)=>gate(base,layer,o.sampling,h),
        fn(u)=>Ok(Gate{below:empty(),above:empty(),options:height()}))?;
    return Ok(Context{geometry:transform,mask:coverage,heights:heights,settings:o});
}

record Job {name:String,source:g.Image,back:Option<g.Image>,target:g.Image,rule:k.MaterialRule,metadata:List<j.Member>,}
fn plan(c:Context,d:g.Descriptor,name:String,mode:String,amount:f64)->k.MaterialRule {
    let o=c.settings;
    let h=c.heights.options;
    let normal=name=="normal";
    return k.MaterialRule{matrix:c.geometry.matrix,vector:if normal {c.geometry.normal} else {c.geometry.flow},
        mode:if normal {normals.mixId(mode)} else {blend.modeId(mode)},opacity:o.opacity,amount:amount,
        local:o.maskSpace=="layer",limited:d.domain=="unit",height:name=="height",
        offset:h.offset,bias:h.bias,softness:h.softness,neutral:neutral(name),rgba:d.alpha!="none"};
}
fn job(base:List<Channel>,front:Channel,c:Context)->Result<List<Job>,String> {
    let name=front.name;
    let back=find(base,name);
    let target=back.fold(fn(row)=>row.raster,fn(u)=>front.raster);
    let d=target.descriptor;
    let choice=ruleFor(name,d,c.settings)?;
    let mode=g.get(choice.mode,"keep");
    if !k.materialActive(mode=="keep",c.settings.opacity,choice.opacity) {return Ok([]);}
    if back.fold(fn(row)=>!sameUV(row,front),fn(u)=>false) {
        return Err(string_concat(string_concat("Material layer map ",name)," uses different UV sets"));
    }
    let checked=typed(target,name)?;
    let paint=typed(front.raster,name)?;
    let layer=paint.descriptor;
    if d.units!=layer.units || (name=="normal" && normals.space(d)!=normals.space(layer)) {
        return Err(string_concat(string_concat("Material layer ",name)," needs matching units or normal space"));
    }
    let rule=plan(c,d,name,mode,choice.opacity);
    let old:Option<g.Image>=back.fold(fn(row)=>Some(row.raster),fn(u)=>None);
    return Ok([Job{name:name,source:paint,back:old,target:checked,rule:rule,metadata:front.metadata}]);
}
fn active(base:List<Channel>,layer:List<Channel>,c:Context)->Result<List<Job>,String> {
    var out:Buffer<Job>=Buffer.empty();
    var issue:String="";
    for front in layer {
        if issue=="" {
            let binding=job(base,front,c);
            issue=binding.fold(fn(v)=>"",fn(e)=>e);
            let changes:List<Job>=binding.fold(fn(v)=>v,fn(e)=>[]);
            for change in changes {out=out.push(change);}
        }
    }
    if issue!="" {return Err(issue);}
    return Ok(out.freeze());
}
fn stack(job:Job,c:Context)->Result<k.MaterialStack,String> {
    let space=adjust.linearSpace(job.target.descriptor.colorSpace);
    let front=plane(job.source,job.name,space,c.settings.sampling)?;
    let back=job.back.fold(fn(v)=>plane(v,job.name,space,sampling()),fn(u)=>Ok(empty()))?;
    return Ok(k.MaterialStack{front:front,back:back,mask:c.mask,below:c.heights.below,above:c.heights.above});
}
fn sampleIssue(name:String,code:u32)->String {
    if code==2 {return "Normal unassociation exceeds its numeric range";}
    if code==4 {return "Material height difference exceeds its numeric range";}
    let key=if code==3 {"mask.layer"} else {name};
    return string_concat(string_concat("Material layer ",key)," samples must be in [0, 1]");
}
fn rgb(curve:color.Curve,p:k.MaterialValue)->r.Point {
    return color.apply(curve,r.point(p.x,p.y,p.z));
}
fn encodeColor(d:g.Descriptor,v:r.Point,a:f64)->Result<List<f64>,String> {
    let associated=d.alpha=="premultiplied";
    let stored=g.encode(a,d,true);
    let red=k.encodedLane(v.x,associated,stored,a);
    let green=k.encodedLane(v.y,associated,stored,a);
    let blue=k.encodedLane(v.z,associated,stored,a);
    let samples=if d.alpha=="none" {[red,green,blue]} else {[red,green,blue,a]};
    return g.packAll(samples,d,"clamp");
}
fn encodeScalar(d:g.Descriptor,p:k.MaterialValue)->Result<List<f64>,String> {
    let count=string_byte_len(d.layout);
    if count==1 {return g.packAll([p.x],d,"error");}
    if count==2 {return g.packAll([p.x,p.y],d,"error");}
    if count==3 {return g.packAll([p.x,p.y,p.z],d,"error");}
    return g.packAll([p.x,p.y,p.z,p.w],d,"error");
}
fn encodeNormal(d:g.Descriptor,p:k.MaterialValue)->Result<List<f64>,String> {
    let words=normals.packed(d,r.point(p.x,p.y,p.z),p.w,"clamp");
    if words.issue!="" {return Err(words.issue);}
    return Ok(words.samples);
}
fn encode(job:Job,values:List<k.MaterialValue>)->Result<g.Image,String> {
    let d=job.target.descriptor;
    let grid=job.target.raster;
    let curve=color.prepare(adjust.linearSpace(d.colorSpace),d.colorSpace);
    let colors=if d.intent=="color" {values.map(fn(v)=>rgb(curve,v))} else {[]};
    let pixels=buffer(colors);
    let original=buffer(grid.data);
    var out:Buffer<f64>=Buffer.empty();
    var issue:String="";
    var i:u32=0;
    for p in values {
        if issue=="" {
            if p.error!=0 {issue=sampleIssue(job.name,p.error);}
            else {
                if p.bounds<0f64 {
                    // Zero-strength pixels preserve the original integer
                    // codes and any hidden RGB under zero alpha.
                    for lane in k.seq(grid.channels) {out=out.push(original.at_or(i*grid.channels+lane,0f64));}
                } else {
                    let encoded=if d.intent=="color" {encodeColor(d,pixels.at_or(i,r.zero()),p.a)}
                        else {if job.name=="normal" {encodeNormal(d,p)} else {encodeScalar(d,p)}};
                    issue=encoded.fold(fn(v)=>"",fn(e)=>e);
                    let samples:List<f64>=encoded.fold(fn(v)=>v,fn(e)=>[]);
                    for x in samples {out=out.push(x);}
                }
            }
        }
        i=i+1;
    }
    if issue!="" {return Err(issue);}
    return Ok(g.wrap(g.Raster{..grid,data:out.freeze()},d));
}
fn paint(job:Job,c:Context)->Result<g.Image,String> {
    let source=stack(job,c)?;
    let grid=job.target.raster;
    let values=k.materials(source,job.rule,0,grid.width*grid.height);
    return encode(job,values);
}
fn collect(jobs:List<Job>,images:List<Result<g.Image,String>>)->Result<Patch,String> {
    var changed:Buffer<Output>=Buffer.empty();
    var added:Buffer<Details>=Buffer.empty();
    var issue:String="";
    var i:u32=0;
    for job in jobs {
        let result=images.at_or(i,Err("Missing material output"));
        if issue=="" {issue=result.fold(fn(v)=>"",fn(e)=>e);}
        let image=result.fold(fn(v)=>v,fn(e)=>job.target);
        changed=changed.push(Output{name:job.name,raster:image});
        if job.back==None {added=added.push(Details{name:job.name,metadata:job.metadata});}
        i=i+1;
    }
    if issue!="" {return Err(issue);}
    return Ok(Patch{maps:changed.freeze(),metadata:added.freeze()});
}
pub fn layerMaterials(base:List<Channel>,layer:List<Channel>,o:Options,mask:Option<g.Image>)->Result<Patch,String> {
    let c=context(base,layer,o,mask)?;
    let jobs=active(base,layer,c)?;
    return collect(jobs,jobs.map(fn(task)=>paint(task,c)));
}
