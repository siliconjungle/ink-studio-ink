export const list=v=>Array.isArray(v)||ArrayBuffer.isView(v)&&typeof v.length==='number';
export const record=v=>v!==null&&typeof v==='object'&&!Array.isArray(v);
export const fields=(v,keys)=>record(v)&&Object.keys(v).every(k=>keys.includes(k));
export const label=v=>typeof v==='string'&&v.length>0&&v.length<=96;
export const integer=(n,lo,hi)=>Number.isSafeInteger(n)&&n>=lo&&n<=hi;
export function all(v,check){
  if(!list(v))return false;
  for(let i=0;i<v.length;i++)if(!check(v[i]))return false;
  return true;
}
export function check(ok,message){if(!ok)throw Error(message);}
function unwrap(value){
  if(value?.status===undefined||!record(value)||!('value' in value||'reason' in value))return value;
  check(value.status==='ok','Simulation probe is '+value.status+(value.reason?' ('+value.reason+')':''));
  return value.value;
}
// Object access and JSON Pointer escaping are part of the foreign record ABI.
export function pointer(path){
  if(typeof path==='string'){
    check(path.startsWith('/')&&!/~(?![01])/u.test(path),'Expected a JSON Pointer or path array');
    path=path.slice(1).split('/').map(k=>k.replace(/~1/g,'/').replace(/~0/g,'~'));
  }
  check(Array.isArray(path)&&path.length&&path.length<=64&&path.every(k=>
    typeof k==='string'&&k.length&&!['__proto__','prototype','constructor'].includes(k)||
    Number.isSafeInteger(k)&&k>=0),'Invalid edit path');
  return path;
}
export function readPointer(value,path){
  for(const key of path){
    if(value==null||!Object.hasOwn(value,key)){value=undefined;break;}
    value=value[key];
  }
  return value;
}
export function select(source,path){
  let value=unwrap(source);
  if(path!==undefined)value=unwrap(readPointer(value,pointer(path)));
  check(value!=null,'Simulation output path is unavailable');
  return value;
}
