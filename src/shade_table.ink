module Studio.ShadeTable;

import "std:json" as j;
import "pixel_values.ink" as v;
import "portauthor_document.ink" as doc;
import "portcolor_core.ink" as color;
import "portcolor_pigment.ink" as grid;
import "shade_paint.ink" as paint;
import "shade_spectrum.ink" as spectrum;
import "shade_mixture.ink" as mixture;

record MixtureTable {size:u32,dimensions:u32,names:List<String>,data:List<f64>,}
record Snapshot {format:String,version:u32,size:u32,dimensions:u32,names:List<String>,data:List<f64>,}
record Texture {width:u32,height:u32,depth:u32,data:List<u32>,}
record LUT {format:String,version:u32,title:String,size:u32,interpolation:String,data:List<f64>,}
record Job {size:u32,dimensions:u32,cells:u32,paints:List<paint.Paint>,observer:spectrum.Observer,}

fn shape(size:u32,dimensions:u32)->u32 {
    return size*(if dimensions>1 {size} else {1})*(if dimensions>2 {size} else {1});
}
fn valid(size:u32,dimensions:u32)->Bool {
    return size>=2 && size<=33 && dimensions>=1 && dimensions<=3;
}
fn job(paints:List<paint.Paint>,size:u32,observer:spectrum.Observer)->Result<Job,String> {
    if length(paints)<2 || length(paints)>4 || size<2 || size>33 {return Err("Paint: table needs 2–4 paints and size 2–33");}
    let dimensions=length(paints)-1;
    return Ok(Job{size:size,dimensions:dimensions,cells:shape(size,dimensions),paints:paints,observer:observer});
}
pub fn prepare(paints:List<paint.Paint>,size:u32)->Result<Job,String> {return job(paints,size,spectrum.observer());}
pub fn prepareDocument(definition:j.Json)->Result<Job,String> {
    if !doc.object(definition) || !v.only(v.fields(definition),["paints","size"]) {return Err("Paint: invalid table settings");}
    let items=v.items(doc.get(definition,"paints"));
    let size=if doc.has(definition,"size") {v.word(doc.get(definition,"size"),33)} else {17};
    if length(items)<2 || length(items)>4 || size<2 || size>33 {return Err("Paint: table needs 2–4 paints and size 2–33");}
    let solved=paint.resolveAll(paint.batch(),items)?;
    return job(solved.paints,size,solved.batch.observer);
}
fn append(data:Buffer<f64>,rgb:List<f64>)->Buffer<f64> {
    return data.push(rgb.at_or(0,0f64)).push(rgb.at_or(1,0f64)).push(rgb.at_or(2,0f64));
}
// When an axis takes all remaining paint, the rest of the coordinates
// have zero weight. Reuse the first identical cell on this page.
fn equivalent(index:u32,size:u32,dimensions:u32)->u32 {
    if rem_or(index,size,0)==size-1 {return size-1;}
    if dimensions==3 && rem_or(quot_or(index,size,0),size,0)==size-1 {return rem_or(index,size*size,0);}
    return index;
}
// A host can bake the largest 33³ grid in bounded pages, keeping the
// first concentration axis contiguous regardless of where a page starts.
pub fn bakePage(task:Job,first:u32,count:u32)->Result<List<f64>,String> {
    if first>task.cells || count>task.cells-first {return Err("Paint: table page outside grid");}
    let rows=mixture.bands(task.observer,task.paints);
    var data:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    var error:String="";
    while i<count && error=="" limit 35937 {
        let cell=equivalent(first+i,task.size,task.dimensions);
        if cell>=first && cell<first+i {
            let from=(cell-first)*3;
            let cached=[data.at_or(from,0f64),data.at_or(from+1,0f64),data.at_or(from+2,0f64)];
            data=append(data,cached);
        } else {
            let weights=grid.weights(f64_from_u32(first+i),f64_from_u32(task.size),task.dimensions);
            let sample=mixture.project(rows,weights);
            data=append(data,sample.fold(fn(x)=>x,fn(issue)=>[]));
            error=sample.fold(fn(x)=>"",fn(issue)=>issue);
        }
        i=i+1;
    }
    if error!="" {return Err(error);}
    return Ok(data.freeze());
}
pub fn finish(task:Job,data:List<f64>)->Result<MixtureTable,String> {
    return restoreTable(Snapshot{format:"ink-studio/paint-table",version:1,size:task.size,dimensions:task.dimensions,
        names:task.paints.map(fn(p)=>p.name),data:data});
}
pub fn bake(task:Job)->Result<MixtureTable,String> {
    let data=bakePage(task,0,task.cells)?;
    return finish(task,data);
}
pub fn bakeTable(definition:j.Json)->Result<MixtureTable,String> {
    let task=prepareDocument(definition)?;
    return bake(task);
}
pub fn snapshot(table:MixtureTable)->Snapshot {
    return Snapshot{format:"ink-studio/paint-table",version:1,size:table.size,dimensions:table.dimensions,names:table.names,data:table.data};
}
pub fn restoreTable(data:Snapshot)->Result<MixtureTable,String> {
    if data.format!="ink-studio/paint-table" || data.version!=1 {return Err("Paint: invalid paint table format");}
    if !valid(data.size,data.dimensions) || length(data.names)!=data.dimensions+1 ||
        length(data.names.filter(fn(name)=>!paint.named(name)))>0 || length(data.data)!=shape(data.size,data.dimensions)*3 ||
        length(data.data.filter(fn(x)=>!color.unit(x)))>0 {return Err("Paint: invalid paint table data");}
    return Ok(MixtureTable{size:data.size,dimensions:data.dimensions,names:data.names,data:data.data});
}
pub fn restoreDocument(definition:j.Json)->Result<MixtureTable,String> {
    let fields=v.fields(definition);
    if !v.only(fields,["format","version","size","dimensions","names","data"]) {return Err("Paint: invalid paint table format");}
    return restoreTable(Snapshot{format:v.text(v.get(fields,"format")),version:v.word(v.get(fields,"version"),1),
        size:v.word(v.get(fields,"size"),33),dimensions:v.word(v.get(fields,"dimensions"),3),
        names:v.items(v.get(fields,"names")).map(fn(x)=>v.text(x)),data:v.items(v.get(fields,"data")).map(fn(x)=>v.number(x))});
}
pub fn coordinates(table:MixtureTable,weights:List<f64>)->Result<List<f64>,String> {
    if length(weights)!=table.dimensions+1 {return Err("Paint: wrong paint count");}
    return paint.coordinates(weights);
}
// A cube may contain 107811 channels. Keep the source in one buffer
// while interpolating successive cells so each corner read is constant time.
record Read {source:Buffer<f64>,rgb:List<f64>,}
fn read(source:Buffer<f64>,size:f64,coords:List<f64>)->Read {
    var red:f64=0f64;
    var green:f64=0f64;
    var blue:f64=0f64;
    for corner in grid.corners(size,coords) {
        let i=v.as_word(corner.offset);
        red=grid.accumulate(red,source.at_or(i,0f64),corner.weight);
        green=grid.accumulate(green,source.at_or(i+1,0f64),corner.weight);
        blue=grid.accumulate(blue,source.at_or(i+2,0f64),corner.weight);
    }
    return Read{source:source,rgb:[red,green,blue]};
}
fn interpolate(table:MixtureTable,coords:List<f64>)->List<f64> {
    let item=read(buffer(table.data),f64_from_u32(table.size),coords);
    return item.rgb;
}
pub fn sample(table:MixtureTable,weights:List<f64>)->Result<List<f64>,String> {
    let coords=coordinates(table,weights)?;
    return Ok(interpolate(table,coords));
}
// The table sampler clears the entire destination before accumulating.
pub fn sampleInto(table:MixtureTable,weights:List<f64>,out:List<f64>)->Result<List<f64>,String> {
    let coords=coordinates(table,weights)?;
    if length(out)<3 {return Err("Paint: output needs three components");}
    return Ok(interpolate(table,coords).concat(buffer_fill(length(out)-3,0f64).freeze()));
}
// The original stores into its target on every corner, so widening
// the accumulator until the last write can change a binary32 result.
pub fn sampleF32(table:MixtureTable,weights:List<f64>,out:List<f32>)->Result<List<f32>,String> {
    let coords=coordinates(table,weights)?;
    if length(out)<3 {return Err("Paint: output needs three components");}
    let source=buffer(table.data);
    var channels:Buffer<f32>=buffer_fill(length(out),0.0);
    for corner in grid.corners(f64_from_u32(table.size),coords) {
        let i=v.as_word(corner.offset);
        for k in 0..3 {
            let old=f64_from_f32(channels.at_or(k,0.0));
            let next=grid.accumulate(old,source.at_or(i+k,0f64),corner.weight);
            channels=channels.set(k,f32_from_f64(next));
        }
    }
    return Ok(channels.freeze());
}
pub fn rgba(table:MixtureTable)->Texture {
    var out:Buffer<u32>=Buffer.empty();
    var lane:u32=0;
    for value in table.data {
        out=out.push(v.as_word(color.byte(value)));
        lane=lane+1;
        if lane==3 {out=out.push(255);lane=0;}
    }
    return Texture{width:table.size,height:if table.dimensions>1 {table.size} else {1},
        depth:if table.dimensions>2 {table.size} else {1},data:out.freeze()};
}
// Preserve trilinear resampling when i / (size - 1) does not land on an
// exact grid knot. Replicate the result over any unused texture axes.
fn knots(size:u32)->List<Bool> {
    let extent=f64_from_u32(size)-1f64;
    var exact:Buffer<Bool>=Buffer.empty();
    for i in 0..33 {
        if i<size {
            let x=f64_from_u32(i);
            exact=exact.push((x/extent)*extent==x);
        }
    }
    return exact.freeze();
}
fn aligned(exact:List<Bool>,i:u32,size:u32)->Bool {
    let row=quot_or(i,size,0);
    return exact.at_or(rem_or(i,size,0),false) && exact.at_or(rem_or(row,size,0),false) &&
        exact.at_or(quot_or(row,size,0),false);
}
fn plane(table:MixtureTable)->List<f64> {
    let n=table.size;
    let exact=knots(n);
    if length(exact.filter(fn(x)=>!x))==0 {return table.data;}
    let cells=shape(n,table.dimensions);
    let dimensions=table.dimensions;
    let size=f64_from_u32(n);
    var source:Buffer<f64>=buffer(table.data);
    var out:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    while i<cells limit 35937 {
        if aligned(exact,i,n) {
            let k=i*3;
            out=out.push(source.at_or(k,0f64)).push(source.at_or(k+1,0f64)).push(source.at_or(k+2,0f64));
        } else {
            let item=read(source,size,grid.grid(f64_from_u32(i),size,dimensions));
            out=append(out,item.rgb);
            source=item.source;
        }
        i=i+1;
    }
    return out.freeze();
}
pub fn asLUT(table:MixtureTable)->LUT {
    let slice=plane(table);
    let layers=if table.dimensions==1 {table.size*table.size} else {if table.dimensions==2 {table.size} else {1}};
    var output:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    while i<layers limit 1089 {
        for value in slice {output=output.push(value);}
        i=i+1;
    }
    return LUT{format:"ink-studio/lut",version:1,title:"Pigment mixture coordinates",size:table.size,
        interpolation:"trilinear",data:output.freeze()};
}
