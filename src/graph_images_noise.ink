module Studio.GraphImageNoise;
import "graph_images.ink" as g;
import "portimages_patterns.ink" as p;
import "portimages_core.ink" as k;
import "portfield_noise.ink" as f;
import "graph_images_lattice.ink" as lattice;
import "portcolor_noise.ink" as ranks;
import "js_number.ink" as number;
import "js_math.ink" as m;

// An absent family option differs from an explicit zero. For example,
// even a zero animation speed is invalid on a discrete noise generator.
record Octaves {first:u32,last:u32,}
record Options {
    dimension:u32,seed:Option<f64>,output:String,mean:Option<f64>,deviation:Option<f64>,
    rankSize:Option<g.Extent>,sigma:Option<f64>,density:Option<f64>,metric:Option<String>,jitter:Option<f64>,
    carrier:Option<String>,octaves:Option<u32>,octaveRange:Option<Octaves>,gain:Option<f64>,lacunarity:Option<f64>,
    angle:Option<f64>,aspect:Option<f64>,wander:Option<f64>,disorder:Option<f64>,animationSpeed:Option<f64>,
    extent:Option<g.Pair>,scale:f64,tileOffset:g.Pair,nonSquareExpansion:Bool,tiling:g.Border,
    offset:Option<List<f64>>,slicePeriods:Option<List<Option<f64>>>,precision:String,pixelPitchMm:Option<g.Pair>,
}
record Info {
    family:String,dimension:u32,seed:f64,periods:List<Option<f64>>,output:String,units:String,tiling:String,
    mean:Option<f64>,deviation:Option<f64>,rankSize:Option<g.Extent>,sigma:Option<f64>,density:Option<f64>,
    metric:Option<String>,jitter:Option<f64>,carrier:Option<String>,octaves:Option<u32>,octaveRange:Option<Octaves>,
    gain:Option<f64>,lacunarity:Option<f64>,angle:Option<f64>,aspect:Option<f64>,wander:Option<f64>,
    disorder:Option<f64>,animationSpeed:Option<f64>,loopSeconds:Option<f64>,phase:Option<f64>,
    width:u32,height:u32,extent:g.Pair,offset:List<f64>,baseExtent:g.Pair,requestedExtent:g.Pair,
    scale:f64,tileOffset:g.Pair,nonSquareExpansion:Bool,address:g.Tiling,precision:String,
}
record Output {value:g.Image,info:Info,}
pub fn options()->Options {
    return Options{dimension:2,seed:None,output:"unit",mean:None,deviation:None,rankSize:None,sigma:None,density:None,
        metric:None,jitter:None,carrier:None,octaves:None,octaveRange:None,gain:None,lacunarity:None,
        angle:None,aspect:None,wander:None,disorder:None,animationSpeed:None,extent:None,scale:1f64,
        tileOffset:g.pair(0f64,0f64),nonSquareExpansion:false,tiling:g.inherit(),offset:None,slicePeriods:None,
        precision:"float32",pixelPitchMm:None};
}
pub fn range(first:u32,last:u32)->Octaves {return Octaves{first:first,last:last};}
pub fn size(width:u32,height:u32)->g.Extent {return g.Extent{width:width,height:height};}
fn real(v:Option<f64>,fallback:f64)->f64 {return v.fold(fn(x)=>x,fn(u)=>fallback);}
fn some(enabled:Bool,v:f64)->Option<f64> {return if enabled {Some(v)} else {None};}
fn stack(name:String)->Bool {return name=="fractal" || name=="ridged";}
fn cell(name:String)->Bool {return name=="worley" || name=="voronoi" || name=="cellular";}
fn discrete(name:String)->Bool {return name=="white" || name=="blue" || name=="gaussian";}
fn oriented(name:String)->Bool {return name=="anisotropic" || name=="directional";}
fn integer(name:String,o:Options)->Bool {
    return name=="perlin" || name=="white" || name=="gaussian" || cell(name) ||
        (stack(name) && g.get(o.carrier,"perlin")=="perlin");
}
fn applicable(name:String,o:Options)->Bool {
    if name!="gaussian" && (o.mean!=None || o.deviation!=None) {return false;}
    if name!="blue" && (o.rankSize!=None || o.sigma!=None || o.density!=None) {return false;}
    if !cell(name) && (o.metric!=None || o.jitter!=None) {return false;}
    if !stack(name) && (o.carrier!=None || o.octaves!=None || o.octaveRange!=None || o.gain!=None || o.lacunarity!=None) {return false;}
    if (!oriented(name) && o.angle!=None) || (name!="anisotropic" && o.aspect!=None) || (name!="directional" && o.wander!=None) {return false;}
    if discrete(name) && (o.disorder!=None || o.animationSpeed!=None) {return false;}
    return discrete(name) || cell(name) || stack(name) || oriented(name) || name=="perlin" || name=="simplex";
}
fn span(v:f64)->Bool {return v>=0.0001f64 && v<=1e6f64;}
fn period(v:Option<f64>)->Bool {return v.fold(fn(x)=>span(x),fn(u)=>true);}
fn nominal(name:String)->f64 {
    if discrete(name) {return 0f64;}
    if stack(name) {return 4f64;}
    return if cell(name) {7f64} else {8f64};
}
fn baseAxis(name:String,side:u32,rank:u32)->f64 {
    let native=f64_from_u32(side);
    if name=="blue" {return p.rankExtent(native,f64_from_u32(rank));}
    return if discrete(name) {native} else {nominal(name)};
}
fn step(name:String,o:Options,rank:u32)->f64 {
    if name=="blue" {return f64_from_u32(rank);}
    return if integer(name,o) {1f64} else {0f64};
}
record Grid {
    width:u32,height:u32,address:g.Tiling,rank:g.Extent,base:g.Pair,requested:g.Pair,
    extent:g.Pair,origin:List<f64>,periods:List<Option<f64>>,
}
fn grid(name:String,w:u32,h:u32,o:Options)->Result<Grid,String> {
    let address=g.borders(o.tiling,g.edges("wrap","wrap"))?;
    let rank=o.rankSize.fold(fn(v)=>v,fn(u)=>size(p.defaultRank(w),p.defaultRank(h)));
    if rank.width<4 || rank.height<4 || rank.width>96 || rank.height>96 {return Err("Invalid noise rank size");}
    let base=o.extent.fold(fn(v)=>v,fn(u)=>g.pair(baseAxis(name,w,rank.width),baseAxis(name,h,rank.height)));
    let offset=o.offset.fold(fn(v)=>v,fn(u)=>buffer_fill(o.dimension,0f64).freeze());
    let tail:List<Option<f64>>=o.slicePeriods.fold(fn(v)=>v,fn(u)=>k.seq(o.dimension-2).map(fn(i)=>some(false,0f64)));
    if !span(base.x) || !span(base.y) || length(offset)!=o.dimension || length(tail)!=o.dimension-2 ||
        length(offset.filter(fn(v)=>!(m.abs(v)<=1e6f64)))>0 || length(tail.filter(fn(v)=>!period(v)))>0 {
        return Err("Noise image needs positive XY extent, a matching offset and valid slice periods");
    }
    if !(o.scale>=0.0625f64 && o.scale<=64f64 && m.abs(o.tileOffset.x)<=64f64 && m.abs(o.tileOffset.y)<=64f64) {
        return Err("Invalid noise scale, tile offset or non-square expansion");
    }
    let expand=o.nonSquareExpansion && (!discrete(name) || o.extent!=None);
    let u=address.u=="wrap";
    let v=address.v=="wrap";
    let x=p.window(base.x,f64_from_u32(w),f64_from_u32(h),o.scale,expand,u,step(name,o,rank.width),f.at(offset,0),o.tileOffset.x);
    let y=p.window(base.y,f64_from_u32(h),f64_from_u32(w),o.scale,expand,v,step(name,o,rank.height),f.at(offset,1),o.tileOffset.y);
    if !span(x.span) || !span(y.span) {return Err("Scaled noise extent exceeds its coordinate budget");}
    if m.abs(x.origin)+x.span>5e7f64 || m.abs(y.origin)+y.span>5e7f64 {return Err("Noise tile offset exceeds its coordinate budget");}
    let origin=offset.map_indexed(fn(i)=>fn(n)=>if i==0 {x.origin} else {if i==1 {y.origin} else {n}});
    return Ok(Grid{width:w,height:h,address:address,rank:rank,base:base,requested:g.pair(x.requested,y.requested),
        extent:g.pair(x.span,y.span),origin:origin,periods:[some(u,x.span),some(v,y.span)].concat(tail)});
}

fn bands(name:String,o:Options)->Result<Octaves,String> {
    if !stack(name) {return Ok(range(0,0));}
    let count=o.octaves.fold(fn(v)=>v,fn(u)=>4);
    let base=g.get(o.carrier,"perlin");
    let lac=real(o.lacunarity,2f64);
    if (base!="perlin" && base!="simplex") || count<1 || count>8 || !g.unit(real(o.gain,0.5f64)) ||
        !(lac>=1f64 && lac<=4f64) {return Err("Invalid fractal carrier, octave count, gain or lacunarity");}
    if o.octaveRange!=None && o.octaves!=None {return Err("Choose octaveRange or octaves for a noise stack");}
    let result=o.octaveRange.fold(fn(v)=>v,fn(u)=>range(0,count-1));
    if result.first>result.last || result.last>7 {return Err("Noise octave range needs ordered inclusive bounds from zero to seven");}
    return Ok(result);
}
fn salt(seed:f64)->u32 {return p.salt(string_concat("noise lattice/",if seed==0f64 {"0"} else {g.number(seed)}));}
fn controls(name:String,o:Options,r:Grid,seed:f64,time:f64)->Result<f.Options,String> {
    let bound:u32=if oriented(name) || name=="blue" {2} else {if cell(name) {3} else {4}};
    if o.dimension>bound || !g.safeInteger(seed) || (o.output!="native" && o.output!="unit") {
        return Err("Invalid dimensions, seed or noise sample encoding");
    }
    let periods=r.periods.map(fn(v)=>real(v,0f64));
    if integer(name,o) && !stack(name) && length(periods.filter(fn(x)=>floor(x)!=x))>0 {return Err("Invalid per-axis noise periods");}
    let motion=real(o.animationSpeed,0f64);
    let disorder=real(o.disorder,0f64);
    if !discrete(name) && (!(m.abs(disorder)<=1e6f64 && m.abs(motion)<=64f64 && m.abs(time)<=1e7f64) ||
        (motion!=0f64 && !is_finite(1f64/motion))) {return Err("Invalid noise disorder phase, animation speed or sample time");}
    let layers=bands(name,o)?;
    let config=f.Options{family:name,periods:periods,seed:salt(seed),disorder:disorder,speed:motion,
        time:if discrete(name) {0f64} else {time},first:layers.first,last:layers.last,
        gain:real(o.gain,0.5f64),lac:real(o.lacunarity,2f64),carrier:if stack(name) {g.get(o.carrier,"perlin")} else {name},
        angle:real(o.angle,0f64),aspect:real(o.aspect,4f64),wander:real(o.wander,0.26f64),metric:g.get(o.metric,"euclidean"),
        jitter:real(o.jitter,1f64),mean:real(o.mean,0f64),deviation:real(o.deviation,1f64)};
    if !is_finite(config.angle) || !(config.aspect>=1f64 && config.aspect<=128f64 && config.wander>=0f64 && config.wander<=4f64) {
        return Err("Invalid noise angle, aspect or directional wander");
    }
    if !g.unit(config.jitter) || (config.metric!="euclidean" && config.metric!="manhattan" && config.metric!="chebyshev") {
        return Err("Cell noise needs a distance metric and jitter from zero to one");
    }
    if !(m.abs(config.mean)<=1e6f64) {return Err("Randomness: invalid normal mean");}
    if !(config.deviation>=1e-8f64 && config.deviation<=1e6f64) {return Err("Randomness: invalid normal deviation");}
    return Ok(config);
}
fn info(o:Options,r:Grid,field:f.Plan,seed:f64)->Info {
    let c=field.c;
    let name=c.family;
    let bell=name=="gaussian";
    let blue=name=="blue";
    let live=!discrete(name);
    let layers=stack(name);
    let units=if o.output=="native" && (name=="worley" || name=="cellular") {"noise-cells"} else {"unitless"};
    return Info{family:name,dimension:o.dimension,seed:seed,periods:r.periods,output:o.output,units:units,tiling:field.tiling,
        mean:some(bell,c.mean),deviation:some(bell,c.deviation),rankSize:if blue {Some(r.rank)} else {None},
        sigma:some(blue,real(o.sigma,1.4f64)),density:some(blue,real(o.density,0.13f64)),
        metric:if cell(name) {Some(c.metric)} else {None},jitter:some(cell(name),c.jitter),
        carrier:if layers {Some(c.carrier)} else {None},octaves:if layers {Some(c.last-c.first+1)} else {None},
        octaveRange:if layers {Some(range(c.first,c.last))} else {None},gain:some(layers,c.gain),lacunarity:some(layers,c.lac),
        angle:some(oriented(name),c.angle),aspect:some(name=="anisotropic",c.aspect),wander:some(name=="directional",c.wander),
        disorder:some(live,c.disorder),animationSpeed:some(live,c.speed),loopSeconds:some(c.speed!=0f64,field.loopTime),
        phase:some(live,field.phase),width:r.width,height:r.height,extent:r.extent,offset:r.origin,baseExtent:r.base,
        requestedExtent:r.requested,scale:o.scale,tileOffset:o.tileOffset,nonSquareExpansion:o.nonSquareExpansion,
        address:r.address,precision:o.precision};
}
fn tile(r:Grid,field:f.Plan,o:Options)->Result<List<u32>,String> {
    if field.c.family!="blue" {return Ok([]);}
    let w=r.rank.width;
    let h=r.rank.height;
    let sigma=real(o.sigma,1.4f64);
    let density=real(o.density,0.13f64);
    if !(sigma>=0.35f64 && sigma<=8f64 && density>=1e-6f64 && density<=0.499999f64) ||
        number.remainder(f.at(field.c.periods,0),f64_from_u32(w))!=0f64 ||
        number.remainder(f.at(field.c.periods,1),f64_from_u32(h))!=0f64 {
        return Err("Blue noise periods must be multiples of its 4–96 texel rank tile");
    }
    let values=ranks.blueNoise(w,h,sigma,density,2*w*h,f64_from_u32(field.c.seed),105000000)?;
    return Ok(values.ranks);
}
record Plan {grid:Grid,field:f.Plan,info:Info,descriptor:g.Descriptor,ranks:List<u32>,}
fn prepare(name:String,width:u32,height:u32,o:Options,graphSeed:f64,time:f64)->Result<Plan,String> {
    if !g.dimensions(width,height) || width*height>4000000 {return Err("Noise image extent exceeds its four-million-texel budget");}
    if o.dimension<2 || o.dimension>4 || !g.precision(o.precision) || (o.output=="native" && !g.floating(o.precision)) {
        return Err("Noise image needs two to four field dimensions and floating precision for native samples");
    }
    if !applicable(name,o) {return Err("Unknown named noise family or option");}
    let r=grid(name,width,height,o)?;
    let seed=real(o.seed,graphSeed);
    let config=controls(name,o,r,seed,time)?;
    let field=f.plan(config);
    if field.error==1 {return Err("Perlin needs integer lattice periods");}
    if field.error==2 {return Err("Periodic lattice needs positive integer periods or null per axis");}
    if width*height>quot_or(160000000,field.cost,0) {return Err("Noise image exceeds its family work budget");}
    let spec=info(o,r,field,seed);
    let sampling=if discrete(name) || name=="voronoi" {"nearest"} else {"linear"};
    let metadata=g.Settings{..g.settings("data"),precision:Some(o.precision),units:Some(spec.units),tiling:r.address,
        pixelPitchMm:o.pixelPitchMm,materialSeed:Some(seed),sampling:sampling};
    let d=g.descriptor(g.raster(width,height,1,[]),metadata)?;
    let data=tile(r,field,o)?;
    return Ok(Plan{grid:r,field:field,info:spec,descriptor:d,ranks:data});
}
fn rankSamples(plan:Plan,xs:List<f64>,ys:List<f64>)->List<f64> {
    let r=plan.grid;
    let w=f64_from_u32(r.rank.width);
    let h=f64_from_u32(r.rank.height);
    let data=buffer(plan.ranks);
    let px=xs.map(fn(x)=>f.mod(x,f.at(plan.field.c.periods,0)));
    var out:Buffer<f64>=Buffer.empty();
    for y in ys {
        let v=f.mod(y,f.at(plan.field.c.periods,1));
        for x in px {
            let index=number.uint32(ranks.pixel(x,v,w,h));
            out=out.push(ranks.threshold(f64_from_u32(data.at_or(index,0)),w,h));
        }
    }
    return out.freeze();
}
fn draw(plan:Plan)->List<f64> {
    let r=plan.grid;
    let xs=p.centers(f.at(r.origin,0),r.extent.x,r.width);
    let ys=p.centers(f.at(r.origin,1),r.extent.y,r.height);
    if length(plan.ranks)>0 {return rankSamples(plan,xs,ys);}
    let tail=k.seq(length(r.origin)-2).map(fn(i)=>f.at(r.origin,i+2));
    let unit=plan.info.output=="unit";
    if plan.info.dimension==2 && plan.field.c.carrier=="perlin" {return lattice.perlin(plan.field,xs,ys,unit);}
    var out:Buffer<f64>=Buffer.empty();
    for y in ys {
        for x in xs {
            let coords=[x,y].concat(tail);
            out=out.push(f.sample(plan.field,coords,unit));
        }
    }
    return out.freeze();
}
pub fn noise(family:String,width:u32,height:u32,o:Options,graphSeed:f64,time:f64)->Result<Output,String> {
    let plan=prepare(family,width,height,o,graphSeed,time)?;
    let samples=g.packAll(draw(plan),plan.descriptor,"error")?;
    let image=g.wrap(g.raster(width,height,1,samples),plan.descriptor);
    return Ok(Output{value:image,info:plan.info});
}
pub fn runNoise(family:String,width:u32,height:u32,o:Options,graphSeed:f64,time:f64)->Result<Output,String> {
    return noise(family,width,height,o,graphSeed,time);
}
