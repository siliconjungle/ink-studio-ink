module StudioMusicWav;

pub fn budget(bytes:f64)->Bool {return bytes<=256065536f64;}
pub fn container(length:f64,size:f64)->f64 {return if size<4f64 || size+8f64>length {0f64} else {size+8f64};}
record Chunk {start:f64,next:f64,kind:u32,}
pub fn advance(at:f64,size:f64,tag:String,metadata:Bool)->Chunk {
    let start=at+8f64;
    let code:u32=if tag=="fmt " {1} else {if tag=="data" {2} else {if metadata && tag=="bext" {3} else {0}}};
    return Chunk{start:start,next:start+size+(size-floor(size/2f64)*2f64),kind:code};
}
record Format {valid:Bool,stride:f64,scale:f64,bias:f64,floating:Bool,align:f64,byteRate:f64,}
pub fn format(kind:f64,bits:f64,rate:f64,channels:f64)->Format {
    let floating=kind==3f64;
    let pcm=kind==1f64 && (bits==8f64 || bits==16f64 || bits==24f64 || bits==32f64);
    let valid=channels>=1f64 && channels<=64f64 && rate>=1f64 && rate<=768000f64 &&
        (pcm || (floating && (bits==32f64 || bits==64f64)));
    let stride=bits/8f64;
    let scale=if floating {1f64} else {if bits==8f64 {128f64} else {
        if bits==16f64 {32768f64} else {if bits==24f64 {8388608f64} else {2147483648f64}}}};
    return Format{valid:valid,stride:stride,scale:scale,bias:if bits==8f64 {128f64} else {0f64},
        floating:floating,align:stride*channels,byteRate:rate*(stride*channels)};
}
pub fn length_ok(length:f64,align:f64)->Bool {return length>=0f64 && length/align==floor(length/align);}
pub fn sample_count(lengths:List<f64>,align:f64,stride:f64)->f64 {
    var total:f64=0f64;
    var ok:Bool=true;
    for n in lengths {
        total=total+n/stride;
        ok=ok && length_ok(n,align) && total<=32000000f64;
    }
    return if ok {total} else {-1f64};
}
record Field {offset:f64,width:u32,value:f64,}
fn u16(offset:f64,value:f64)->Field {return Field{offset:offset,width:2,value:value};}
fn u32le(offset:f64,value:f64)->Field {return Field{offset:offset,width:4,value:value};}
record Header {length:f64,start:f64,extension:f64,fields:List<Field>,}
pub fn header(kind:f64,bits:f64,rate:f64,channels:f64,size:f64,extension:f64)->Header {
    let f=format(kind,bits,rate,channels);
    let multi=channels>2f64;
    let fmt=if multi {40f64} else {if f.floating {18f64} else {16f64}};
    let data=size*f.stride;
    let start=28f64+fmt+(if f.floating {12f64} else {0f64})+extension;
    let n=start+data+(data-floor(data/2f64)*2f64);
    var out:Buffer<Field>=Buffer.empty();
    out=out.push(u32le(0f64,1179011410f64)).push(u32le(4f64,n-8f64));
    out=out.push(u32le(8f64,1163280727f64)).push(u32le(12f64,544501094f64)).push(u32le(16f64,fmt));
    out=out.push(u16(20f64,if multi {65534f64} else {kind})).push(u16(22f64,channels));
    out=out.push(u32le(24f64,rate)).push(u32le(28f64,f.byteRate)).push(u16(32f64,f.align)).push(u16(34f64,bits));
    if multi {
        out=out.push(u16(36f64,22f64)).push(u16(38f64,bits)).push(u32le(44f64,kind));
        out=out.push(u32le(48f64,1048576f64)).push(u32le(52f64,2852126848f64)).push(u32le(56f64,1905997824f64));
    }
    if f.floating {
        out=out.push(u32le(start-20f64,1952670054f64)).push(u32le(start-16f64,4f64)).push(u32le(start-12f64,size/channels));
    }
    out=out.push(u32le(start-8f64,1635017060f64)).push(u32le(start-4f64,data));
    return Header{length:n,start:start,extension:start-8f64-extension,fields:out.freeze()};
}
fn quantize(x:f64,scale:f64,bias:f64)->f64 {
    let value=x*scale;
    let lo=floor(value);
    let rounded=if value-lo<0.5f64 {lo} else {lo+1f64};
    return bias+(if rounded>=scale {scale-1f64} else {rounded});
}
record Block {valid:Bool,values:List<f64>,}
pub fn encode(samples:List<f64>,f:Format)->Block {
    var out:Buffer<f64>=Buffer.empty();
    var ok:Bool=true;
    for x in samples {
        ok=ok && x>=(-1f64) && x<=1f64;
        out=out.push(if f.floating {x} else {quantize(x,f.scale,f.bias)});
    }
    return Block{valid:ok,values:out.freeze()};
}
pub fn decode(samples:List<f64>,f:Format,preserve:Bool)->Block {
    var out:Buffer<f64>=Buffer.empty();
    var ok:Bool=true;
    for raw in samples {
        let x=if f.floating {raw} else {(raw-f.bias)/f.scale};
        ok=ok && is_finite(x);
        out=out.push(if preserve && f.floating {x} else {if x<(-1f64) {-1f64} else {if x>1f64 {1f64} else {x}}});
    }
    return Block{valid:ok,values:out.freeze()};
}

record Broadcast {length:f64,size:f64,mode:String,}
pub fn broadcast(channels:f64,history:f64)->Broadcast {
    let size=602f64+history;
    let mode=if channels==1f64 {"mono"} else {if channels==2f64 {"stereo"} else {"multichannel"}};
    return Broadcast{length:8f64+size+(size-floor(size/2f64)*2f64),size:size,mode:mode};
}
