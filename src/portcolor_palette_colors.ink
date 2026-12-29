module Studio.PaletteColors;
import "portcolor_core.ink" as core;

// Authoring works in normalized sRGB. Only quantize when crossing a byte
// palette boundary. Keeping the input triples intact matters for OKLab paths.
pub fn valid(rgb:List<f64>)->Bool {
    return length(rgb)==3 && core.unit(rgb.at_or(0,0f64)) &&
        core.unit(rgb.at_or(1,0f64)) && core.unit(rgb.at_or(2,0f64));
}
pub fn checked(colors:List<List<f64>>)->Bool {
    return foldl(colors,true,fn(color)=>fn(ok)=>ok && valid(color));
}
pub fn index(x:f64)->u32 {return u32_from_f64(x).fold(fn(i)=>i,fn(n)=>0);}
pub fn rgb(word:u32)->List<f64> {return core.unpack(word);}
pub fn palette(words:List<u32>)->List<List<f64>> {return words.map(fn(w)=>rgb(w));}
pub fn packed(color:List<f64>)->u32 {
    return index(core.pack(color.at_or(0,0f64),color.at_or(1,0f64),color.at_or(2,0f64)));
}
pub fn bytes(color:List<f64>)->List<f64> {return rgb(packed(color));}
pub fn lab(color:List<f64>)->List<f64> {
    return core.lab(core.linear(color.at_or(0,0f64)),core.linear(color.at_or(1,0f64)),core.linear(color.at_or(2,0f64)));
}
pub fn gamut(value:List<f64>)->List<f64> {
    return core.gamut(value.at_or(0,0f64),value.at_or(1,0f64),value.at_or(2,0f64));
}
pub fn hex(word:u32)->String {
    var out:String="#";
    for i in 0..6 {
        let n=wrapping_shr(word,4*(5-i))&15;
        let digit=string_slice("0123456789abcdef",n,n+1).fold(fn(s)=>s,fn(e)=>"");
        out=string_concat(out,digit);
    }
    return out;
}
pub fn text(color:List<f64>)->String {return hex(packed(color));}
fn digit(x:u32)->u32 {
    if x>=48 && x<=57 {return x-48;}
    if x>=65 && x<=70 {return x-55;}
    if x>=97 && x<=102 {return x-87;}
    return 16;
}
pub fn parse(s:String)->Result<List<f64>,String> {
    if string_byte_len(s)!=7 || string_byte_at(s,0)!=Some(35) {return Err("Expected #rrggbb");}
    var ok:Bool=true;
    var word:u32=0;
    for i in 1..7 {
        let value=digit(string_byte_at(s,i).fold(fn(c)=>c,fn(n)=>0));
        ok=ok && value<16;
        word=word*16+value;
    }
    if !ok {return Err("Expected #rrggbb");}
    return Ok(rgb(word));
}
pub fn parsePalette(values:List<String>)->Result<List<List<f64>>,String> {
    let colors=values.map(fn(s)=>parse(s).fold(fn(row)=>row,fn(e)=>[]));
    if !checked(colors) {return Err("Expected #rrggbb");}
    return Ok(colors);
}

pub fn series(count:u32)->List<u32> {
    return buffer_fill(count,0).freeze().map_indexed(fn(i)=>fn(n)=>i);
}
pub fn increasing(at:List<f64>,count:u32)->Bool {
    if length(at)!=count {return false;}
    var prior:f64= -1f64;
    var valid:Bool=true;
    for x in at {valid=valid && core.unit(x) && x>prior;prior=x;}
    return valid;
}
// Stable argsort for nonnegative measurements. Keep every mantissa bit,
// even for pairs separated by less than the precision of the RGB8 chart.
pub fn order(values:List<f64>)->List<u32> {
    let keys=values.map(fn(n)=>f64_bits(if n==0f64 {0f64} else {n}));
    let sorted=keys.sort();
    let count=length(keys);
    var starts:Map<u64,u32>=Map.empty();
    var at:u32=0;
    for key in sorted {
        if starts.get_or(key,count)==count {starts=starts.set(key,at);}
        at=at+1;
    }
    var ids:Buffer<u32>=buffer_fill(count,0);
    var i:u32=0;
    for key in keys {
        let dest=starts.get_or(key,0);
        ids=ids.set(dest,i);
        starts=starts.set(key,dest+1);
        i=i+1;
    }
    return ids.freeze();
}
