module Studio.GraphImageSampling;
import "graph_images.ink" as g;
import "graph_images_mips.ink" as mip;
import "graph_images_color.ink" as color;
import "portimages_core.ink" as k;
import "rig.ink" as r;

// Cache entries hold only reduced levels. A point read at level zero
// decodes the addressed taps directly. Cache values are threaded through
// reads so distinct immutable images never reuse stale mip data.
record Entry {source:g.Image,levels:List<mip.Level>,}
record Cache {entries:List<Entry>,bytes:u32,}
pub fn createCache()->Cache {return Cache{entries:[],bytes:0};}
fn find(source:g.Image,cache:Cache)->Option<Entry> {
    var matchEntry:Option<Entry>=None;
    for entry in cache.entries {
        if entry.source==source {matchEntry=Some(entry);}
    }
    return matchEntry;
}
pub fn valid(kind:String,source:g.Image,cache:Cache)->Bool {
    let compatible=(kind=="colorImage" && source.descriptor.intent=="color") ||
        (kind=="grayImage" && g.gray(source.descriptor));
    if !compatible {return false;}
    return find(source,cache)!=None || g.valid(source,None);
}
record Options {filter:String,wrapU:String,wrapV:String,mip:f64,mipFilter:String,}
pub fn options()->Options {
    return Options{filter:"image",wrapU:"image",wrapV:"image",mip:0f64,mipFilter:"linear"};
}
fn inherited(policy:String)->Option<String> {return if policy=="image" {None} else {Some(policy)};}
fn plan(source:g.Image,uv:g.Pair,o:Options,rgb:Bool)->Result<List<k.TextureLevel>,String> {
    if !g.finitePair(uv) {return Err("Function texture sampling needs two finite UV coordinates");}
    let d=source.descriptor;
    let filter=g.get(inherited(o.filter),d.sampling);
    if !g.sampling(filter) || !is_finite(o.mip) || o.mip<0f64 || !g.sampling(o.mipFilter) {
        return Err("Invalid function texture filter or mip choice");
    }
    let edges=g.borders(g.Border{u:inherited(o.wrapU),v:inherited(o.wrapV)},d.tiling)?;
    let grid=g.grid(source.raster.width,source.raster.height,if rgb {4} else {1},edges);
    return Ok(k.texturePlan(grid,uv.x,uv.y,o.mip,filter=="linear",o.mipFilter=="linear"));
}
fn origin(image:g.Image,rgb:Bool)->Result<mip.Level,String> {
    let grid=image.raster;
    if !rgb {return Ok(mip.level(grid.width,grid.height,1,false,k.decoded(grid.data,g.scale(image.descriptor))));}
    let pixels=color.colors(image,"srgb-linear",1f64,"preserve")?;
    return Ok(mip.level(grid.width,grid.height,4,true,color.flatten(pixels,true)));
}
record Ready {levels:List<mip.Level>,cache:Cache,}
fn prepare(source:g.Image,cache:Cache,rgb:Bool,index:u32)->Result<Ready,String> {
    let prior=find(source,cache);
    let levels:List<mip.Level>=prior.fold(fn(e)=>e.levels,fn(u)=>[]);
    let count=length(levels);
    if prior!=None && index<=count {return Ok(Ready{levels:levels,cache:cache});}
    let sizes=mip.schedule(source.raster,count,index);
    let extra=mip.bytes(sizes,if rgb {4} else {1});
    if !mip.fits(cache.bytes,extra) {return Err("Function texture mips exceed the working memory budget");}
    let base:Result<mip.Level,String>=if count>0 {Ok(levels.at_or(count-1,mip.empty()))} else {
        if index>0 {origin(source,rgb)} else {Ok(mip.empty())}
    };
    let first=base?;
    let all=levels.concat(mip.build(first,sizes));
    let other=cache.entries.filter(fn(e)=>e.source!=source);
    let entries=other.concat([Entry{source:source,levels:all}]);
    return Ok(Ready{levels:all,cache:Cache{entries:entries,bytes:cache.bytes+extra}});
}
fn colorTap(image:g.Image,tap:k.TextureTap)->k.TextureSample {
    let scale=g.scale(image.descriptor);
    let stride=image.raster.channels;
    let i=quot_or(tap.index,4,0)*stride;
    let values=image.raster.data;
    let a=if stride==4 {values.at_or(i+3,0f64)/scale} else {1f64};
    let v=r.point(values.at_or(i,0f64),values.at_or(i+1,0f64),values.at_or(i+2,0f64));
    let rgb=if a==0f64 {r.zero()} else {color.unassociate(v,scale,a,image.descriptor.alpha=="premultiplied")};
    return k.TextureSample{x:rgb.x,y:rgb.y,z:rgb.z,a:a,weight:tap.weight,raw:true};
}
fn tapAt(image:g.Image,level:mip.Level,tap:k.TextureTap,raw:Bool,rgb:Bool)->k.TextureSample {
    if raw && rgb {return colorTap(image,tap);}
    let i=tap.index;
    if !rgb {
        let x=if raw {image.raster.data.at_or(i,0f64)/g.scale(image.descriptor)} else {level.data.at_or(i,0f64)};
        return k.TextureSample{x:x,y:0f64,z:0f64,a:1f64,weight:tap.weight,raw:raw};
    }
    let values=level.data;
    return k.TextureSample{x:values.at_or(i,0f64),y:values.at_or(i+1,0f64),z:values.at_or(i+2,0f64),
        a:values.at_or(i+3,0f64),weight:tap.weight,raw:false};
}
fn gather(image:g.Image,levels:List<mip.Level>,plans:List<k.TextureLevel>,rgb:Bool)->List<k.TextureSample> {
    var samples:Buffer<k.TextureSample>=Buffer.empty();
    for p in plans {
        let level=if p.index==0 {mip.empty()} else {levels.at_or(p.index-1,mip.empty())};
        for tap in p.addresses {samples=samples.push(tapAt(image,level,tap,p.index==0,rgb));}
    }
    return samples.freeze();
}
fn converted(sample:k.TextureSample,curve:color.Curve)->k.TextureSample {
    if !sample.raw || sample.a==0f64 {return sample;}
    let v=color.apply(curve,r.point(sample.x,sample.y,sample.z));
    return k.TextureSample{..sample,x:v.x,y:v.y,z:v.z};
}
fn last(plans:List<k.TextureLevel>)->u32 {
    var index:u32=0;
    for p in plans {index=p.index;}
    return index;
}
record Read {value:List<f64>,cache:Cache,}
record Gray {value:f64,cache:Cache,}
fn sample(source:g.Image,uv:g.Pair,o:Options,cache:Cache,rgb:Bool)->Result<Read,String> {
    if !valid(if rgb {"colorImage"} else {"grayImage"},source,cache) {
        return Err(if rgb {"Expected a typed color texture"} else {"Expected a typed grayscale texture"});
    }
    let plans=plan(source,uv,o,rgb)?;
    let state=prepare(source,cache,rgb,last(plans))?;
    let taps=gather(source,state.levels,plans,rgb);
    let curve=color.prepare(source.descriptor.colorSpace,"srgb-linear");
    let values=if rgb {taps.map(fn(t)=>converted(t,curve))} else {taps};
    let result=k.textureResult(values,rgb,source.descriptor.domain=="unit");
    return Ok(Read{value:result,cache:state.cache});
}
pub fn readColor(source:g.Image,uv:g.Pair,o:Options,cache:Cache)->Result<Read,String> {
    return sample(source,uv,o,cache,true);
}
pub fn readGray(source:g.Image,uv:g.Pair,o:Options,cache:Cache)->Result<Gray,String> {
    let result=sample(source,uv,o,cache,false)?;
    return Ok(Gray{value:result.value.at_or(0,0f64),cache:result.cache});
}
pub fn sampleColor(source:g.Image,uv:g.Pair,o:Options)->Result<List<f64>,String> {
    let result=readColor(source,uv,o,createCache())?;
    return Ok(result.value);
}
pub fn sampleGray(source:g.Image,uv:g.Pair,o:Options)->Result<f64,String> {
    let result=readGray(source,uv,o,createCache())?;
    return Ok(result.value);
}
