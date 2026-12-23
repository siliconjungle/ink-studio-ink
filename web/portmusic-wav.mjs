// Node owns file handles, byte views, ASCII fields and SHA-256. Keep PCM
// conversion bounded even for a full 32-million-sample Studio take.
const block=4096;
const encodings={pcm8:[1,8],pcm16:[1,16],pcm24:[1,24],pcm32:[1,32],float32:[3,32],float64:[3,64]};
const fields=[['description',0,256],['originator',256,32],['originatorReference',288,32],['date',320,10],['time',330,8]];
const int=(n,min,max)=>Number.isSafeInteger(n)&&n>=min&&n<=max;
const check=(ok,message)=>{if(!ok)throw new RangeError(message);};

export function installWav(I,provide){
  function extension(bwf,rate,channels,bits){
    const {description='',originator='Ink Studio',originatorReference='',date='',time='',timeReference=0}=bwf;
    const text={description,originator,originatorReference,date,time};
    if(!fields.every(([k,,size])=>typeof text[k]==='string'&&text[k].length<=size&&/^[ -~]*$/.test(text[k]))||
       date&&!/^\d{4}-\d{2}-\d{2}$/.test(date)||time&&!/^([01]\d|2[0-3]):[0-5]\d:[0-5]\d$/.test(time)||
       !(int(timeReference,0,Number.MAX_SAFE_INTEGER)||typeof timeReference==='bigint'||
         typeof timeReference==='string'&&/^\d{1,20}$/.test(timeReference)))
      throw new TypeError('Invalid Broadcast Wave origin or time reference');
    const reference=BigInt(timeReference);
    check(reference>=0n&&reference<2n**64n,'Broadcast Wave time reference exceeds 64 bits');
    const mode=I.broadcast(channels,0).mode;
    const history='A=PCM,F='+rate+',W='+bits+',M='+mode+'\r\n';
    const layout=I.broadcast(channels,history.length),out=Buffer.alloc(layout.length);
    out.write('bext',0);
    out.writeUInt32LE(layout.size,4);
    for(const [k,offset] of fields)out.write(text[k],8+offset,'ascii');
    out.writeBigUInt64LE(reference,346);
    out.writeUInt16LE(1,354);
    out.write(history,610,'ascii');
    return out;
  }
  function encodeWav(source,{encoding='pcm16',bwf}={}){
    const {sampleRate,channels,samples}=source===undefined?{}:source;
    if(!int(sampleRate,1,768000)||!int(channels,1,64)||!(Array.isArray(samples)||ArrayBuffer.isView(samples))||
      !int(samples.length,0,32000000)||!I.length_ok(samples.length,channels))
      throw new TypeError('Audio needs a sample rate, channel count and bounded interleaved samples');
    if(!Object.hasOwn(encodings,encoding))throw new RangeError('Unsupported WAV encoding '+encoding);
    const [kind,bits]=encodings[encoding],fmt=I.format(kind,bits,sampleRate,channels);
    if(bwf!==undefined&&(kind!==1||!bwf||typeof bwf!=='object'))
      throw new TypeError('Broadcast Wave export needs a PCM encoding and metadata');
    const ext=bwf===undefined?null:extension(bwf,sampleRate,channels,bits);
    const layout=I.header(kind,bits,sampleRate,channels,samples.length,ext?.length??0);
    const bytes=Buffer.alloc(layout.length);
    for(const {offset,value,width} of layout.fields)bytes.writeUIntLE(value,offset,width);
    if(ext)ext.copy(bytes,layout.extension);
    const write=fmt.floating?(bits===32?bytes.writeFloatLE:bytes.writeDoubleLE):
      bits===8?bytes.writeUInt8:bytes.writeIntLE;
    let at=layout.start;
    for(let i=0;i<samples.length;i+=block){
      const size=Math.min(block,samples.length-i),input=new Float64Array(size);
      for(let j=0;j<size;j++){
        const n=samples[i+j];
        if(typeof n!=='number')throw new RangeError('WAV encode needs finite normalized samples');
        input[j]=n;
      }
      const result=I.encode(input,fmt);
      check(result.valid,'WAV encode needs finite normalized samples');
      for(const value of result.values)at=write.call(bytes,value,at,fmt.stride);
    }
    return bytes;
  }
  function format(bytes,at,size){
    check(size>=16,'Invalid WAV format chunk');
    let kind=bytes.readUInt16LE(at);
    const channels=bytes.readUInt16LE(at+2),sampleRate=bytes.readUInt32LE(at+4),bits=bytes.readUInt16LE(at+14);
    if(kind===65534){
      check(size>=40&&bytes.readUInt16LE(at+16)>=22&&bytes.readUInt16LE(at+18)<=bits&&
        bytes.readUInt32LE(at+28)===1048576&&bytes.readUInt32LE(at+32)===2852126848&&bytes.readUInt32LE(at+36)===1905997824,
        'Unsupported WAVEFORMATEXTENSIBLE subtype');
      kind=bytes.readUInt32LE(at+24);
    }
    const fmt=I.format(kind,bits,sampleRate,channels);
    check(fmt.valid&&fmt.align===bytes.readUInt16LE(at+12)&&fmt.byteRate===bytes.readUInt32LE(at+8),
      'Unsupported WAV format. Use PCM or IEEE floating point');
    return {fmt,channels,sampleRate,bits};
  }
  function decodeWav(source,{metadata=false,preserveFloatRange=false}={}){
    if(!(source instanceof Uint8Array))throw new TypeError('WAV decoding needs bytes');
    const bytes=Buffer.from(source.buffer,source.byteOffset,source.byteLength);
    if(bytes.length<12||!I.budget(bytes.length)||bytes.toString('ascii',0,4)!=='RIFF'||bytes.toString('ascii',8,12)!=='WAVE')
      throw new TypeError('Expected a bounded little-endian RIFF/WAVE file');
    const end=I.container(bytes.length,bytes.readUInt32LE(4));
    check(end,'Truncated WAV container');
    let info,bwf;
    const chunks=[];
    for(let at=12,n=0;at<end;n++){
      check(at+8<=end&&n<65536,'Invalid WAV chunk table');
      const tag=bytes.toString('ascii',at,at+4),size=bytes.readUInt32LE(at+4);
      const {start,next,kind}=I.advance(at,size,tag,!!metadata);
      check(next<=end,'Truncated or unpadded WAV chunk '+tag);
      if(kind===1){
        check(!info,'Duplicate WAV format chunk');
        info=format(bytes,start,size);
      }else if(kind===2)chunks.push({start,size});
      else if(kind===3){
        check(!bwf&&size>=602,'Invalid Broadcast Wave metadata');
        bwf=Object.fromEntries(fields.map(([name,off,len])=>[name,bytes.toString('ascii',start+off,start+off+len).split('\0')[0]]));
        bwf.timeReference=bytes.readBigUInt64LE(start+338).toString();
        bwf.version=bytes.readUInt16LE(start+346);
      }
      at=next;
    }
    check(info&&chunks.length,'WAV needs format and data chunks');
    const {sampleRate,channels,bits,fmt}=info;
    const count=I.sample_count(chunks.map(c=>c.size),fmt.align,fmt.stride);
    check(count>=0,'Invalid WAV frame alignment or audio budget');
    const samples=new Float64Array(count);
    const read=fmt.floating?(bits===32?bytes.readFloatLE:bytes.readDoubleLE):bits===8?bytes.readUInt8:bytes.readIntLE;
    let offset=0;
    for(const {start,size} of chunks){
      for(let at=start;at<start+size;){
        const input=new Float64Array(Math.min(block,(start+size-at)/fmt.stride));
        for(let j=0;j<input.length;j++,at+=fmt.stride)input[j]=read.call(bytes,at,fmt.stride);
        const result=I.decode(input,fmt,!!preserveFloatRange);
        check(result.valid,'WAV contains a nonfinite PCM sample');
        samples.set(result.values,offset);
        offset+=input.length;
      }
    }
    return {sampleRate,channels,samples,...(bwf&&{bwf})};
  }
  function readWav(file,options){
    const fs=globalThis.process.getBuiltinModule('fs');
    check(I.budget(fs.statSync(file).size),'WAV file exceeds the audio budget');
    const bytes=fs.readFileSync(file);
    if(options?.sha256!==undefined){
      const hash=globalThis.process.getBuiltinModule('crypto').createHash('sha256').update(bytes).digest('hex');
      check(hash===options.sha256,'WAV hash does not match its reference');
    }
    return decodeWav(bytes,options);
  }
  for(const [key,fn] of Object.entries({encodeWav,decodeWav,readWav}))
    provide('studio.'+key,fn,{partial:key!=='encodeWav'});
}
