// Closures expose live simulation port values and query callbacks. Ink
// determines causal ordering, fan-in, output provenance and ring retention.
export function beginFactory(I,{check,record,id,own,freeze,buffered,equal,copy,endpoint}){
  const refs=values=>I.refs([...new Set(values)]);
  const carries=(v,type)=>type==='event'?v.length>0:type==='vec3'?v.some(Boolean):v!==0;
  return function begin(previous,tick,ports,incoming,{limit,inspection}){
    const pending=[],retained=new Map(previous.nodes.map(row=>[row.id,row]));
    const outputs={...previous.outputs},inputs={...previous.inputs},manual={...previous.manual},
      delays={...previous.delays},buffers={...previous.buffers},actions={...previous.actions},delayed={};
    let staged={},ordinal=0;
    const balances=inspection&&new Map(previous.nodes.filter(row=>row.type==='state'&&row.kind==='account-balance')
      .map(row=>[row.data.account,row]));
    const reducers=new Map();
    for(const edge of incoming.values())if(buffered(edge)){
      if(!reducers.has(edge.from))reducers.set(edge.from,[]);
      reducers.get(edge.from).push(edge);
    }
    function add(type,system,kind,data,parents=[],location={}){
      const index=ordinal++,ref='c.'+tick+'.'+index;
      check(Array.isArray(parents)&&parents.every(p=>typeof p==='string')&&I.earlier_refs(tick,index,parents),
        'Invalid or forward causal reference');
      const row=freeze({id:ref,tick,type,system,kind,data:copy(data),parents:refs(parents),...location});
      const slot=I.ring_index(index,limit);
      if(pending[slot])retained.delete(pending[slot].id);
      pending[slot]=row;
      retained.set(ref,row);
      return ref;
    }
    function input(name,port,value,sample,location){
      const parents=sample.parents,before=retained.get(inputs[port]);
      const data={value,source:sample.source??null,delay:sample.delay??0,sample:sample.mode??'hold',
        ...(sample.latencyTicks!==undefined&&{latencyTicks:sample.latencyTicks})};
      if(before?.type==='input'&&equal(before.data,data)&&equal(before.parents,parents))return before.id;
      return inputs[port]=add('input',name,'signal-sampled',data,parents,{port,...location});
    }
    const delayedRefs=port=>delays[port]?.[0]??[];
    function held(port,edge,live){
      if(!edge)return manual[port]??[];
      if(edge.delay)return delayedRefs(port);
      const ref=(live?staged:outputs)[edge.from];
      return ref?[ref]:[];
    }
    function collect(port,parents){
      if(parents.length)buffers[port]=refs([...(buffers[port]??[]),...parents]);
    }
    function consume(port,retain=false){
      const parents=buffers[port]??[];
      if(!retain)delete buffers[port];
      return parents;
    }
    function publish(port,value,early=false){
      if(!staged[port])return;
      for(const edge of reducers.get(port)??[]){
        if(Boolean(edge.earlyEvent)!==early||!carries(value,ports.inputs[edge.to].type))continue;
        if(edge.delay)delayed[edge.to]=refs([...(delayed[edge.to]??[]),staged[port]]);
        else collect(edge.to,[staged[port]]);
      }
    }
    function scope(system,values,sources,query,{root,substep,queryTick=tick,queryTime}={}){
      const attached=Object.create(null),observed=Object.create(null);
      const location=substep===undefined?{}:{substep};
      const actionCauses=root?[root]:own(actions,system)?actions[system]:[];
      function sample(key){
        check(own(values,key),'Unknown causal input '+system+'/'+key);
        return observed[key]??=input(system,system+'/'+key,values[key],sources[key],location);
      }
      const all=()=>refs([...actionCauses,...Object.keys(values).map(sample)]);
      const api=Object.freeze({
        input:sample,
        previous(key){return outputs[system+'/'+key]??null},
        record(kind,data,{inputs=[],causes=[],outputs=[]}={}){
          check(id(kind)&&record(data)&&[inputs,causes,outputs].every(Array.isArray)&&
            causes.every(p=>typeof p==='string'&&I.valid_reference(p))&&outputs.every(key=>own(ports.outputs,system+'/'+key)),
            'Invalid causal decision');
          const ref=add('decision',system,kind,data,[...actionCauses,...inputs.map(sample),...causes],location);
          for(const key of outputs)attached[key]=ref;
          return ref;
        },
        read(field,at,args){
          const result=query.probe(field,at,{...args,explain:true});
          const cause=add('reading',system,'field-read',{field,at:at??null,queryTick,...(queryTime!==undefined&&{queryTime}),result},
            [],location);
          return {result,cause};
        }
      });
      return {api,emitParents:all,all,attached,location};
    }
    function output(system,key,value,source,previousValue){
      const port=system+'/'+key,before=outputs[port],cause=source.attached[key],type=ports.outputs[port].type;
      const event=type==='event',sum=!!reducers.get(port)?.some(edge=>edge.sample==='sum');
      const pulse=(event||sum)&&carries(value,type);
      const basis=I.output_basis(!!before,!!cause,event,sum,pulse,!!before&&!cause&&!pulse&&equal(previousValue,value),retained.has(before));
      staged[port]=basis==='reuse'?before:add('output',system,'signal-published',{value},
        cause?[cause]:basis==='held'?[before]:source.all(),{port,basis,...source.location});
    }
    function completePhase(){Object.assign(outputs,staged);staged={}}
    function balance(before,after,transfer,at){
      const {name:account,resource,units}=after,system=endpoint(account)[0],last=balances.get(account);
      const detail={account,resource,units,at};
      const prior=last&&equal(last.data.balance,before.balance)?last.id:
        add('state',system,'balance-before-transfer',{...detail,balance:before.balance},[],{basis:'observed'});
      const balance=after.balance,ref=add('state',system,'account-balance',{...detail,balance,
        previous:before.balance},[prior,transfer],{basis:'settled-transfer'});
      balances.set(account,{id:ref,data:{balance}});
    }
    function finish(){
      completePhase();
      for(const [port,descriptor] of Object.entries(ports.inputs))if(descriptor.type==='event')delete manual[port];
      for(const edge of incoming.values())if(edge.delay&&!edge.crossing){
        const parents=buffered(edge)?delayed[edge.to]??[]:outputs[edge.from]?[outputs[edge.from]]:[];
        delays[edge.to]=[...delays[edge.to].slice(1),parents];
      }
      const {start,dropped}=I.retention(limit,previous.nodes.length,ordinal,previous.dropped);
      const nodes=previous.nodes.concat(pending.slice(start),pending.slice(0,start)).slice(-limit);
      return freeze({nodes,dropped,outputs,inputs,manual,delays,buffers,actions});
    }
    return {scope,output,completePhase,publish,collect,consume,held,delayedRefs,finish,publication:port=>staged[port],
      ...(inspection&&{balance}),ran:name=>{delete actions[name]},
      action(system,ref){actions[system]=refs([...(own(actions,system)?actions[system]:[]),ref])},
      manual(port,ref,append){manual[port]=append?refs([...(manual[port]??[]),ref]):[ref]},
      command:(system,item)=>add('command',system,'scheduled-command',{action:item.action,args:item.args,
        ...(item.id!==undefined&&{commandId:item.id})}),
      eventReference(id){for(const row of retained.values())if(row.event===id)return row.id},
      event:(row,causes,location,basis)=>add('event',row.system,row.kind,row,causes,{event:row.id,basis,...location})};
  };
}
