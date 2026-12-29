module Studio.TypeFontTests;
import "../src/porttype_core.ink" as t;
import "../src/porttype_font.ink" as sf;
import "../src/js_math.ink" as m;

// Rebuild ee23e527 tests/typography.test.js sfnt() in Ink. No installed
// fonts or binary fixture files are needed. Negative words use two's complement.
record Entry {name:String,data:List<u32>,}
fn zeros(n:u32)->List<u32> {let zero:u32=0;return buffer_fill(n,zero).freeze();}
fn words(values:List<u32>)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    for v in values {out=out.push(word_and(wrapping_shr(v,8),255)).push(word_and(v,255));}
    return out.freeze();
}
fn longs(values:List<u32>)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    for v in values {out=out.push(wrapping_shr(v,16)).push(word_and(v,65535));}
    return words(out.freeze());
}
fn tag(name:String)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    for i in 0..4 {out=out.push(string_byte_at(name,i).fold(fn(v)=>v,fn(e)=>0));}
    return out.freeze();
}
fn table(name:String,data:List<u32>)->Entry {return Entry{name:name,data:data};}
fn assemble(tables:List<Entry>)->List<u32> {
    let count=length(tables);
    var header:List<u32>=words([1,0,count,0,0,0]);
    var body:List<u32>=[];
    for item in tables {
        let pos=12+16*count+length(body);
        header=header.concat(tag(item.name)).concat(longs([0,pos,length(item.data)]));
        body=body.concat(item.data);
    }
    return header.concat(body);
}
fn replace(data:List<u32>,at:u32,values:List<u32>)->List<u32> {
    return data.take(at).concat(values).concat(data.drop(at+length(values)));
}
fn mapping(format:u32)->List<u32> {
    if format==12 {
        let groups=longs([65,65,1,86,86,2,233,233,3,0x1f600,0x1f600,3]);
        return words([0,1,3,10,0,12,12,0]).concat(longs([64,0,4])).concat(groups);
    }
    let codes=words([65,86,233,65535]);
    let deltas=words([65472,65452,65306,1,0,0,0,0]);
    return words([0,1,3,1,0,12,4,48,0,8,0,0,0]).concat(codes).concat([0,0]).concat(codes).concat(deltas);
}
fn pairs(kind:u32)->List<u32> {
    if kind==1 {return words([1,18,4,0,1,12,1,2,65446,1,1,1]);}
    return words([2,24,4,0,30,38,2,2,0,0,0,65426,1,1,1,1,1,1,1,1,2,1,1]);
}
fn gpos(kind:u32,flags:u32,sub:List<u32>)->List<u32> {
    let prefix=words([1,0,0,10,24,1]).concat(tag("kern"));
    return prefix.concat(words([8,0,1,0,1,4,kind,flags,1,8])).concat(sub);
}
fn triangle()->List<u32> {
    return words([1,0,0,0,0,2,0]).concat([1,1,1]).concat(words([0,600,65236,0,0,700]));
}
fn curved()->List<u32> {
    return words([1,0,0,0,0,3,0,0,0,0,300,300,65236,350,350,65186,65186]);
}
fn composite()->List<u32> {return words([65535,0,0,0,0,3,2,80,120]);}
fn legacy()->List<u32> {return words([0,1,0,20,1,1,0,0,0,1,2,65461]);}
fn baseTables(format:u32,a:List<u32>,b:List<u32>,c:List<u32>)->List<Entry> {
    let head=zeros(18).concat(words([1000])).concat(zeros(30)).concat(words([1,0]));
    let hhea=words([0,0,800,65336]).concat(zeros(26)).concat(words([4]));
    let glyf=a.concat(b).concat(c);
    let loca=longs([0,0,length(a),length(a)+length(b),length(glyf)]);
    return [table("head",head),table("hhea",hhea),table("maxp",words([0,0,4])),
        table("hmtx",words([500,0,650,0,700,0,720,0])),table("loca",loca),table("glyf",glyf),
        table("cmap",mapping(format)),table("kern",legacy())];
}
fn tables(format:u32)->List<Entry> {return baseTables(format,triangle(),curved(),composite());}
fn sfnt(format:u32,kind:u32)->List<u32> {
    let data=tables(format);
    if kind==0 {return assemble(data);}
    return assemble(data.concat([table("GPOS",gpos(2,0,pairs(kind)))]));
}
fn font(data:List<u32>)->t.Font {return t.trueType(data).fold(fn(v)=>v,fn(e)=>t.bitmap());}
fn read(f:t.Font,ch:String)->t.Glyph {return t.glyph(f,ch).fold(fn(v)=>v,fn(e)=>t.letter("",0f64,[]));}
fn outline(f:t.Font,ch:String)->List<t.XY> {
    return t.outline(f,ch,None).fold(fn(loops)=>loops.at_or(0,[]),fn(e)=>[]);
}
fn translated(a:List<t.XY>,b:List<t.XY>)->Bool {
    var ok:Bool=length(a)>3 && length(a)==length(b);
    var i:u32=0;
    for p in a {
        let q=b.at_or(i,t.xy(0f64,0f64));
        ok=ok && m.abs(q.x-p.x-80f64)<1e-8f64 && m.abs(q.y-p.y-120f64)<1e-8f64;
        i=i+1;
    }
    return ok;
}
fn cmap(format:u32)->Bool {
    let data=sfnt(format,0);
    let f=font(data);
    let a=read(f,"A");
    let b=read(f,"V");
    let c=read(f,"é");
    let view=zeros(7).concat(data).concat(zeros(13)).drop(7).take(length(data));
    return f.metrics.unitsPerEm==1000f64 && f.metrics.ascender==800f64 && f.metrics.descender== -200f64 &&
        a.numericId==Some(1f64) && b.numericId==Some(2f64) && c.numericId==Some(3f64) &&
        a.advance==650f64 && b.advance==700f64 && c.advance==720f64 && read(font(view),"A")==a &&
        a.commands==[t.move(0f64,0f64),t.line(600f64,0f64),t.line(300f64,700f64),t.line(0f64,0f64),t.close()] &&
        b.commands.map(fn(cmd)=>cmd.kind)==[0,2,2,2,2,4] && translated(outline(f,"V"),outline(f,"é")) &&
        t.kerning(f,"A","V")==Ok(-75f64) && t.kerning(f,"V","A")==Ok(0f64);
}
fn test_unicode_cmap_and_composites()->Bool {
    let f=font(sfnt(12,0));
    let bmp=font(sfnt(4,0));
    return cmap(4) && cmap(12) && read(f,"😀").numericId==Some(3f64) &&
        read(f,"😀").commands==read(f,"é").commands && !t.has(bmp,"😀") && read(bmp,"😀").id==".notdef" &&
        !t.has(f,"?") && read(f,"?").advance==600f64;
}
fn test_gpos_and_layout_precedence()->Bool {
    let data=sfnt(12,2);
    let f=t.trueTypeWith(data,"test.ttf",[t.pair("A","V",-42f64)]).fold(fn(v)=>v,fn(e)=>t.bitmap());
    let opts=t.LayoutOptions{..t.layoutDefaults(),size:2f64};
    let run=t.layout("AV",font(sfnt(12,0)),opts);
    let width=run.fold(fn(v)=>v.width,fn(e)=>0f64);
    return t.kerning(font(sfnt(12,1)),"A","V")==Ok(-90f64) && t.kerning(font(data),"A","V")==Ok(-110f64) &&
        t.kerning(f,"A","V")==Ok(-42f64) && f.metrics.name=="test.ttf" && m.abs(width-2.55f64)<1e-12f64;
}
fn test_reject_invalid_sfnt()->Bool {
    let data=sfnt(12,0);
    let otf=replace(data,0,tag("OTTO"));
    let bad=replace(data,20,longs([0xffffffff]));
    let duplicate=replace(data,28,tag("head"));
    return t.trueType(otf)==Err("expected an uncompressed glyf-based .ttf") &&
        t.trueType(bad)==Err("truncated or invalid table offset") && t.trueType(duplicate)==Err("duplicate table") &&
        t.trueType([])==Err("truncated or invalid table offset") && t.trueType(data.take(4))==Err("truncated or invalid table offset") &&
        t.trueType(data.take(12))==Err("truncated or invalid table offset") &&
        t.trueType(data.take(100))==Err("truncated or invalid table offset") &&
        t.trueType(data.take(length(data)-2))==Err("truncated or invalid table offset") &&
        t.trueType(words([1,0,257]))==Err("table budget exceeded") && t.trueType([300])==Err("expected font bytes");
}
fn test_lazy_decoder_errors()->Bool {
    let cycle=replace(composite(),12,words([3]));
    let recursive=font(assemble(baseTables(12,triangle(),curved(),cycle)));
    let bad=replace(triangle(),14,[9,3]);
    let flags=font(assemble(baseTables(12,bad,curved(),composite())));
    let cut=font(assemble(baseTables(12,triangle().take(28),curved(),composite())));
    return t.glyph(recursive,"é")==Err("invalid or recursive composite glyph") && read(recursive,"A").advance==650f64 &&
        t.layout("Aé",recursive,t.layoutDefaults())==Err("invalid or recursive composite glyph") &&
        t.glyph(flags,"A")==Err("invalid repeated flags") && t.glyph(cut,"A")==Err("truncated or invalid table offset");
}

fn withTable(entries:List<Entry>,name:String,data:List<u32>)->List<Entry> {
    return entries.map(fn(e)=>if e.name==name {table(name,data)} else {e});
}
fn named(entries:List<Entry>,name:String)->List<u32> {
    return entries.filter(fn(e)=>e.name==name).map(fn(e)=>e.data).at_or(0,[]);
}
fn test_short_loca_and_repeated_advances()->Bool {
    let data=baseTables(12,triangle().concat([0]),curved(),composite());
    let head=replace(named(data,"head"),50,words([0]));
    let hhea=replace(named(data,"hhea"),34,words([2]));
    let metrics=withTable(withTable(data,"head",head),"hhea",hhea);
    let short=withTable(withTable(metrics,"hmtx",words([500,0,650,0,0,0])),"loca",words([0,0,15,32,41]));
    let f=font(assemble(short));
    let bad=assemble(withTable(short,"loca",words([0,0,15,14,41])));
    return read(f,"A").advance==650f64 && read(f,"V").advance==650f64 && read(f,"é").advance==650f64 &&
        translated(outline(f,"V"),outline(f,"é")) && t.trueType(bad)==Err("invalid loca range") &&
        t.trueType(assemble(withTable(short,"hmtx",zeros(11))))==Err("truncated or invalid table offset");
}
fn variant(a:List<u32>,c:List<u32>)->t.Font {return font(assemble(baseTables(12,a,curved(),c)));}
fn test_short_coordinate_deltas_and_repeated_flags()->Bool {
    let head=words([1,0,0,0,0,2,0]);
    let compact=variant(head.concat([49,51,39,100,100,100]),composite());
    let repeated=variant(head.concat([57,2]),composite());
    let end=variant(words([2,0,0,0,0,2,1,0]),composite());
    let expected=[t.move(0f64,0f64),t.line(100f64,0f64),t.line(0f64,100f64),t.line(0f64,0f64),t.close()];
    return read(compact,"A").commands==expected && length(read(repeated,"A").commands)==5 &&
        t.outline(repeated,"A",None)==Ok([]) && t.glyph(end,"A")==Err("invalid contour endpoints");
}
fn test_composite_scaling_metrics_and_attachment()->Bool {
    let header=words([65535,0,0,0,0]);
    // USE_MY_METRICS, SCALED_COMPONENT_OFFSET, ROUND_XY_TO_GRID, 0.5 scale.
    let scaled=variant(triangle(),header.concat(words([2575,1,3,65533,8192])));
    let a=read(scaled,"é");
    let anchored=header.concat(words([35,1,0,0,1,1,1,0]));
    let twice=read(variant(triangle(),anchored),"é");
    let invalid=variant(triangle(),replace(anchored,22,words([3])));
    return a.advance==650f64 && a.commands.take(3)==[t.move(2f64,-1f64),t.line(302f64,-1f64),t.line(152f64,349f64)] &&
        length(twice.commands)==10 && twice.commands.at_or(5,t.close())==t.move(600f64,0f64) &&
        t.glyph(invalid,"é")==Err("invalid composite point attachment");
}
fn test_gpos_extensions_and_mark_filter()->Bool {
    let data=tables(12);
    let ext=table("GPOS",gpos(9,0,words([1,2,0,8]).concat(pairs(1))));
    let flags=table("GPOS",gpos(2,8,pairs(2)));
    let mark=table("GDEF",words([1,0,6,1,1,2,0,3]));
    let plain=table("GDEF",words([1,0,6,1,1,2,0,1]));
    let skip=font(assemble(data.concat([flags,mark])));
    let keep=font(assemble(data.concat([flags,plain])));
    return t.kerning(font(assemble(data.concat([ext]))),"A","V")==Ok(-90f64) && t.kerning(skip,"A","V")==Ok(-75f64) &&
        t.kerning(keep,"A","V")==Ok(-110f64) && t.kerning(font(assemble(data.concat([flags]))),"A","V")==Ok(-75f64);
}
fn test_gpos_zero_and_legacy_add_replace()->Bool {
    let data=tables(12);
    let zero=table("GPOS",gpos(2,0,replace(pairs(1),16,words([0]))));
    let first=legacy().drop(4);
    let second=replace(first,18,words([13]));
    let two=words([0,2]).concat(first);
    let add=font(assemble(withTable(data,"kern",two.concat(second))));
    let set=font(assemble(withTable(data,"kern",two.concat(replace(second,4,words([9]))))));
    return t.kerning(font(assemble(data.concat([zero]))),"A","V")==Ok(0f64) &&
        t.kerning(add,"A","V")==Ok(-62f64) && t.kerning(set,"A","V")==Ok(13f64);
}
fn test_invalid_positioning()->Bool {
    let data=tables(12);
    let block=gpos(2,0,pairs(1));
    let lookup=table("GPOS",replace(block,22,words([1])));
    let value=table("GPOS",replace(block,40,words([256])));
    let index=table("GPOS",replace(gpos(2,0,pairs(2)),48,words([1])));
    let cut=table("GPOS",replace(block,48,words([30,9])));
    let malformed=font(assemble(data.concat([value])));
    return t.trueType(assemble(data.concat([lookup])))==Err("invalid GPOS lookup index") &&
        t.kerning(malformed,"A","V")==Err("invalid GPOS value format") &&
        t.layout("AV",malformed,t.layoutDefaults())==Err("invalid GPOS value format") &&
        t.kerning(font(assemble(data.concat([index]))),"A","V")==Err("invalid GPOS class index") &&
        t.kerning(font(assemble(data.concat([cut]))),"A","V")==Err("truncated or invalid table offset");
}

fn test_sfnt_mapping_limits_and_missing_tables()->Bool {
    let rows=tables(12);
    let map=mapping(12);
    let many=font(assemble(withTable(rows,"cmap",replace(map,24,longs([1000002])))));
    let unsupported=assemble(withTable(rows,"cmap",replace(map,12,words([6]))));
    let segments=font(assemble(withTable(rows,"cmap",replace(mapping(4),18,words([7])))));
    let bare=assemble(rows.take(5));
    return sf.read(bare)==Err("missing glyf table") && sf.read(unsupported)==Err("needs Unicode cmap format 4 or 12") &&
        t.glyph(many,"A")==Err("cmap group budget exceeded") && t.glyph(segments,"A")==Err("invalid cmap segments");
}
fn test_composite_and_contour_limits()->Bool {
    let header=words([65535,0,0,0,0]);
    var parts:List<u32>=header;
    for unused in 0..256 {parts=parts.concat(words([35,1,0,0]));}
    let oversized=variant(triangle(),parts.concat(words([3,1,0,0])));
    let contours=variant(words([4097]),composite());
    let badKind=variant(words([65534]),composite());
    let missing=variant(triangle(),header.concat(words([3,4,0,0])));
    return t.glyph(oversized,"é")==Err("composite component budget exceeded") &&
        t.glyph(contours,"A")==Err("contour budget exceeded") &&
        t.glyph(badKind,"A")==Err("invalid composite contour count") &&
        t.glyph(missing,"é")==Err("invalid or recursive composite glyph");
}
