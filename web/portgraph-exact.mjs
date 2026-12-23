export {native,pair} from './animation-timecode.mjs';

export function timeServices(load){
  // Resolve lazily after linker installation, including the frame registry.
  return Object.fromEntries(['read','seconds','div','mul','requireFrame','index','period','roundDown','compare','add','sub']
    .map(name=>{
      let fn;
      return [name,(...args)=>(fn??=load('KIT.procedural.takeTime.'+name))(...args)];
    }));
}
