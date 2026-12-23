// Keep Studio's synchronous API without loading every generated runtime for
// a single operation. The linker supplies the exact exported ABI names.
export function lazyModule(open,names){
  let module;
  const read=()=>module??=open();
  const functions=Object.create(null);
  for(const name of names){
    let fn;
    functions[name]=(...args)=>{
      fn??=read().functions[name];
      if(typeof fn!=='function')throw TypeError('Missing compiled Studio function '+name);
      return fn(...args);
    };
  }
  return Object.freeze({
    functions:Object.freeze(functions),
    get compiledValues(){return read().compiledValues;},
    prepareCompiled:(...args)=>read().prepareCompiled(...args),
    callPreparedCompiled:(...args)=>read().callPreparedCompiled(...args)
  });
}
