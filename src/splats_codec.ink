module StudioSplatsCodec;
import "js_math.ink" as math;
import "js_number.ink" as number;
import "std:binary64_decimal" as decimal;

pub fn maxEncodedBytes(count:f64)->f64 {
    return 8f64+16f64*(4f64*count-floor(-count/2048f64));
}

fn wrap(value:f64)->f64 { return value-65536f64*floor(value/65536f64); }
fn abs(x:f64)->f64 { return if x<0f64 { -x } else { x }; }
fn zigzag(q:f64,previous:f64)->f64 {
    let delta=wrap(q-previous+32768f64)-32768f64;
    return if delta<0f64 { -2f64*delta-1f64 } else { 2f64*delta };
}
fn positionFits(x:f64,decoded:f64,tolerance:f64)->Bool {
    return f64_bits(x)!=9223372036854775808 && abs(math.fround(decoded)-x)<=tolerance;
}

// Empty means the entire column must be stored exactly.
pub fn quantize(values:List<f64>,lo:f64,hi:f64,tolerance:f64)->List<f64> {
    let step=(hi-lo)/65535f64;
    if step<=0f64 || step*0.5f64>tolerance { return []; }
    var codes:Buffer<f64>=Buffer.empty();
    var previous:f64=0f64;
    var valid:Bool=true;
    for x in values {
        let q=number.round((x-lo)/step);
        if !positionFits(x,lo+q*step,tolerance) { valid=false; }
        codes=codes.push(zigzag(q,previous));
        previous=q;
    }
    let result=codes.freeze();
    return if valid { result } else { [] };
}

pub fn positions(codes:List<f64>,lo:f64,hi:f64)->List<f64> {
    let step=(hi-lo)/65535f64;
    var values:Buffer<f64>=Buffer.empty();
    var q:f64=0f64;
    for code in codes {
        let half=floor(code/2f64);
        let delta=if code==2f64*half { half } else { -half-1f64 };
        q=wrap(q+delta);
        values=values.push(lo+q*step);
    }
    return values.freeze();
}

record Direction { x:f64,y:f64,z:f64, }
fn sign(x:f64)->f64 { return if x<0f64 { -1f64 } else { 1f64 }; }
fn direction(u:f64,v:f64)->Direction {
    let a=u*(2f64/2047f64)-1f64;
    let b=v*(2f64/2047f64)-1f64;
    let z=1f64-abs(a)-abs(b);
    let x=if z<0f64 { (1f64-abs(b))*sign(a) } else { a };
    let y=if z<0f64 { (1f64-abs(a))*sign(b) } else { b };
    let k=1f64/sqrt(x*x+y*y+z*z);
    return Direction{x:x*k,y:y*k,z:z*k};
}
fn variance(code:f64)->f64 {
    let whole=floor(code/512f64);
    return math.pow(2f64,whole-64f64)*math.pow(2f64,code/512f64-whole);
}
record Cov { a:f64,b:f64,c:f64,d:f64,e:f64,f:f64, }
fn expand(n:Direction,across:f64,along:f64)->Cov {
    let t=along-across;
    return Cov{
        a:math.fround(across+t*n.x*n.x),b:math.fround(t*n.x*n.y),
        c:math.fround(t*n.x*n.z),d:math.fround(across+t*n.y*n.y),
        e:math.fround(t*n.y*n.z),f:math.fround(across+t*n.z*n.z)
    };
}
pub fn covariance(u:f64,v:f64,lp:f64,la:f64)->List<f64> {
    let m=expand(direction(u,v),variance(lp),variance(la));
    return [m.a,m.b,m.c,m.d,m.e,m.f];
}
fn norm2(a:f64,b:f64,c:f64,d:f64,e:f64,f:f64)->f64 {
    return a*a+d*d+f*f+2f64*(b*b+c*c+e*e);
}
fn column(x:f64,b:f64,c:f64,y:f64,e:f64,z:f64)->Direction {
    if abs(y)>abs(x) && abs(y)>=abs(z) { return Direction{x:b,y:y,z:e}; }
    if abs(z)>abs(x) { return Direction{x:c,y:e,z:z}; }
    return Direction{x:x,y:b,z:c};
}

fn centeredSign(m:Cov,mean:f64)->f64 {
    let aa=m.a-mean;
    let dd=m.d-mean;
    let ff=m.f-mean;
    let p=aa*(dd*ff-m.e*m.e);
    let q=m.b*(m.b*ff-m.c*m.e);
    let r=m.c*(m.b*m.e-m.c*dd);
    return sign(p-q+r);
}
fn projectedVariance(m:Cov,n:Direction)->f64 {
    let x=m.a*n.x+m.b*n.y+m.c*n.z;
    let y=m.b*n.x+m.d*n.y+m.e*n.z;
    let z=m.c*n.x+m.e*n.y+m.f*n.z;
    return n.x*x+n.y*y+n.z*z;
}
fn accepted(m:Cov,n:Direction,lp:f64,la:f64,limit:f64)->Bool {
    let along=variance(la);
    let t=expand(n,variance(lp),along);
    let err=norm2(t.a-m.a,t.b-m.b,t.c-m.c,t.d-m.d,t.e-m.e,t.f-m.f);
    if !(err<=limit) { return false; }
    let projected=projectedVariance(m,n);
    let smaller=if along<projected { along } else { projected };
    return !(abs(along-projected)>smaller*0.01f64);
}
fn coordinate(value:f64)->f64 {
    return number.round((value*0.5f64+0.5f64)*2047f64);
}
fn packAxis(m:Cov,col:Direction,lp:f64,la:f64,limit:f64)->List<f64> {
    let sum=abs(col.x)+abs(col.y)+abs(col.z);
    let scale=if sum==0f64 { 1f64 } else { sum };
    let flip=sign(col.z/scale);
    let u=coordinate(flip*(col.x/scale));
    let v=coordinate(flip*(col.y/scale));
    if !accepted(m,direction(u,v),lp,la,limit) { return []; }
    return [u+2048f64*v,lp,la];
}
fn logCode(value:f64)->f64 {
    return number.round((math.log2(value)+64f64)*512f64);
}
fn fit(m:Cov,plane:f64,axis:f64,limit:f64)->List<f64> {
    if !(plane>0f64 && axis>0f64) { return []; }
    let lp=logCode(plane);
    let la=logCode(axis);
    if !(lp>=0f64 && lp<=65535f64 && la>=0f64 && la<=65535f64) { return []; }
    let col=column(m.a-plane,m.b,m.c,m.d-plane,m.e,m.f-plane);
    return packAxis(m,col,lp,la,limit);
}
// Fit an isolated eigenvalue and a repeated eigenvalue, then test the
// reconstructed binary32 tensor before accepting the compact representation.
pub fn axial(a:f64,b:f64,c:f64,d:f64,e:f64,f:f64,tolerance:f64)->List<f64> {
    let m=Cov{a:a,b:b,c:c,d:d,e:e,f:f};
    let trace=a+d+f;
    let mean=trace/3f64;
    let norm=norm2(a,b,c,d,e,f);
    let gap=1.5f64*(norm-trace*mean);
    let spread=centeredSign(m,mean)*sqrt(if gap<0f64 { 0f64 } else { gap });
    return fit(m,mean-spread/3f64,mean+spread*(2f64/3f64),tolerance*tolerance*norm);
}

// IRC1 is a little-endian stream of independently encoded 2048-row
// blocks. Each input item is one unsigned byte. Keep column descriptors
// during validation, never allocate row data from an unchecked header.
record Decoded {count:u32,data:List<f32>,}
record Column {mode:u32,field:u32,first:u32,rows:u32,at:u32,end:u32,compact:u32,}
fn planes(bytes:List<u32>,start:u32,rows:u32,i:u32,n:u32)->u32 {
    var value:u32=0;
    var p:u32=0;
    while p<n limit 4 {
        value=value|wrapping_shl(bytes.at_or(start+rows*p+i,0),8*p);
        p=p+1;
    }
    return value;
}
fn word(bytes:List<u32>,at:u32)->u32 {return planes(bytes,at,1,0,4);}
fn bound(bytes:List<u32>,at:u32)->f64 {return f64_from_f32(f32_from_bits(word(bytes,at)));}
fn masked(bytes:List<u32>,at:u32,i:u32)->Bool {
    return (bytes.at_or(at+wrapping_shr(i,3),0)&wrapping_shl(1,i&7))!=0;
}
fn maskSize(rows:u32)->u32 {return wrapping_shr(rows+7,3);}
fn checkAxes(bytes:List<u32>,col:Column)->Result<Column,String> {
    let payload=col.at+maskSize(col.rows);
    if payload>length(bytes) {return Err("Truncated splat covariance mask");}
    let padding=col.rows&7;
    if padding!=0 && wrapping_shr(bytes.at_or(payload-1,0),padding)!=0 {
        return Err("Invalid splat covariance mask");
    }
    var compact:u32=0;
    var i:u32=0;
    while i<col.rows limit 2048 {
        if masked(bytes,col.at,i) {compact=compact+1;}
        i=i+1;
    }
    let end=payload+7*compact+24*(col.rows-compact);
    if end>length(bytes) {return Err("Truncated splat covariance payload");}
    var j:u32=0;
    while j<compact && bytes.at_or(payload+2*compact+j,0)<64 limit 2048 {j=j+1;}
    if j!=compact {return Err("Invalid splat covariance direction");}
    return Ok(Column{..col,end:end,compact:compact});
}
fn finiteWord(bits:u32)->Bool {return (bits&0x7f800000)!=0x7f800000;}
fn checkColumn(bytes:List<u32>,col:Column)->Result<Column,String> {
    if col.mode==3 && col.field==4 {return checkAxes(bytes,col);}
    if col.mode<=1 {
        let n:u32=choose(col.mode==0,1,col.rows);
        let end=col.at+n*4;
        if end>length(bytes) {return Err("Truncated splat codec column");}
        if col.field<3 {
            var i:u32=0;
            while i<n && finiteWord(planes(bytes,col.at,n,i,4)) limit 2048 {i=i+1;}
            if i!=n {return Err("Splat position must be finite");}
        }
        return Ok(Column{..col,end:end});
    }
    if col.mode==2 && col.field<3 {
        let end=col.at+8+2*col.rows;
        if end>length(bytes) {return Err("Truncated splat codec column");}
        let lo=bound(bytes,col.at);
        let hi=bound(bytes,col.at+4);
        if !is_finite(lo)||!is_finite(hi)||lo>=hi {return Err("Invalid splat position bounds");}
        return Ok(Column{..col,end:end});
    }
    return Err("Invalid or missing splat codec column");
}
fn columns(bytes:List<u32>,count:u32)->Result<List<Column>,String> {
    var out:Buffer<Column>=Buffer.empty();
    var first:u32=0;
    var at:u32=8;
    var field:u32=0;
    var axialBlock:Bool=false;
    var error:String="";
    // 1954 blocks at MAX_ROWS and at most 16 tags per block.
    while first<count && error=="" limit 31264 {
        let rows:u32=choose(count-first>2048,2048,count-first);
        let col=Column{mode:bytes.at_or(at,255),field:field,first:first,rows:rows,at:at+1,end:at,compact:0};
        let checked=checkColumn(bytes,col);
        error=checked.fold(fn(c)=>"",fn(e)=>e);
        let next=checked.fold(fn(c)=>c,fn(e)=>col);
        out=out.push(next);
        at=next.end;
        if field==4 {axialBlock=col.mode==3;}
        field=if axialBlock && field==4 {7} else {if axialBlock && field==7 {11} else {field+1}};
        if field==16 {first=first+rows;field=0;axialBlock=false;}
    }
    if error!="" {return Err(error);}
    if at!=length(bytes) {return Err("Unexpected trailing splat codec data");}
    return Ok(out.freeze());
}
fn tensor(bytes:List<u32>,col:Column,i:u32)->List<f64> {
    let start=col.at+maskSize(col.rows);
    let n=col.compact;
    let code=planes(bytes,start,n,i,3);
    let lp=planes(bytes,start+3*n,n,i,2);
    let la=planes(bytes,start+5*n,n,i,2);
    return covariance(f64_from_u32(code&2047),f64_from_u32(wrapping_shr(code,11)),f64_from_u32(lp),f64_from_u32(la));
}
fn unpackAxes(bytes:List<u32>,col:Column,data:Buffer<f32>)->Buffer<f32> {
    let raw=col.at+maskSize(col.rows)+7*col.compact;
    let exact=col.rows-col.compact;
    var out:Buffer<f32>=data;
    var j:u32=0;
    var i:u32=0;
    while i<col.rows limit 2048 {
        let compact=masked(bytes,col.at,i);
        let values=if compact {tensor(bytes,col,j)} else {[]};
        let base=(col.first+i)*16;
        for k in 0..6 {
            let value=if compact {f32_from_f64(values.at_or(k,0f64))}
                else {f32_from_bits(planes(bytes,raw+k*4*exact,exact,i-j,4))};
            out=out.set(base+k+choose(k<3,4,5),value);
        }
        if compact {j=j+1;}
        i=i+1;
    }
    return out;
}
fn unpackPositions(bytes:List<u32>,col:Column,data:Buffer<f32>)->Buffer<f32> {
    var codes:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    while i<col.rows limit 2048 {
        codes=codes.push(f64_from_u32(planes(bytes,col.at+8,col.rows,i,2)));
        i=i+1;
    }
    let values=positions(codes.freeze(),bound(bytes,col.at),bound(bytes,col.at+4));
    var out:Buffer<f32>=data;
    var j:u32=col.first*16+col.field;
    for value in values {out=out.set(j,f32_from_f64(value));j=j+16;}
    return out;
}
fn unpack(bytes:List<u32>,col:Column,data:Buffer<f32>)->Buffer<f32> {
    if col.mode==3 {return unpackAxes(bytes,col,data);}
    if col.mode==2 {return unpackPositions(bytes,col,data);}
    let constant=word(bytes,col.at);
    var out:Buffer<f32>=data;
    var i:u32=0;
    while i<col.rows limit 2048 {
        let bits=if col.mode==0 {constant} else {planes(bytes,col.at,col.rows,i,4)};
        out=out.set((col.first+i)*16+col.field,f32_from_bits(bits));
        i=i+1;
    }
    return out;
}
fn label(n:u32)->String {return decimal.finite(f64_from_u32(n)).fold(fn(s)=>s,fn(unit)=>"0");}
pub fn decodeLimited(bytes:List<u32>,maxRows:u32,expectedCount:Option<u32>)->Result<Decoded,String> {
    if length(bytes)<8 {return Err("Invalid splat codec header");}
    if maxRows>4000000 {return Err("Invalid splat codec row limit");}
    if word(bytes,0)!=0x31435249 {return Err("Unsupported splat codec format");}
    let count=word(bytes,4);
    if count>maxRows {return Err("Splat codec row limit exceeded");}
    let expected=expectedCount.fold(fn(n)=>n,fn(unit)=>count);
    if expected>4000000 {return Err("Invalid expected splat row count");}
    if expected!=count {
        return Err(string_concat("Expected ",string_concat(label(expected),string_concat(" splat rows, got ",label(count)))));
    }
    var valid:Bool=true;
    for byte in bytes {valid=valid && byte<=255;}
    if !valid {return Err("Invalid splat codec byte");}
    let descriptors=columns(bytes,count)?;
    var data:Buffer<f32>=buffer_fill(count*16,0.0);
    for col in descriptors {data=unpack(bytes,col,data);}
    return Ok(Decoded{count:count,data:data.freeze()});
}
// KIT.procedural.splatCodec.decode
pub fn decode(bytes:List<u32>)->Result<Decoded,String> {return decodeLimited(bytes,4000000,None);}

// IRC1 writer. The active count may be smaller than the capacity of
// a world. Preserve all 32 bits in every lane that takes the exact path.
record Options {maxPositionError:f64,maxCovarianceError:f64,}
pub fn options()->Options {
    return Options{maxPositionError:0.0001f64,maxCovarianceError:0.004f64};
}
fn putWord(bytes:Buffer<u32>,v:u32)->Buffer<u32> {
    return bytes.push(v&255).push(wrapping_shr(v,8)&255).push(wrapping_shr(v,16)&255).push(wrapping_shr(v,24));
}
fn putPlanes(bytes:Buffer<u32>,words:List<u32>,n:u32)->Buffer<u32> {
    var out:Buffer<u32>=bytes;
    var p:u32=0;
    while p<n limit 4 {
        for w in words {out=out.push(wrapping_shr(w,p*8)&255);}
        p=p+1;
    }
    return out;
}
fn lane(data:List<f32>,start:u32,i:u32)->u32 {
    return f32_bits(data.at_or(start+i*16,0.0));
}
fn varying(data:List<f32>,start:u32,rows:u32)->Bool {
    let first=lane(data,start,0);
    var i:u32=1;
    while i<rows && lane(data,start,i)==first limit 2048 {i=i+1;}
    return i<rows;
}
fn gather(data:List<f32>,start:u32,rows:u32,mask:List<u32>)->List<u32> {
    var words:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    while i<rows limit 2048 {
        if length(mask)==0 || !masked(mask,0,i) {words=words.push(lane(data,start,i));}
        i=i+1;
    }
    return words.freeze();
}
fn putPosition(bytes:Buffer<u32>,words:List<u32>,tolerance:f64)->Buffer<u32> {
    let values=words.map(fn(w)=>f64_from_f32(f32_from_bits(w)));
    var lo:f64=values.at_or(0,0f64);
    var hi:f64=lo;
    for value in values {
        if value<lo {lo=value;}
        if value>hi {hi=value;}
    }
    let codes=quantize(values,lo,hi,tolerance);
    if length(codes)==0 {return putPlanes(bytes.push(1),words,4);}
    let minWord=f32_bits(f32_from_f64(lo));
    let maxWord=f32_bits(f32_from_f64(hi));
    let start=putWord(putWord(bytes.push(2),minWord),maxWord);
    return putPlanes(start,codes.map(fn(c)=>number.uint32(c)),2);
}
fn putLane(bytes:Buffer<u32>,data:List<f32>,start:u32,rows:u32,position:Bool,tolerance:f64)->Buffer<u32> {
    if !varying(data,start,rows) {return putWord(bytes.push(0),lane(data,start,0));}
    let words=gather(data,start,rows,[]);
    if position && rows>4 && tolerance>0f64 {return putPosition(bytes,words,tolerance);}
    return putPlanes(bytes.push(1),words,4);
}
fn fields()->List<u32> {return [4,5,6,8,9,10];}
fn exactBytes(data:List<f32>,start:u32,rows:u32)->u32 {
    var size:u32=0;
    for f in fields() {size=size+1+choose(varying(data,start+f,rows),rows*4,4);}
    return size;
}
fn valueAt(data:List<f32>,at:u32)->f64 {return f64_from_f32(data.at_or(at,0.0));}
fn fitRow(data:List<f32>,at:u32,tolerance:f64)->List<f64> {
    return axial(valueAt(data,at+4),valueAt(data,at+5),valueAt(data,at+6),
        valueAt(data,at+8),valueAt(data,at+9),valueAt(data,at+10),tolerance);
}
record Codes {dir:u32,plane:u32,axis:u32,}
record Axes {mask:List<u32>,codes:List<Codes>,}
fn fitted(data:List<f32>,start:u32,rows:u32,tolerance:f64)->Axes {
    var mask:Buffer<u32>=buffer_fill(maskSize(rows),0);
    var codes:Buffer<Codes>=Buffer.empty();
    var i:u32=0;
    while i<rows limit 2048 {
        let fitValues=fitRow(data,start+16*i,tolerance);
        if length(fitValues)==3 {
            let index=wrapping_shr(i,3);
            let bits=mask.at_or(index,0)|wrapping_shl(1,i&7);
            mask=mask.set(index,bits);
            codes=codes.push(Codes{dir:number.uint32(fitValues.at_or(0,0f64)),
                plane:number.uint32(fitValues.at_or(1,0f64)),axis:number.uint32(fitValues.at_or(2,0f64))});
        }
        i=i+1;
    }
    return Axes{mask:mask.freeze(),codes:codes.freeze()};
}
// A column group only wins when the mask, seven compact byte planes
// and the unfitted rows together beat all six independent exact lanes.
fn axesFor(data:List<f32>,start:u32,rows:u32,tolerance:f64)->List<u32> {
    if tolerance==0f64 || rows<8 {return [];}
    let exact=exactBytes(data,start,rows);
    if 1+maskSize(rows)+7*rows>=exact {return [];}
    let fitData=fitted(data,start,rows,tolerance);
    let n=length(fitData.codes);
    if n==0 || 1+maskSize(rows)+7*n+24*(rows-n)>=exact {return [];}
    var out:Buffer<u32>=buffer([3].concat(fitData.mask));
    out=putPlanes(out,fitData.codes.map(fn(c)=>c.dir),3);
    out=putPlanes(out,fitData.codes.map(fn(c)=>c.plane),2);
    out=putPlanes(out,fitData.codes.map(fn(c)=>c.axis),2);
    if n<rows {
        for f in fields() {out=putPlanes(out,gather(data,start+f,rows,fitData.mask),4);}
    }
    return out.freeze();
}
fn writeBlock(bytes:Buffer<u32>,data:List<f32>,start:u32,rows:u32,o:Options)->Buffer<u32> {
    let group=axesFor(data,start,rows,o.maxCovarianceError);
    var out:Buffer<u32>=bytes;
    for f in 0..16 {
        if f==4 {for b in group {out=out.push(b);}}
        if length(group)==0 || f<4 || f==7 || f>10 {
            out=putLane(out,data,start+f,rows,f<3,o.maxPositionError);
        }
    }
    return out;
}
fn validPositions(data:List<f32>,start:u32,rows:u32)->Bool {
    var i:u32=0;
    while i<rows && finiteWord(lane(data,start,i)) && finiteWord(lane(data,start+1,i)) &&
        finiteWord(lane(data,start+2,i)) limit 2048 {i=i+1;}
    return i==rows;
}
pub fn encodeWith(data:List<f32>,count:u32,o:Options)->Result<List<u32>,String> {
    if count>4000000 || count*16>length(data) {return Err("Splat codec needs native rows and a valid count");}
    if !is_finite(o.maxPositionError) || o.maxPositionError<0f64 {
        return Err("Splat codec position error must be finite and nonnegative");
    }
    if !is_finite(o.maxCovarianceError) || o.maxCovarianceError<0f64 || o.maxCovarianceError>0.05f64 {
        return Err("Splat codec covariance error must be in [0, 0.05]");
    }
    var bytes:Buffer<u32>=putWord(buffer([73,82,67,49]),count);
    var first:u32=0;
    var valid:Bool=true;
    while first<count && valid limit 1954 {
        let rows=choose(count-first>2048,2048,count-first);
        valid=validPositions(data,first*16,rows);
        if valid {bytes=writeBlock(bytes,data,first*16,rows,o);}
        first=first+rows;
    }
    if !valid {return Err("Splat position must be finite");}
    return Ok(bytes.freeze());
}
// KIT.procedural.splatCodec.encode
pub fn encode(data:List<f32>)->Result<List<u32>,String> {
    if (length(data)&15)!=0 {return Err("Splat codec needs native rows and a valid count");}
    return encodeWith(data,wrapping_shr(length(data),4),options());
}
