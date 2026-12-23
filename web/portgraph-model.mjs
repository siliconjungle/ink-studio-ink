import {check,fields,record} from './portgraph-abi.mjs';

const own=(v,key)=>v!=null&&Object.hasOwn(v,key);
const codes=name=>Array.from(name,c=>c.charCodeAt(0));
function freeze(value){
  if(value&&typeof value==='object'){
    for(const child of Object.values(value))freeze(child);
    Object.freeze(value);
  }
  return value;
}

export function modelOperations(K,identifier,clone,load){
  const id=name=>identifier(name,true);
  const tableOK=(kind,name)=>kind==='world'?K.worldTable(name):K.visualTable(name);
  const valid=kind=>kind==='visual'||kind==='world';
  function validate(definition,kind){
    const {generation}=definition;
    if(generation===undefined)return;
    check(fields(generation,['version','model','sections'])&&generation.version===1&&id(generation.model)&&
      record(generation.sections),'Invalid procedural part identities');
    for(const [table,entries] of Object.entries(generation.sections)){
      check(tableOK(kind,table)&&record(entries),'Invalid procedural identity section '+table);
      for(const [key,parent] of Object.entries(entries))
        check(id(key)&&own(definition[table],key)&&(parent===null||id(parent)&&parent!==key),
          'Invalid procedural identity or split source for '+table+'/'+key);
    }
  }
  function prefab({model,revision,sections,base={},kind='visual'}={}){
    check(valid(kind)&&id(model)&&Number.isSafeInteger(revision)&&revision>0&&record(sections)&&record(base)&&
      !own(base,'generation')&&!own(base,'revision'),'A procedural prefab needs a model ID, revision and named sections');
    const definition=clone(base);
    definition.revision=revision;
    definition.generation={version:1,model,sections:{}};
    for(const [table,sources] of Object.entries(sections)){
      const batches=Array.isArray(sources)?[sources]:record(sources)?Object.values(sources):null;
      check(tableOK(kind,table)&&batches&&batches.every(Array.isArray)&&K.batchOK(batches.map(b=>b.length))&&
        (!own(definition,table)||record(definition[table])),'Invalid procedural prefab section '+table);
      const keys=new Set(),rows=[];
      for(const {batch,index} of K.parts(batches.map(b=>b.length))){
        const source=batches[batch];
        if(!(index in source))continue;
        const row=source[index];
        check(record(row)&&id(row.id)&&record(row.value)&&(row.splitFrom===undefined||
          id(row.splitFrom)&&row.splitFrom!==row.id),'Invalid procedural part in '+table);
        check(!keys.has(row.id)&&!own(definition[table],row.id),'Duplicate procedural part '+table+'/'+row.id);
        keys.add(row.id);
        rows.push(row);
      }
      definition[table]={...definition[table],...Object.fromEntries(rows.map(row=>[row.id,clone(row.value)]))};
      definition.generation.sections[table]=Object.fromEntries(rows.map(row=>[row.id,row.splitFrom??null]));
    }
    if(kind==='visual'&&!own(definition,'solids'))definition.solids={};
    return {value:freeze(definition)};
  }
  function compare({before,after,kind='visual'}){
    check(record(before)&&record(after)&&valid(kind),'Procedural identity review needs two prefab definitions of the same kind');
    validate(before,kind);
    validate(after,kind);
    const prior=before.generation,next=after.generation,sections={},conflicts=[];
    const tables=Object.keys({...prior?.sections,...next?.sections});
    for(const i of K.modelOrder(tables.map(codes))){
      const table=tables[i],left=prior?.sections[table]??{},right=next?.sections[table]??{};
      // Intern each ID once. Ink only sees ordinal handles and UTF-16 keys.
      const slots=new Map();
      for(const name of [...Object.keys(left),...Object.keys(right),...Object.values(right)])
        if(name!==null&&!slots.has(name))slots.set(name,slots.size);
      const names=[...slots.keys()];
      const members=names.map(name=>({existed:own(before[table],name),survives:own(after[table],name),
        tracked:own(left,name),next:own(right,name),parent:slots.get(right[name])??names.length}));
      const {rows,children}=K.review(members,K.modelOrder(names.map(codes)),!!prior,!!prior&&prior.model!==next?.model);
      sections[table]=Object.fromEntries(rows.map(({slot,status,start,stop,reason})=>{
        const id=names[slot];
        if(reason)conflicts.push({table,id,reason});
        return [id,{status,...(stop>start&&{descendants:children.slice(start,stop).map(index=>names[index])}),
          ...(reason&&{reason})}];
      }));
    }
    return {value:freeze({ok:!conflicts.length,from:before.revision??1,to:after.revision??1,
      ...(prior&&{fromModel:prior.model}),...(next&&{model:next.model}),sections,conflicts})};
  }
  function modifiers({source,modifiers,targets},context){
    const plan=load('KIT.meshTopology.evaluateModifiers')(source,modifiers,{diagnostics:context.modeling,
      target:id=>Object.hasOwn(targets,id)?targets[id]:undefined});
    const {stages}=plan.report;
    if(context.modeling)context.recordModeling({stages,lineage:plan.diagnosticLineage});
    const report=context.modeling?{...plan.report,stages:stages.map(({diagnostics,elapsedMs,...stage})=>{
      if(!K.stageFacing({mirror:stage.kind==='mirror',facing:!!stage.evidence?.facing,view:!!stage.evidence?.viewFrom}))return stage;
      const {facing,...evidence}=stage.evidence;
      return {...stage,evidence};
    })}:plan.report;
    return {value:plan.document,report,lineage:plan.lineage};
  }
  return {prefab,compare,modifiers};
}
