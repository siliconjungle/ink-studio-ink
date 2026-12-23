import {numberValue as num} from './numeric-values.mjs';

const water=({depth,mx,mz})=>({depth,mx,mz});
const ok=value=>({status:'ok',value});
const outside=()=>({status:'outside',reason:'outside water grid'});

export function waterBlocks(I,{check,original}){
  return function blocks(settings,{width,height,dx,dz,origin,maxDepth,index,rain,drain,friction,system,sensors}){
    const {model,factor=4}=settings;
    check(model==='blocks'&&Object.keys(settings).every(key=>key==='model'||key==='factor')&&
      Number.isSafeInteger(factor)&&factor>=2&&factor<=16&&width%factor===0&&height%factor===0,
      'Water block factor must divide both grid dimensions and be 2–16');
    const motion=original('KIT.procedural.motion'),freeze=original('KIT.procedural.data.freeze');
    const grid={width:width/factor,height:height/factor,cell:[dx*factor,dz*factor],origin,maxDepth};
    motion.gridSpacing(grid);
    const g=I.grid(width,height,factor,dx,dz,maxDepth);
    let scratch;
    const solver=()=>scratch??=motion.shallowWater(grid);
    function reduce({fluid}){
      const coarse=key=>I.coarse(g,Array.from(fluid[key])).map(num);
      return freeze({bed:fluid.bed,fluid:{...fluid,bed:coarse('bed'),depth:coarse('depth'),mx:coarse('mx'),mz:coarse('mz')}});
    }
    function expand({bed,fluid}){
      const {depth,mx,mz}=I.expand(g,bed,water(fluid));
      return freeze({fluid:{...fluid,bed,depth:depth.map(num),mx:mx.map(num),mz:mz.map(num)},gate:{},pump:{},terrain:[],manual:{}});
    }
    function measure({fluid},aggregate){
      const {volume,momentum}=I.measure(g,water(fluid),!!aggregate);
      return {volume:num(volume),momentum:momentum.map(num)};
    }
    const volume=state=>num(I.water_volume(g,state.fluid.depth));
    function mass({state}){
      const {startVolume:initial,added,drained,moved:transferred}=state.fluid,total=volume(state);
      return ok({volume:total,initial,added,drained,transferred,error:num(I.water_error(total,initial,added,drained))});
    }
    function at({fluid},point){
      if(!point)return null;
      const i=index(point[0],point[2]);
      if(i<0)return null;
      const sample=I.water_sample(g,i,fluid.bed,water(fluid));
      return {...sample,velocity:sample.velocity.map(num),surface:num(sample.surface),flow:num(sample.flow)};
    }
    const channel=key=>({state,target,args})=>{
      const sample=at(state,target.point);
      if(!sample)return outside();
      return {status:'ok',value:sample[key],...(args.explain&&{source:{kind:'water-block',factor,cell:sample.cell}})};
    };
    return {quantities:{volume:{units:'world^3'},momentum:{units:'world^4/s'}},reduce,expand,measure,
      validate(state){
        check(Array.isArray(state?.bed)&&state.bed.length===width*height&&state.bed.every(n=>Number.isFinite(n)&&I.within(n,-1e7,1e7)),
          'Invalid retained detailed water bed');
        solver().restore(state.fluid);
      },
      step(state,ctx){
        const instance=solver();
        instance.restore(state.fluid);
        instance.step(ctx.dt,{rain,drain,friction,...ctx.simulationLOD?.tuning});
        return freeze({bed:state.bed,fluid:instance.checkpoint({shareBed:true})});
      },
      output(state){
        const out={volume:volume(state)};
        for(const [key,[x,z]] of Object.entries(sensors)){
          const sample=at(state,[x,0,z]);
          out['depth.'+key]=sample.depth;
          out['flow.'+key]=sample.flow;
        }
        return out;
      },
      describe:()=>({cells:g.across*g.rows,detailCells:width*height}),
      fields:{mass,depth:channel('depth'),flow:channel('velocity'),'surface-height':channel('surface'),
        bed:({state,target})=>{
          const p=target.point,i=p?index(p[0],p[2]):-1;
          return i<0?outside():ok(state.bed[i]);
        },
        water:({state,target})=>{
          const sample=at(state,target.point);
          if(!sample)return outside();
          const {wet,cell,flow,...reading}=sample;
          return {status:wet?'ok':'dry',value:{id:system,...reading}};
        }
      }
    };
  };
}
