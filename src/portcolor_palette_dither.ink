module Studio.PaletteDither;
import "portcolor_palette.ink" as k;
import "portcolor_palette_colors.ink" as c;
import "portcolor_palette_policy.ink" as p;
import "portcolor_palette_noise.ink" as blue;
import "portcolor_palette_chart.ink" as chart;
import "portcolor_core.ink" as core;
import "surface_look.ink" as look;
import "js_math.ink" as m;

record Definition {target:List<f64>,policy:p.Policy,size:List<u32>,}
pub fn definition(target:List<f64>,policy:p.Policy)->Definition {
    return Definition{target:target,policy:policy,size:[32,24]};
}
record Solid {color:String,error:f64,}
record Mix {secondPixels:u32,share:f64,average:String,error:f64,}
record Fit {colors:List<String>,secondPixels:u32,share:f64,average:String,error:f64,}
record Report {target:String,lightness:f64,pattern:String,solid:Solid,fit:Fit,}
record Grid {w:u32,h:u32,tile:List<f64>,}
record ResultFit {report:Report,grid:Grid,cutoff:f64,}
record Swatch {text:String,linear:List<f64>,lab:List<f64>,}
record Plan {
    target:String,lab:List<f64>,lightness:f64,solid:Solid,locked:Bool,pattern:String,grid:Grid,
    swatches:List<Swatch>,pairs:List<p.Pair>,
}
fn swatch(w:u32)->Swatch {
    let rgb=c.rgb(w);
    return Swatch{text:c.hex(w),linear:rgb.map(fn(x)=>core.linear(x)),lab:c.lab(rgb)};
}
fn grid(w:u32,h:u32,d:p.Dither)->Grid {
    let bayer=c.series(16).map(fn(i)=>k.bayer(i&3,wrapping_shr(i,2)));
    let checker=[0.25f64,0.75f64,0.75f64,0.25f64];
    let ranks=if d.pattern=="checker" {checker} else {
        if d.pattern=="blue-noise" {blue.ranks(d.seed).map(fn(i)=>(f64_from_u32(i)+0.5f64)/1024f64)} else {bayer}
    };
    let span=sqrt(f64_from_u32(length(ranks)));
    // Scale each axis before wrapping, then reuse its addresses on every
    // row and column. This also handles subpixel scales that skip ranks.
    let xs=c.series(w).map(fn(i)=>c.index(k.rank_index(f64_from_u32(i),0f64,d.scale,span,span)));
    let ys=c.series(h).map(fn(i)=>c.index(k.rank_index(0f64,f64_from_u32(i),d.scale,span,span)));
    let tile=c.series(w*h).map(fn(i)=>ranks.at_or(xs.at_or(rem_or(i,w,0),0)+ys.at_or(quot_or(i,w,0),0),0f64));
    return Grid{w:w,h:h,tile:tile};
}
fn prepare(d:Definition,ctx:look.Palette)->Result<Plan,String> {
    if !c.valid(d.target) {return Err("Dither target needs a normalized RGB triple");}
    let w=d.size.at_or(0,0);
    let h=d.size.at_or(1,0);
    if length(d.size)!=2 || w<1 || w>256 || h<1 || h>256 {return Err("Dither width and height must be in [1, 256]");}
    let target=c.packed(d.target);
    let lab=c.lab(c.rgb(target));
    let light=core.sat(lab.at_or(0,0f64));
    let policy=p.prepare(d.policy,ctx,light)?;
    let swatches=policy.colors.map(fn(entry)=>swatch(entry.word));
    var solid:Solid=Solid{color:"",error:m.infinity()};
    var locked:Bool=false;
    var i:u32=0;
    for entry in policy.colors {
        let item=swatches.at_or(i,Swatch{text:"",linear:[],lab:[]});
        if entry.reserved && entry.word==target {locked=true;solid=Solid{color:item.text,error:0f64};}
        if !locked && entry.matchable {
            let gap=k.delta(lab,item.lab);
            if gap<solid.error {solid=Solid{color:item.text,error:gap};}
        }
        i=i+1;
    }
    let dither=d.policy.dither;
    return Ok(Plan{target:c.hex(target),lab:lab,lightness:light,solid:solid,locked:locked,pattern:dither.pattern,
        grid:grid(w,h,dither),swatches:swatches,pairs:policy.pairs});
}
// All three threshold tables have exact multiples of 1/2048. Accumulate
// only the ranks actually seen in this crop, including clipped edge cells.
fn rankId(rank:f64)->u32 {return c.index(rank*2048f64);}
fn coverage(grid:Grid)->List<k.Coverage> {
    var counts:Buffer<u32>=buffer_fill(2048,0);
    var keys:Buffer<u32>=Buffer.empty();
    for rank in grid.tile {
        let id=rankId(rank);
        let old=counts.at_or(id,0);
        if old==0 {keys=keys.push(id);}
        counts=counts.set(id,old+1);
    }
    let area=grid.w*grid.h;
    var total:u32=0;
    var levels:Buffer<k.Coverage>=Buffer.empty();
    for id in keys.freeze().sort() {
        total=total+counts.at_or(id,0);
        if total<area {
            let pixels=f64_from_u32(total);
            levels=levels.push(k.Coverage{rank:f64_from_u32(id)/2048f64,pixels:pixels,share:pixels/f64_from_u32(area)});
        }
    }
    return levels.freeze();
}
fn levels(plan:Plan,requested:Option<f64>)->List<k.Coverage> {
    if plan.pattern=="none" || plan.locked || length(plan.pairs.filter(fn(pair)=>pair.matchesLightness))==0 {return [];}
    let all=coverage(plan.grid);
    if requested==None || length(all)==0 {return all;}
    let share=requested.fold(fn(x)=>x,fn(e)=>0f64);
    let first=all.at_or(0,k.Coverage{rank:0f64,pixels:0f64,share:0f64});
    return [foldl(all,first,fn(item)=>fn(best)=>if m.abs(item.share-share)<m.abs(best.share-share) {item} else {best})];
}
record Candidate {fit:Fit,cutoff:f64,}
fn bestMix(target:List<f64>,a:Swatch,b:Swatch,options:List<k.Coverage>)->Candidate {
    let best=k.fit(target,a.linear,b.linear,options);
    let chosen=options.at_or(best.index,k.Coverage{rank:0f64,pixels:0f64,share:0f64});
    let fit=Fit{colors:[a.text,b.text],secondPixels:c.index(chosen.pixels),share:chosen.share,
        average:c.text(best.rgb),error:best.error};
    return Candidate{fit:fit,cutoff:chosen.rank};
}
fn item(colors:List<Swatch>,i:u32)->Swatch {return colors.at_or(i,Swatch{text:"",linear:[],lab:[]});}
pub fn fitDither(d:Definition,ctx:look.Palette)->Result<ResultFit,String> {
    let plan=prepare(d,ctx)?;
    let solid=plan.solid;
    let single=Fit{colors:[solid.color],secondPixels:0,share:0f64,average:solid.color,error:solid.error};
    var best:Candidate=Candidate{fit:single,cutoff: -1f64};
    let options:List<k.Coverage>=if solid.error>0f64 {levels(plan,None)} else {[]};
    if length(options)>0 {
        let colors=plan.swatches;
        let target=plan.lab;
        for pair in plan.pairs {
            if pair.matchesLightness {
                let result=bestMix(target,item(colors,pair.a),item(colors,pair.b),options);
                if result.fit.error<best.fit.error {best=result;}
            }
        }
    }
    let report=Report{target:plan.target,lightness:plan.lightness,pattern:plan.pattern,solid:solid,fit:best.fit};
    return Ok(ResultFit{report:report,grid:plan.grid,cutoff:best.cutoff});
}

record Settings {minGain:f64,textureLimit:f64,share:Option<f64>,}
pub fn defaults()->Settings {return Settings{minGain:0.01f64,textureLimit:0.12f64,share:None};}
record Contrast {distance:f64,lightness:f64,}
record Edges {different:u32,total:u32,share:f64,}
record Texture {edges:Edges,mixRms:f64,edgeRms:f64,score:f64,}
record Pair {
    index:u32,colors:List<String>,contrast:Contrast,status:String,lightnessRanges:List<Option<List<f64>>>,
    mix:Option<Mix>,gain:Option<f64>,texture:Option<Texture>,flags:Option<List<String>>,useful:Option<Bool>,
}
record ReviewReport {
    target:String,lightness:f64,pattern:String,scale:f64,width:u32,height:u32,metric:String,seed:Option<f64>,
    settings:Settings,solid:Solid,pairs:List<Pair>,
}
record Review {report:ReviewReport,grid:Grid,cutoffs:List<f64>,}
record EdgeCounts {total:u32,changes:List<u32>,}
// A neighboring pair differs for every cutoff from its lower rank up to,
// but excluding, its higher rank. Accumulate starts and ends in one visit
// so a blue-noise review can rate all 1,023 levels without rescanning the crop.
fn mark(events:Buffer<u32>,a:u32,b:u32)->Buffer<u32> {
    if a==b {return events;}
    let start=if a<b {a} else {b};
    let end=2048+(if a<b {b} else {a});
    let lo=events.at_or(start,0);
    let hi=events.at_or(end,0);
    return events.set(start,lo+1).set(end,hi+1);
}
fn edgeCounts(grid:Grid)->EdgeCounts {
    let total=k.edge_total(f64_from_u32(grid.w),f64_from_u32(grid.h));
    let w=grid.w;
    let count=length(grid.tile);
    let ranks=grid.tile.map(fn(rank)=>rankId(rank));
    let lookup:Buffer<u32>=buffer(ranks);
    var events:Buffer<u32>=buffer_fill(4096,0);
    var i:u32=0;
    for rank in ranks {
        if rem_or(i+1,w,0)!=0 {events=mark(events,rank,lookup.at_or(i+1,0));}
        if i+w<count {events=mark(events,rank,lookup.at_or(i+w,0));}
        i=i+1;
    }
    var different:u32=0;
    var changes:Buffer<u32>=Buffer.empty();
    for id in 0..2048 {
        different=different+events.at_or(id,0)-events.at_or(id+2048,0);
        changes=changes.push(different);
    }
    return EdgeCounts{total:c.index(total),changes:changes.freeze()};
}
fn edges(counts:EdgeCounts,cutoff:f64)->Edges {
    let n=counts.changes.at_or(rankId(cutoff),0);
    return Edges{different:n,total:counts.total,share:k.share(f64_from_u32(n),f64_from_u32(counts.total))};
}
fn reasons(gain:f64,score:f64,s:Settings)->List<String> {
    var out:List<String>=[];
    if gain<=0f64 {out=["no-improvement"];} else {if gain<s.minGain {out=["small-improvement"];}}
    if score>s.textureLimit {out=out.concat(["high-texture"]);}
    return out;
}
fn rating(base:Pair,fit:Fit,solid:Solid,changes:Edges,s:Settings)->Pair {
    let values=k.texture(base.contrast.distance,fit.share,changes.share);
    let texture=Texture{edges:changes,mixRms:values.at_or(0,0f64),edgeRms:values.at_or(1,0f64),score:values.at_or(2,0f64)};
    let gain=solid.error-fit.error;
    let flags=reasons(gain,texture.score,s);
    let mix=Mix{secondPixels:fit.secondPixels,share:fit.share,average:fit.average,error:fit.error};
    return Pair{..base,mix:Some(mix),gain:Some(gain),texture:Some(texture),flags:Some(flags),useful:Some(length(flags)==0)};
}
fn status(locked:Bool,pattern:String,open:Bool,available:Bool)->String {
    if locked {return "reserved-target";}
    if pattern=="none" {return "dither-disabled";}
    if !open {return "outside-lightness";}
    return if available {"reviewed"} else {"no-mixed-coverage"};
}
record Rows {pairs:Buffer<Pair>,cutoffs:Buffer<f64>,index:u32,}
record ReviewScan {
    lab:List<f64>,locked:Bool,solid:Solid,pattern:String,swatches:List<Swatch>,counts:EdgeCounts,
}
fn add(rows:Rows,plan:ReviewScan,pair:p.Pair,options:List<k.Coverage>,s:Settings)->Rows {
    let a=item(plan.swatches,pair.a);
    let b=item(plan.swatches,pair.b);
    let contrast=Contrast{distance:k.delta(a.lab,b.lab),lightness:m.abs(a.lab.at_or(0,0f64)-b.lab.at_or(0,0f64))};
    let state=status(plan.locked,plan.pattern,pair.matchesLightness,length(options)>0);
    let base=Pair{index:rows.index,colors:[a.text,b.text],contrast:contrast,status:state,lightnessRanges:pair.ranges,
        mix:None,gain:None,texture:None,flags:None,useful:None};
    if state!="reviewed" {
        return Rows{pairs:rows.pairs.push(base),cutoffs:rows.cutoffs.push(-1f64),index:rows.index+1};
    }
    let result=bestMix(plan.lab,a,b,options);
    let changes=edges(plan.counts,result.cutoff);
    return Rows{pairs:rows.pairs.push(rating(base,result.fit,plan.solid,changes,s)),
        cutoffs:rows.cutoffs.push(result.cutoff),index:rows.index+1};
}
pub fn reviewDither(d:Definition,s:Settings,ctx:look.Palette)->Result<Review,String> {
    if !is_finite(s.minGain) || s.minGain<0f64 || !is_finite(s.textureLimit) || s.textureLimit<0f64 ||
        !s.share.fold(fn(x)=>x>0f64 && x<1f64,fn(e)=>true) {
        return Err("Use nonnegative review limits and a share strictly between 0 and 1");
    }
    let plan=prepare(d,ctx)?;
    let options=levels(plan,s.share);
    let counts=if length(options)>0 {edgeCounts(plan.grid)} else {EdgeCounts{total:0,changes:[]}};
    let scan=ReviewScan{lab:plan.lab,locked:plan.locked,solid:plan.solid,pattern:plan.pattern,
        swatches:plan.swatches,counts:counts};
    let start=Rows{pairs:Buffer.empty(),cutoffs:Buffer.empty(),index:0};
    let rows=foldl(plan.pairs,start,fn(pair)=>fn(state)=>add(state,scan,pair,options,s));
    let grid=plan.grid;
    let pattern=plan.pattern;
    let seed:Option<f64>=if pattern=="blue-noise" {Some(d.policy.dither.seed)} else {None};
    let report=ReviewReport{target:plan.target,lightness:plan.lightness,pattern:pattern,scale:d.policy.dither.scale,
        width:grid.w,height:grid.h,metric:"oklab-distance",seed:seed,settings:s,solid:plan.solid,pairs:rows.pairs.freeze()};
    return Ok(Review{report:report,grid:grid,cutoffs:rows.cutoffs.freeze()});
}

fn tile(grid:Grid,colors:List<String>,cutoff:f64,size:Option<List<f64>>,wrap:Bool)->chart.Indexed {
    let extent=size.fold(fn(v)=>v,fn(e)=>[1f64,f64_from_u32(grid.h)/f64_from_u32(grid.w)]);
    let slots:List<Option<u32>>=k.slots(grid.tile,cutoff).map(fn(i)=>Some(i));
    return chart.Indexed{width:grid.w,height:grid.h,palette:colors,origin:"top-left",slots:slots,size:extent,wrap:wrap};
}
pub fn indexed(result:ResultFit,size:Option<List<f64>>,wrap:Bool)->chart.Indexed {
    return tile(result.grid,result.report.fit.colors,result.cutoff,size,wrap);
}
pub fn reviewIndexed(result:Review,index:u32,size:Option<List<f64>>,wrap:Bool)->Result<chart.Indexed,String> {
    let cutoff=result.cutoffs.at_or(index, -1f64);
    if cutoff<0f64 {return Err("Choose a reviewed dither pair index");}
    let colors=result.report.pairs.map(fn(pair)=>pair.colors).at_or(index,[]);
    return Ok(tile(result.grid,colors,cutoff,size,wrap));
}
record Preview {width:u32,height:u32,palette:List<String>,slots:List<Option<u32>>,}
fn compare(image:chart.Indexed,refs:List<String>)->Preview {
    let offset=length(refs);
    let width=image.width+offset*(image.width+2);
    let w=image.width;
    let lookup:Buffer<Option<u32>>=buffer(image.slots);
    var slots:Buffer<Option<u32>>=Buffer.empty();
    for y in c.series(image.height) {
        for index in c.series(offset) {
            for x in c.series(w) {slots=slots.push(Some(index));}
            slots=slots.push(None);
            slots=slots.push(None);
        }
        for x in c.series(w) {
            slots=slots.push(lookup.at_or(y*w+x,None).map(fn(slot)=>slot+offset));
        }
    }
    return Preview{width:width,height:image.height,palette:refs.concat(image.palette),slots:slots.freeze()};
}
pub fn preview(result:ResultFit)->Preview {
    return compare(indexed(result,None,false),[result.report.target,result.report.solid.color]);
}
pub fn reviewPreview(result:Review,index:u32)->Result<Preview,String> {
    let image=reviewIndexed(result,index,None,false)?;
    let averages=result.report.pairs.map(fn(pair)=>pair.mix.fold(fn(mix)=>mix.average,fn(e)=>""));
    return Ok(compare(image,[result.report.target,result.report.solid.color,averages.at_or(index,"")]));
}
