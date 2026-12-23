import {retained} from './geometry-retained.mjs';
import {numberValue} from './numeric-values.mjs';

const axes=['x','y','z','time'];
const validSeed=n=>Number.isSafeInteger(n)&&Math.abs(n)<=4294967295;
const finite=n=>Number.isFinite(n)&&Math.abs(n)<=1e9;
const positive=n=>finite(n)&&n>=1e-8;
const point=p=>Array.isArray(p)&&p.length===3&&p.every(finite);
const constant=value=>({value,d:[0,0,0,0]});
function error(message){throw Error('Field expression: '+message);}
function number(raw,fallback,label,valid=finite){
  const value=raw??fallback;
  if(!valid(value))error('invalid '+label);
  return value;
}
function only(node,allowed){
  if(Object.keys(node).some(key=>!allowed.includes(key)))error('invalid '+node.type+' field');
}

// Check the original graph before cloning. Shared subtrees are legal, but
// a mutable reference captured through an ancestor would bypass the limits.
function snapshot(spec,data){
  const path=new WeakSet();
  let count=0;
  function visit(x,depth){
    if(depth>32||++count>300000||Array.isArray(x)&&x.length>300000)error('serialization exceeds its value budget');
    if(!x||typeof x!=='object')return;
    if(path.has(x))error('expected a noncyclic field expression');
    path.add(x);
    for(const child of Array.isArray(x)?x:Object.values(x))visit(child,depth+1);
    path.delete(x);
  }
  visit(spec,0);
  return data.freeze(data.clone(spec));
}
function instruction(op,args=[],axes=[],salt=0,children=[]){
  return {op,args,axes,salt:salt>>>0,children,cost:children.reduce((v,child)=>v+child.cost,0)||1};
}

function noise(I,node,salt){
  const raw=node.scale??1,scale=Array.isArray(raw)?raw.slice():[raw,raw,raw];
  if(scale.length!==3||!scale.every(positive))error('scale must contain positive lengths');
  const loop=node.type==='loop',order=node.axes??(loop?['x','z']:['x','y','z']);
  if(!Array.isArray(order)||order.length<2||order.length>(loop?2:3)||new Set(order).size!==order.length||
    order.some(x=>!['x','y','z'].includes(x)))error('invalid spatial axes');
  const indices=order.map(x=>axes.indexOf(x));
  if(loop){
    if(!positive(node.period))error('loop period must be positive');
    const radius=number(node.radius,1,'loop radius',positive);
    return instruction('loop',[...scale,node.period,radius],indices,salt);
  }
  if(node.type==='periodic'){
    const {period}=node;
    if(!Array.isArray(period)||period.length!==3||!period.every(n=>n===null||positive(n)))
      error('periodic fields need three axis periods or null');
    const params=I.periods(indices,scale,period.map(n=>n??0));
    if(!params.valid)throw Error('Periodic lattice needs positive integer periods or null per axis');
    return instruction('periodic',params.scale.concat(params.counts),indices,salt);
  }
  return instruction('simplex',scale,indices,salt);
}

// Flatten adjacent operators, noise sources and analytic fields once.
// Separate callbacks are needed only where the caller changes coordinates
// or supplies a service (such as path contacts) with independent ownership.
function bind(module,tree){
  if(tree.run)return tree.run;
  const steps=[],calls=[];
  function emit(node){
    if(node.run){
      const index=calls.push(node.run)-1;
      return steps.push({op:'input',args:[],axes:[],salt:0,inputs:[index]})-1;
    }
    const {op,args,axes,salt,children}=node;
    const inputs=children.map(emit);
    return steps.push({op,args,axes,salt,inputs})-1;
  }
  emit(tree);
  const program=module.functions.prepare(steps);
  const evaluate=retained(module,program,steps.length<=128)('evaluate');
  return (p,derive)=>{
    const result=evaluate(p,calls.map(fn=>fn(p,derive)));
    if(!result.valid)throw Error('Noise needs finite coordinates matching its dimension');
    return result.jet;
  };
}

export function fields(module,load){
  const I=module.functions;
  function fractal(node,child){
    const source=child(node.source??{type:'simplex',scale:node.scale,seed:node.seed});
    const config={kind:node.type,
      octaves:number(node.octaves,4,'octaves',n=>Number.isSafeInteger(n)&&n>=1&&n<=12),
      gain:number(node.gain,.5,'gain',n=>finite(n)&&n>0&&n<=1),
      lacunarity:number(node.lacunarity,2,'lacunarity',n=>finite(n)&&n>=1&&n<=8),
      offset:number(node.offset,1,'ridge offset',positive),
      feedback:number(node.feedback,2,'ridge feedback',n=>finite(n)&&n>=0&&n<=16)};
    const run=bind(module,source);
    return {cost:source.cost*config.octaves,run(p,derive){
      const samples=I.locations(config,p).map(q=>run(q,derive));
      return I.fractal(config,samples,derive);
    }};
  }
  function warp(node,child,seed){
    const source=child(node.source);
    const vector=node.vector??[13,47,101].map(salt=>({type:'simplex',seed:(seed^salt)>>>0,scale:node.scale}));
    const strength=number(node.strength,.4,'warp strength');
    const iterations=number(node.iterations,2,'warp iterations',n=>Number.isSafeInteger(n)&&n>=1&&n<=8);
    const decay=number(node.decay,.5,'warp decay',n=>finite(n)&&n>=0&&n<=1);
    if(!Array.isArray(vector)||vector.length!==3)error('warp needs three vector component fields');
    const components=vector.map(child),fields=components.map(x=>bind(module,x)),run=bind(module,source);
    const cost=source.cost+iterations*components.reduce((sum,child)=>sum+child.cost,0);
    return {cost,run(p,derive){
      let w=I.warp_start(p,strength);
      for(let k=0;k<iterations;k++){
        const values=fields.map(fn=>fn(w.point,derive));
        w=I.warp_step(w,values,decay);
      }
      const value=run(w.point,derive);
      return derive?I.warp_finish(w,value):value;
    }};
  }
  function distance(node){
    const flat=node.axes==='xz',at=node.point;
    const radius=number(node.radius,0,'distance radius',n=>finite(n)&&n>=0);
    if(node.axes!==undefined&&!flat)error('distance axes must be xz when specified');
    if(at!==undefined&&!point(at))error('distance point must be XYZ');
    if(at!==undefined&&node.paths!==undefined)error('distance takes a point or paths');
    if(at)return instruction('distance',[...at,radius,+flat]);
    if(!Array.isArray(node.paths))error('distance needs a point or path list');
    const paths=node.paths.map(path=>{
      if(!Array.isArray(path)||!path.every(point))error('distance paths need XYZ coordinates');
      return flat?path.map(([x,,z])=>[x,0,z]):path;
    });
    const index=load('KIT.procedural.contacts.field')(paths);
    if(!index.bounds)error('distance paths need a nonzero segment');
    return {cost:1,run(p){
      const hit=index.nearest([p[0],flat?0:p[1],p[2]]);
      return I.radial(p,hit.point,flat,radius,hit.distance);
    }};
  }
  function chart(node,child){
    only(node,['type','mapping','source','fallback']);
    const map=load('MathFields.mapping')(node.mapping),source=child(node.source);
    const fallback=number(node.fallback,0,'coordinate fallback'),run=bind(module,source);
    return {cost:map.cost+source.cost,run(p,derive){
      const q=map.sample(...p);
      if(!q.valid)return constant(fallback);
      const value=run([...q.point,p[3]],derive);
      return derive?I.mapped(value,q.jacobian,q.dt):value;
    }};
  }
  function mask(node){
    only(node,['type','mapping','pattern','frequency','phase','rate','threshold','feather','invert']);
    const {type,mapping,...options}=node;
    const pattern=load('MathFields.mapping')(mapping).mask(options);
    return {cost:pattern.cost,run(p,derive){
      if(!derive)return constant(pattern(...p));
      const value=pattern.sample(...p);
      return {value:value.value,d:[...value.gradient,value.dt]};
    }};
  }

  function compile(spec,{seed=0,maxOperations=8192}={}){
    if(!validSeed(seed)||!Number.isSafeInteger(maxOperations)||maxOperations<1||maxOperations>65536)
      error('invalid seed or operation budget');
    const definition=snapshot(spec,load('KIT.procedural.data'));
    let count=0;
    function build(raw,depth){
      if(depth>24||++count>512)error('expression exceeds its tree budget');
      const node=typeof raw==='number'?{type:'constant',value:raw}:raw;
      if(!node||typeof node!=='object'||Array.isArray(node))error('expected a scalar or field node');
      const child=v=>build(v,depth+1),salt=number(node.seed,seed,'seed',validSeed);
      const op=node.type;
      let result;
      switch(op){
        case 'constant':result=instruction(op,[number(node.value,0,'constant')]);break;
        case 'axis':{
          const i=axes.indexOf(node.axis),scale=number(node.scale,1,'axis scale');
          if(i<0)error('invalid axis');
          result=instruction(op,[scale],[i]);
          break;
        }
        case 'namedNoise':{
          const path=Array.isArray(node.stream)?node.stream:[node.stream];
          const stream=load('Randomness.create')(salt).stream(...path);
          result=noise(I,node,stream.seed32);
          break;
        }
        case 'simplex':case 'periodic':case 'loop':result=noise(I,node,salt);break;
        case 'fbm':case 'ridge':case 'billow':result=fractal(node,child);break;
        case 'warp':result=warp(node,child,salt);break;
        case 'distance':result=distance(node);break;
        case 'add':case 'multiply':case 'min':case 'max':{
          if(!Array.isArray(node.inputs)||node.inputs.length<2||node.inputs.length>32)
            error(op+' requires two to 32 inputs');
          result=instruction(op,[],[],0,node.inputs.map(child));
          break;
        }
        case 'clamp':{
          const source=child(node.source),lo=number(node.min,0,'clamp minimum'),hi=number(node.max,1,'clamp maximum');
          if(lo>=hi)error('clamp limits must be ordered');
          result=instruction(op,[lo,hi],[],0,[source]);
          break;
        }
        case 'terrace':{
          const source=child(node.source),step=number(node.step,.25,'terrace step',positive);
          const offset=number(node.offset,0,'terrace offset');
          const width=number(node.transition,.2,'terrace transition',n=>finite(n)&&n>=0&&n<=1);
          result=instruction(op,[step,offset,width],[],0,[source]);
          break;
        }
        case 'coordinateMap':result=chart(node,child);break;
        case 'mathMask':result=mask(node);break;
        default:error('unknown operation '+op);
      }
      if(result.cost>maxOperations)error('evaluation exceeds its operation budget');
      return result;
    }
    const run=bind(module,build(definition,0));
    function sample(x,y,z,time,derive){
      const p=[x,y,z,time];
      if(!p.every(finite))error('expected finite world coordinates and time');
      return run(p,derive);
    }
    function field(x,y,z,time=0){return numberValue(sample(x,y,z,time,false).value);}
    field.sample=(x,y,z,time=0)=>{
      const {value,d}=sample(x,y,z,time,true);
      return {value:numberValue(value),gradient:d.slice(0,3).map(numberValue),dt:numberValue(d[3])};
    };
    field.gradient=(x,y,z,time=0)=>field.sample(x,y,z,time).gradient;
    field.spec=definition;
    field.seed=seed;
    return Object.freeze(field);
  }
  return {compile};
}
