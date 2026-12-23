import {point,xyz,bounds as unpack} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';
import {retained} from './geometry-retained.mjs';

const valid=channel=>channel==='grain'||channel==='speed';
const value=hit=>hit.valid?numberValue(hit.value):null;
const finite=Number.isFinite;
const invalid='expected finite projected velocity and texture coverage from 0 to 1';
const absent={ink:-1,v:{x:0,y:0,z:0}};

function capture(I,grid,total,seed,grain,{domain,read},texture,mask,check){
  const cells=new Array(total).fill(absent);
  for(let first=0;first<total;first+=512){
    const sites=I.sites(grid,domain,first,Math.min(512,total-first),seed>>>0,grain,!!texture);
    for(let j=0;j<sites.length;j++){
      const site=sites[j];
      if(mask&&!mask(...xyz(site.point).map(numberValue)))continue;
      if(!site.hit.valid){
        check(xyz(site.point).map(numberValue).every(finite),'sample coordinates must be finite');
        continue;
      }
      const v=read(site.hit);
      if(v===null)continue;
      const ink=texture?texture(numberValue(site.u),numberValue(site.v)):numberValue(site.ink);
      check(finite(ink)&&ink>=0&&ink<=1,invalid);
      const velocity=point(v);
      // Unit axes and the validated nearly perpendicular frame keep normal
      // inputs finite. Validate extreme projections before the next callback.
      if(Math.max(Math.abs(v[0]),Math.abs(v[1]),Math.abs(v[2]))>1e300)
        check(finite(numberValue(I.project(grid,velocity,ink).speed)),invalid);
      cells[first+j]={v:velocity,ink};
    }
  }
  return cells;
}

export function convolution(module){
  const I=module.functions;
  return ({data,check,bounded,vector,frameFor,gridSize,rangeOf,source,sources})=>function lic(field,{
    plane,counts=[128,96],length,step,seed=0,grain,texture,mask,kernel='hann',motion,minSpeed=1e-8,maxWork=12000000
  }={}){
    const {frame,native}=frameFor(field.bounds,plane);
    const [cols,rows]=gridSize(counts,2,65536),grid=I.grid(native,cols,rows);
    const pixel=numberValue(grid.pixel);
    length??=numberValue(grid.distance);
    step??=numberValue(grid.step);
    grain??=pixel;
    const {wavelength,phase=0}=motion??{};
    check([length,step,grain,pixel].every(n=>finite(n)&&n>0)&&Math.max(...frame.size)/grain<=1e9&&
      Number.isSafeInteger(seed)&&Math.abs(seed)<=0xffffffff&&['box','tent','hann'].includes(kernel)&&
      finite(minSpeed)&&minSpeed>=0&&(texture===undefined||typeof texture==='function')&&
      (mask===undefined||typeof mask==='function')&&(motion===undefined||
        motion&&finite(wavelength)&&wavelength>0&&finite(phase)&&length/wavelength<=1e6)&&
      bounded(maxWork,1,64000000),'invalid line integral convolution options');
    const plan=I.plan(grid,length,step,kernel,!!motion,wavelength??1,phase,minSpeed,maxWork);
    check(plan.steps>0,'line integral convolution exceeds its work budget');
    const input=capture(I,grid,cols*rows,seed,grain,sources.get(field),texture,mask,check);
    const raster=I.convolve(grid,plan,input);
    const values=raster.cells.map(cell=>cell.alive?numberValue(cell.v.x):null);
    const speeds=raster.cells.map(cell=>cell.alive?numberValue(cell.v.y):null);
    const bind=retained(module,raster);
    let uv,world;
    function sample(u,v,channel='grain'){
      check(valid(channel),'unknown LIC channel');
      uv??=bind('read');
      return value(uv(Number(u),Number(v),channel==='grain'));
    }
    function fieldSource(channel='grain',{bounds,project}={}){
      check(valid(channel)&&(project===undefined||typeof project==='function'&&bounds),'invalid LIC field projection');
      return source({type:'number',bounds:bounds??unpack(I.bounds(grid)),units:channel==='speed'?field.units:null,
        sample(x,y,z){
          if(!project){
            world??=bind('readWorld');
            return value(world({x,y,z},channel==='grain'));
          }
          const p=project([x,y,z]);
          return vector(p,2)?sample(...p,channel):null;
        }});
    }
    return data.freeze({kind:'lic',frame,counts:counts.slice(),values,speeds,range:rangeOf(values),units:null,
      step:numberValue(plan.ds),length,sample,source:fieldSource});
  };
}
