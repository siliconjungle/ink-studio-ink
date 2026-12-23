import {point,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

const coords=p=>xyz(p).map(numberValue);
const integer=(n,min,max)=>Number.isSafeInteger(n)&&n>=min&&n<=max;
const finite=(n,min,max)=>Number.isFinite(n)&&n>=min&&n<=max;
const compact=node=>({origin:point(node.origin),width:node.width,depth:node.depth});

function gather(root){
  const nodes=[root],leaves=[],links=[];
  for(const node of nodes){
    if(node.children){
      links.push(nodes.length);
      nodes.push(...node.children);
    }else{
      links.push(0);
      leaves.push(node);
    }
  }
  return {nodes,links,leaves};
}

// Resolve an Ink path against the public tree so lookups return the same
// frozen leaf objects. This closure does not retain the field sample cache.
function expose(I,data,g,bounds,root,leaves,work,field,iso,normal,refine,readField){
  function leaf(path){
    if(!path.valid)return null;
    let node=root;
    for(const i of path.steps){
      if(!node.children)break;
      node=node.children[i];
    }
    return node;
  }
  function find(x,y,z){
    return [x,y,z].every(Number.isFinite)?leaf(I.path(g,{x,y,z},false,false)):null;
  }
  const world=p=>coords(I.world(g,point(p)));
  const fromWorld=(x,y,z,closed)=>I.path(g,{x:Number(x),y:Number(y),z:Number(z)},true,closed);
  const lookup=(x,y,z)=>leaf(fromWorld(x,y,z,false));
  function at(x,y,z){
    const path=fromWorld(x,y,z,true),node=leaf(path);
    return node?numberValue(I.interpolate(node.values,compact(node),path.point,iso)):null;
  }
  return data.freeze({bounds,edge:numberValue(g.edge),spacing:coords(g.spacing),root,leaves,work,lookup,at,
    grid:{find,world,zero:numberValue(g.zero),field,iso,normal,refine,...(field===readField?{}:{readField})}});
}

export function octree(I,H,data,space,brickSampler){
  return function octree(field,rawBounds,{
    minDepth=2,maxDepth=7,tolerance=.027,variation=.23,lipschitz=1,iso=0,normal,surfaceDepth,
    refine=1,maxNodes=190000,maxSamples=6500000,maxBalance=4800000
  }={}){
    const bounds=space.bounds(rawBounds);
    if(typeof field!=='function'||!bounds.max.every((v,i)=>finite(v-bounds.min[i],1e-6,2e6))||
      !integer(maxDepth,1,9)||!integer(minDepth,0,maxDepth)||!finite(tolerance,0,1e6)||
      !finite(variation,0,2)||!finite(lipschitz,0,1e6)||!Number.isFinite(iso)||
      normal!==undefined&&typeof normal!=='function'||surfaceDepth!==undefined&&typeof surfaceDepth!=='function'||
      !integer(refine,0,8)||!integer(maxNodes,9,520000)||!integer(maxSamples,1,16000000)||
      !integer(maxBalance,1,20000000))
      throw Error('Signed octrees need a bounded field, depth and refinement controls');
    const readField=brickSampler?.(field)??field;
    const g=I.grid(point(bounds.min),point(bounds.max),maxDepth);
    const epsilon=numberValue(g.epsilon);
    const work={nodes:0,samples:0,balance:0,splits:0},cache=new Map();
    function evaluate(x,y,z){
      if(work.samples>=maxSamples)throw Error('Signed octree exceeds its field sample budget');
      work.samples++;
      const d=readField(x,y,z)-iso;
      if(!Number.isFinite(d))throw Error('Signed octree field must be finite');
      return d;
    }
    function sample({key,point:p}){
      const cached=cache.get(key);
      if(cached!==undefined)return cached;
      const value=evaluate(numberValue(p.x),numberValue(p.y),numberValue(p.z));
      cache.set(key,value);
      return value;
    }
    function read({probes}){
      if(work.nodes>=maxNodes)throw Error('Signed octree exceeds its node budget');
      work.nodes++;
      return {corners:probes.corners.map(sample),center:sample(probes.center)};
    }
    function subdivide(node){
      const branches=I.branches(g,compact(node));
      const terminal=branches[0].cell.depth===maxDepth;
      const reviews=terminal?I.inspect(g,branches[0].cell,branches.map(read),lipschitz):null;
      node.children=branches.map((branch,i)=>build(branch,node.key+'/'+i,reviews?.[i]));
    }
    function build(branch,key,review){
      const {cell,probes:{corners,center}}=branch;
      const {depth}=cell,width=numberValue(cell.width);
      const result=review??I.inspect(g,cell,[read(branch)],lipschitz)[0];
      const {state}=result,{bits}=state,values=result.values.map(numberValue),centerValue=numberValue(result.centerValue);
      const node={origin:coords(cell.origin),width,depth,key,values,bits,centerValue};
      if(state.complete)return node;
      const requested=surfaceDepth?surfaceDepth(coords(center.point),{depth,width,bits}):minDepth;
      if(!integer(requested,0,maxDepth))throw Error('Octree control must request an integer depth within the domain');
      const plan=I.plan(state,depth,minDepth,requested);
      if(plan.split){subdivide(node);return node;}
      const world=i=>coords(corners[i].point);
      const hits=plan.edges.map(({from,to,axis})=>H.crossing(evaluate,world(from),world(to),values[from],values[to],
        {bounds,epsilon,normal,refine,axis}));
      const fit=H.fit(hits,{min:world(0),max:world(7)},'dualContour');
      if(I.uncertain(hits.map(hit=>point(hit.n)),fit.error,variation,tolerance)||
          I.outside(evaluate(...fit.point),tolerance))subdivide(node);
      return node;
    }
    const cell={origin:point([0,0,0]),width:g.edge,depth:0};
    const root=build({cell,probes:I.probes(g,cell)},'root');
    for(;;){
      const {nodes,links,leaves}=gather(root);
      const {used,coarse}=I.balance(links,g.edge,maxBalance-work.balance);
      work.balance+=used;
      if(work.balance>maxBalance)throw Error('Signed octree exceeds its balancing budget');
      if(!coarse.length)return expose(I,data,g,bounds,root,leaves,work,field,iso,normal,refine,readField);
      for(const i of coarse){
        subdivide(nodes[i]);
        work.splits++;
      }
    }
  };
}
