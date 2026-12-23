import {hash} from './portfield-sample.mjs';
export function installGrammar({ink,load,provide}){
  const I=ink('portfield_rewrite'),S=ink('portfield_sample');
  const keyOK=v=>typeof v==='string'&&v.length>0&&v.length<=120;
  function children(layout,{partType='grammarPart',socketType='grammarSocket'}={}){
    if(!Array.isArray(layout?.parts)||!Array.isArray(layout?.sockets)||!keyOK(partType)||!keyOK(socketType))
      throw new Error('Shape grammar: retained children need an expanded layout and named types');
    return I.children(layout.parts.length,layout.sockets.length).map(({socket,index})=>{
      const parameters=(socket?layout.sockets:layout.parts)[index];
      return {key:parameters.key,type:socket?socketType:partType,parameters};
    });
  }
  const integer = (n, min, max) => Number.isSafeInteger(n) && n >= min && n <= max,
    scalar = v => v === null || typeof v === 'boolean' || typeof v === 'string' && v.length <= 1000 || Number.isFinite(v),
    name = v => typeof v === 'string' && v.length > 0 && v.length <= 180,
    validWeight = v => Number.isFinite(v) && v > 0 && v <= 1e6;
  function cells(raw, minimum = 1, maximum = 512) {
    if (!Array.isArray(raw) || !integer(raw.length, minimum, maximum))
      throw new Error('Rewrite rules need rectangular scalar rows');
    const rows = raw.map(row => typeof row === 'string' ? [...row] : Array.isArray(row) ? row.slice() : null),
      width = rows[0]?.length;
    if (!integer(width, minimum, maximum) || rows.some(row => !row || row.length !== width || !row.every(scalar)))
      throw new Error('Rewrite rules need equally sized scalar rows');
    return rows;
  }
  function rewriteGrid(input, rawRules, { wildcard = '*', keep = '=', pinned = [], wrap = false, ...options } = {}) {
    const rows = cells(input),
      height = rows.length, width = rows[0].length;
    if (!scalar(wildcard) || !scalar(keep) || wildcard === keep || typeof wrap !== 'boolean' ||
      !Array.isArray(pinned) || pinned.length > width * height || !Array.isArray(rawRules) || !integer(rawRules.length, 1, 128))
      throw new Error('Grid rewriting needs distinct tokens, pinned coordinates and bounded rules');
    const rules = rawRules.map(rule => {
        const id = rule?.id, weight = rule?.weight ?? 1,
          find = cells(rule?.find, 1, 32), replace = cells(rule?.replace, 1, 32);
        if (!name(id) || !validWeight(weight) || find.length !== replace.length || find[0].length !== replace[0].length ||
          find.length > height || find[0].length > width)
          throw new Error('Grid rewrite replacements must fit the matching pattern and the grid');
        return { id, weight, find, replace };
      });
    if (new Set(rules.map(rule => rule.id)).size !== rules.length) throw new Error('Rewrite rule IDs must be unique');
    for (const point of pinned) {
      if (!Array.isArray(point) || point.length !== 2 || !integer(point[0], 0, width - 1) || !integer(point[1], 0, height - 1))
        throw new Error('Grid rewrite pins need in-range XZ indices');
    }
    const { seed = 0, steps = 48, maxChecks = 2500000 } = options;
    if (!Array.isArray(rules) || !integer(rules.length, 1, 128) ||
      !Number.isSafeInteger(seed) || !integer(steps, 0, 10000) || !integer(maxChecks, 1, 30000000))
      throw new Error('Rewriting needs a rule list, integer seed and work limits');
    const ids=new Map(),values=[];
    function token(v){
      if(!ids.has(v))ids.set(v,values.push(v)-1);
      return ids.get(v);
    }
    const c={w:width,h:height,wrap,keep:token(keep),wild:token(wildcard),
      key:hash(S,'procedural-rewrite',seed),budget:maxChecks};
    const patterns=rules.map(({weight,find,replace},id)=>({id,weight,w:find[0].length,h:find.length,
      find:find.flat().map(token),replace:replace.flat().map(token)}));
    const out=I.rewrite(c,rows.flat().map(token),pinned,patterns,steps);
    return load('KIT.procedural.data.freeze')({status:out.status,width,height,
      rows:out.rows.map(row=>row.map(i=>values[i])),
      history:out.history.map(({rule,x,z})=>({rule:rules[rule].id,x,z})),
      work:{checks:out.checks,steps:out.steps}});
  }
  for(const [key,fn] of Object.entries({children,rewriteGrid}))provide('KIT.procedural.grammar.'+key,fn);
}
