module StudioPortfieldText;
import "pixel_bitmap_font.ink" as font;
import "js_number.ink" as n;
import "js_math.ink" as m;

pub fn atlas()->font.Font {return font.atlas();}
record Line {x:f64,y:f64,baseline:f64,positions:List<f64>,}
record Layout {width:f64,height:f64,lines:List<Line>,}
pub fn layout(rows:List<List<f64>>,scale:f64,tracking:f64,leading:f64,align:f64)->Layout {
    let step=8f64*scale+leading;
    let advance=6f64*scale+tracking;
    var width:f64=1f64;
    var runs:Buffer<Line>=Buffer.empty();
    var y:f64=0f64;
    for row in rows {
        var x:f64=0f64;
        var positions:Buffer<f64>=Buffer.empty();
        var first:Bool=true;
        for shift in row {
            if !first {x=x+(advance+shift);}
            first=false;
            positions=positions.push(x);
        }
        let w=if first {0f64} else {x+6f64*scale};
        width=m.max(width,w);
        runs=runs.push(Line{x:w,y:y,baseline:y+7f64*scale,positions:positions.freeze()});
        y=y+step;
    }
    var lines:Buffer<Line>=Buffer.empty();
    for row in runs.freeze() {
        lines=lines.push(Line{..row,x:floor((width-row.x)*align)});
    }
    return Layout{width:width,height:y-leading,lines:lines.freeze()};
}
pub fn pixels(lo:u32,hi:u32)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    let indices=buffer_fill(48,0).freeze().map_indexed(fn(i)=>fn(v)=>i);
    for i in indices {
        let bits=if i<24 {lo} else {hi};
        if word_and(wrapping_shr(bits,rem_or(i,24,0)),1)==1 {out=out.push(i);}
    }
    return out.freeze();
}
