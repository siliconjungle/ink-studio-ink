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
    var at:u32=4;
    var result:f64=-1f64;
    for unused in buffer_fill(count,0).freeze() {
        if result== -1f64 {
            if at+2>length(data) {result=-2f64;}
            else {
                let start=u16(data,at);
                if format==1 {
                    if start==id {result=f64_from_u32(at-4)/2f64;}
                } else {
                    if id>=start {result=rangeValue(data,at,id,start,classes);}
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
    var found:Bool=false;
    var valid:Bool=true;
    var value:f64=0f64;
    var pos:u32=0;
    for unused in buffer_fill(size,0).freeze() {
        if !found {
            if pos+stride>length(data) {valid=false;}
            if u16(data,pos)==second {
                found=true;
                if a.hasAdvance {value=signed(data,pos+2+a.advance);}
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
