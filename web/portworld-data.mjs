export function worldData(I,{check,safeKey,finite}){
  const own=(obj,key)=>obj!=null&&Object.hasOwn(obj,key);
  function selector(path){
    if(typeof path==='string'){
      const message='Expected a JSON Pointer or path array';
      check(path.startsWith('/'),message);
      const tokens=I.pointer(path.slice(1).split('/').map(part=>part.split('~')));
      check(tokens.every(row=>row.valid),message);
      path=tokens.map(row=>row.value);
    }
    check(Array.isArray(path)&&I.selector_length(path.length)&&
      path.every(key=>safeKey(key)||Number.isSafeInteger(key)&&key>=0),'Invalid edit path');
    return path;
  }
  function endpoint(value){
    const parts=typeof value==='string'?value.split('/'):[];
    check(I.endpoint(parts),'Expected system/port, got '+value);
    return parts;
  }
  function portOf(source,value){
    const [key,pin]=endpoint(value);
    const ports=source.entities[key]?.ports;
    return own(ports,pin)?ports[pin]:value;
  }
  function clone(value,path){
    if(value===null||typeof value==='string'||typeof value==='boolean'||finite(value))return value;
    if(Array.isArray(value))return Array.from(value,(item,i)=>clone(item,I.child_path(path,String(i),true)));
    if(value&&typeof value==='object'&&[Object.prototype,null].includes(Object.getPrototypeOf(value))){
      const out={};
      for(const key of Object.keys(value)){
        check(I.path_key(key),path+': unsafe key '+key);
        out[key]=clone(value[key],I.child_path(path,key,false));
      }
      return out;
    }
    throw Error(path+': expected finite JSON data');
  }
  function copy(value){
    check(value!==undefined,'A world value must be JSON data');
    return clone(value,'$');
  }
  function equal(a,b){
    if(a===b)return true;
    const left=a!==null&&typeof a==='object',right=b!==null&&typeof b==='object';
    const keys=left&&right?Object.keys(a):[];
    const result=I.comparable(left,right,Array.isArray(a)===Array.isArray(b),keys.length,
      left&&right?Object.keys(b).length:0);
    return result&&keys.every(key=>own(b,key)&&equal(a[key],b[key]));
  }
  return {selector,endpoint,portOf,copy,equal};
}
