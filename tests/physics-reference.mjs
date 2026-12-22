import {createRequire} from 'node:module';
import {resolve} from 'node:path';
import {existsSync} from 'node:fs';
import {original,suite} from './geometry-reference.mjs';
export const KIT=original.KIT;
export {suite};

// Time identical, independently initialized workloads. Alternate which
// backend runs first and keep setup, assertions and reporting out of timing.
export function benchmark(label,setup,run,count){
  const durations=[[],[]];
  for(let round=0;round<7;round++)for(let j=0;j<2;j++){
    const k=(round+j)%2,state=setup(k);
    const start=performance.now();
    for(let i=0;i<count;i++)run(state,i);
    const elapsed=performance.now()-start;
    if(round>=2)durations[k].push(elapsed*1e6/count);
  }
  const [js,ink]=durations.map(samples=>Math.round(samples.sort((a,b)=>a-b)[2]));
  console.log(JSON.stringify({label,count,nsPerOperation:{js,ink},ratio:ink/js}));
}

export function referencePackage(){
  const location=process.env.INK_STUDIO_JS??'../../inkwell-ink/node_modules/ink-studio';
  return createRequire(import.meta.url)(existsSync(location)?resolve(location):'ink-studio');
}
