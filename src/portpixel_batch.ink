module StudioPortPixelBatch;
import "portpixel_color.ink" as c;
import "rig.ink" as r;
import "js_math.ink" as m;
import "js_number.ink" as n;

record Selector { channel:f64,gain:f64,bias:f64, }
fn apply(values:List<f64>,i:u32,s:Selector)->f64 {
    return c.channel(values.at_or(i,0f64),values.at_or(i+1,0f64),values.at_or(i+2,0f64),
        values.at_or(i+3,0f64),s.channel,s.gain,s.bias);
}
// One contiguous RGBA chunk per bridge call. All four reads refer to the
// source pixel even for a permutation that exchanges red and alpha.
pub fn channels(values:List<f64>,order:List<Selector>)->List<f64> {
    var result:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    var k:u32=0;
    for v in values {
        if k==0 {
            for s in order { result=result.push(apply(values,i,s)); }
            if length(order)==3 { result=result.push(values.at_or(i+3,0f64)); }
            i=i+4;
        }
        k=if k==3 { 0 } else { k+1 };
    }
    return result.freeze();
}
record RGBA { rgb:r.Point,a:f64, }
pub fn posterize(values:List<f64>,palette:List<RGBA>,alpha:Bool)->List<f64> {
    var result:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    var k:u32=0;
    for v in values {
        if k==0 {
            let source=r.point(v,values.at_or(i+1,0f64),values.at_or(i+2,0f64));
            let opacity=values.at_or(i+3,0f64);
            var closest:RGBA=RGBA{rgb:source,a:opacity};
            var best:f64=m.infinity();
            for color in palette {
                if best>0f64 {
                    let d=c.error(source,if alpha { opacity } else { 255f64 },color.rgb);
                    if d<best { best=d; closest=color; }
                }
            }
            result=result.push(n.round(closest.rgb.x));
            result=result.push(n.round(closest.rgb.y));
            result=result.push(n.round(closest.rgb.z));
            result=result.push(if alpha { n.round(closest.a) } else { opacity });
            i=i+4;
        }
        k=if k==3 { 0 } else { k+1 };
    }
    return result.freeze();
}
