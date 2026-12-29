module Studio.GraphImageRegions;
import "graph_images.ink" as g;
import "graph_images_morphology.ink" as morphology;
import "graph_images_ports.ink" as ports;
import "graph_images_resample.ink" as res;
import "graph_images_spatial.ink" as spatial;
import "graph_images_maps.ink" as maps;
import "graph_images_swatches.ink" as swatch;
import "portimages_patterns.ink" as patterns;
import "portimages_core.ink" as k;
import "pixel_labels.ink" as text;
import "js_math.ink" as m;

// IDs stay tied to the first active texel. Charts can extend across an
// edge, so a region has both a tile center and an unwrapped chart center.
record Flags {x:Bool,y:Bool,}
record Seed {x:u32,y:u32,}
record Row {
    id:u32,area:u32,seed:Seed,bounds:patterns.Box,center:g.Pair,
    chartCenter:g.Pair,angle:f64,crosses:Flags,winding:Flags,
}
record Field {format:String,version:u32,seed:f64,regions:List<Row>,labels:g.Image,positions:g.Image,}
record Flood {
    connectivity:u32,channel:Option<String>,threshold:f64,invert:Bool,
    minArea:f64,border:g.Border,seed:Option<f64>,
}
pub fn flood()->Flood {
    return Flood{connectivity:4,channel:None,threshold:0.5f64,invert:false,minArea:1f64,border:g.inherit(),seed:None};
}
fn row(r:patterns.Row)->Row {
    return Row{id:r.id,area:r.area,seed:Seed{x:r.seedX,y:r.seedY},bounds:r.bounds,
        center:g.pair(r.centerX,r.centerY),chartCenter:g.pair(r.u,r.v),angle:r.angle,
        crosses:Flags{x:r.crossX,y:r.crossY},winding:Flags{x:r.wx,y:r.wy}};
}
fn coordinates(field:patterns.Field)->List<f64> {
    let ys=buffer(field.ys);
    var out:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for x in field.xs {out=out.push(x).push(ys.at_or(i,0f64));i=i+1;}
    return out.freeze();
}
fn plane(source:g.Image,data:List<f64>,layout:String,units:String,precision:String)->Result<g.Image,String> {
    let r=source.raster;
    let d=source.descriptor;
    let intent=if precision=="unorm8" {"color"} else {"data"};
    let options=g.Settings{..g.settings(intent),layout:Some(layout),units:Some(units),precision:Some(precision),
        tiling:d.tiling,pixelPitchMm:d.pixelPitchMm,materialSeed:d.materialSeed};
    return g.declare(g.Raster{..g.raster(r.width,r.height,string_byte_len(layout),data),pivot:r.pivot},options);
}
fn packet(source:g.Image,split:patterns.Field,seed:f64)->Result<Field,String> {
    if length(split.rows)>32768 {return Err("Raster exceeds its connected-component budget");}
    let labels=plane(source,split.labels.map(fn(i)=>f64_from_u32(i)),"r","region-id","float32")?;
    let positions=plane(source,coordinates(split),"rg","art-px","float32")?;
    return Ok(Field{format:"ink-studio/region-field",version:1,seed:seed,regions:split.rows.map(fn(r)=>row(r)),
        labels:labels,positions:positions});
}
fn parameters(o:Flood,seed:f64)->Bool {
    return (o.connectivity==4 || o.connectivity==8) && is_finite(o.threshold) &&
        g.safeInteger(o.minArea) && o.minArea>=1f64 && g.safeInteger(seed);
}
pub fn floodRegions(source:g.Image,o:Flood,graphSeed:f64)->Result<Field,String> {
    let measured=morphology.measure(source,o.channel,4000000)?;
    let d=measured.image.descriptor;
    let r=measured.image.raster;
    let seed=o.seed.fold(fn(n)=>n,fn(u)=>d.materialSeed.fold(fn(n)=>n,fn(v)=>graphSeed));
    if !parameters(o,seed) {return Err("Flood regions need a bounded grid, valid connectivity, threshold, area and seed");}
    let edges=g.borders(o.border,d.tiling)?;
    if !g.finite(measured.values) {return Err("Flood regions need finite decoded samples");}
    let domain=patterns.Domain{width:r.width,height:r.height,wrapX:edges.u=="wrap",wrapY:edges.v=="wrap",minimum:o.minArea};
    let split=patterns.flood(measured.values,domain,o.connectivity==8,o.threshold,o.invert,1f64);
    return packet(g.wrap(r,g.Descriptor{..d,tiling:edges}),split,seed);
}

fn inside(x:f64,y:f64,b:patterns.Box)->Bool {
    return x>b.x && x<b.x+b.width && y>b.y && y<b.y+b.height;
}
fn rectangle(b:patterns.Box,w:f64,h:f64,n:f64)->Bool {
    return g.safeInteger(b.x) && g.safeInteger(b.y) && g.safeInteger(b.width) && g.safeInteger(b.height) &&
        b.x>=0f64 && b.x<w && b.y>=0f64 && b.y<h && b.width>=1f64 && b.width<=n &&
        b.height>=1f64 && b.height<=n;
}
fn recordValid(r:Row,w:u32,h:u32)->Bool {
    let width=f64_from_u32(w);
    let height=f64_from_u32(h);
    let box=r.bounds;
    let p=r.id-1;
    return r.area>=1 && r.area<=w*h && r.seed.x==rem_or(p,w,0) && r.seed.y==quot_or(p,w,0) &&
        is_finite(r.angle) && m.abs(r.angle)<=1.5707963705062866f64 &&
        rectangle(box,width,height,width*height) && inside(r.chartCenter.x,r.chartCenter.y,box) &&
        r.center.x>=0f64 && r.center.x<width && r.center.y>=0f64 && r.center.y<height;
}
fn indexed(source:Field)->Bool {
    let grid=source.labels.raster;
    let count=grid.width*grid.height;
    let absent=patterns.Box{x:0f64,y:0f64,width:0f64,height:0f64};
    var table:Buffer<patterns.Box>=buffer_fill(count+1,absent);
    let labels=buffer(grid.data);
    var previous:u32=0;
    var good:Bool=true;
    for r in source.regions {
        good=good && r.id>previous && r.id<=count && recordValid(r,grid.width,grid.height) &&
            labels.at_or(r.id-1,0f64)==f64_from_u32(r.id);
        if good {table=table.set(r.id,r.bounds);}
        previous=r.id;
    }
    let pos=buffer(source.positions.raster.data);
    var i:u32=0;
    for id in grid.data {
        if id!=0f64 && good {
            let box=table.at_or(res.unsigned(id),absent);
            good=id>=1f64 && id<=f64_from_u32(i+1) && id==floor(id) &&
                inside(pos.at_or(i*2,0f64),pos.at_or(i*2+1,0f64),box);
        }
        i=i+1;
    }
    return good;
}
pub fn valid(source:Field)->Bool {
    if source.format!="ink-studio/region-field" || source.version!=1 || !g.safeInteger(source.seed) ||
        length(source.regions)>32768 {return false;}
    let ids=source.labels;
    let xy=source.positions;
    if !g.valid(ids,Some("data")) || !g.valid(xy,Some("data")) || !g.aligned(ids,xy,false) {return false;}
    return ids.descriptor.layout=="r" && ids.descriptor.units=="region-id" &&
        xy.descriptor.layout=="rg" && xy.descriptor.units=="art-px" &&
        ids.raster.width*ids.raster.height<=4000000 && indexed(source);
}
fn require(source:Field)->Result<Field,String> {
    if !valid(source) {return Err("Expected a versioned flood region field");}
    return Ok(source);
}

record MapOptions {units:String,angle:f64,align:String,seed:Option<f64>,palette:Option<List<String>>,}
pub fn mapOptions()->MapOptions {
    return MapOptions{units:"pixels",angle:0f64,align:"tile",seed:None,palette:None};
}
record Shape {index:u32,layout:String,units:String,precision:String,}
fn shape(index:u32,layout:String,units:String)->Shape {
    let precision=if index==7 {"float64"} else {if index==8 {"unorm8"} else {"float32"}};
    return Shape{index:index,layout:layout,units:units,precision:precision};
}
fn specification(kind:String,norm:Bool)->Result<Shape,String> {
    let unit=if norm {"unitless"} else {"art-px"};
    if kind=="area" {return Ok(shape(0,"r","texels"));}
    if kind=="orientation" {return Ok(shape(1,"r","radians"));}
    if kind=="center" {return Ok(shape(2,"rg",unit));}
    if kind=="bounds" {return Ok(shape(3,"rgba",unit));}
    if kind=="position" {return Ok(shape(4,"rg",unit));}
    if kind=="localUV" {return Ok(shape(5,"rg","unitless"));}
    if kind=="gradient" {return Ok(shape(6,"r","unitless"));}
    if kind=="randomValue" {return Ok(shape(7,"r","unitless"));}
    if kind=="randomColor" {return Ok(shape(8,"rgba","unitless"));}
    if kind=="id" {return Ok(shape(10,"r","region-id"));}
    return Err("Unknown flood region map kind or option");
}
fn palette(values:List<String>)->Result<List<f64>,String> {
    var out:Buffer<f64>=Buffer.empty();
    var good:Bool=true;
    for s in values {
        let n=string_byte_len(s);
        good=good && (n==7 || n==9) && text.byte(s,0)==35;
        for i in 0..4 {
            let j=1+i*2;
            if j==7 && n==7 {out=out.push(255f64);}
            else {
                let hi=swatch.digit(text.byte(s,j));
                let lo=swatch.digit(text.byte(s,j+1));
                good=good && hi<16 && lo<16;
                out=out.push(f64_from_u32(hi*16+lo));
            }
        }
    }
    if !good {return Err("Drawing color must be #rrggbb or #rrggbbaa");}
    return Ok(out.freeze());
}
fn region(r:Row,prefix:String)->patterns.Region {
    let key=if prefix=="" {""} else {string_concat(prefix,string_concat(g.number(f64_from_u32(r.id)),"/"))};
    return patterns.Region{id:r.id,area:r.area,angle:r.angle,bounds:r.bounds,u:r.chartCenter.x,v:r.chartCenter.y,
        x:r.center.x,y:r.center.y,seedX:r.seed.x,seedY:r.seed.y,key:key};
}
fn prefix(seed:f64)->String {
    let value=if seed==0f64 {"0"} else {g.number(seed)};
    return string_concat("region/",string_concat(value,"/"));
}
fn project(field:Field,kind:u32,o:MapOptions,seed:f64,colors:List<f64>)->List<f64> {
    let grid=field.labels.raster;
    let plan=patterns.Options{width:grid.width,height:grid.height,kind:kind,degrees:o.angle,
        align:o.align=="orientation",norm:o.units=="normalized"};
    let key=if kind==7 || kind==8 {prefix(seed)} else {""};
    let rows=field.regions.map(fn(r)=>region(r,key));
    return patterns.mapRegions(grid.data,field.positions.raster.data,rows,plan,colors);
}
fn optionsValid(o:MapOptions,seed:f64)->Bool {
    return (o.units=="pixels" || o.units=="normalized") && is_finite(o.angle) &&
        (o.align=="tile" || o.align=="orientation") && g.safeInteger(seed) &&
        o.palette.fold(fn(p)=>length(p)>0 && length(p)<=256,fn(u)=>true);
}
pub fn regionMap(source:Field,kind:String,o:MapOptions)->Result<g.Image,String> {
    let field=require(source)?;
    let normalized=o.units=="normalized";
    let spec=specification(kind,normalized)?;
    let seed=o.seed.fold(fn(n)=>n,fn(u)=>field.seed);
    if !optionsValid(o,seed) {return Err("Invalid region map units, angle, alignment, seed or palette");}
    if kind=="id" {return Ok(field.labels);}
    if kind=="position" && !normalized {return Ok(field.positions);}
    let colors=palette(o.palette.fold(fn(values)=>values,fn(u)=>[]))?;
    let data=project(field,spec.index,o,seed,colors);
    return plane(field.labels,data,spec.layout,spec.units,spec.precision);
}

record Lookup {coordinates:String,filter:Option<String>,border:g.Border,}
pub fn lookup()->Lookup {return Lookup{coordinates:"localUV",filter:None,border:g.inherit()};}
fn addresses(field:Field,kind:u32)->List<k.UV> {
    // Compute the unrounded float64 coordinates. Reading a baked float32
    // UV map here can select a different texel on an exact boundary.
    let o=MapOptions{..mapOptions(),units:"normalized"};
    let xy=buffer(project(field,kind,o,0f64,[]));
    var points:Buffer<k.UV>=Buffer.empty();
    var i:u32=0;
    for id in field.labels.raster.data {
        let p=if id==0f64 {maps.outside()} else {k.uv(xy.at_or(i,0f64),xy.at_or(i+1,0f64))};
        points=points.push(p);
        i=i+2;
    }
    return points.freeze();
}
fn destination(field:Field,result:g.Image)->Result<g.Image,String> {
    let d=field.labels.descriptor;
    let output=g.Descriptor{..result.descriptor,tiling:d.tiling,pixelPitchMm:d.pixelPitchMm};
    return Ok(g.wrap(g.Raster{..result.raster,pivot:field.labels.raster.pivot},output));
}
fn coordinateKind(s:String)->Result<u32,String> {
    if s=="localUV" {return Ok(5);}
    if s=="center" {return Ok(2);}
    if s=="position" {return Ok(4);}
    if s=="seed" {return Ok(9);}
    return Err("Unknown region lookup coordinates");
}
pub fn regionLookup(source:Field,texture:g.Image,o:Lookup)->Result<g.Image,String> {
    let field=require(source)?;
    let kind=coordinateKind(o.coordinates)?;
    let grid=field.labels.raster;
    let output=res.Output{..res.size(grid.width,grid.height),filter:o.filter,border:o.border};
    let frame=spatial.full(texture,output)?;
    let result=res.atPoints(frame,addresses(field,kind))?;
    return destination(field,result);
}

record Ports {value:Field,labels:g.Image,regions:List<Row>,}
pub fn runFloodRegions(source:g.Image,o:Flood,graphSeed:f64)->Result<Ports,String> {
    let field=floodRegions(source,o,graphSeed)?;
    return Ok(Ports{value:field,labels:field.labels,regions:field.regions});
}
pub fn runRegionMap(source:Field,kind:String,o:MapOptions)->Result<g.Value,String> {
    return ports.value(regionMap(source,kind,o));
}
pub fn runRegionLookup(regions:Field,source:g.Image,o:Lookup)->Result<g.Value,String> {
    return ports.value(regionLookup(regions,source,o));
}
