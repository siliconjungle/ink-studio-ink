module Studio.ShadeTableTests;

import "std:json" as j;
import "../src/portcolor_core.ink" as color;
import "../src/pixel_values.ink" as v;
import "../src/shade_table.ink" as tables;
import "../src/shade_paint.ink" as paint;
import "../src/shade_spectrum.ink" as spectral;
import "shade_fixture.ink" as f;

fn table(result:Result<tables.MixtureTable,String>)->tables.MixtureTable {
    return result.fold(fn(t)=>t,fn(e)=>tables.MixtureTable{size:0,dimensions:0,names:[],data:[]});
}
fn values(result:Result<List<f64>,String>)->List<f64> {return result.fold(fn(xs)=>xs,fn(e)=>[]);}
fn at(t:tables.MixtureTable,w:List<f64>)->List<f64> {return values(tables.sample(t,w));}
fn task(result:Result<tables.Job,String>)->tables.Job {
    return result.fold(fn(t)=>t,fn(e)=>tables.Job{size:0,dimensions:0,cells:0,paints:[],observer:spectral.Observer{response:[]}});
}
// Independent eight-corner lookup in the exported red-fast color LUT.
fn channel(lut:tables.LUT,position:List<f64>,axis:u32)->f64 {
    let offset=v.as_word(f.value(position,0))+axis;
    let row=3*lut.size;
    let layer=row*lut.size;
    let data=lut.data;
    return color.tri_sample(f.value(position,1),f.value(position,2),f.value(position,3),
        f.value(data,offset),f.value(data,offset+3),f.value(data,offset+row),f.value(data,offset+row+3),
        f.value(data,offset+layer),f.value(data,offset+layer+3),f.value(data,offset+layer+row),f.value(data,offset+layer+row+3));
}
fn lookup(lut:tables.LUT,coords:List<f64>)->List<f64> {
    let size=f64_from_u32(lut.size);
    let scale=size-1f64;
    let position=color.lattice(f.value(coords,0)*scale,f.value(coords,1)*scale,f.value(coords,2)*scale,size,true);
    return [channel(lut,position,0),channel(lut,position,1),channel(lut,position,2)];
}
fn agrees(t:tables.MixtureTable,lut:tables.LUT,w:List<f64>)->Bool {
    let coords=values(tables.coordinates(t,w));
    let rgb=lookup(lut,coords);
    return length(coords)==3 && spectral.maxError(rgb,at(t,w))<1e-12f64;
}
fn corners(t:tables.MixtureTable)->Bool {
    return spectral.hex(at(t,[1f64,0f64,0f64,0f64]))==2971046 && spectral.hex(at(t,[0f64,1f64,0f64,0f64]))==15913006 &&
        spectral.hex(at(t,[0f64,0f64,1f64,0f64]))==13519157 && spectral.hex(at(t,[0f64,0f64,0f64,1f64]))==16448250;
}
fn trilinear(t:tables.MixtureTable,lut:tables.LUT,w:List<f64>)->Bool {
    return lut.format=="ink-studio/lut" && lut.interpolation=="trilinear" && lut.size==9 && length(lut.data)==2187 &&
        agrees(t,lut,w) && agrees(t,lut,[0f64,1f64,1f64,0f64]) &&
        agrees(t,lut,[1f64,0f64,0f64,0f64]) && agrees(t,lut,[0f64,0f64,0f64,1f64]);
}
fn rounded(t:tables.MixtureTable,w:List<f64>)->Bool {
    let expected:List<u32>=[1061824572,1050889331,1047397598,0];
    let narrow=tables.sampleF32(t,w,[1.0,2.0,3.0,4.0]).fold(fn(q)=>q,fn(e)=>[]);
    let late=f32_from_f64(at(t,w).at_or(0,0f64));
    return narrow.map(fn(v0)=>f32_bits(v0))==expected && f32_bits(late)==1061824571 &&
        tables.sampleF32(t,w,[1.0,2.0])==Err("Paint: output needs three components");
}
fn test_four_paint_grid_preserves_edges_and_matches_a_trilinear_color_lut()->Bool {
    let spec=f.json("{\"paints\":[{\"preset\":\"blue\"},{\"preset\":\"yellow\"},{\"preset\":\"red\"},{\"preset\":\"white\"}],\"size\":9}");
    let t=table(tables.bakeTable(spec));
    let rgba=tables.rgba(t);
    let lut=tables.asLUT(t);
    let edge=[0.5f64,0.5f64,0f64,0f64];
    let w=[1f64,2f64,3f64,4f64];
    let mean=[1f64,1f64,1f64,1f64];
    let copy=table(tables.restoreTable(tables.snapshot(t)));
    return length(t.data)==2187 && length(rgba.data)==2916 && t.names==["Blue","Lemon yellow","Warm red","Titanium-style white"] &&
        rgba.width==9 && rgba.height==9 && rgba.depth==9 && rgba.data.take(12)==[250,250,250,255,166,197,237,255,136,176,228,255] &&
        tables.coordinates(t,edge)==Ok([0.5f64,1f64,0f64]) && f.near(at(t,edge),[0.22013446010475518f64,0.4550944778100074f64,0.3511197674312245f64]) &&
        corners(t) && rounded(t,[1f64,6f64,10f64,2f64]) &&
        f.near(at(t,mean),[0.5951347977972568f64,0.2738052112687208f64,0.34606636665704493f64]) &&
        f.near(at(t,mean),at(copy,[1e300f64,1e300f64,1e300f64,1e300f64])) &&
        f.near(at(t,w),[0.7796491265996621f64,0.3576783813970649f64,0.36159458893939306f64]) &&
        trilinear(t,lut,w);
}
fn expansion(strip:tables.MixtureTable,sheet:tables.MixtureTable,line:tables.LUT,volume:tables.LUT)->Bool {
    return length(line.data)==14739 && line.data.take(51)==strip.data && line.data.drop(14688)==strip.data &&
        volume.data==sheet.data.concat(sheet.data).concat(sheet.data);
}
fn endings(sheet:tables.MixtureTable,strip:tables.MixtureTable,white:paint.Paint,grey:paint.Paint)->Bool {
    return f.near(at(sheet,[0f64,1f64,0f64]),grey.rgb) && f.near(at(strip,[1f64,0f64]),white.rgb) &&
        f.near(at(sheet,[0.5f64,0.5f64,0f64]),f.blend(white,grey,0.5f64).rgb) &&
        tables.sampleInto(sheet,[1f64,0f64,0f64],[1f64,2f64,3f64,4f64])==Ok(white.rgb.concat([0f64]));
}
fn test_one_and_two_dimensional_tables_expand_unused_lut_axes()->Bool {
    let white=f.preset("white");
    let black=f.preset("black");
    let grey=f.swatch("{\"reflectance\":0.5}");
    let job=task(tables.prepare([white,grey,black],3));
    let sheet=table(tables.bake(job));
    let strip=table(tables.bakeTable(f.json("{\"paints\":[{\"preset\":\"white\"},{\"preset\":\"black\"}]}")));
    let volume=tables.asLUT(sheet);
    let line=tables.asLUT(strip);
    let tex=tables.rgba(strip);
    let square=tables.rgba(sheet);
    let page1=values(tables.bakePage(job,0,4));
    let page2=values(tables.bakePage(job,4,5));
    return sheet.dimensions==2 && sheet.size==3 && length(sheet.data)==27 && length(strip.data)==51 &&
        tex.width==17 && tex.height==1 && tex.depth==1 && square.height==3 && square.depth==1 &&
        expansion(strip,sheet,line,volume) && tables.finish(job,page1.concat(page2))==Ok(sheet) &&
        tables.bakePage(job,9,0)==Ok([]) && tables.bakePage(job,8,2)==Err("Paint: table page outside grid") &&
        endings(sheet,strip,white,grey);
}
fn test_maximum_size_supports_independent_partial_pages()->Bool {
    let black=f.preset("black");
    let white=f.preset("white");
    let work=task(tables.prepare([black,white,black,white],33));
    let last=values(tables.bakePage(work,35936,1));
    let snapshot=tables.Snapshot{size:33,dimensions:3,names:["a","b","c","d"],format:"ink-studio/paint-table",version:1,
        data:buffer_fill(107811,0.5f64).freeze()};
    let restored=table(tables.restoreTable(snapshot));
    let texture=tables.rgba(restored);
    return work.cells==35937 && f.near(last,black.rgb) && length(restored.data)==107811 &&
        length(texture.data)==143748 && texture.data.drop(143744)==[128,128,128,255] &&
        at(restored,[1f64,0f64,0f64,0f64])==[0.5f64,0.5f64,0.5f64] &&
        tables.finish(work,last)==Err("Paint: invalid paint table data") &&
        tables.prepare([black,white],34)==Err("Paint: table needs 2–4 paints and size 2–33");
}
fn test_bad_weights_formats_and_corrupt_data_are_rejected()->Bool {
    let t=table(tables.bakeTable(f.json("{\"paints\":[{\"reflectance\":0.2},{\"reflectance\":0.6}],\"size\":3}")));
    let data=tables.snapshot(t);
    let bad=tables.Snapshot{..data,data:[f64_from_bits(9221120237041090560)].concat(data.data.drop(1))};
    let wrong=tables.Snapshot{..data,names:["constructor","a"]};
    let impossible=tables.Snapshot{..data,dimensions:4};
    let reversed=tables.Snapshot{..data,format:"ink-studio/lut"};
    return tables.restoreTable(bad).fold(fn(v0)=>false,fn(e)=>true) &&
        length(t.data)==9 && tables.restoreTable(wrong)==Err("Paint: invalid paint table data") &&
        tables.restoreTable(impossible)==Err("Paint: invalid paint table data") &&
        tables.restoreTable(reversed)==Err("Paint: invalid paint table format") &&
        tables.bakeTable(f.json("{\"paints\":[0]}"))==Err("Paint: table needs 2–4 paints and size 2–33") &&
        tables.bakeTable(f.json("{\"paints\":[0,1],\"size\":34}"))==Err("Paint: table needs 2–4 paints and size 2–33") &&
        tables.bakeTable(f.json("{\"width\":9}"))==Err("Paint: invalid table settings") &&
        tables.coordinates(t,[1f64,2f64,3f64])==Err("Paint: wrong paint count") &&
        tables.sample(t,[0f64,0f64])==Err("Paint: a mixture needs positive total weight") &&
        tables.sampleInto(t,[1f64,0f64],[0f64,0f64])==Err("Paint: output needs three components");
}

fn test_portable_table_uses_the_first_axis_for_the_first_paint()->Bool {
    let spec=f.json("{\"format\":\"ink-studio/paint-table\",\"version\":1,\"size\":2,\"dimensions\":1,\"names\":[\"red\",\"blue\"],\"data\":[0,0,1,1,0,0]}");
    let t=table(tables.restoreDocument(spec));
    let damaged=f.json("{\"format\":\"ink-studio/paint-table\",\"version\":1,\"size\":2,\"dimensions\":1,\"names\":[\"red\",\"blue\"],\"data\":[0,0,1,1,0,1.1]}");
    return tables.sample(t,[3f64,1f64])==Ok([0.75f64,0f64,0.25f64]) && t.names==["red","blue"] &&
        tables.restoreDocument(damaged)==Err("Paint: invalid paint table data");
}

fn test_default_cube_keeps_conditional_concentrations_and_axis_order()->Bool {
    let spec=f.json("{\"paints\":[{\"preset\":\"blue\"},{\"preset\":\"yellow\"},{\"preset\":\"red\"},{\"preset\":\"white\"}]}");
    let t=table(tables.bakeTable(spec));
    // Conditional coordinates (7,11,9)/16 leave 9/16, then 45/256,
    // then 315/4096 of the original mass after each paint.
    let weights=[1792f64,1584f64,405f64,315f64];
    let expected=[0.4502541770981983f64,0.23507249396883528f64,0.3318310492682337f64];
    let middle=[0.44942499404127717f64,0.22591373596575237f64,0.352616629891113f64];
    return t.size==17 && t.dimensions==3 && length(t.data)==14739 &&
        f.near(at(t,weights),expected) && f.near(t.data.drop(3*(7+17*11+289*9)).take(3),expected) &&
        f.near(at(t,[4f64,2f64,1f64,1f64]),middle) && t.data.drop(14736)==t.data.drop(48).take(3);
}

fn test_zero_extinction_in_a_middle_cell_fails_only_the_affected_page()->Bool {
    let trace=f.faint();
    let work=task(tables.prepare([trace,trace],3));
    let bad="Paint: mixture coefficients must be finite and have positive extinction";
    return tables.bake(work)==Err(bad) && tables.bakePage(work,1,1)==Err(bad) &&
        tables.bakePage(work,0,1)==Ok([0f64,0f64,0f64]) && tables.bakePage(work,2,1)==Ok([0f64,0f64,0f64]);
}

// At size 30, (15 / 29) * 29 is slightly above 15 on all three axes.
// RGB texture bytes use direct cells, while the LUT mixes all eight corners.
fn test_lut_retains_tiny_corner_weights_on_nonbinary_grid_knots()->Bool {
    let i:u32=15+30*15+900*15;
    var data:Buffer<f64>=buffer_fill(81000,0f64);
    data=data.set(i*3,1f64).set((i+1)*3+1,1f64).set((i+930)*3+2,1f64);
    let source=tables.Snapshot{format:"ink-studio/paint-table",version:1,names:["a","b","c","d"],
        dimensions:3,size:30,data:data.freeze()};
    let t=table(tables.restoreTable(source));
    let lut=tables.asLUT(t);
    let bytes=tables.rgba(t);
    return length(lut.data)==81000 && bytes.data.drop(4*i).take(8)==[255,0,0,255,0,255,0,255] &&
        lut.data.drop(i*3).take(3)==[0.9999999999999947f64,1.7763568394002442e-15f64,3.1554436208840416e-30f64] &&
        lut.data.drop(i*3+3).take(3)==[0f64,0.9999999999999964f64,0f64];
}
