import {evaluators} from './portmedia-evaluators.mjs';

const collections=['audition','auditionProduction','reviewProducer'];
const pathFor=name=>'operations.'+(evaluators[name]?.family??'music')+'%2E'+name+'.run';
export const evaluationPaths=[...Object.keys(evaluators),...collections].map(pathFor);

// Undefined and null have distinguished slots so Ink can select defaults
// without inspecting arbitrary Studio records or copying their payloads.
function table(){
  // Slots 2 and 3 are literal defaults. Each empty record must be fresh.
  const values=[undefined,null,undefined,''];
  const slot=v=>v===undefined?0:v===null?1:values.push(v)-1;
  const read=i=>i===2?{}:values[i];
  const entries=rows=>Object.fromEntries(rows.map(x=>[read(x.key),read(x.value)]));
  return {slot,read,entries};
}
function record(fields,read){
  const value={};
  for(const field of fields){
    const item=read(field);
    if(field.key===''){
      // Spread copies own enumerable keys, including symbols and __proto__.
      Object.defineProperties(value,Object.getOwnPropertyDescriptors({...item}));
    }else value[field.key]=item;
  }
  return value;
}
export function installEvaluation({ink,load,register,local={}}){
  const bind=(name,fn)=>register(pathFor(name),fn,true);
  for(const [name,abi] of Object.entries(evaluators)){
    if(Object.hasOwn(local,name)){register(pathFor(name),local[name],false);continue;}
    function evaluate(input,context){
      abi.validate?.(input);
      const kernel=ink('portmedia_evaluation'),{slot,read}=table();
      function unpack(port){
        const x=port.fields.length?record(port.fields,f=>read(f.slot)):read(port.slot);
        if(port.service.startsWith('field:'))return x.map(row=>row[port.service.slice(6)]);
        return port.service?load(port.service)(x):x;
      }
      const request=kernel['request_'+name](abi.inputs(input,context).map(slot));
      const receiver=load(request.service)(...request.args.map(unpack));
      const result=request.method?receiver[request.method](...request.params.map(unpack)):receiver;
      const ports=kernel['output_'+name](abi.result(result,input).map(slot));
      return ports.length?record(ports,unpack):result;
    }
    bind(name,abi.inputs.length===2?evaluate:input=>evaluate(input));
  }
  function collect(takes,production,review){
    const {slot,read,entries}=table();
    const items=takes.map(t=>{
      const audio=production||review?t.value:t.audio;
      return {id:slot(t.id),production:slot(production?t.production:undefined),report:slot(production?t.report:undefined),
        audio:slot(audio),available:!!audio,stems:slot(production?t.stems:undefined),focus:slot(review?t.focus:undefined)};
    });
    const result=ink('portmedia_takes').collect(items,production,review);
    return {audio:entries(result.audio),focus:entries(result.focus),stems:entries(result.stems),
      rows:result.rows.map(x=>({id:read(x.id),production:read(x.production),report:read(x.report)}))};
  }
  bind('audition',({source,variants,options})=>{
    const {takes,report}=load('KIT.procedural.musicComposer.audition')(source,variants,options);
    const {audio}=collect(takes,false,false);
    return {value:takes.map(({audio,...rest})=>rest),audio,report};
  });
  bind('auditionProduction',({source,variants,assets,options})=>{
    const {takes,report}=load('KIT.procedural.musicProduction.audition')(source,variants,assets,options);
    const {rows,audio,stems}=collect(takes,true,false);
    return {value:rows,audio,stems,report};
  });
  bind('reviewProducer',({source,session,assets,options})=>{
    const {takes,report}=load('KIT.procedural.musicProduction.reviewProducer')(source,session,assets,options);
    const {audio,focus}=collect(takes,false,true);
    return {value:report,report,audio,focus};
  });
}
