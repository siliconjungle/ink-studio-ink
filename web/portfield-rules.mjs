import {hash} from './portfield-sample.mjs';
import {json as clone} from './portfield-data.mjs';

export function installRules({ink,load,provide}){
  const freeze=value=>load('KIT.procedural.data.freeze')(value);
  const I=ink('portfield_rules'),S=ink('portfield_sample');
  const integer = (n, min, max) => Number.isSafeInteger(n) && n >= min && n <= max,
    name = v => typeof v === 'string' && v.length > 0 && v.length <= 180,
    validWeight = v => Number.isFinite(v) && v > 0 && v <= 1e6;
  function rewriteGraph(input, rawRules, { maxNodes = 12000, maxEdges = 60000, ...options } = {}) {
    if (!integer(maxNodes, 1, 20000) || !integer(maxEdges, 1, 100000) ||
      !Array.isArray(input?.nodes) || input.nodes.length > maxNodes || !Array.isArray(input.edges) ||
      input.edges.length > maxEdges || !Array.isArray(rawRules) || !integer(rawRules.length, 1, 128))
      throw new Error('Graph rewriting needs bounded labeled nodes, edges and rules');
    const nodes = new Map(),
      edges = new Map(),
      edgeKey = ({ from, to, type }) => JSON.stringify([from, to, type]);
    function placeEdge(raw) {
      const { from, to, type } = raw;
      const entry = { from, to, type, data: clone(raw.data ?? {}) };
      const key = edgeKey(entry);
      if (!edges.has(key) && edges.size >= maxEdges) throw new Error('Graph rewrite exceeds its edge budget');
      edges.set(key, entry);
    }
    for (const entry of input.nodes) {
      if (!name(entry?.id) || !name(entry.type) || nodes.has(entry.id)) throw new Error('Graph rewrite nodes need unique IDs and types');
      nodes.set(entry.id, { id: entry.id, type: entry.type, data: clone(entry.data ?? {}) });
    }
    for (const edge of input.edges) {
      if (!nodes.has(edge?.from) || !nodes.has(edge?.to) || !name(edge.type) || edges.has(edgeKey(edge)))
        throw new Error('Graph rewrite edges need distinct valid definitions');
      placeEdge(edge);
    }
    function pattern(part, replacing) {
      if (!Array.isArray(part?.nodes) || !integer(part.nodes.length, replacing ? 0 : 1, 16) ||
        !Array.isArray(part.edges) || part.edges.length > 128)
        throw new Error('Graph rewrite patterns need bounded nodes and edges');
      const keys = new Set();
      for (const vertex of part.nodes) {
        if (!name(vertex?.key) || keys.has(vertex.key) || (vertex.type !== undefined && !name(vertex.type)) ||
          (!replacing && vertex.data !== undefined)) throw new Error('Invalid graph rule vertex');
        keys.add(vertex.key);
      }
      for (const edge of part.edges) {
        if (!keys.has(edge?.from) || !keys.has(edge?.to) || ((replacing || edge.type !== undefined) && !name(edge.type)))
          throw new Error('Invalid graph rule edge');
      }
      return { ...part, keys };
    }
    const rules = rawRules.map(spec => {
      if (!name(spec?.id) || !validWeight(spec.weight ?? 1)) throw new Error('Graph rewrite rules need IDs and positive weights');
      const find = pattern(spec.find,false), replace = pattern(spec.replace,true);
      for (const vertex of replace.nodes) {
        if (!find.keys.has(vertex.key) && !name(vertex.type)) throw new Error('New graph nodes need types');
      }
      return { id: spec.id, weight: spec.weight ?? 1, find, replace };
    });
    if (new Set(rules.map(rule => rule.id)).size !== rules.length) throw new Error('Rewrite rule IDs must be unique');
    const { seed = 0, steps = 48, maxChecks = 2500000 } = options;
    if (!Array.isArray(rules) || !integer(rules.length, 1, 128) ||
      !Number.isSafeInteger(seed) || !integer(steps, 0, 10000) || !integer(maxChecks, 1, 30000000))
      throw new Error('Rewriting needs a rule list, integer seed and work limits');
    const words=[undefined],ids=new Map([[undefined,0]]);
    function token(word){
      if(!ids.has(word)) ids.set(word,words.push(word)-1);
      return ids.get(word);
    }
    const payload=[undefined],data=v=>v==null?0:payload.push(v)-1;
    const edge=(e,keys)=>({a:keys.get(e.from),b:keys.get(e.to),kind:token(e.type),data:data(e.data)});
    const patterns=rules.map(({find,weight})=>{
      const keys=new Map(find.nodes.map((n,i)=>[n.key,i]));
      return {kinds:find.nodes.map(v=>token(v.type)),edges:find.edges.map(e=>edge(e,keys)),weight};
    });
    const names=new Map([...nodes.keys()].map(k=>[k,token(k)]));
    let graph={nodes:[...nodes.values()].map(v=>({id:token(v.id),kind:token(v.type),data:data(v.data)})),
      edges:[...edges.values()].map(e=>edge(e,names))};
    const limits={nodes:maxNodes,edges:maxEdges,checks:maxChecks},key=hash(S,'procedural-rewrite',seed);
    const history=[],word=i=>words[i];
    let status='limit',checks=0,cursor=0;
    while(history.length<steps){
      // The matcher addresses slots in insertion order. Edits use stable IDs.
      const slots=new Map(graph.nodes.map((v,i)=>[v.id,i])),adj=graph.nodes.map(()=>[]);
      for(const e of graph.edges)adj[slots.get(e.a)].push({...e,a:slots.get(e.a),b:slots.get(e.b)});
      const draw=I.pickRule({kinds:graph.nodes.map(v=>v.kind),edges:adj},patterns,key,checks,cursor,maxChecks);
      checks=draw.checks;
      if(checks>maxChecks){checks=maxChecks;status='budget';break;}
      const rule=rules[draw.rule];
      if(!rule){status='complete';break;}
      cursor=draw.cursor;
      const picks=draw.picks.map(i=>graph.nodes[i].id);
      const matched=new Map(rule.find.nodes.map((v,i)=>[v.key,picks[i]])),keys=new Map();
      const fresh=new Map();
      for(const v of rule.replace.nodes){
        let id=matched.get(v.key);
        if(id===undefined){
          id=words.push(undefined)-1;
          fresh.set(id,v.key);
        }
        keys.set(v.key,id);
      }
      const replace={nodes:rule.replace.nodes.map(v=>({id:keys.get(v.key),kind:token(v.type),data:data(v.data)})),
        edges:rule.replace.edges.map(e=>edge(e,keys))};
      const out=I.editGraph(graph,patterns[draw.rule],picks,replace,checks,limits);
      if(out.error===1){status='budget';break;}
      if(out.error===2)throw new Error('Graph rewrite exceeds its node budget');
      if(out.error===3)throw new Error('Graph rewrite exceeds its edge budget');
      const taken=new Set();
      for(const {id} of out.nodes){
        if(fresh.has(id)){
          const chars=JSON.stringify([rule.id,fresh.get(id)]).split('').map(c=>c.charCodeAt(0));
          const base='generated:'+history.length+':'+I.label(chars).toString(16);
          words[id]=base;
          for(let suffix=1;taken.has(words[id]);suffix++)words[id]=base+':'+suffix;
        }
        taken.add(word(id));
      }
      for(const v of [...replace.nodes,...replace.edges])if(v.data)payload[v.data]=clone(payload[v.data]);
      checks=out.checks;
      graph={nodes:out.nodes,edges:out.edges};
      history.push({rule:rule.id,matched:out.matched.map(word),remaining:out.remaining.map(word)});
    }
    return freeze({status,nodes:graph.nodes.map(v=>({id:word(v.id),type:word(v.kind),data:payload[v.data]??{}})),
      edges:graph.edges.map(e=>({from:word(e.a),to:word(e.b),type:word(e.kind),data:payload[e.data]??{}})),
      history,work:{steps:history.length,checks}});
  }
  provide('KIT.procedural.grammar.rewriteGraph',rewriteGraph);
}
