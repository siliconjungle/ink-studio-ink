import {point} from './geometry-values.mjs';

// Weak caches and column identity are observable by snapshot consumers.
export function storage(I,{original,check,record,id,finite,equal}){
  const freeze=value=>original('KIT.procedural.data.freeze')(value);
  const indexes=new WeakMap(),orders=new WeakMap(),projections=new WeakMap(),legacy=new WeakMap();
  const emptyPage=()=>({ids:[],generations:[],positions:[],velocities:[],tasks:[],details:[]});
  const vectorKey=key=>key==='positions'||key==='velocities';
  const count=({pages})=>I.population(pages.length,pages.at(-1)?.ids.length??0);
  function order(roster){
    if(!orders.has(roster))orders.set(roster,I.agent_order(roster.pages.map(page=>page.ids)));
    return orders.get(roster);
  }
  function find(roster,name){
    if(typeof name!=='string')return null;
    const hits=roster.pages.map(({ids})=>{
      if(!indexes.has(ids))indexes.set(ids,new Map(I.index_page(ids).map(({id,i})=>[id,i+1])));
      return indexes.get(ids).get(name)??0;
    });
    const slot=I.lookup_page(hits);
    return slot.p===hits.length?null:slot;
  }
  function read(roster,{p,i}){
    const page=roster.pages[p],at=I.column_at(i);
    return {...page.details[i],id:page.ids[i],generation:page.generations[i],
      position:page.positions.slice(at,at+3),velocity:page.velocities.slice(at,at+3),
      task:roster.taskNames[I.task_index(page.tasks[i])]??null};
  }
  function select(roster,name){
    const slot=find(roster,name);
    return slot&&read(roster,slot);
  }
  function atRest(roster,{p,i}){
    const page=roster.pages[p],row=page.details[i];
    if(row.mode!=='rest')return false;
    const at=I.column_at(i);
    return I.agent_rest(row.goal,page.positions.slice(at,at+row.goal.length),page.velocities.slice(at,at+row.goal.length));
  }
  function rows(roster){
    if(!projections.has(roster))projections.set(roster,freeze(Object.fromEntries(order(roster).map(s=>[s.id,read(roster,s)]))));
    return projections.get(roster);
  }
  function edit(roster){
    const pages=roster.pages.slice(),copied=new Map();
    let taskNames=roster.taskNames,serial=roster.serial,changed=false,layout=false;
    function write({p,i},key,value){
      if(!copied.has(p)){
        pages[p]=pages[p]?{...pages[p]}:emptyPage();
        copied.set(p,new Set());
      }
      const page=pages[p],columns=copied.get(p);
      if(!columns.has(key)){
        page[key]=page[key].slice();
        columns.add(key);
      }
      if(vectorKey(key)){
        const at=I.column_at(i);
        for(let axis=0;axis<3;axis++)page[key][at+axis]=value[axis];
      }else page[key][i]=value;
      changed=true;
    }
    function taskCode(task){
      if(task==null)return 0;
      const index=taskNames.indexOf(task);
      if(index>=0)return index+1;
      if(taskNames===roster.taskNames)taskNames=taskNames.slice();
      return taskNames.push(task);
    }
    function put(slot,row,before){
      const {id,generation,position,velocity,task,...details}=row;
      if(!before){
        write(slot,'ids',id);
        write(slot,'generations',generation);
      }
      if(!before||!I.same_vector(point(before.position),point(position)))write(slot,'positions',position);
      if(!before||!I.same_vector(point(before.velocity),point(velocity)))write(slot,'velocities',velocity);
      if(!before||before.task!==task)write(slot,'tasks',taskCode(task));
      if(!before||!equal(roster.pages[slot.p].details[slot.i],details))write(slot,'details',details);
    }
    return {
      update(slot,before,row){if(before!==row)put(slot,row,before)},
      add(row){
        const pos=I.slot(count({pages}));
        const generation=row.generation??I.generation(serial);
        check(Number.isSafeInteger(generation),'Agent generation limit exceeded');
        serial=I.next_serial(serial,generation);
        put(pos,{...row,generation},null);
        layout=true;
        return generation;
      },
      remove(slot){
        const p=pages.length-1,i=pages[p].ids.length-1;
        if(slot.p!==p||slot.i!==i)put(slot,read({pages,taskNames},{p,i}),null);
        if(i===0)pages.pop();
        else{
          pages[p]=Object.fromEntries(Object.entries(pages[p]).map(([key,column])=>
            [key,column.slice(0,vectorKey(key)?I.column_at(i):i)]));
          copied.delete(p);
        }
        layout=changed=true;
      },
      finish(){
        if(!changed)return roster;
        const result=freeze({version:1,pages,taskNames,serial});
        if(!layout&&orders.has(roster))orders.set(result,orders.get(roster));
        return result;
      }
    };
  }
  function get(state){
    if(state.roster)return state.roster;
    if(!legacy.has(state)){
      const draft=edit(original('KIT.world.agentStorage.empty'));
      for(const name of Object.keys(state.agents).sort())draft.add({...state.agents[name],id:name,velocity:[0,0,0],task:null});
      legacy.set(state,draft.finish());
    }
    return legacy.get(state);
  }
  function view(state){
    if(!state?.roster)return state;
    const {roster,...rest}=state;
    return Object.freeze({...rest,get agents(){return rows(roster)}});
  }
  function legacyState(state,expected){
    if(state?.format==='ink-studio/aggregate-state'&&state.format===expected?.format){
      const data=legacyState(state.data,expected.data);
      if(data===state.data)return state;
      return {...state,data:{...data,groups:data.groups.map(({velocity,...group})=>group)}};
    }
    if(!state?.roster||expected?.roster||!record(expected?.agents))return state;
    const {roster,...rest}=state;
    const entries=order(roster).map(slot=>{
      const {generation,velocity,task,...row}=read(roster,slot);
      return [slot.id,row];
    });
    return {...rest,agents:Object.fromEntries(entries)};
  }
  function validate(roster,maxAgents,validateRow){
    check(record(roster)&&roster.version===1&&Array.isArray(roster.pages)&&Array.isArray(roster.taskNames)&&
      typeof roster.serial==='number'&&I.agent_header(roster.serial,roster.pages.length,+maxAgents)&&
      roster.taskNames.every(id)&&new Set(roster.taskNames).size===roster.taskNames.length,'Invalid packed agent checkpoint');
    const names=new Set(),generations=new Set();
    for(const [p,page] of roster.pages.entries()){
      const keys=['generations','positions','velocities','tasks','details'];
      check(record(page)&&Array.isArray(page.ids)&&keys.every(key=>Array.isArray(page[key]))&&
        I.agent_page(page.ids.length,p===roster.pages.length-1,keys.map(key=>page[key].length))&&
        page.positions.every(finite)&&page.velocities.every(finite),'Invalid packed agent page');
      for(const [i,name] of page.ids.entries()){
        const generation=page.generations[i],task=page.tasks[i];
        check(id(name)&&!names.has(name)&&typeof generation==='number'&&typeof task==='number'&&
          I.agent_identity(generation,roster.serial,task,roster.taskNames.length)&&!generations.has(generation)&&
          record(page.details[i])&&['id','generation','position','velocity','task'].every(key=>!Object.hasOwn(page.details[i],key)),
          'Invalid packed agent identity or task');
        names.add(name);
        generations.add(generation);
        validateRow(name,read(roster,{p,i}));
      }
    }
    check(names.size<=maxAgents,'Agent checkpoint exceeds capacity');
    return names;
  }
  return {count,order,find,read,select,atRest,rows,edit,get,view,legacyState,validate};
}
