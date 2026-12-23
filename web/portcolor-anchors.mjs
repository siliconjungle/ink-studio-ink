import {numberValue} from './numeric-values.mjs';
const vector=(a,n)=>(Array.isArray(a)||ArrayBuffer.isView(a))&&a.length===n&&Array.from(a).every(Number.isFinite);
const bounded=(v,min,max)=>Number.isFinite(v)&&v>=min&&v<=max;
const finite32=x=>Number.isFinite(Math.fround(x));
function write(out,row){for(let i=0;i<3;i++)out[i]=numberValue(row[i]);}

export function anchors(I){
  function sample(){
    const {position,normal,covariance,color,alpha}=I.sample();
    return {position:position.slice(),normal:normal.slice(),covariance:covariance.slice(),color,alpha,velocity:null};
  }
  function color(value){
    if(typeof value==='string'&&/^#[0-9a-f]{6}$/i.test(value))return I.from_hex(parseInt(value.slice(1),16));
    if(vector(value,3)&&Array.from(value).every(x=>bounded(x,0,1)))return I.from_rgb(...value);
    if(Number.isInteger(value)&&bounded(value,0,0xffffff))return value;
    throw new RangeError('Materialisation color needs hex text, normalized RGB or packed splat RGB');
  }
  function validate(row){
    const c=row.covariance;
    if(!vector(row.position,3)||!row.position.every(finite32)||
      !vector(row.normal,3)||!I.valid(Array.from(row.normal))||
      !vector(c,6)||!c.every(finite32)||!I.covariance(...c)||
      !Number.isInteger(row.color)||!bounded(row.color,0,0xffffff)||
      !bounded(row.alpha,0,100)||(row.velocity!==null&&!vector(row.velocity,3)))
      throw new RangeError('A materialisation anchor must return finite geometry, PSD covariance and packed RGB');
    return row;
  }
  function arc({axis=[0,1,0],height=1}={}){
    if(!vector(axis,3)||!I.valid(Array.from(axis))||!Number.isFinite(height))
      throw new RangeError('An arc needs a direction and finite height');
    const value=I.arc(Array.from(axis),height);
    return (ctx,out)=>write(out,value);
  }
  function vortex({axis=[0,1,0],radius=1,turns=2}={}){
    if(!vector(axis,3)||!I.valid(Array.from(axis))||!bounded(radius,0,1000)||!bounded(turns,-100,100))
      throw new RangeError('A vortex needs a direction, radius and bounded turns');
    const frame=I.basis(Array.from(axis));
    return (ctx,out)=>write(out,I.vortex(frame,+ctx.progress,+ctx.seed,turns,radius));
  }
  return {sample,color,'anchors.validate':validate,'paths.arc':arc,'paths.vortex':vortex};
}

export function installAnchors({ink,provide}){
  for(const [key,fn] of Object.entries(anchors(ink('portcolor_anchors'))))provide('KIT.materialisation.'+key,fn);
}
