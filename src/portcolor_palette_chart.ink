module Studio.PaletteChart;
import "portcolor_palette.ink" as k;
import "portcolor_palette_pairs.ink" as p;
import "portcolor_palette_colors.ink" as c;
import "portcolor_core.ink" as core;
import "js_number.ink" as number;
import "std:json" as j;
import "std:binary64_decimal" as decimal;

record Settings {
    kind:String,labels:Bool,gap:u32,cell:List<u32>,columns:u32,limit:u32,
    pairs:Option<List<List<u32>>>,mix:Option<List<f64>>,
}
fn bars(kind:String)->Bool {return kind=="brightness" || kind=="saturation";}
pub fn settings(kind:String)->Settings {
    let dither=kind=="dither-pairs";
    let dimensions:List<u32>=if bars(kind) {[104,8]} else {if dither {[24,16]} else {[32,20]}};
    return Settings{kind:kind,labels:true,gap:2,cell:dimensions,columns:if kind=="swatches" {4} else {3},
        limit:if dither {4} else {12},pairs:None,mix:None};
}
record Cell {
    bounds:List<u32>,index:Option<u32>,indices:Option<List<u32>>,value:Option<f64>,pixels:Option<u32>,
    distance:Option<f64>,lightnessDelta:Option<f64>,share:Option<f64>,actualShare:Option<f64>,
}
record Chart {kind:String,w:u32,h:u32,palette:List<String>,cells:List<Cell>,indices:List<i32>,words:List<u32>,}
record Indexed {width:u32,height:u32,slots:List<Option<u32>>,palette:List<String>,origin:String,size:List<f64>,wrap:Bool,}
record Raster {w:u32,h:u32,rgb:List<u32>,alpha:List<u32>,indices:List<i32>,palette:List<String>,}
pub fn indexed(chart:Chart,size:Option<List<f64>>,wrap:Bool)->Indexed {
    let extent=size.fold(fn(v)=>v,fn(n)=>[1f64,f64_from_u32(chart.h)/f64_from_u32(chart.w)]);
    let slots:List<Option<u32>>=chart.indices.map(fn(i)=>if i<0 {None} else {Some(p.id(i))});
    return Indexed{width:chart.w,height:chart.h,slots:slots,palette:chart.palette,origin:"top-left",size:extent,wrap:wrap};
}
fn numeric(value:f64)->j.Json {
    return decimal.finite(value).fold(fn(token)=>j.number(token),fn(e)=>j.null());
}
fn integer(value:u32)->j.Json {return numeric(f64_from_u32(value));}
// Feed the retained projection reader directly, preserving null gaps and
// duplicate indices even when the scene uses an unrelated global palette.
pub fn indexedAsset(image:Indexed)->j.Json {
    let numbers=c.series(length(image.palette)).map(fn(i)=>integer(i));
    let slots=image.slots.map(fn(value)=>value.fold(fn(i)=>if i<length(numbers) {numbers.at_or(i,j.null())} else {integer(i)},fn(e)=>j.null()));
    return j.object([j.Member{key:"width",value:integer(image.width)},j.Member{key:"height",value:integer(image.height)},
        j.Member{key:"slots",value:j.array(slots)},j.Member{key:"palette",value:j.array(image.palette.map(fn(v)=>j.text(v)))},
        j.Member{key:"origin",value:j.text(image.origin)},j.Member{key:"size",value:j.array(image.size.map(fn(v)=>numeric(v)))},
        j.Member{key:"wrap",value:j.boolean(image.wrap)}]);
}
pub fn raster(chart:Chart)->Raster {
    let picture=p.picture(chart.w,chart.h,chart.words,chart.indices);
    return Raster{w:chart.w,h:chart.h,rgb:picture.rgb,alpha:picture.alpha,indices:chart.indices,palette:chart.palette};
}
fn validate(s:Settings,count:u32,mix:List<f64>)->Result<Bool,String> {
    let bar=bars(s.kind);
    let dither=s.kind=="dither-pairs";
    let pair=dither || s.kind=="closest-pairs";
    if (!bar && !pair && s.kind!="swatches") || count<1 || count>48 || s.gap>32 {
        return Err("Use a known chart type, 1–48 swatches, a boolean label setting and a gap from 0 to 32");
    }
    let w=s.cell.at_or(0,0);
    let h=s.cell.at_or(1,0);
    let short=if bar || dither {h<8} else {h<10 || w<if pair {28} else {14}};
    if length(s.cell)!=2 || w<1 || w>256 || h<1 || h>128 || s.columns<1 || s.columns>48 ||
        s.limit<1 || s.limit>48 || (s.labels && short) {
        return Err("Palette chart cells, labels, columns or limit are out of range");
    }
    if (!dither && (s.pairs!=None || s.mix!=None)) || (pair && count<2) ||
        (dither && (length(mix)<1 || length(mix)>17 || !foldl(mix,true,fn(v)=>fn(ok)=>ok && core.unit(v)))) {
        return Err("Dither charts take a list of pairs and 1–17 mix shares. Pair charts need at least two swatches");
    }
    return Ok(true);
}
fn validPair(pair:List<u32>,count:u32)->Bool {
    return length(pair)==2 && pair.at_or(0,0)<count && pair.at_or(1,0)<count && pair.at_or(0,0)!=pair.at_or(1,0);
}
fn selected(rows:List<p.Row>,s:Settings)->Result<List<p.Measure>,String> {
    if s.kind!="dither-pairs" && s.kind!="closest-pairs" {return Ok([]);}
    if s.pairs!=None {
        let authored=s.pairs.fold(fn(ids)=>ids,fn(n)=>[]);
        if length(authored)==0 || length(authored)>48 {return Err("Use 1–48 dither pairs");}
        if !foldl(authored,true,fn(pair)=>fn(ok)=>ok && validPair(pair,length(rows))) {
            return Err("A dither pair needs two distinct palette indices");
        }
        return Ok(authored.map(fn(ids)=>p.measure(rows.at_or(ids.at_or(0,0),p.blank()),rows.at_or(ids.at_or(1,0),p.blank()))));
    }
    let ranked=p.ranked(rows);
    let count=if s.limit<length(ranked) {s.limit} else {length(ranked)};
    return Ok(c.series(count).map(fn(i)=>ranked.at_or(i,p.empty())));
}
record Grid {w:u32,h:u32,cols:u32,cw:u32,ch:u32,gap:u32,gutter:u32,}
fn grid(s:Settings,count:u32,shares:u32)->Grid {
    let bar=bars(s.kind);
    let dither=s.kind=="dither-pairs";
    let columns=if s.columns<count {s.columns} else {count};
    let cols:u32=if bar {1} else {if dither {shares} else {columns}};
    let rows=if bar || dither {count} else {quot_or(count+cols-1,cols,0)};
    let gutter:u32=if !s.labels {0} else {if bar {16} else {if dither {34} else {0}}};
    let cw=s.cell.at_or(0,0);
    let ch=s.cell.at_or(1,0);
    let w=gutter+cols*(cw+s.gap)-s.gap;
    let h=rows*(ch+s.gap)-s.gap;
    return Grid{w:w,h:h,cols:cols,cw:cw,ch:ch,gap:s.gap,gutter:gutter};
}
fn bounds(g:Grid,i:u32)->List<u32> {
    return [g.gutter+rem_or(i,g.cols,0)*(g.cw+g.gap),quot_or(i,g.cols,0)*(g.ch+g.gap),g.cw,g.ch];
}
record Contrast {low:p.Row,high:p.Row,}
fn contrast(rows:List<p.Row>)->Contrast {
    let first=rows.at_or(0,p.blank());
    let low=foldl(rows,first,fn(row)=>fn(best)=>if row.lightness<best.lightness {row} else {best});
    let high=foldl(rows,first,fn(row)=>fn(best)=>if row.lightness>best.lightness {row} else {best});
    return Contrast{low:low,high:high};
}
fn ink(row:p.Row,e:Contrast)->i32 {
    return p.slot(if k.contrast(row.lightness,e.low.lightness,e.high.lightness) {e.low.index} else {e.high.index});
}
record Label {x:u32,y:u32,index:u32,ink:i32,}
fn label(x:u32,y:u32,row:p.Row,tint:i32)->Label {return Label{x:x,y:y,index:row.index,ink:tint};}
fn glyph(l:Label,w:u32,i:u32,out:Buffer<i32>)->Buffer<i32> {
    let x=rem_or(i,12,0);
    let y=quot_or(i,12,0);
    let digit=if x<6 {quot_or(l.index,10,0)} else {rem_or(l.index,10,0)};
    if !k.digit(digit,rem_or(x,6,0),y) {return out;}
    return out.set((l.y+y)*w+l.x+x,l.ink);
}
fn text(l:Label,w:u32,out:Buffer<i32>)->Buffer<i32> {
    return repeat_until(96,out,fn(buf)=>false,fn(i)=>fn(buf)=>glyph(l,w,i,buf));
}
record Tile {x:u32,y:u32,w:u32,cw:u32,left:u32,a:i32,b:i32,share:Option<f64>,}
record Painted {slots:Buffer<i32>,second:u32,}
fn dot(t:Tile,i:u32,state:Painted)->Painted {
    let x=rem_or(i,t.cw,0);
    let y=quot_or(i,t.cw,0);
    let second=t.share.fold(fn(v)=>k.bayer(x,y)<v,fn(n)=>x>=t.left);
    let pixel=(t.y+y)*t.w+t.x+x;
    return Painted{slots:state.slots.set(pixel,if second {t.b} else {t.a}),
        second:if second {state.second+1} else {state.second}};
}
record Drawing {cells:Buffer<Cell>,slots:Buffer<i32>,}
fn base(bounds:List<u32>)->Cell {
    return Cell{bounds:bounds,index:None,indices:None,value:None,pixels:None,distance:None,
        lightnessDelta:None,share:None,actualShare:None};
}
fn draw(state:Drawing,g:Grid,t:Tile,cell:Cell,labels:List<Label>)->Drawing {
    let initial=Painted{slots:state.slots,second:0};
    let image=repeat_until(g.cw*g.ch,initial,fn(out)=>false,fn(i)=>fn(out)=>dot(t,i,out));
    let result=Cell{..cell,actualShare:t.share.map(fn(v)=>f64_from_u32(image.second)/f64_from_u32(g.cw*g.ch))};
    let pixels=foldl(labels,image.slots,fn(l)=>fn(out)=>text(l,g.w,out));
    return Drawing{cells:state.cells.push(result),slots:pixels};
}
fn single(state:Drawing,g:Grid,s:Settings,e:Contrast,row:p.Row)->Drawing {
    let box=bounds(g,row.index);
    let x=box.at_or(0,0);
    let y=box.at_or(1,0);
    let bar=bars(s.kind);
    let value=if s.kind=="brightness" {row.lightness} else {row.saturation};
    let width=if bar {c.index(number.round(value*f64_from_u32(g.cw)))} else {g.cw};
    let tile=Tile{x:x,y:y,w:g.w,cw:g.cw,left:width,a:p.slot(row.index),b: -1,share:None};
    let mark=if bar {label(0,y,row,p.slot(e.high.index))} else {label(x+1,y+1,row,ink(row,e))};
    let cell=Cell{..base(box),index:Some(row.index),value:if bar {Some(value)} else {None},pixels:if bar {Some(width)} else {None}};
    return draw(state,g,tile,cell,if s.labels {[mark]} else {[]});
}
record PairTile {first:p.Row,last:p.Row,measure:p.Measure,}
fn pairLabels(e:Contrast,t:PairTile,x:u32,y:u32,left:u32,dither:Bool)->List<Label> {
    if dither {
        let tint=p.slot(e.high.index);
        return [label(0,y,t.first,tint),label(16,y,t.last,tint)];
    }
    return [label(x+1,y+1,t.first,ink(t.first,e)),label(x+left+1,y+1,t.last,ink(t.last,e))];
}
fn paired(state:Drawing,g:Grid,t:PairTile,e:Contrast,labels:Bool,i:u32,share:Option<f64>)->Drawing {
    let box=bounds(g,i);
    let x=box.at_or(0,0);
    let y=box.at_or(1,0);
    let left=quot_or(g.cw,2,0);
    let tile=Tile{x:x,y:y,w:g.w,cw:g.cw,left:left,a:p.slot(t.first.index),b:p.slot(t.last.index),share:share};
    let marks=if labels {pairLabels(e,t,x,y,left,share!=None)} else {[]};
    let gap:Option<f64>=if share==None {Some(t.measure.lightnessDelta)} else {None};
    let cell=Cell{..base(box),indices:Some(t.measure.indices),distance:Some(t.measure.distance),lightnessDelta:gap,share:share};
    return draw(state,g,tile,cell,marks);
}
record Plan {grid:Grid,rows:List<p.Row>,selected:List<p.Measure>,mix:List<f64>,contrast:Contrast,settings:Settings,}
fn paint(d:Plan,i:u32,out:Drawing)->Drawing {
    if length(d.selected)==0 {return single(out,d.grid,d.settings,d.contrast,d.rows.at_or(i,p.blank()));}
    let dither=d.settings.kind=="dither-pairs";
    let entry=if dither {quot_or(i,d.grid.cols,0)} else {i};
    let pair=d.selected.at_or(entry,p.empty());
    let a=d.rows.at_or(pair.indices.at_or(0,0),p.blank());
    let b=d.rows.at_or(pair.indices.at_or(1,0),p.blank());
    let tile=PairTile{first:a,last:b,measure:pair};
    let share:Option<f64>=if dither {Some(d.mix.at_or(rem_or(i,d.grid.cols,0),0f64))} else {None};
    return paired(out,d.grid,tile,d.contrast,d.settings.labels && (!dither || rem_or(i,d.grid.cols,0)==0),i,share);
}
pub fn chart(palette:List<List<f64>>,s:Settings)->Result<Chart,String> {
    let mix=s.mix.fold(fn(v)=>v,fn(n)=>[0f64,0.25f64,0.5f64,0.75f64,1f64]);
    let checked=validate(s,length(palette),mix)?;
    let rows=p.rows(palette)?;
    let pairs=selected(rows,s)?;
    let count=if length(pairs)>0 {length(pairs)} else {length(rows)};
    let g=grid(s,count,length(mix));
    if g.w*g.h>1048576 {return Err("Palette chart exceeds 1,048,576 pixels");}
    let plan=Plan{grid:g,rows:rows,selected:pairs,mix:mix,contrast:contrast(rows),settings:s};
    let initial=Drawing{cells:Buffer.empty(),slots:buffer_fill(g.w*g.h,-1)};
    let cells=if s.kind=="dither-pairs" {count*g.cols} else {count};
    let out=repeat_until(cells,initial,fn(state)=>false,fn(i)=>fn(state)=>paint(plan,i,state));
    return Ok(Chart{kind:s.kind,w:g.w,h:g.h,palette:rows.map(fn(row)=>row.swatch),cells:out.cells.freeze(),
        indices:out.slots.freeze(),words:rows.map(fn(row)=>row.word)});
}
