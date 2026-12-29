module StudioFont;
import "js_number.ink" as n;
import "js_math.ink" as m;

record Vertex {x:f64,y:f64,on:Bool,}
record Transform {xx:f64,xy:f64,yx:f64,yy:f64,}
record Delta {x:f64,y:f64,}
record Segment {kind:u32,x:f64,y:f64,u:f64,v:f64,}
record Coords {next:u32,values:List<f64>,}
record Simple {valid:Bool,points:List<Vertex>,}
fn byte(data:List<u32>,p:u32)->f64 {return f64_from_u32(data.at_or(p,0));}
fn signed(data:List<u32>,p:u32)->f64 {
    let x=byte(data,p)*256f64+byte(data,p+1);
    return if x>=32768f64 {x-65536f64} else {x};
}
fn axis(flags:List<u32>,data:List<u32>,start:u32,short:u32,same:u32)->Coords {
    var values:Buffer<f64>=Buffer.empty();
    var at:u32=start;
    var value:f64=0f64;
    for flag in flags {
        if word_and(flag,short)!=0 {
            let d=byte(data,at);
            value=value+(if word_and(flag,same)!=0 {d} else {-d});
            at=at+1;
        } else {
            if word_and(flag,same)==0 {
                value=value+signed(data,at);
                at=at+2;
            }
        }
        values=values.push(value);
    }
    return Coords{next:at,values:values.freeze()};
}
pub fn decode(flags:List<u32>,data:List<u32>)->Simple {
    let xs=axis(flags,data,0,2,16);
    let ys=axis(flags,data,xs.next,4,32);
    let points=flags.map_indexed(fn(i)=>fn(f)=>Vertex{x:xs.values.at_or(i,0f64),y:ys.values.at_or(i,0f64),on:word_and(f,1)!=0});
    return Simple{valid:ys.next<=length(data),points:points};
}
fn affine(q:Vertex,t:Transform)->Vertex {
    return Vertex{x:t.xx*q.x+t.xy*q.y,y:t.yx*q.x+t.yy*q.y,on:q.on};
}
pub fn composite(points:List<Vertex>,t:Transform,flags:u32,a:f64,b:f64,parent:Vertex)->List<Vertex> {
    let scaled=points.map(fn(q)=>affine(q,t));
    let byPosition=word_and(flags,2)!=0;
    let target=scaled.at_or(n.uint32(b),parent);
    let offset=Vertex{x:a,y:b,on:false};
    let p=if word_and(flags,2048)!=0 {affine(offset,t)} else {offset};
    let delta=if !byPosition {Delta{x:parent.x-target.x,y:parent.y-target.y}} else {
        if word_and(flags,4)!=0 {Delta{x:n.round(p.x),y:n.round(p.y)}} else {Delta{x:p.x,y:p.y}}
    };
    return scaled.map(fn(q)=>Vertex{x:q.x+delta.x,y:q.y+delta.y,on:q.on});
}
fn implied(raw:List<Vertex>)->List<Vertex> {
    var points:Buffer<Vertex>=Buffer.empty();
    var i:u32=0;
    for a in raw {
        let b=raw.at_or(rem_or(i+1,length(raw),0),a);
        points=points.push(a);
        if !a.on && !b.on {points=points.push(Vertex{x:(a.x+b.x)/2f64,y:(a.y+b.y)/2f64,on:true});}
        i=i+1;
    }
    return points.freeze();
}
pub fn contour(raw:List<Vertex>)->List<Segment> {
    let points=implied(raw);
    let size=length(points);
    var first:u32=0;
    var found:Bool=false;
    for p in points {
        if p.on {found=true;}
        if !found {first=first+1;}
    }
    var result:Buffer<Segment>=Buffer.empty();
    var i:u32=first+1;
    var skip:Bool=false;
    for unused in points {
        let q=points.at_or(rem_or(i,size,0),unused);
        let end=points.at_or(rem_or(i+1,size,0),q);
        if !skip {
            let kind:u32=if q.on {1} else {2};
            result=result.push(Segment{kind:kind,x:q.x,y:q.y,u:end.x,v:end.y});
        }
        skip=!skip && !q.on;
        i=i+1;
    }
    return result.freeze();
}
pub fn advanceOffset(id:f64,metrics:f64)->f64 {return m.min(id,metrics-1f64)*4f64;}
pub fn format4(code:f64,delta:f64,relative:Bool,total:f64)->f64 {
    let id=if relative && code==0f64 {0f64} else {n.bit_and(code+delta,65535f64)};
    return if id<total {id} else {0f64};
}
pub fn format12(code:f64,start:f64,base:f64,total:f64)->f64 {
    let id=base+code-start;
    return if id<total {id} else {0f64};
}
pub fn pair(left:f64,right:f64)->f64 {return left*65536f64+right;}
pub fn gpos(base:f64,a:f64,b:f64,width:f64,f1:u32,f2:u32)->f64 {
    var size:f64=0f64;
    for i in 0..8 {
        let bit:u32=wrapping_shl(1,i);
        if word_and(f1,bit)!=0 {size=size+2f64;}
        if word_and(f2,bit)!=0 {size=size+2f64;}
    }
    return base+16f64+(a*width+b)*size;
}
pub fn validFont(units:f64,ascender:f64,descender:f64)->Bool {
    return units>=1f64 && units<=1e6f64 && m.abs(ascender)<=1e9f64 && m.abs(descender)<=1e9f64 && ascender>descender;
}
pub fn commands(kinds:List<u32>)->u32 {
    var open:Bool=false;
    var error:u32=0;
    for k in kinds {
        if error==0 {
            if k>4 {error=1;}
            else {
                if k==0 {
                    if open {error=2;}
                    open=true;
                } else {
                    if !open {error=3;}
                    if k==4 {open=false;}
                }
            }
        }
    }
    if error!=0 {return error;}
    return if open {2} else {0};
}

pub fn fallback(advance:f64,commands:List<List<f64>>)->List<List<f64>> {
    let rows=commands.map(fn(row)=>row.map(fn(v)=>v*100f64));
    var result:Buffer<List<f64>>=Buffer.empty();
    result=result.push([advance*110f64]);
    for row in rows {result=result.push(row);}
    return result.freeze();
}

// SFNT integers are big endian. Keep offsets in bytes to handle unaligned tables.
fn u16(data:List<u32>,at:u32)->u32 {return data.at_or(at,0)*256+data.at_or(at+1,0);}
fn u32be(data:List<u32>,at:u32)->f64 {
    return f64_from_u32(u16(data,at))*65536f64+f64_from_u32(u16(data,at+2));
}
record Locations {error:u32,values:List<f64>,}
pub fn locations(data:List<u32>,count:u32,wide:Bool,limit:f64)->Locations {
    var values:Buffer<f64>=Buffer.empty();
    var previous:f64=0f64;
    var offset:u32=0;
    var error:u32=0;
    let stride:u32=if wide {4} else {2};
    for unused in buffer_fill(count+1,0).freeze() {
        let x=if wide {u32be(data,offset)} else {f64_from_u32(u16(data,offset))*2f64};
        offset=offset+stride;
        if error==0 {
            if offset>length(data) {error=1;}
            else {if x<previous || x>limit {error=2;}}
        }
        values=values.push(x);
        previous=x;
    }
    return Locations{error:error,values:values.freeze()};
}
pub fn cmap4(data:List<u32>,code:f64,total:f64)->f64 {
    if code>65535f64 {return 0f64;}
    if length(data)<8 {return -1f64;}
    let bytes=u16(data,6);
    if bytes==0 || word_and(bytes,1)!=0 {return -2f64;}
    if length(data)<16+bytes*4 {return -1f64;}
    var id:f64=0f64;
    var found:Bool=false;
    var offset:u32=0;
    for unused in buffer_fill(wrapping_shr(bytes,1),0).freeze() {
        if !found && code<=f64_from_u32(u16(data,14+offset)) {
            found=true;
            let start=f64_from_u32(u16(data,16+bytes+offset));
            if code>=start {
                let delta=signed(data,16+bytes*2+offset);
                let pos=16+bytes*3+offset;
                let relative=u16(data,pos);
                let at=pos+relative+2*n.uint32(code-start);
                let value=if relative==0 {code} else {f64_from_u32(u16(data,at))};
                id=if relative!=0 && at+2>length(data) {-1f64} else {format4(value,delta,relative!=0,total)};
            }
        }
        offset=offset+2;
    }
    return id;
}
// A format 12 cmap can be 12 MB. Search one page at a time, retaining the
// global bisection order and without expanding a whole table to JS numbers.
record Search {lo:f64,hi:f64,id:f64,done:Bool,}
pub fn cmap12(page:List<u32>,first:f64,cp:f64,total:f64,lo:f64,hi:f64)->Search {
    var left:f64=lo;
    var right:f64=hi;
    var id:f64=0f64;
    var found:Bool=false;
    let end=first+f64_from_u32(length(page))/12f64;
    for pass in 0..21 {
        let mid=floor((left+right)/2f64);
        if !found && left<=right && mid>=first && mid<end {
            let pos=n.uint32(mid-first)*12;
            let start=u32be(page,pos);
            let stop=u32be(page,pos+4);
            if cp<start {right=mid-1f64;}
            else {
                if cp>stop {left=mid+1f64;}
                else {id=format12(cp,start,u32be(page,pos+8),total);found=true;}
            }
        }
    }
    return Search{lo:left,hi:right,id:id,done:found || left>right};
}
pub fn cmapPage(lo:f64,hi:f64)->f64 {return floor((lo+hi)/512f64)*256f64;}
// Coverage and class lists use the same six-byte ranges but differing offsets.
pub fn lookup(data:List<u32>,id:u32,classes:Bool)->f64 {
    if length(data)<2 {return -2f64;}
    let format=u16(data,0);
    if !classes && length(data)<4 {return -2f64;}
    if format!=1 && format!=2 {return -3f64;}
    if length(data)<4 {return -2f64;}
    let count=u16(data,2);
    if classes && format==1 {
        if length(data)<6 {return -2f64;}
        if id<count || id>=count+u16(data,4) {return 0f64;}
        let at=6+2*(id-count);
        if at+2>length(data) {return -2f64;}
        return f64_from_u32(u16(data,at));
    }
    let stride:u32=if format==1 {2} else {6};
    // Only scan the advertised records. A following GPOS table can be
    // much larger than this coverage or class subtable.
    let rows=data.take(4+count*stride);
    var at:u32=4;
    var result:f64=-1f64;
    for unused in buffer_fill(count,0).freeze() {
        if result== -1f64 {
            if at+2>length(rows) {result=-2f64;}
            else {
                let start=u16(rows,at);
                if format==1 {
                    if start==id {result=f64_from_u32(at-4)/2f64;}
                } else {
                    if id>=start {result=rangeValue(rows,at,id,start,classes);}
                }
            }
        }
        at=at+stride;
    }
    return if classes && result== -1f64 {0f64} else {result};
}
fn rangeValue(data:List<u32>,at:u32,id:u32,start:u32,classes:Bool)->f64 {
    if at+4>length(data) {return -2f64;}
    if id>u16(data,at+2) {return -1f64;}
    if at+6>length(data) {return -2f64;}
    let base=u16(data,at+4);
    return if classes {f64_from_u32(base)} else {f64_from_u32(base+id-start)};
}
record Format {width:u32,advance:u32,hasAdvance:Bool,}
pub fn valueFormat(bits:u32)->Format {
    var width:u32=0;
    var offset:u32=0;
    for i in 0..8 {
        if word_and(bits,wrapping_shl(1,i))!=0 {
            if i==2 {offset=width;}
            width=width+2;
        }
    }
    return Format{width:width,advance:offset,hasAdvance:word_and(bits,4)!=0};
}
record PairValue {found:Bool,valid:Bool,value:f64,}
pub fn pairSet(data:List<u32>,second:u32,size:u32,f1:u32,f2:u32)->PairValue {
    let a=valueFormat(f1);
    let stride=2+a.width+valueFormat(f2).width;
    let rows=data.take(size*stride);
    var found:Bool=false;
    var valid:Bool=true;
    var value:f64=0f64;
    var pos:u32=0;
    for unused in buffer_fill(size,0).freeze() {
        if !found {
            if pos+stride>length(rows) {valid=false;}
            if u16(rows,pos)==second {
                found=true;
                if a.hasAdvance {value=signed(rows,pos+2+a.advance);}
            }
        }
        pos=pos+stride;
    }
    return PairValue{found:found,valid:valid,value:value};
}
pub fn kerning(values:List<f64>,legacy:f64)->f64 {
    if length(values)==0 {return legacy;}
    var total:f64=0f64;
    for value in values {total=total+value;}
    return total;
}

// A Unicode scalar is the lookup key for both the bitmap atlas and cmap.
// Ink strings already hold well-formed UTF-8. Reserve U+110000 for errors.
fn octet(s:String,i:u32)->u32 {return string_byte_at(s,i).fold(fn(v)=>v,fn(e)=>0);}
pub fn codepoint(s:String)->u32 {
    let a=octet(s,0);
    let b=octet(s,1)&63;
    let c=octet(s,2)&63;
    let size=string_byte_len(s);
    if size==1 {return a;}
    if size==2 && a>=192 {return (a&31)*64+b;}
    if size==3 && a>=224 {return (a&15)*4096+b*64+c;}
    if size==4 && a>=240 {return (a&7)*262144+b*4096+c*64+(octet(s,3)&63);}
    return 0x110000;
}

// SFNT offsets are unsigned big-endian words. Check each offset before
// subtracting it from the available length, without unsigned wraparound.
record TableEntry {tag:u32,start:u32,size:u32,}
record Directory {data:List<u32>,tables:List<TableEntry>,}
fn truncated()->String {return "truncated or invalid table offset";}
fn tag(data:List<u32>,at:u32)->u32 {
    return word_or(wrapping_shl(u16(data,at),16),u16(data,at+2));
}
fn span(data:List<u32>,start:u32,size:u32)->Bool {
    return start<=length(data) && size<=length(data)-start;
}
fn section(data:List<u32>,start:u32,size:u32)->List<u32> {return data.drop(start).take(size);}
fn indexOf(tables:List<TableEntry>,key:u32)->Option<TableEntry> {
    var found:Option<TableEntry>=None;
    for table in tables {if table.tag==key {found=Some(table);}}
    return found;
}
fn table(d:Directory,key:u32)->List<u32> {
    return indexOf(d.tables,key).fold(fn(row)=>section(d.data,row.start,row.size),fn(e)=>[]);
}
pub fn directory(data:List<u32>)->Result<Directory,String> {
    if length(data)>67108864 {return Err("expected at most 64 MiB of font bytes");}
    var bytes:Bool=true;
    for value in data {bytes=bytes && value<256;}
    if !bytes {return Err("expected font bytes");}
    if length(data)<4 {return Err(truncated());}
    let signature=tag(data,0);
    if signature!=0x10000 && signature!=0x74727565 {return Err("expected an uncompressed glyf-based .ttf");}
    if length(data)<6 {return Err(truncated());}
    let count=u16(data,4);
    if count>256 {return Err("table budget exceeded");}
    if count>0 && !span(data,12,count*16) {return Err(truncated());}
    var tables:List<TableEntry>=[];
    var issue:String="";
    var pos:u32=12;
    for unused in buffer_fill(count,0).freeze() {
        let id=tag(data,pos);
        let from=tag(data,pos+8);
        let size=tag(data,pos+12);
        if issue=="" {
            if indexOf(tables,id).fold(fn(row)=>true,fn(e)=>false) {issue="duplicate table";}
            else {
                if !span(data,from,size) {issue=truncated();}
                else {tables=tables.concat([TableEntry{tag:id,start:from,size:size}]);}
            }
        }
        pos=pos+16;
    }
    if issue!="" {return Err(issue);}
    return Ok(Directory{data:data,tables:tables});
}

record Mapping {format:u32,data:List<u32>,}
fn unicode(data:List<u32>)->Result<Mapping,String> {
    if length(data)<4 {return Err(truncated());}
    let count=u16(data,2);
    if !span(data,4,count*8) {return Err(truncated());}
    var pos:u32=4;
    var best:u32=0;
    var offset:u32=0;
    var valid:Bool=true;
    for unused in buffer_fill(count,0).freeze() {
        let platform=u16(data,pos);
        let encoding=u16(data,pos+2);
        if platform==0 || (platform==3 && (encoding==1 || encoding==10)) {
            let at=tag(data,pos+4);
            if !span(data,at,2) {valid=false;}
            else {
                let fmt=u16(data,at);
                if (fmt==4 || fmt==12) && fmt>best {best=fmt;offset=at;}
            }
        }
        pos=pos+8;
    }
    if !valid {return Err(truncated());}
    if best==0 {return Err("needs Unicode cmap format 4 or 12");}
    if !span(data,offset,if best==4 {4} else {8}) {return Err(truncated());}
    let size=if best==4 {u16(data,offset+2)} else {tag(data,offset+4)};
    if !span(data,offset,size) {return Err(truncated());}
    return Ok(Mapping{format:best,data:section(data,offset,size)});
}
fn mapped(map:Mapping,cp:u32,count:u32)->Result<u32,String> {
    let total=f64_from_u32(count);
    let code=f64_from_u32(cp);
    if map.format==4 {
        let id=cmap4(map.data,code,total);
        if id== -2f64 {return Err("invalid cmap segments");}
        if id<0f64 {return Err(truncated());}
        return Ok(n.uint32(id));
    }
    if length(map.data)<16 {return Err(truncated());}
    let groups=tag(map.data,12);
    if groups>1000001 {return Err("cmap group budget exceeded");}
    if !span(map.data,16,groups*12) {return Err(truncated());}
    var state:Search=Search{lo:0f64,hi:f64_from_u32(groups)-1f64,id:0f64,done:groups==0};
    while !state.done limit 21 {
        let first=cmapPage(state.lo,state.hi);
        let page=section(map.data,16+12*n.uint32(first),3072);
        state=cmap12(page,first,code,total,state.lo,state.hi);
    }
    return Ok(n.uint32(state.id));
}

// A legacy horizontal kern subtable can either add to previous records or
// replace them. Ignore vertical, cross-stream and unsupported formats.
record KernRange {start:u32,count:u32,replace:Bool,}
fn legacyRanges(data:List<u32>)->Result<List<KernRange>,String> {
    if length(data)<2 {return Err(truncated());}
    if u16(data,0)!=0 {return Ok([]);}
    if length(data)<4 {return Err(truncated());}
    var ranges:Buffer<KernRange>=Buffer.empty();
    var pos:u32=4;
    var issue:String="";
    for unused in buffer_fill(u16(data,2),0).freeze() {
        if issue=="" {
            let size=u16(data,pos+2);
            let flags=u16(data,pos+4);
            let count=u16(data,pos+6);
            if !span(data,pos,6) || !span(data,pos,size) {issue=truncated();}
            else {
                if size<6 {issue="invalid kern subtable";}
                else {
                    if word_and(flags,0xff07)==1 {
                        if size<14+6*count {issue=truncated();}
                        ranges=ranges.push(KernRange{start:pos+14,count:count,replace:word_and(flags,8)!=0});
                    }
                }
            }
            pos=pos+size;
        }
    }
    if issue!="" {return Err(issue);}
    return Ok(ranges.freeze());
}
fn legacyValue(data:List<u32>,ranges:List<KernRange>,left:u32,right:u32)->f64 {
    var result:f64=0f64;
    for row in ranges {
        var at:u32=row.start;
        for unused in buffer_fill(row.count,0).freeze() {
            if u16(data,at)==left && u16(data,at+2)==right {
                let value=signed(data,at+4);
                result=if row.replace {value} else {result+value};
            }
            at=at+6;
        }
    }
    return result;
}

record PairLookup {subtables:List<u32>,ignoreMarks:Bool,}
record Positioning {data:List<u32>,classes:List<u32>,lookups:List<PairLookup>,}
fn noPositioning()->Positioning {return Positioning{data:[],classes:[],lookups:[]};}
// A lookup referenced from several 'kern' features is applied only once.
record Selection {seen:Buffer<Bool>,ids:Buffer<u32>,visits:u32,issue:String,}
fn selectFeature(g:List<u32>,at:u32,lookups:u32,s:Selection)->Selection {
    let entries=u16(g,at+2);
    let total=u16(g,lookups);
    let visits=s.visits+entries;
    if !span(g,at+4,entries*2) || (entries>0 && !span(g,lookups,2)) {return Selection{..s,issue:truncated()};}
    if visits>1000000 {return Selection{..s,issue:"GPOS feature budget exceeded"};}
    var out:Selection=Selection{..s,visits:visits};
    var pos:u32=at+4;
    for unused in buffer_fill(entries,0).freeze() {
        let id=u16(g,pos);
        if id>=total {out=Selection{..out,issue:"invalid GPOS lookup index"};}
        else {
            if !out.seen.at_or(id,false) {
                out=Selection{seen:out.seen.set(id,true),ids:out.ids.push(id),visits:visits,issue:out.issue};
            }
        }
        pos=pos+2;
    }
    return out;
}
fn selected(g:List<u32>,features:u32,lookups:u32)->Result<List<u32>,String> {
    if !span(g,features,2) {return Err(truncated());}
    let count=u16(g,features);
    if !span(g,features+2,count*6) {return Err(truncated());}
    var rows:Selection=Selection{seen:buffer_fill(u16(g,lookups),false),ids:Buffer.empty(),visits:0,issue:""};
    var at:u32=features+2;
    for unused in buffer_fill(count,0).freeze() {
        if rows.issue=="" && tag(g,at)==0x6b65726e {rows=selectFeature(g,features+u16(g,at+4),lookups,rows);}
        at=at+6;
    }
    if rows.issue!="" {return Err(rows.issue);}
    return Ok(rows.ids.freeze());
}
fn subtables(g:List<u32>,base:u32,extension:Bool)->Result<List<u32>,String> {
    let count=u16(g,base+4);
    if !span(g,base+6,count*2) {return Err(truncated());}
    var out:Buffer<u32>=Buffer.empty();
    var valid:Bool=true;
    var pos:u32=base+6;
    for unused in buffer_fill(count,0).freeze() {
        let at=base+u16(g,pos);
        if !extension {out=out.push(at);}
        else {
            if !span(g,at,4) {valid=false;}
            else {
                if u16(g,at)==1 && u16(g,at+2)==2 {
                    let offset=tag(g,at+4);
                    if !span(g,at,8) || !span(g,at,offset) {valid=false;}
                    else {out=out.push(at+offset);}
                }
            }
        }
        pos=pos+2;
    }
    if !valid {return Err(truncated());}
    return Ok(out.freeze());
}
fn positioning(g:List<u32>,gdef:List<u32>,hasDef:Bool)->Result<Positioning,String> {
    if length(g)<10 {return Err(truncated());}
    let lookups=u16(g,8);
    let ids=selected(g,u16(g,6),lookups);
    var issue:String=ids.fold(fn(v)=>"",fn(e)=>e);
    var out:Buffer<PairLookup>=Buffer.empty();
    var visits:u32=0;
    let base=u16(gdef,4);
    for id in ids.fold(fn(v)=>v,fn(e)=>[]) {
        if issue=="" {
            let pos=lookups+2+id*2;
            let at=lookups+u16(g,pos);
            let kind=u16(g,at);
            let flags=u16(g,at+2);
            if !span(g,pos,2) || !span(g,at,4) || (flags==8 && hasDef && length(gdef)<6) {issue=truncated();}
            if issue=="" && (flags==0 || (flags==8 && base!=0)) && (kind==2 || kind==9) {
                visits=visits+u16(g,at+4);
                if visits>1000000 {issue="GPOS subtable budget exceeded";}
                else {
                    let rows=subtables(g,at,kind==9);
                    issue=rows.fold(fn(v)=>"",fn(e)=>e);
                    out=out.push(PairLookup{subtables:rows.fold(fn(v)=>v,fn(e)=>[]),ignoreMarks:flags==8});
                }
            }
        }
    }
    if issue!="" {return Err(issue);}
    return Ok(Positioning{data:g,classes:gdef.drop(base),lookups:out.freeze()});
}
fn classError(value:f64)->String {
    return if value== -3f64 {"unsupported OpenType class definition"} else {truncated()};
}
fn pairAdjustment(data:List<u32>,a:u32,b:u32)->Result<Option<f64>,String> {
    if length(data)<4 {return Err(truncated());}
    let index=lookup(data.drop(u16(data,2)),a,false);
    if index== -1f64 {return Ok(None);}
    if index== -3f64 {return Err("unsupported GPOS coverage");}
    if index<0f64 || length(data)<8 {return Err(truncated());}
    let kind=u16(data,0);
    let f1=u16(data,4);
    let f2=u16(data,6);
    if f1>255 || f2>255 {return Err("invalid GPOS value format");}
    if kind==1 {
        if length(data)<10 {return Err(truncated());}
        if n.uint32(index)>=u16(data,8) {return Err("invalid GPOS pair coverage");}
        let offset=10+2*n.uint32(index);
        let at=u16(data,offset);
        if !span(data,offset,2) || !span(data,at,2) {return Err(truncated());}
        let result=pairSet(data.drop(at+2),b,u16(data,at),f1,f2);
        if !result.valid {return Err(truncated());}
        return Ok(if result.found {Some(result.value)} else {None});
    }
    if kind==2 {
        if length(data)<16 {return Err(truncated());}
        let ca=lookup(data.drop(u16(data,8)),a,true);
        let cb=lookup(data.drop(u16(data,10)),b,true);
        if ca<0f64 {return Err(classError(ca));}
        if cb<0f64 {return Err(classError(cb));}
        let width=f64_from_u32(u16(data,14));
        if ca>=f64_from_u32(u16(data,12)) || cb>=width {return Err("invalid GPOS class index");}
        let at=gpos(0f64,ca,cb,width,f1,f2);
        let field=valueFormat(f1);
        if at+f64_from_u32(field.width)>f64_from_u32(length(data)) {return Err(truncated());}
        return Ok(Some(if field.hasAdvance {signed(data,n.uint32(at)+field.advance)} else {0f64}));
    }
    return Ok(None);
}
fn adjusted(g:Positioning,entry:PairLookup,a:u32,b:u32)->Result<Option<f64>,String> {
    if entry.ignoreMarks {
        let left=lookup(g.classes,a,true);
        if left<0f64 {return Err(classError(left));}
        if left==3f64 {return Ok(None);}
        let right=lookup(g.classes,b,true);
        if right<0f64 {return Err(classError(right));}
        if right==3f64 {return Ok(None);}
    }
    var result:Result<Option<f64>,String>=Ok(None);
    for sub in entry.subtables {
        if result==Ok(None) {result=pairAdjustment(g.data.drop(sub),a,b);}
    }
    return result;
}

record Face {
    unitsPerEm:f64,ascender:f64,descender:f64,lineGap:f64,count:u32,metrics:u32,
    offsets:List<f64>,glyf:List<u32>,hmtx:List<u32>,mapping:Mapping,
    kern:List<u32>,ranges:List<KernRange>,positioning:Positioning,
}
fn hasTable(d:Directory,key:u32)->Bool {return indexOf(d.tables,key).fold(fn(v)=>true,fn(e)=>false);}
fn required(d:Directory)->String {
    if !hasTable(d,0x68656164) {return "missing head table";}
    if !hasTable(d,0x68686561) {return "missing hhea table";}
    if !hasTable(d,0x6d617870) {return "missing maxp table";}
    if !hasTable(d,0x6c6f6361) {return "missing loca table";}
    if !hasTable(d,0x676c7966) {return "missing glyf table";}
    if !hasTable(d,0x686d7478) {return "missing hmtx table";}
    if !hasTable(d,0x636d6170) {return "missing cmap table";}
    return "";
}
fn openFace(d:Directory)->Result<Face,String> {
    let missing=required(d);
    if missing!="" {return Err(missing);}
    let head=table(d,0x68656164);
    let hhea=table(d,0x68686561);
    let maxp=table(d,0x6d617870);
    if length(head)<52 || length(hhea)<36 || length(maxp)<6 {return Err(truncated());}
    let count=u16(maxp,4);
    let metrics=u16(hhea,34);
    let wide=u16(head,50);
    if count==0 || metrics==0 || metrics>count || wide>1 {return Err("invalid glyph metrics");}
    let glyf=table(d,0x676c7966);
    let offsets=locations(table(d,0x6c6f6361),count,wide==1,f64_from_u32(length(glyf)));
    if offsets.error==1 {return Err(truncated());}
    if offsets.error!=0 {return Err("invalid loca range");}
    let hmtx=table(d,0x686d7478);
    if length(hmtx)<metrics*4+(count-metrics)*2 {return Err(truncated());}
    return metricsAndPairs(d,count,metrics,head,hhea,glyf,hmtx,offsets);
}
fn metricsAndPairs(d:Directory,count:u32,metrics:u32,head:List<u32>,hhea:List<u32>,glyf:List<u32>,
    hmtx:List<u32>,offsets:Locations)->Result<Face,String> {
    let mapping=unicode(table(d,0x636d6170));
    let kern=table(d,0x6b65726e);
    let legacy:Result<List<KernRange>,String>=if hasTable(d,0x6b65726e) {legacyRanges(kern)} else {Ok([])};
    let gpos:Result<Positioning,String>=if hasTable(d,0x47504f53) {
        positioning(table(d,0x47504f53),table(d,0x47444546),hasTable(d,0x47444546))
    } else {Ok(noPositioning())};
    let issue=mapping.fold(fn(v)=>legacy.fold(fn(a)=>gpos.fold(fn(b)=>"",fn(e)=>e),fn(e)=>e),fn(e)=>e);
    if issue!="" {return Err(issue);}
    let units=f64_from_u32(u16(head,18));
    let ascent=signed(hhea,4);
    let descent=signed(hhea,6);
    if !validFont(units,ascent,descent) {return Err("invalid font metrics");}
    return Ok(Face{unitsPerEm:units,ascender:ascent,descender:descent,lineGap:m.max(0f64,signed(hhea,8)),
        count:count,metrics:metrics,offsets:offsets.values,glyf:glyf,hmtx:hmtx,
        mapping:mapping.fold(fn(v)=>v,fn(e)=>Mapping{format:0,data:[]}),kern:kern,
        ranges:legacy.fold(fn(v)=>v,fn(e)=>[]),positioning:gpos.fold(fn(v)=>v,fn(e)=>noPositioning())});
}
pub fn read(data:List<u32>)->Result<Face,String> {
    return directory(data).fold(fn(d)=>openFace(d),fn(e)=>Err(e));
}
pub fn glyphId(face:Face,ch:String)->Result<u32,String> {
    return mapped(face.mapping,codepoint(ch),face.count);
}
fn pairById(face:Face,a:u32,b:u32)->Result<f64,String> {
    var issue:String="";
    var results:Buffer<f64>=Buffer.empty();
    for entry in face.positioning.lookups {
        if issue=="" {
            let v=adjusted(face.positioning,entry,a,b);
            issue=v.fold(fn(value)=>"",fn(e)=>e);
            let adjustment=v.fold(fn(value)=>value,fn(e)=>None);
            if adjustment!=None {results=results.push(adjustment.fold(fn(value)=>value,fn(e)=>0f64));}
        }
    }
    if issue!="" {return Err(issue);}
    let adjustments=results.freeze();
    let fallback=if length(adjustments)==0 {legacyValue(face.kern,face.ranges,a,b)} else {0f64};
    return Ok(kerning(adjustments,fallback));
}
pub fn horizontal(face:Face,left:String,right:String)->Result<f64,String> {
    return glyphId(face,left).fold(fn(a)=>glyphId(face,right).fold(fn(b)=>pairById(face,a,b),fn(e)=>Err(e)),fn(e)=>Err(e));
}

// Exclusive contour ends keep each glyph's points contiguous, including
// through point-to-point composite attachment and USE_MY_METRICS.
record Shape {id:u32,advance:f64,points:List<Vertex>,ends:List<u32>,}
record Component {flags:u32,id:u32,a:f64,b:f64,matrix:Transform,}
record Pending {shape:Shape,children:List<Component>,next:u32,}
fn emptyShape(id:u32,advance:f64)->Shape {return Shape{id:id,advance:advance,points:[],ends:[]};}
fn simpleShape(data:List<u32>,count:u32,base:Shape)->Result<Shape,String> {
    if count>4096 {return Err("contour budget exceeded");}
    let instructions=10+count*2;
    if !span(data,instructions,2) {return Err(truncated());}
    var end:u32=0;
    var at:u32=10;
    var ends:Buffer<u32>=Buffer.empty();
    var issue:String="";
    for unused in buffer_fill(count,0).freeze() {
        let next=u16(data,at)+1;
        if next<=end {issue="invalid contour endpoints";}
        ends=ends.push(next);
        end=next;
        at=at+2;
    }
    if issue!="" {return Err(issue);}
    at=instructions+2+u16(data,instructions);
    if at>length(data) {return Err(truncated());}
    return coordinates(data,at,end,ends.freeze(),base);
}
fn coordinates(data:List<u32>,start:u32,end:u32,ends:List<u32>,base:Shape)->Result<Shape,String> {
    var flags:Buffer<u32>=Buffer.empty();
    var at:u32=start;
    var issue:String="";
    var flag:u32=0;
    var repeats:u32=0;
    var remaining:u32=end;
    for unused in buffer_fill(end,0).freeze() {
        remaining=remaining-1;
        if issue=="" {
            if repeats==0 {
                flag=data.at_or(at,0);
                at=at+1;
                if word_and(flag,8)!=0 {repeats=data.at_or(at,0);at=at+1;}
                if at>length(data) {issue=truncated();}
                else {if repeats>remaining {issue="invalid repeated flags";}}
            } else {repeats=repeats-1;}
            flags=flags.push(flag);
        }
    }
    if issue!="" {return Err(issue);}
    let result=decode(flags.freeze(),data.drop(at));
    if !result.valid {return Err(truncated());}
    return Ok(Shape{..base,points:result.points,ends:ends});
}
fn argument(data:List<u32>,at:u32,wide:Bool,xy:Bool)->f64 {
    if wide {return if xy {signed(data,at)} else {f64_from_u32(u16(data,at))};}
    let q=byte(data,at);
    return if xy && q>127f64 {q-256f64} else {q};
}
fn identity()->Transform {return Transform{xx:1f64,xy:0f64,yx:0f64,yy:1f64};}
fn fixed(data:List<u32>,at:u32)->f64 {return signed(data,at)/16384f64;}
record ComponentRead {part:Component,next:u32,}
fn nextComponent(data:List<u32>,at:u32)->ComponentRead {
    let flags=u16(data,at);
    let wide=word_and(flags,1)!=0;
    let xy=word_and(flags,2)!=0;
    let width:u32=if wide {2} else {1};
    let a=argument(data,at+4,wide,xy);
    let b=argument(data,at+4+width,wide,xy);
    let pos=at+4+2*width;
    let part=Component{flags:flags,id:u16(data,at+2),a:a,b:b,matrix:identity()};
    if word_and(flags,8)!=0 {
        let k=fixed(data,pos);
        return ComponentRead{part:Component{..part,matrix:Transform{..identity(),xx:k,yy:k}},next:pos+2};
    }
    if word_and(flags,64)!=0 {
        let mtx=Transform{..identity(),xx:fixed(data,pos),yy:fixed(data,pos+2)};
        return ComponentRead{part:Component{..part,matrix:mtx},next:pos+4};
    }
    if word_and(flags,128)!=0 {
        let mtx=Transform{xx:fixed(data,pos),yx:fixed(data,pos+2),xy:fixed(data,pos+4),yy:fixed(data,pos+6)};
        return ComponentRead{part:Component{..part,matrix:mtx},next:pos+8};
    }
    return ComponentRead{part:part,next:pos};
}
fn components(data:List<u32>)->Result<List<Component>,String> {
    var out:Buffer<Component>=Buffer.empty();
    var at:u32=10;
    var more:Bool=true;
    var instructions:Bool=false;
    var count:u32=0;
    while more && count<256 && at<=length(data) limit 256 {
        let parsed=nextComponent(data,at);
        at=parsed.next;
        instructions=instructions || word_and(parsed.part.flags,256)!=0;
        more=word_and(parsed.part.flags,32)!=0;
        count=count+1;
        out=out.push(parsed.part);
    }
    if at>length(data) {return Err(truncated());}
    if more {return Err("composite component budget exceeded");}
    if instructions && !span(data,at,2+u16(data,at)) {return Err(truncated());}
    return Ok(out.freeze());
}
fn pending(shape:Shape)->Pending {return Pending{shape:shape,children:[],next:0};}
fn invalidComposite()->String {return "invalid or recursive composite glyph";}
fn openGlyph(face:Face,id:u32)->Result<Pending,String> {
    if id>=face.count {return Err(invalidComposite());}
    let at=n.uint32(advanceOffset(f64_from_u32(id),f64_from_u32(face.metrics)));
    let base=emptyShape(id,f64_from_u32(u16(face.hmtx,at)));
    let first=n.uint32(face.offsets.at_or(id,0f64));
    let end=n.uint32(face.offsets.at_or(id+1,0f64));
    if end==first {return Ok(pending(base));}
    if first>end || end>length(face.glyf) {return Err("invalid loca range");}
    let data=section(face.glyf,first,end-first);
    if length(data)<2 {return Err(truncated());}
    let contours=signed(data,0);
    if contours>=0f64 {
        return simpleShape(data,n.uint32(contours),base).fold(fn(shape)=>Ok(pending(shape)),fn(e)=>Err(e));
    }
    if contours!= -1f64 {return Err("invalid composite contour count");}
    return components(data).fold(fn(parts)=>Ok(Pending{shape:base,children:parts,next:0}),fn(e)=>Err(e));
}
fn attach(parent:Shape,part:Component,child:Shape)->Result<Shape,String> {
    let count=length(parent.points);
    if count+length(child.points)>65536 {return Err("composite point budget exceeded");}
    if word_and(part.flags,2)==0 && (n.uint32(part.a)>=count || n.uint32(part.b)>=length(child.points)) {
        return Err("invalid composite point attachment");
    }
    let source=parent.points.at_or(n.uint32(part.a),Vertex{x:0f64,y:0f64,on:false});
    let transformed=composite(child.points,part.matrix,part.flags,part.a,part.b,source);
    let width=if word_and(part.flags,512)!=0 {child.advance} else {parent.advance};
    return Ok(Shape{..parent,advance:width,points:parent.points.concat(transformed),
        ends:parent.ends.concat(child.ends.map(fn(end)=>end+count))});
}

// Traverse components with an explicit bounded stack. Finished children can
// be reused. A pending ancestor must never be used as its own component.
record Traversal {stack:List<Pending>,cache:Buffer<Option<Shape>>,charged:u32,issue:String,}
fn attachNext(state:Traversal,parent:Pending,part:Component,child:Shape)->Traversal {
    let merged=attach(parent.shape,part,child);
    let next=Pending{..parent,shape:merged.fold(fn(shape)=>shape,fn(e)=>parent.shape),next:parent.next+1};
    let stack=state.stack.take(length(state.stack)-1).concat([next]);
    return Traversal{..state,stack:stack,issue:merged.fold(fn(v)=>"",fn(e)=>e)};
}
fn traverse(face:Face,state:Traversal,zero:Pending)->Traversal {
    let last=length(state.stack)-1;
    let node=state.stack.at_or(last,zero);
    if node.next==length(node.children) {
        let charged=state.charged+length(node.shape.points);
        if charged>2000000 {return Traversal{..state,issue:"decoded point budget exceeded"};}
        return Traversal{stack:state.stack.take(last),cache:state.cache.set(node.shape.id,Some(node.shape)),charged:charged,issue:""};
    }
    let empty=Component{flags:0,id:0,a:0f64,b:0f64,matrix:identity()};
    let child=node.children.at_or(node.next,empty);
    let ready=state.cache.at_or(child.id,None);
    if ready!=None {return attachNext(state,node,child,ready.fold(fn(v)=>v,fn(e)=>zero.shape));}
    if length(state.stack)>16 || length(state.stack.filter(fn(row)=>row.shape.id==child.id))>0 {
        return Traversal{..state,issue:invalidComposite()};
    }
    let next=openGlyph(face,child.id);
    let stack=state.stack.concat([next.fold(fn(v)=>v,fn(e)=>zero)]);
    return Traversal{..state,stack:stack,issue:next.fold(fn(v)=>"",fn(e)=>e)};
}
fn resolve(face:Face,first:Pending)->Result<Shape,String> {
    if length(first.children)==0 {return Ok(first.shape);}
    var s:Traversal=Traversal{stack:[first],cache:buffer_fill(face.count,None),charged:0,issue:""};
    var work:u32=0;
    while length(s.stack)>0 && s.issue=="" && work<65536 limit 65536 {
        work=work+1;
        s=traverse(face,s,first);
    }
    if s.issue!="" {return Err(s.issue);}
    if length(s.stack)>0 {return Err("composite traversal budget exceeded");}
    return s.cache.at_or(first.shape.id,None).fold(fn(v)=>Ok(v),fn(e)=>Err(invalidComposite()));
}
pub fn readGlyph(face:Face,id:u32)->Result<Shape,String> {
    return openGlyph(face,id).fold(fn(first)=>resolve(face,first),fn(e)=>Err(e));
}
pub fn outlines(shape:Shape)->List<List<Segment>> {
    var rings:Buffer<List<Segment>>=Buffer.empty();
    var from:u32=0;
    for end in shape.ends {
        let chain=contour(shape.points.drop(from).take(end-from));
        if length(chain)>0 {rings=rings.push(chain);}
        from=end;
    }
    return rings.freeze();
}
