module StudioPhysicsDeflate;

// RFC 1950 framing for the byte planes in phf-cloth-review. Never allocate
// from an unverified distance or expand beyond the declared clip length.
fn digit(n:u32)->String {
    let table="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=";
    return string_slice(table,n,n+1).fold(fn(s)=>s,fn(e)=>"");
}
fn quartet(v:List<u32>,i:u32)->String {
    let a=v.at_or(i,0);
    let b=v.at_or(i+1,0);
    let c=v.at_or(i+2,0);
    let l=string_concat(digit(quot_or(a,4,0)),digit((a&3)*16+quot_or(b,16,0)));
    let r=string_concat(digit(if i+1<length(v) {(b&15)*4+quot_or(c,64,0)} else {64}),digit(if i+2<length(v) {c&63} else {64}));
    return string_concat(l,r);
}
fn indices(n:u32)->List<u32> {return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(q)=>i);}
fn base64(v:List<u32>)->String {
    var parts:List<String>=indices(quot_or(length(v)+2,3,0)).map(fn(i)=>quartet(v,3*i));
    while length(parts)>1 limit 32 {
        let rows=parts;
        parts=indices(quot_or(length(rows)+1,2,0)).map(fn(i)=>string_concat(rows.at_or(2*i,""),rows.at_or(2*i+1,"")));
    }
    return parts.at_or(0,"");
}
fn symbol(s:String,i:u32)->u32 {
    let a=string_byte_at(s,i).fold(fn(v)=>v,fn(e)=>0);
    if a>=65 && a<=90 {return a-65;}
    if a>=97 && a<=122 {return a-71;}
    if a>=48 && a<=57 {return a+4;}
    if a==43 {return 62;}
    if a==47 {return 63;}
    return if a==61 {64} else {65};
}
fn unpack(s:String)->Result<List<u32>,String> {
    let n=string_byte_len(s);
    var out:Buffer<u32>=Buffer.empty();
    var ok:Bool=true;
    for k in indices(quot_or(n,4,0)) {
        let i=k*4;
        let a=symbol(s,i);
        let b=symbol(s,i+1);
        let c=symbol(s,i+2);
        let d=symbol(s,i+3);
        if a>=64 || b>=64 || c>64 || d>64 || (c==64 && d!=64) || (i+4<n && d==64) {ok=false;}
        out=out.push(a*4+quot_or(b,16,0));
        if c<64 {out=out.push((b&15)*16+quot_or(c,4,0));}
        if d<64 {out=out.push((c&3)*64+d);}
    }
    if !ok {return Err("Invalid cloth base64");}
    return Ok(out.freeze());
}
fn checkBytes(v:List<u32>)->List<u32> {
    var a:u32=1;
    var b:u32=0;
    for x in v {
        a=rem_or(a+x,65521,0);
        b=rem_or(b+a,65521,0);
    }
    return [quot_or(b,256,0),b&255,quot_or(a,256,0),a&255];
}
fn byte(v:List<u32>,i:u32)->u32 {return v.at_or(i,0);}
fn bits(v:List<u32>,p:u32,n:u32)->u32 {
    let i=quot_or(p,8,0);
    let word=byte(v,i)+256*byte(v,i+1)+65536*byte(v,i+2);
    let one:u32=1;
    return wrapping_shr(word,p&7)&(wrapping_shl(one,n)-1);
}
record Tree {counts:List<u32>,symbols:List<u32>,}
fn tree(widths:List<u32>,strict:Bool)->Result<Tree,String> {
    var counts:Buffer<u32>=buffer_fill(16,0);
    var keys:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for w in widths {
        if w>0 {let next=counts.at_or(w,0)+1;counts=counts.set(w,next);keys=keys.push(512*w+i);}
        i=i+1;
    }
    var left:u32=1;
    var bad:Bool=false;
    for n in 1..16 {
        let used=counts.at_or(n,0);
        if used>2*left {bad=true;} else {left=2*left-used;}
    }
    if bad || (left>0 && (strict || keys.len()!=counts.at_or(1,0))) {return Err("Invalid cloth Huffman tree");}
    return Ok(Tree{counts:counts.freeze(),symbols:keys.freeze().sort().map(fn(k)=>k&511)});
}
record Code {id:u32,next:u32,}
fn decode(v:List<u32>,pos:u32,t:Tree)->Code {
    var offset:u32=0;
    var key:u32=0;
    var width:u32=0;
    var id:u32=512;
    let x=bits(v,pos,15);
    while width<15 && id==512 limit 15 {
        key=key*2+(wrapping_shr(x,width)&1);
        width=width+1;
        let count=t.counts.at_or(width,0);
        if key<count {id=t.symbols.at_or(offset+key,512);}
        else {offset=offset+count;key=key-count;}
    }
    return Code{id:id,next:pos+width};
}
record Tables {literals:Tree,distances:Tree,pos:u32,}
fn tables(widths:List<u32>,n:u32,p:u32)->Result<Tables,String> {
    if widths.at_or(256,0)==0 {return Err("No end of cloth block");}
    let literals=tree(widths.take(n),false)?;
    let distances=tree(widths.drop(n),false)?;
    return Ok(Tables{literals:literals,distances:distances,pos:p});
}
fn fixed(pos:u32)->Result<Tables,String> {
    let widths:List<u32>=indices(320).map(fn(i)=>if i<144 {8} else {if i<256 {9} else {if i<280 {7} else {if i<288 {8} else {5}}}});
    return tables(widths,288,pos);
}
fn codeTree(v:List<u32>,pos:u32,n:u32)->Result<Tree,String> {
    let order:List<u32>=[16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15];
    var widths:Buffer<u32>=buffer_fill(19,0);
    for i in indices(n) {widths=widths.set(order.at_or(i,0),bits(v,pos+3*i,3));}
    return tree(widths.freeze(),true);
}
fn repeats(v:List<u32>,c:Code)->Code {
    if c.id<16 {return Code{id:1,next:c.next};}
    let n:u32=if c.id==16 {2} else {if c.id==17 {3} else {7}};
    let base:u32=if c.id==18 {11} else {3};
    return Code{id:base+bits(v,c.next,n),next:c.next+n};
}
fn dynamic(v:List<u32>,p:u32)->Result<Tables,String> {
    let n=257+bits(v,p,5);
    let d=1+bits(v,p+5,5);
    let k=4+bits(v,p+10,4);
    if n>286 || d>30 {return Err("Invalid cloth alphabet");}
    let t=codeTree(v,p+14,k)?;
    return widthsFrom(v,p+14+3*k,n,d,t);
}
fn widthsFrom(v:List<u32>,at:u32,n:u32,d:u32,t:Tree)->Result<Tables,String> {
    var pos:u32=at;
    var widths:Buffer<u32>=Buffer.empty();
    var previous:u32=0;
    var ok:Bool=true;
    while widths.len()<n+d && ok limit 316 {
        let c=decode(v,pos,t);
        if c.id>18 || (c.id==16 && widths.len()==0) {ok=false;}
        if c.id!=16 {previous=if c.id>16 {0} else {c.id};}
        let run=repeats(v,c);
        pos=run.next;
        for i in indices(run.id) {widths=widths.push(previous);}
    }
    if !ok || widths.len()!=n+d {return Err("Invalid cloth code lengths");}
    return tables(widths.freeze(),n,pos);
}
fn lengths()->List<u32> {
    return [3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163,195,227,258];
}
fn extra(i:u32)->u32 {return if i<8 || i==28 {0} else {quot_or(i,4,0)-1};}
fn back(v:List<u32>,c:Code)->Code {
    if c.id<4 {return Code{id:c.id+1,next:c.next};}
    if c.id>29 {return Code{id:0,next:c.next};}
    let n=quot_or(c.id,2,0)-1;
    let high:u32=2+(c.id&1);
    return Code{id:1+wrapping_shl(high,n)+bits(v,c.next,n),next:c.next+n};
}
record Stream {out:Buffer<u32>,pos:u32,done:Bool,valid:Bool,}
fn fail(q:Stream)->Stream {return Stream{..q,valid:false};}
fn copyRun(v:List<u32>,q:Stream,size:u32,t:Tree,c:Code)->Stream {
    if c.id>285 {return fail(q);}
    let i=c.id-257;
    let n=extra(i);
    let count=lengths().at_or(i,0)+bits(v,c.next,n);
    let dist=back(v,decode(v,c.next+n,t));
    if dist.id==0 || dist.id>q.out.len() || count>size-q.out.len() {return fail(q);}
    var out:Buffer<u32>=q.out;
    for k in indices(count) {let item=out.at_or(out.len()-dist.id,0);out=out.push(item);}
    return Stream{..q,out:out,pos:dist.next};
}
fn token(v:List<u32>,q:Stream,size:u32,t:Tables)->Stream {
    let c=decode(v,q.pos,t.literals);
    if c.id==256 {return Stream{..q,done:true,pos:c.next};}
    if c.id>256 {return copyRun(v,q,size,t.distances,c);}
    if q.out.len()>=size {return fail(q);}
    return Stream{..q,out:q.out.push(c.id),pos:c.next};
}
fn coded(v:List<u32>,q:Stream,size:u32,t:Tables)->Stream {
    let first=Stream{..q,pos:t.pos,done:false};
    let end=repeat_until(size+1,first,fn(s)=>s.done || !s.valid || s.pos>length(v)*8,
        fn(i)=>fn(s)=>token(v,s,size,t));
    return Stream{..end,done:q.done,valid:end.valid && end.done};
}
fn stored(v:List<u32>,q:Stream,size:u32)->Stream {
    let p=quot_or(q.pos+7,8,0);
    let n=bits(v,p*8,16);
    if n+bits(v,p*8+16,16)!=65535 || p+4+n>length(v) || n>size-q.out.len() {return fail(q);}
    var out:Buffer<u32>=q.out;
    for i in indices(n) {out=out.push(byte(v,p+4+i));}
    return Stream{..q,out:out,pos:(p+4+n)*8};
}
fn block(v:List<u32>,s:Stream,size:u32)->Stream {
    let q=Stream{..s,pos:s.pos+3,done:bits(v,s.pos,1)==1};
    let kind=bits(v,s.pos+1,2);
    if kind==0 {return stored(v,q,size);}
    if kind==3 {return fail(q);}
    let t=if kind==1 {fixed(q.pos)} else {dynamic(v,q.pos)};
    return t.fold(fn(treePair)=>coded(v,q,size,treePair),fn(e)=>fail(q));
}
fn inflate(v:List<u32>,size:u32)->Result<List<u32>,String> {
    let a=byte(v,0);
    let b=byte(v,1);
    if length(v)<8 || (a&15)!=8 || a>120 || (b&32)!=0 || rem_or(a*256+b,31,1)!=0 {return Err("Invalid zlib header");}
    let limitBit=(length(v)-4)*8;
    let start=Stream{out:Buffer.empty(),pos:16,done:false,valid:true};
    let q=repeat_until(length(v),start,fn(s)=>!s.valid || s.done || s.pos>=limitBit,fn(i)=>fn(s)=>block(v,s,size));
    if !q.valid || !q.done || quot_or(q.pos+7,8,0)!=length(v)-4 || q.out.len()!=size {return Err("Invalid compressed cloth size");}
    let data=q.out.freeze();
    if checkBytes(data)!=v.drop(length(v)-4) {return Err("Invalid cloth checksum");}
    return Ok(data);
}
pub fn read(data:String,size:u32)->Result<List<u32>,String> {
    let n=string_byte_len(data);
    if size>32027648 || n==0 || (n&3)!=0 || f64_from_u32(n)>-floor(-(1.01f64*f64_from_u32(size)+64f64)/3f64)*4f64 {
        return Err("Invalid compressed cloth clip");
    }
    let bytes=unpack(data)?;
    return inflate(bytes,size);
}

// The delta codec groups like bytes into planes. Fixed Huffman literals
// and distance-one runs compress these directly without a search window.
// Incompressible planes use stored blocks to keep the JS size bound.
record Writer {out:Buffer<u32>,word:u32,used:u32,}
fn emit(q:Writer,b:u32,n:u32)->Writer {
    var bitsLeft:u32=q.used+n;
    var w:u32=q.word|wrapping_shl(b,q.used);
    var out:Buffer<u32>=q.out;
    while bitsLeft>=8 limit 2 {
        out=out.push(w&255);
        w=wrapping_shr(w,8);
        bitsLeft=bitsLeft-8;
    }
    return Writer{out:out,word:w,used:bitsLeft};
}
fn reverse(code:u32,n:u32)->u32 {
    var v:u32=0;
    var i:u32=0;
    while i<n limit 9 {
        v=2*v+(wrapping_shr(code,i)&1);
        i=i+1;
    }
    return v;
}
fn literal(q:Writer,n:u32)->Writer {
    if n<144 {return emit(q,reverse(48+n,8),8);}
    if n<256 {return emit(q,reverse(400+n-144,9),9);}
    if n<280 {return emit(q,reverse(n-256,7),7);}
    return emit(q,reverse(192+n-280,8),8);
}
fn run(q:Writer,count:u32)->Writer {
    let base=lengths();
    var i:u32=0;
    while i<28 && base.at_or(i+1,259)<=count limit 28 {i=i+1;}
    let start=literal(q,257+i);
    let extended=emit(start,count-base.at_or(i,0),extra(i));
    return emit(extended,0,5);
}
fn streak(v:List<u32>,i:u32)->u32 {
    if i==0 {return 0;}
    let prior=byte(v,i-1);
    var size:u32=0;
    while size<258 && i+size<length(v) && byte(v,i+size)==prior limit 258 {size=size+1;}
    return size;
}
fn encoded(v:List<u32>)->List<u32> {
    var writer:Writer=Writer{out:buffer([120,1]),word:3,used:3};
    var next:u32=0;
    var i:u32=0;
    for b in v {
        if i==next {
            let n=streak(v,i);
            if n>=3 {writer=run(writer,n);next=i+n;}
            else {writer=literal(writer,b);next=i+1;}
        }
        i=i+1;
    }
    let last=literal(writer,256);
    let n=last.used;let padded=if n==0 {last} else {emit(last,0,8-n)};
    return padded.out.freeze();
}
fn raw(v:List<u32>)->List<u32> {
    var out:Buffer<u32>=buffer([120,1]);
    var i:u32=0;
    for b in v {
        if rem_or(i,65535,1)==0 {
            let left=length(v)-i;
            let n:u32=if left>65535 {65535} else {left};
            let a=n&255;
            let h=wrapping_shr(n,8);
            out=out.push(if left>65535 {0} else {1}).push(a).push(h).push(255-a).push(255-h);
        }
        out=out.push(b);
        i=i+1;
    }
    return out.freeze();
}
pub fn write(v:List<u32>)->String {
    let deflated=encoded(v);
    let body=if length(deflated)>length(v)+7 && length(v)>0 {raw(v)} else {deflated};
    return base64(body.concat(checkBytes(v)));
}
