import {sampleOperations,schemas} from './portmedia-sample-ops.mjs';
import {installCatalog} from './portmedia-catalog.mjs';

const format='ink-studio/sample-edit';
const hash=x=>typeof x==='string'&&/^[a-f0-9]{64}$/.test(x);
const check=(ok,message)=>{if(!ok)throw new RangeError(message);};
const problems=[
  '', 'Markers need unique IDs and source frames','Clip IDs must be unique','Invalid sample crossfade',
  'A join needs adjacent clips in playback order','Crossfades overlap or exceed a clip',
  'Sample edit exceeds the output PCM budget','Sample marker already exists or exceeds the marker budget',
  'Invalid sample marker','Attack, body and tail need three nonempty ranges','Unknown marker to delete',
  'Unknown sample marker ','Unknown source slice ','Invalid sample clip range','Unknown sample clip ',
  'Trim must leave a nonempty clip','Slip moves the clip outside its source','Invalid sample edit document',
  'Invalid add marker edit','Invalid move marker edit','Invalid hit split','Assembly needs one to 512 clips',
  'Invalid clip trim','Invalid clip slip','Invalid clip reverse','Invalid crossfade edit','Unknown sample edit operation'
];
function checked(state,ops=[]){
  const {issue,step,detail,doc}=state;
  if(!issue)return doc;
  let message=problems[issue];
  if(issue===11||issue===14)message+=ops[step].id;
  if(issue===12)message+=ops[step].clips[detail].slice;
  throw new RangeError(message);
}
function checkWindow({issue},options){
  if(!issue)return;
  if(issue===30)throw new RangeError('Sample render is outside the playback range');
  if(issue===31)throw new RangeError('Sample audition exceeds the output PCM budget');
  if(issue===32)throw new RangeError('Unknown sample slice '+options.slice);
  if(issue===33)throw new RangeError('Audition handles need a nonempty range of up to two seconds on each side');
  if(issue===34)throw new RangeError('Unknown audition marker '+options.marker);
  throw new RangeError(problems[issue]);
}
const integer=v=>Number.isSafeInteger(v)?v:NaN;
const optional=v=>v===undefined?-1:Number.isSafeInteger(v)&&v>=0?v:NaN;
const curve=j=>j.power?'equal-power':'linear';
const recording=({sampleRate,channels,samples})=>({rate:sampleRate,channels,frames:samples.length/channels,samples:Array.from(samples)});
const pcm=(source,w)=>({sampleRate:source.sampleRate,channels:source.channels,samples:Float64Array.from(w.data)});
const span=({firstSample,endSample,center})=>({firstSample,endSample,center});
const assetOf=asset=>asset===undefined?{}:{asset};

export function installSamples({kernels,bank,register,plain,int,audio,original,midi,normalize}){
  const fields=(row,keys)=>plain(row)&&Object.keys(row).every(k=>keys.includes(k));
  const only=(row,key)=>fields(row,schemas[key]);
  const freeze=value=>original('KIT.procedural.data.freeze')(value);
  const id=bank.takeId;
  function sourceInfo(row){
    check(only(row,'source')&&id(row.id)&&int(row.sampleRate,1,768000)&&int(row.channels,1,64)&&
      int(row.frames,1,32e6/row.channels)&&(row.asset===undefined||hash(row.asset)),'Invalid sample edit source');
    const {id:key,sampleRate,channels,frames,asset}=row;
    return {id:key,sampleRate,channels,frames,...assetOf(asset)};
  }
  function document(raw){
    check(only(raw,'document')&&raw.format===format&&raw.version===1&&Array.isArray(raw.markers)&&raw.markers.length<=4096&&
      Array.isArray(raw.clips)&&int(raw.clips.length,1,512)&&Array.isArray(raw.joins)&&raw.joins.length<raw.clips.length,problems[17]);
    const source=sourceInfo(raw.source),{frames,channels}=source,I=kernels();
    // A separate symbol table per document keeps marker metadata and unknown
    // lookup keys out of the numeric editing and rendering state.
    const ids=new Map(),names=[undefined],metadata=[{kind:'slice'}];
    function key(name){
      if(!ids.has(name)){ids.set(name,names.length);names.push(name);}
      return ids.get(name);
    }
    const leading=key('leading');
    const empty={id:0,at:0,meta:0,attack:false};
    function marker(row){
      if(!only(row,'marker')||!id(row.id)||row.id==='leading'||!int(row.at,0,frames-1)||
        !['slice','attack','body','tail'].includes(row.kind??'slice')||
        row.label!==undefined&&!(typeof row.label==='string'&&row.label.trim()&&row.label.length<=128)||
        row.strength!==undefined&&!(Number.isFinite(row.strength)&&row.strength>=0))return empty;
      const {kind='slice',label,strength}=row;
      const meta=metadata.push({kind,...(label!==undefined&&{label}),...(strength!==undefined&&{strength})})-1;
      return {id:key(row.id),at:row.at,meta,attack:false};
    }
    function clip(row,assembly){
      const slice=assembly&&only(row,'slice')&&row.slice!==undefined;
      const ok=(slice||only(row,'clip')&&int(row.from,0,frames-1)&&int(row.to,row.from+1,frames))&&
        id(row.id)&&(row.reverse===undefined||typeof row.reverse==='boolean')&&(row.slice===undefined||id(row.slice));
      return {id:ok?key(row.id):0,from:ok&&!slice?row.from:0,to:ok&&!slice?row.to:0,reverse:ok&&!!row.reverse,
        slice:slice||ok&&row.slice!==undefined?key(row.slice):0};
    }
    function join(j,edit){
      const ok=only(j,edit?'crossfade':'join')&&['linear','equal-power'].includes(j.curve??'linear')&&int(j.frames,edit?0:1,frames);
      return {left:key(j?.left),right:key(j?.right),frames:ok?j.frames:0,power:j?.curve==='equal-power'};
    }
    function action(op){
      const code=typeof op?.op==='string'?op.op:'';
      const a={code,id:key(op?.id),marker:empty,body:empty,tail:empty,clips:[],join:{left:0,right:0,frames:0,power:false},x:0,y:0,issue:0};
      switch(code){
        case 'add':{
          if(!only(op,'add'))a.issue=18;
          const {op:kind,...row}=op;
          a.marker=marker(row);
          break;
        }
        case 'move':
          if(!only(op,'move')||!int(op.at,0,frames-1))a.issue=19;
          else a.x=op.at;
          break;
        case 'delete':if(!only(op,'remove'))a.issue=10;break;
        case 'splitHit':{
          if(!only(op,'splitHit'))a.issue=20;
          const stem=typeof op.id==='string'?op.id.slice(0,43):'';
          a.body=marker({id:op.bodyId??stem+'-body',at:0,kind:'body'});
          a.tail=marker({id:op.tailId??stem+'-tail',at:0,kind:'tail'});
          a.x=optional(op.body??undefined);
          a.y=optional(op.tail??undefined);
          break;
        }
        case 'assemble':
          if(!only(op,'assemble')||!Array.isArray(op.clips)||!int(op.clips.length,1,512))a.issue=21;
          else a.clips=Array.from(op.clips,x=>clip(x,true));
          break;
        case 'trim':
          if(!only(op,'trim'))a.issue=22;
          a.x=op.head===undefined?0:integer(op.head);
          a.y=op.tail===undefined?0:integer(op.tail);
          break;
        case 'slip':
          if(!only(op,'slip'))a.issue=23;
          a.x=integer(op.frames);
          break;
        case 'reverse':if(!only(op,'remove'))a.issue=24;break;
        case 'crossfade':
          if(!only(op,'crossfade')||!int(op.frames,0,frames)||!['linear','equal-power'].includes(op.curve??'linear'))a.issue=25;
          a.join=join(op,true);
          break;
        default:a.issue=26;
      }
      return a;
    }
    const markers=Array.from(raw.markers,x=>{const m=marker(x);check(m.id,problems[8]);return m;});
    const clips=Array.from(raw.clips,x=>{const c=clip(x,false);check(c.id,problems[13]);return c;});
    const joins=Array.from(raw.joins,x=>join(x,false));
    const doc=checked(I.validate({markers,clips,joins},channels));
    const readMark=({id,meta,attack})=>({id:names[id],...metadata[meta],...(attack&&{kind:'attack'})});
    const readClip=({id,from,to,reverse,slice})=>({id:names[id],from,to,reverse,...(slice&&{slice:names[slice]})});
    const readJoin=j=>({left:names[j.left],right:names[j.right],frames:j.frames,curve:curve(j)});
    const publish=value=>freeze({format,version:1,source,markers:value.markers.map(m=>({id:names[m.id],at:m.at,...readMark(m)})),
      clips:value.clips.map(readClip),joins:value.joins.map(readJoin)});
    return {I,source,doc,leading,key,action,readMark,readClip,readJoin,publish};
  }

  function validate(raw){
    const {doc,publish}=document(raw);
    return publish(doc);
  }
  function initial(source,markers){
    return validate({format,version:1,source,markers,clips:[{id:'original',from:0,to:source.frames}],joins:[]});
  }
  function create(input,options={}){
    check(only(options,'create')&&only(options.source??{},'sourceRef')&&
      (options.detect===undefined||plain(options.detect)),'Invalid sample slice options');
    const raw=audio(input),{sampleRate,channels,samples}=raw;
    const source=sourceInfo({id:'recording',...options.source,sampleRate,channels,frames:samples.length/channels});
    const hits=options.detect===undefined?[]:kernels().attacks(recording(raw),bank.detection(raw,options.detect));
    bank.checkAttacks(hits.length);
    return initial(source,hits.map(({sample,strength})=>({id:'hit-'+sample,at:sample,kind:'attack',strength})));
  }
  function edit(previous,ops=[]){
    const {I,doc,source,leading,action,publish}=document(previous);
    check(Array.isArray(ops)&&ops.length<=512,'Sample edit needs up to 512 operations');
    const s={frames:source.frames,rate:source.sampleRate,channels:source.channels,leading};
    return publish(checked(I.execute(doc,Array.from(ops,action),s),ops));
  }
  function open(input,raw){
    const pcm=audio(input),state=document(raw),{sampleRate,channels,frames}=state.source;
    check(pcm.sampleRate===sampleRate&&pcm.channels===channels&&pcm.samples.length===frames*channels,
      'PCM does not match the sample edit source');
    return {...state,r:recording(pcm)};
  }
  function render(input,raw,options={}){
    check(only(options,'render'),'Invalid sample render options');
    const {I,r,doc,leading,key,source,readMark,readClip,readJoin}=open(input,raw);
    const slice=options.slice===undefined?0:key(options.slice);
    const result=I.render(r,doc,leading,slice,integer(options.firstSample===undefined?0:options.firstSample),optional(options.endSample));
    checkWindow(result.value,options);
    const {firstSample,endSample}=result.value;
    const slices=result.regions.map(({marker,to})=>({...readMark(marker),from:marker.at,to}));
    const clips=result.rows.map(({clip,start,end})=>({
      ...(slice?{...readMark(result.selected),from:clip.from,to:clip.to}:readClip(clip)),start,end}));
    const joins=result.joins.map(({fade,at})=>({...readJoin(fade),at}));
    return {value:pcm(source,result.value),report:{source,firstSample,endSample,gain:result.gain,slices,clips,joins}};
  }
  function audition(input,raw,options={}){
    check(only(options,'audition')&&(options.marker!==undefined?options.left===undefined&&options.right===undefined:
      id(options.left)&&id(options.right)),'Choose a source marker or an adjacent clip join');
    const {I,r,source,doc,key}=open(input,raw);
    const {marker,left,right}=options;
    const {edited,dry,gain,fade}=I.audition(r,doc,{marker:marker===undefined?0:key(marker),left:key(left),right:key(right),
      before:optional(options.before),after:optional(options.after)});
    checkWindow(edited,options);
    const value=pcm(source,edited);
    if(marker!==undefined)return {value,report:{...span(edited),marker,source}};
    checkWindow(dry,options);
    return {value,hardCut:pcm(source,dry),report:{edited:span(edited),dry:span(dry),gain,source,left,right,
      overlap:fade.frames,curve:fade.frames?curve(fade):null}};
  }
  const sampleEdit={create,validate,edit,render,audition};
  const catalog=installCatalog({kernels,fields,only,plain,id,int,hash,audio,midi,normalize,freeze,initial,check});
  const api={sampleEdit,...catalog};
  for(const [group,methods] of Object.entries(api))for(const [name,fn] of Object.entries(methods))
    register(group+'.'+name,fn,fn!==render&&fn!==audition);
  sampleOperations((name,fn,partial)=>register('operations.'+name.replace('.','%2E')+'.run',fn,partial),api);
}
