import {numberValue} from './numeric-values.mjs';

const edges=['xMin','xMax','zMin','zMax'];
const channels=Object.freeze(['potential','gradient','flow','magnitude']);
const record=v=>v!=null&&[Object.prototype,null].includes(Object.getPrototypeOf(v));
const valid=v=>Number.isFinite(v)&&Math.abs(v)<=1e9;
const bounded=(n,max)=>Number.isSafeInteger(n)&&n>0&&n<=max;
const pair=p=>Array.isArray(p)&&p.length===2&&Array.from(p).every(Number.isFinite);
const check=(ok,why)=>{if(!ok)throw new RangeError('Potential field: '+why);};
const anchor=value=>check(valid(value),'fixed values must be finite and at most 1e9 in magnitude');
const vectorField=channel=>channel==='gradient'||channel==='flow';
function pinSpec({at,radius,value}){
  // Represent invalid records in order, so the first conflicting or
  // unreachable pin wins even when a later record is malformed.
  if(!pair(at)||!valid(value)||radius!==undefined&&(!Number.isFinite(radius)||radius<=0||radius>1e8))
    return {point:{x:0,y:0},radius:-1,value:0};
  return {point:{x:at[0],y:at[1]},radius:radius??0,value};
}

export function potentialFields(I,C,gridDomain,load){
  return function potential(options={}){
    const {width,height,size,dx,dz,ox,oz,bounds,inside,open}=gridDomain(options);
    check(open.includes(1),'the mask must contain an open cell');
    const grid={width,height,dx,dz,ox,oz},domain={grid,open:Array.from(open)},prior=new WeakMap();
    function constraints(pin,boundary){
      const rules=edges.map(key=>boundary[key]);
      const outer=rules.some(v=>v!==undefined&&v!=='insulate');
      const fixed=[],faces=[];
      if(pin||outer)for(let first=0;first<size;first+=2048){
        const rows=C.markers(grid,first,domain.open.slice(first,first+2048),!!pin,outer);
        for(const {index,center,faces:boundaryFaces} of rows){
          const value=pin?.(center.x,center.y,index);
          if(value!=null){anchor(value);fixed.push({index,value});}
          for(const {point,side} of boundaryFaces){
            const rule=rules[side];
            const value=typeof rule==='function'?rule(point.x,point.y,index):rule;
            if(value==null||value==='insulate')continue;
            anchor(value);
            faces.push({index,side,value});
          }
        }
      }
      return {fixed,faces};
    }
    function solve({pins=[],pin,boundary={},floating=0,initial,tolerance=1e-8,maxIterations=2400,maxWork=16000000}={}){
      check(Array.isArray(pins)&&pins.length<=256&&Array.from(pins).every(record)&&
        (pin===undefined||typeof pin==='function')&&record(boundary)&&
        Object.entries(boundary).every(([key,v])=>edges.includes(key)&&(v==='insulate'||valid(v)||typeof v==='function'))&&
        valid(floating)&&(initial===undefined||prior.has(initial))&&Number.isFinite(tolerance)&&tolerance>0&&
        bounded(maxIterations,10000)&&bounded(maxWork,64000000),'invalid constraints or solver controls');
      const rules={...constraints(pin,boundary),pins:pins.map(pinSpec),previous:prior.get(initial)??[],floating};
      const result=I.solve(domain,rules,{tolerance,maxIterations,maxWork});
      check(!result.error,result.error);
      const {potential:u,gx,gz}=result;
      function sample(channel,x,z){
        check(channels.includes(channel),'unknown field channel');
        if(!inside(x,z))return null;
        const rows=I.stencil(grid,x,z);
        const inputs=rows.map(({index,h,t})=>({u:u[index],x:gx[index],z:gz[index],open:!!open[index],h:!!open[h],t:!!open[t]}));
        const value=I.interpolate(channel,rows,inputs);
        return vectorField(channel)?[numberValue(value.x),numberValue(value.y)]:numberValue(value.x);
      }
      function source(channel='potential',{bounds:box,project,vectorToWorld,units=null}={}){
        const vector=vectorField(channel);
        check(channels.includes(channel)&&(project===undefined||typeof project==='function'&&box)&&
          (vectorToWorld===undefined||vector&&typeof vectorToWorld==='function'),'invalid field source projection');
        const world=box??{min:[bounds.min[0],0,bounds.min[1]],max:[bounds.max[0],0,bounds.max[1]]};
        return load('KIT.fieldViews.source')({type:vector?'vec3':'number',bounds:world,units,sample(x,y,z){
          const point=[x,y,z],p=project?project(point):[x,z];
          if(!pair(p))return null;
          const value=sample(channel,...p);
          return value===null||!vector?value:vectorToWorld?vectorToWorld(value,point):[value[0],0,value[1]];
        }});
      }
      function data(channel='potential'){
        check(channels.includes(channel),'unknown field channel');
        if(channel==='potential')return Float64Array.from(u,numberValue);
        const width=vectorField(channel)?2:1,values=new Float64Array(size*width);
        for(let i=0;i<size;i+=2048){
          const part=I.pack(channel,domain.open.slice(i,i+2048),gx.slice(i,i+2048),gz.slice(i,i+2048));
          values.set(part.map(numberValue),i*width);
        }
        return values;
      }
      const stats=Object.freeze({...result.stats,residual:numberValue(result.stats.residual)});
      const field=Object.freeze({width,height,bounds,channels,stats,sample,source,data,contains:inside,
        frame:()=>field,mask:()=>open.slice(),contours:options=>load('KIT.fieldViews.contours')(source(),options)});
      prior.set(field,u);
      return field;
    }
    return Object.freeze({width,height,bounds,solve});
  };
}
