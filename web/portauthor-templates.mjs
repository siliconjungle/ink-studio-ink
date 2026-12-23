// Keep the parameter object and untouched authored branches in the caller's
// realm. Ink returns the leaf-to-root writes needed for a substitution.
export function lookTemplate(I,value,params){
  const rows=[],objects=[],keys=[],names=[],values=[];
  function visit(item,parent,key){
    const id=rows.length,array=Array.isArray(item);
    const record=!!item&&Object.getPrototypeOf(item)===Object.prototype;
    const parameter=record&&Object.hasOwn(item,'$param');
    const name=parameter?item.$param:undefined;
    const valid=parameter&&Object.keys(item).length===1&&typeof name==='string'&&Object.hasOwn(params,name);
    rows.push({parent,parameter,valid,same:valid&&params[name]===item});
    objects.push(item);keys.push(key);names.push(name);values.push(item);
    if(array)for(let i=0;i<item.length;i++)visit(item[i],id,i);
    else if(record&&!parameter)for(const [k,v] of Object.entries(item))visit(v,id,k);
  }
  visit(value,0);
  const {invalid,writes}=I.substitute(rows);
  if(invalid<rows.length)throw Error('Unknown or invalid look parameter: '+names[invalid]);
  for(const id of writes){
    const {parent,parameter}=rows[id];
    if(parameter)values[id]=params[names[id]];
    if(!id)continue;
    if(values[parent]===objects[parent]){
      const prior=objects[parent];
      values[parent]=Array.isArray(prior)?prior.slice():{...prior};
    }
    values[parent][keys[id]]=values[id];
  }
  return values[0];
}

export function styleResolver(I,K,documentView=K.authoring.data.documentView){
  const catalogs=new WeakMap();
  return function resolveStyle(source,id){
    const view=documentView(typeof source.snapshot==='function'?source.snapshot():source);
    if(!catalogs.has(view.styles))catalogs.set(view.styles,K.procedural.styles.catalog(view.styles));
    const catalog=catalogs.get(view.styles),layers=view.environment.styleRef?[view.environment.styleRef]:[];
    if(!id)return catalog.resolve(...layers);
    const index=new Map([[id,0]]),names=[id],edges=[];
    for(const name of names){
      const entity=Object.hasOwn(view.entities,name)?view.entities[name]:undefined;
      const row=[];
      for(const key of [entity?.anchor?.host,entity?.parent])if(key){
        if(!index.has(key)){index.set(key,names.length);names.push(key);}
        row.push(index.get(key));
      }
      edges.push(row);
    }
    const {order,cycle}=I.style(edges);
    for(const i of order){
      const key=names[i];
      if(!Object.hasOwn(view.entities,key))throw Error('Unknown styled entity: '+key);
      const entity=view.entities[key];
      if(entity.styleRef)layers.push(entity.styleRef);
      if(entity.appearance)layers.push(entity.appearance);
    }
    if(cycle<names.length)throw Error('Cyclic appearance relationships: '+names[cycle]);
    return catalog.resolve(...layers);
  };
}
