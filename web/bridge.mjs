// Studio exposes both a package API and the objects returned by load().
// Replace methods on new branches only. A frozen reference package, untouched
// data, non-enumerable properties and original descriptors remain observable.
// Graph operation names (for example 'anim.clock') may themselves contain
// dots. Escape individual keys so the path always addresses the same value.
const escapeField=field=>field.replaceAll('%','%25').replaceAll('.','%2E');
export const pathFields=path=>path.split('.').map(field=>field.replaceAll('%2E','.').replaceAll('%25','%'));
const object = value => typeof value === 'function' || value !== null && typeof value === 'object';

function copyBranch(base,children,implementation=base) {
  const properties=Object.getOwnPropertyDescriptors(base);
  for (const [name,entry] of children) {
    const descriptor=properties[name];
    if (!descriptor || !('value' in descriptor)) throw Error('Missing Studio data property '+name);
    const source=descriptor.value;
    const attached=typeof source==='function'&&Object.keys(source).length>0;
    descriptor.value=entry.children.size||attached ? copyBranch(source,entry.children,entry.fn??source) : entry.fn;
  }
  let result;
  if (typeof base==='function') {
    result=function(...args) {
      return new.target ? Reflect.construct(implementation,args,new.target===result?implementation:new.target) : Reflect.apply(implementation,this,args);
    };
    Object.setPrototypeOf(result,Object.getPrototypeOf(base));
  } else {
    result=Array.isArray(base)?[]:Object.create(Object.getPrototypeOf(base));
  }
  Object.defineProperties(result,properties);
  if (!Object.isExtensible(base)) Object.preventExtensions(result);
  return result;
}

export function connect(studio,modules,installers,compiled={}) {
  const reference=studio.load(),entries=new Map(),root={children:new Map()};
  const base={...Object.getOwnPropertyDescriptors(reference)};
  if (base.studio) throw Error('Reserved Studio namespace');
  const source=Object.defineProperties({}, {...base,studio:{value:studio}});
  let bound;
  function lookup(target,path) {
    for(const field of pathFields(path)) {
      if(!field||!object(target)||!Object.hasOwn(target,field)) throw Error('Unknown Studio path '+path);
      target=target[field];
    }
    return target;
  }
  const original=path=>lookup(source,path);
  const load=path=>bound?lookup(bound,path):entries.get(path)?.fn??original(path);
  function ink(name) {
    if (!Object.hasOwn(modules,name)) throw Error('Missing Ink build for '+name);
    return modules[name];
  }
  function compiledModule(name){
    if(Object.hasOwn(compiled,name))return compiled[name];
    return {functions:ink(name)};
  }
  const owners=new WeakMap();
  function register(path,fn,partial,part,aliasOf) {
    if (typeof fn!=='function'||typeof original(path)!=='function') throw TypeError('Expected Studio function '+path);
    if(entries.has(path))throw Error('Duplicate Studio implementation '+path);
    let branch=root,parent=source;
    const fields=pathFields(path);
    for(const [i,name] of fields.entries()) {
      if(!branch.children.has(name))branch.children.set(name,{children:new Map()});
      branch=branch.children.get(name);
      if(i+1<fields.length)parent=parent[name];
    }
    branch.fn=fn;
    const entry={path,fn,partial,part,aliasOf};
    entries.set(path,entry);
    // Only the same property of the same data object is an alias. Two
    // distinct factories may share a function but have different receivers.
    if(!aliasOf&&typeof parent==='object'){
      if(!owners.has(parent))owners.set(parent,new Map());
      const slots=owners.get(parent),name=fields.at(-1);
      if(!slots.has(name))slots.set(name,entry);
      else if(slots.get(name)?.fn!==fn||slots.get(name)?.partial!==partial)slots.set(name,null);
    }
  }
  for(const [part,install] of Object.entries(installers)) {
    install({ink,compiledModule,load,original,provide:(path,fn,{partial=false}={})=>register(path,fn,partial,part)});
  }
  // Graph nodes are also exposed under their individual tool modules.
  // Follow shared namespaces without calling accessors or changing unrelated
  // function properties. Explicit installers always own their own paths.
  function aliases(value,path,ancestors){
    if(!value||typeof value!=='object'||ArrayBuffer.isView(value)||ancestors.has(value))return;
    ancestors.add(value);
    const slots=owners.get(value);
    for(const name of Object.keys(value)){
      const desc=Object.getOwnPropertyDescriptor(value,name);
      if(!Object.hasOwn(desc,'value'))continue;
      const key=path?path+'.'+escapeField(name):escapeField(name);
      const item=slots?.get(name);
      if(item&&!entries.has(key))register(key,item.fn,item.partial,item.part,item.path);
      else aliases(desc.value,key,ancestors);
    }
    ancestors.delete(value);
  }
  aliases(reference,'',new Set());
  aliases(studio,'studio',new Set());
  let kit;
  register('studio.load',()=>kit,true,'bridge');
  bound=copyBranch(source,root.children);
  const descriptors=Object.getOwnPropertyDescriptors(bound);
  delete descriptors.studio;
  kit=Object.create(Object.getPrototypeOf(reference),descriptors);
  if(!Object.isExtensible(reference))Object.preventExtensions(kit);
  const coverage=Object.freeze(Object.fromEntries([...entries].map(([path,{part,partial,aliasOf}])=>
    [path,Object.freeze(aliasOf?{part,partial,aliasOf}:{part,partial})])));
  return Object.freeze({studio:bound.studio,load,original,coverage});
}

// Count callable paths without invoking getters or traversing cyclic graphs.
// Factory-produced methods are tested by their individual subsystem suites.
export function inventory(studio) {
  const paths=[];
  function visit(value,path,ancestors) {
    if(typeof value==='function')paths.push(path);
    if(!object(value)||ArrayBuffer.isView(value)||ancestors.has(value))return;
    ancestors.add(value);
    const descriptors=Object.getOwnPropertyDescriptors(value);
    for(const [name,descriptor] of Object.entries(descriptors)){
      if(!descriptor.enumerable||!('value' in descriptor))continue;
      const field=escapeField(name);
      visit(descriptor.value,path?path+'.'+field:field,ancestors);
    }
    ancestors.delete(value);
  }
  visit(studio,'studio',new Set());
  visit(studio.load(),'',new Set());
  return paths.sort();
}
