const MAGIC=0x31435249, LIMIT=4_000_000, BLOCK=2048, COV=[4,5,6,8,9,10];
const valid=n=>Number.isSafeInteger(n)&&n>=0&&n<=LIMIT;
const viewOf=a=>new DataView(a.buffer,a.byteOffset,a.byteLength);
const marked=(bytes,start,i)=>bytes[start+(i>>3)]&(1<<(i&7));

function put(bytes,at,n,j,width,word){
  for(let p=0;p<width;p++)bytes[at+p*n+j]=word>>>(8*p);
}
function get(bytes,at,n,j,width){
  let word=0;
  for(let p=0;p<width;p++)word|=bytes[at+p*n+j]<<(8*p);
  return word;
}
function constant(words,start,n){
  for(let i=1;i<n;i++)if(words[start+i*16]!==words[start])return false;
  return true;
}

// A single covariance tag replaces six ordinary columns. Failed fits are
// transposed separately so their original float bit patterns survive.
function packCovariance(I,data,words,base,n,error,bytes,start){
  if(n<8||!error)return false;
  const varying=COV.filter(f=>!constant(words,base+f,n)).length;
  const budget=30+4*(n-1)*varying, mask=Math.ceil(n/8);
  if(1+mask+7*n>=budget)return false;
  const fits=[],raw=[];
  bytes.fill(0,start+1,start+1+mask);
  for(let i=0;i<n;i++){
    const k=base+i*16;
    const fit=I.axial(data[k+4],data[k+5],data[k+6],data[k+8],data[k+9],data[k+10],error);
    if(!fit.length){raw.push(k);continue;}
    bytes[start+1+(i>>3)]|=1<<(i&7);
    fits.push(fit);
  }
  const m=fits.length,size=1+mask+7*m+24*raw.length;
  if(!m||size>=budget)return false;
  bytes[start]=3;
  let at=start+1+mask;
  for(let i=0;i<m;i++){
    const [dir,plane,axis]=fits[i];
    put(bytes,at,m,i,3,dir);
    put(bytes,at+3*m,m,i,2,plane);
    put(bytes,at+5*m,m,i,2,axis);
  }
  at+=7*m;
  for(const f of COV){
    for(let i=0;i<raw.length;i++)put(bytes,at,raw.length,i,4,words[raw[i]+f]);
    at+=4*raw.length;
  }
  return at;
}

function unpackCovariance(I,bytes,start,base,n,data,words){
  const at=start+Math.ceil(n/8);
  if(at>bytes.length)throw new RangeError('Truncated splat covariance mask');
  if(n%8&&bytes[at-1]>>>(n%8))throw new TypeError('Invalid splat covariance mask');
  let m=0;
  for(let i=0;i<n;i++)if(marked(bytes,start,i))m++;
  const raw=at+7*m,end=raw+24*(n-m);
  if(end>bytes.length)throw new RangeError('Truncated splat covariance payload');
  for(let j=0;j<m;j++)if(bytes[at+2*m+j]>=64)throw new TypeError('Invalid splat covariance direction');
  if(!data)return end;
  let j=0,k=0;
  for(let i=0;i<n;i++){
    const offset=base+16*i;
    if(marked(bytes,start,i)){
      const dir=get(bytes,at,m,j,3);
      const values=I.covariance(dir&2047,dir>>>11,get(bytes,at+3*m,m,j,2),get(bytes,at+5*m,m,j,2));
      for(let f=0;f<6;f++)data[offset+COV[f]]=values[f];
      j++;
    }else{
      for(let f=0;f<6;f++)words[offset+COV[f]]=get(bytes,raw+4*f*(n-m),n-m,k,4);
      k++;
    }
  }
  return end;
}

export function codec(I){
  function maxEncodedBytes(count){
    if(!valid(count))throw new RangeError('Invalid splat codec row count');
    return I.maxEncodedBytes(count);
  }
  function encode(data,count=data?.length/16,{maxPositionError=0.0001,maxCovarianceError=0.004}={}){
    if(!(data instanceof Float32Array)||!valid(count)||16*count>data.length)
      throw new RangeError('Splat codec needs native rows and a valid count');
    if(!Number.isFinite(maxPositionError)||maxPositionError<0)
      throw new RangeError('Splat codec position error must be finite and nonnegative');
    if(!Number.isFinite(maxCovarianceError)||maxCovarianceError<0||maxCovarianceError>0.05)
      throw new RangeError('Splat codec covariance error must be in [0, 0.05]');
    const words=new Uint32Array(data.buffer,data.byteOffset,16*count);
    const bytes=new Uint8Array(16+64*Math.min(count,BLOCK)),view=viewOf(bytes),blocks=[];
    let length=8;
    for(let first=0;first<count;first+=BLOCK){
      const base=first*16,n=Math.min(count-first,BLOCK);
      let at=0,packed=false;
      for(let f=0;f<16;f++){
        if(f===4){
          packed=packCovariance(I,data,words,base,n,maxCovarianceError,bytes,at);
          if(packed)at=packed;
        }
        if(packed&&COV.includes(f))continue;
        const start=base+f;
        if(constant(words,start,n)){
          if(f<3&&!Number.isFinite(data[start]))throw new TypeError('Splat position must be finite');
          bytes[at++]=0;
          view.setUint32(at,words[start],true);
          at+=4;
          continue;
        }
        if(f<3){
          const column=[];
          let lo=Infinity,hi=-Infinity;
          for(let i=0;i<n;i++){
            const x=data[start+16*i];
            if(!Number.isFinite(x))throw new TypeError('Splat position must be finite');
            column.push(x);
            lo=Math.min(lo,x);
            hi=Math.max(hi,x);
          }
          if(n>4&&maxPositionError>0&&!column.some(x=>Object.is(x,-0))){
            const codes=I.quantize(column,lo,hi,maxPositionError);
            if(codes.length){
              bytes[at++]=2;
              view.setFloat32(at,lo,true);
              view.setFloat32(at+4,hi,true);
              at+=8;
              for(let i=0;i<n;i++)put(bytes,at,n,i,2,codes[i]);
              at+=2*n;
              continue;
            }
          }
        }
        bytes[at++]=1;
        for(let i=0;i<n;i++)put(bytes,at,n,i,4,words[start+16*i]);
        at+=4*n;
      }
      blocks.push(bytes.slice(0,at));
      length+=at;
    }
    const out=new Uint8Array(length),header=viewOf(out);
    header.setUint32(0,MAGIC,true);
    header.setUint32(4,count,true);
    let offset=8;
    for(const block of blocks){out.set(block,offset);offset+=block.length;}
    return out;
  }

  function decode(bytes,{maxRows=LIMIT,expectedCount}={}){
    if(!(bytes instanceof Uint8Array)||bytes.length<8)throw new TypeError('Invalid splat codec header');
    if(!valid(maxRows))throw new RangeError('Invalid splat codec row limit');
    const view=viewOf(bytes);
    if(view.getUint32(0,true)!==MAGIC)throw new TypeError('Unsupported splat codec format');
    const count=view.getUint32(4,true);
    if(count>maxRows)throw new RangeError('Splat codec row limit exceeded');
    if(expectedCount!==undefined){
      if(!valid(expectedCount))throw new RangeError('Invalid expected splat row count');
      if(count!==expectedCount)throw new RangeError(`Expected ${expectedCount} splat rows, got ${count}`);
    }
    function visit(data){
      const words=data&&new Uint32Array(data.buffer);
      let at=8;
      for(let first=0;first<count;first+=BLOCK){
        const base=first*16,n=Math.min(BLOCK,count-first);
        let packed=false;
        for(let f=0;f<16;f++){
          if(packed&&COV.includes(f))continue;
          const tag=bytes[at++];
          if(f===4&&tag===3){
            at=unpackCovariance(I,bytes,at,base,n,data,words);
            packed=true;
            continue;
          }
          if(tag===0||tag===1){
            const size=tag===0?4:4*n;
            if(at+size>bytes.length)throw new RangeError('Truncated splat codec column');
            if(words||f<3){
              const initial=tag===0?view.getUint32(at,true):0;
              for(let i=0;i<n;i++){
                const word=tag===0?initial:get(bytes,at,n,i,4);
                if(f<3&&(word&0x7f800000)===0x7f800000)throw new TypeError('Splat position must be finite');
                if(words)words[base+16*i+f]=word;
                else if(tag===0)break;
              }
            }
            at+=size;
          }else if(tag===2&&f<3){
            if(at+8+2*n>bytes.length)throw new RangeError('Truncated splat codec column');
            const lo=view.getFloat32(at,true),hi=view.getFloat32(at+4,true);
            if(!Number.isFinite(lo)||!Number.isFinite(hi)||lo>=hi)throw new TypeError('Invalid splat position bounds');
            at+=8;
            if(data){
              const codes=Array.from({length:n},(_,i)=>get(bytes,at,n,i,2));
              const values=I.positions(codes,lo,hi);
              for(let i=0;i<n;i++)data[base+16*i+f]=values[i];
            }
            at+=2*n;
          }else throw new TypeError('Invalid or missing splat codec column');
        }
      }
      if(at!==bytes.length)throw new TypeError('Unexpected trailing splat codec data');
    }
    visit(null);
    const data=new Float32Array(16*count);
    visit(data);
    return {data,count};
  }
  return {encode,decode,maxEncodedBytes};
}

export function installCodec({provide},I){
  for(const [name,fn] of Object.entries(codec(I)))provide('KIT.procedural.splatCodec.'+name,fn);
}
