module StudioPortPixelRows;
import "js_number.ink" as n;
import "js_math.ink" as m;
import "portpixel_filter.ink" as f;

record Edit { mode:String,start:u32,count:u32,source:f64, }
fn span(e:Edit,h:u32)->u32 { return if e.start+e.count>h { h-e.start } else { e.count }; }
pub fn addresses(edits:List<Edit>,height:u32)->List<f64> {
    var skipped:Buffer<u32>=buffer_fill(height,0);
    for e in edits {
        if e.mode=="skip" && e.start<height { skipped=skipped.fill_range(e.start,span(e,height),1); }
    }
    var output:Buffer<f64>=buffer_fill(height,-1f64);
    var row:u32=0;
    var dest:u32=0;
    for skip in skipped.freeze() {
        if skip==0 { output=output.set(dest,f64_from_u32(row)); dest=dest+1; }
        row=row+1;
    }
    for e in edits {
        if e.mode!="skip" && e.start<height {
            let src=if e.source<0f64 { m.max(0f64,f64_from_u32(e.start)-1f64) } else { e.source };
            let value=if e.mode=="repeat" && src<f64_from_u32(height) { src } else { -1f64 };
            output=output.fill_range(e.start,span(e,height),value);
        }
    }
    return output.freeze();
}
fn unit(x:f64)->f64 { return m.max(0f64,m.min(1f64,x)); }
fn byte(x:f64)->u32 { return n.uint32(n.round(m.max(0f64,m.min(255f64,x)))); }
fn single(v:f64)->f64 { return f64_from_f32(f32_from_f64(v)); }
pub fn gaussian(radius:f64,sigma:f64)->List<f64> {
    return f.weights(radius,false,if sigma<0f64 { m.max(0.5f64,radius/2f64) } else { sigma });
}
pub fn coverage(samples:List<f64>,pixels:List<f64>,channels:u32,threshold:f64,alpha:Bool)->List<f64> {
    let mask=!alpha && (channels==2 || channels==4);
    return samples.map_indexed(fn(i)=>fn(v)=>if v>=threshold {
        single(unit(v/255f64)*(if mask { unit(pixels.at_or((i+1)*channels-1,0f64)/255f64) } else { 1f64 }))
    } else { 0f64 });
}
fn blur(data:List<f64>,weights:List<f64>,radius:u32,i:u32)->f64 {
    var index:u32=i;
    var sum:f64=0f64;
    for w in weights {
        if index>=radius { sum=sum+data.at_or(index-radius,0f64)*w; }
        index=index+1;
    }
    return single(sum);
}
pub fn convolve(data:List<f64>,weights:List<f64>,radius:u32)->List<f64> {
    if radius==0 { return data; }
    return data.map_indexed(fn(i)=>fn(v)=>blur(data,weights,radius,i));
}
record Layer { colors:List<u32>,mask:List<u32>, }
pub fn tint(field:List<f64>,color:List<u32>,strength:f64)->Layer {
    var colors:Buffer<u32>=Buffer.empty();
    var mask:Buffer<u32>=Buffer.empty();
    for value in field {
        let a=byte(single(unit(value*strength))*f64_from_u32(color.at_or(3,255)));
        colors=colors.push(if a>0 { color.at_or(0,0) } else { 0 });
        colors=colors.push(if a>0 { color.at_or(1,0) } else { 0 });
        colors=colors.push(if a>0 { color.at_or(2,0) } else { 0 }).push(a);
        mask=mask.push(byte(value*strength*255f64));
    }
    return Layer{colors:colors.freeze(),mask:mask.freeze()};
}
