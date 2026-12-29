module Studio.PalettePairs;
import "portcolor_palette.ink" as k;
import "portcolor_palette_colors.ink" as c;
import "portcolor_core.ink" as core;
import "js_math.ink" as m;

record Row {index:u32,word:u32,swatch:String,lab:List<f64>,lightness:f64,saturation:f64,}
fn row(i:u32,color:List<f64>)->Row {
    let word=c.packed(color);
    let rgb=c.rgb(word);
    let lab=c.lab(rgb);
    return Row{index:i,word:word,swatch:c.hex(word),lab:lab,lightness:core.sat(lab.at_or(0,0f64)),saturation:k.saturation(rgb)};
}
pub fn rows(palette:List<List<f64>>)->Result<List<Row>,String> {
    if !c.checked(palette) {return Err("Palette swatches need finite normalized RGB");}
    return Ok(palette.map_indexed(fn(i)=>fn(rgb)=>row(i,rgb)));
}
pub fn blank()->Row {return Row{index:0,word:0,swatch:"",lab:[],lightness:0f64,saturation:0f64};}
record Measure {indices:List<u32>,swatches:List<String>,distance:f64,lightnessDelta:f64,}
pub fn measure(a:Row,b:Row)->Measure {
    let gap=m.abs(a.lab.at_or(0,0f64)-b.lab.at_or(0,0f64));
    return Measure{indices:[a.index,b.index],swatches:[a.swatch,b.swatch],distance:k.delta(a.lab,b.lab),lightnessDelta:gap};
}
fn empty()->Measure {return Measure{indices:[],swatches:[],distance:0f64,lightnessDelta:0f64};}
pub fn ranked(colors:List<Row>)->List<Measure> {
    var out:Buffer<Measure>=Buffer.empty();
    for a in colors {
        for b in colors {
            if a.index<b.index {out=out.push(measure(a,b));}
        }
    }
    let pairs=out.freeze();
    let order=c.order(pairs.map(fn(pair)=>pair.distance));
    return order.map(fn(i)=>pairs.at_or(i,empty()));
}
record Thresholds {maxDistance:f64,maxLightnessDelta:f64,}
record Settings {thresholds:Thresholds,sort:String,limit:u32,columns:u32,}
pub fn defaults()->Settings {
    return Settings{thresholds:Thresholds{maxDistance:0.035f64,maxLightnessDelta:0.02f64},
        sort:"distance",limit:12,columns:4};
}
record Pair {
    indices:List<u32>,swatches:List<String>,distance:f64,lightnessDelta:f64,distanceRank:u32,lightnessRank:u32,
    classification:String,lowLightnessSeparation:Bool,
}
record Group {swatch:String,indices:List<u32>,}
record Counts {pairs:u32,duplicate:u32,close:u32,lowLightnessSeparation:u32,}
record Cell {indices:List<u32>,distanceRank:u32,lightnessRank:u32,bounds:List<u32>,}
record Report {
    palette:List<String>,sort:String,thresholds:Thresholds,duplicateGroups:List<Group>,pairs:List<Pair>,
    counts:Counts,cells:List<Cell>,
}
record Review {report:Report,words:List<u32>,w:u32,h:u32,}
fn pair(value:Measure,distance:u32,light:u32,t:Thresholds)->Pair {
    let colors=value.swatches;
    let duplicate=colors.at_or(0,"")==colors.at_or(1,"");
    let kind=if duplicate {"duplicate"} else {if value.distance<=t.maxDistance {"close"} else {"distinct"}};
    return Pair{indices:value.indices,swatches:colors,distance:value.distance,lightnessDelta:value.lightnessDelta,
        distanceRank:distance,lightnessRank:light,classification:kind,lowLightnessSeparation:value.lightnessDelta<=t.maxLightnessDelta};
}
fn ranks(order:List<u32>)->List<u32> {
    var inverse:Buffer<u32>=buffer_fill(length(order),0);
    var rank:u32=1;
    for i in order {inverse=inverse.set(i,rank);rank=rank+1;}
    return inverse.freeze();
}
fn pairs(measures:List<Measure>,s:Settings)->List<Pair> {
    // Sort gaps in distance order so a tied lightness rank follows the
    // distance rank, including exact duplicates at distinct source indices.
    let byLight=c.order(measures.map(fn(v)=>v.lightnessDelta));
    let lightRank=ranks(byLight);
    let order=if s.sort=="lightness" {byLight} else {c.series(length(measures))};
    return order.map(fn(i)=>pair(measures.at_or(i,empty()),i+1,lightRank.at_or(i,0),s.thresholds));
}
fn duplicateGroups(rows:List<Row>)->List<Group> {
    var groups:Buffer<Group>=Buffer.empty();
    for item in rows {
        let ids=rows.filter(fn(v)=>v.word==item.word).map(fn(v)=>v.index);
        if length(ids)>1 && ids.at_or(0,0)==item.index {groups=groups.push(Group{swatch:item.swatch,indices:ids});}
    }
    return groups.freeze();
}
fn counts(rows:List<Pair>)->Counts {
    var duplicate:u32=0;
    var close:u32=0;
    var low:u32=0;
    for item in rows {
        if item.classification=="duplicate" {duplicate=duplicate+1;}
        if item.classification=="close" {close=close+1;}
        if item.lowLightnessSeparation {low=low+1;}
    }
    return Counts{pairs:length(rows),duplicate:duplicate,close:close,lowLightnessSeparation:low};
}
fn cell(item:Pair,i:u32,columns:u32)->Cell {
    let bounds=k.bounds(f64_from_u32(i),f64_from_u32(columns)).map(fn(v)=>c.index(v));
    return Cell{indices:item.indices,bounds:bounds,distanceRank:item.distanceRank,lightnessRank:item.lightnessRank};
}
fn visible(rows:List<Pair>,n:u32,columns:u32)->List<Cell> {
    var cells:Buffer<Cell>=Buffer.empty();
    var i:u32=0;
    for item in rows {
        if i<n {cells=cells.push(cell(item,i,columns));}
        i=i+1;
    }
    return cells.freeze();
}
pub fn reviewPairs(palette:List<List<f64>>,s:Settings)->Result<Review,String> {
    if length(palette)>256 || !core.unit(s.thresholds.maxDistance) || !core.unit(s.thresholds.maxLightnessDelta) ||
        (s.sort!="distance" && s.sort!="lightness") || s.limit<1 || s.limit>256 || s.columns<1 || s.columns>16 {
        return Err("Use up to 256 swatches, thresholds in [0, 1], a distance or lightness sort, and valid preview dimensions");
    }
    let colors=rows(palette)?;
    let swatches=colors.map(fn(item)=>item.swatch);
    let ordered=pairs(ranked(colors),s);
    let n=if s.limit<length(ordered) {s.limit} else {length(ordered)};
    let cols=if s.columns<n {s.columns} else {n};
    let cells=visible(ordered,n,cols);
    let w=if cols==0 {1} else {3*cols-1};
    let h=if cols==0 {1} else {2*quot_or(n+cols-1,cols,1)-1};
    let report=Report{palette:swatches,sort:s.sort,thresholds:s.thresholds,duplicateGroups:duplicateGroups(colors),
        pairs:ordered,counts:counts(ordered),cells:cells};
    return Ok(Review{report:report,words:colors.map(fn(item)=>item.word),w:w,h:h});
}

record Picture {w:u32,h:u32,rgb:List<u32>,alpha:List<u32>,}
pub fn slot(i:u32)->i32 {return i32_from_f64(f64_from_u32(i)).fold(fn(n)=>n,fn(e)=> -1);}
pub fn id(i:i32)->u32 {return c.index(f64_from_i32(i));}
record Pixels {rgb:Buffer<u32>,alpha:Buffer<u32>,}
fn pixel(state:Pixels,color:u32,visible:Bool)->Pixels {
    let rgb=state.rgb.push(wrapping_shr(color,16)).push(wrapping_shr(color,8)&255).push(color&255);
    return Pixels{rgb:rgb,alpha:state.alpha.push(if visible {255} else {0})};
}
pub fn picture(w:u32,h:u32,words:List<u32>,slots:List<i32>)->Picture {
    let initial=Pixels{rgb:Buffer.empty(),alpha:Buffer.empty()};
    let out=foldl(slots,initial,fn(index)=>fn(state)=>pixel(state,if index<0 {0} else {words.at_or(id(index),0)},index>=0));
    return Picture{w:w,h:h,rgb:out.rgb.freeze(),alpha:out.alpha.freeze()};
}
fn fill(item:Cell,w:u32,scale:u32,slots:Buffer<i32>)->Buffer<i32> {
    let x=item.bounds.at_or(0,0)*scale;
    let y=item.bounds.at_or(1,0)*scale;
    let a=slot(item.indices.at_or(0,0));
    let b=slot(item.indices.at_or(1,0));
    return repeat_until(scale*scale,slots,fn(out)=>false,fn(i)=>fn(out)=>
        paint(out,(y+quot_or(i,scale,0))*w+x+rem_or(i,scale,0),scale,a,b));
}
fn paint(out:Buffer<i32>,at:u32,scale:u32,a:i32,b:i32)->Buffer<i32> {
    return out.set(at,a).set(at+scale,b);
}
pub fn preview(review:Review,scale:u32)->Result<Picture,String> {
    if scale==0 || scale>64 || review.w*review.h*scale*scale>4194304 {
        return Err("Palette pair preview exceeds its scale or pixel budget");
    }
    let width=review.w*scale;
    let height=review.h*scale;
    let clear:Buffer<i32>=buffer_fill(width*height,-1);
    let painted=foldl(review.report.cells,clear,fn(item)=>fn(out)=>fill(item,width,scale,out));
    return Ok(picture(width,height,review.words,painted.freeze()));
}
