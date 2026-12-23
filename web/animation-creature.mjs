import {axes,point,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

const page=256;
const result=p=>xyz(p).map(numberValue);

export function creatureRig(I,raised,{V,M,ease,frac},bones){
  return function makeRig(B,S){
    const norm=B.norm,names={},owners=[],secondary=[],weights=[],splits=[];
    const parents=new Map(),rest=new Map();
    let matrices,poseAt,capturing=false;
    const bone=name=>names[name]||(names[name]=Object.keys(names).length+1);
    S.emit=(primitive,start,end)=>{
      if(!primitive?.tag)return;
      const id=bone(primitive.tag);
      for(let i=start;i<end;i++)owners[i]=id;
    };
    function part(name,draw){
      const start=B.count(),id=bone(name);
      draw();
      for(let i=start;i<B.count();i++)owners[i]=id;
    }
    function set(name,R,o,p){
      const id=names[name];
      if(!id||!matrices)return;
      if(capturing&&!rest.has(name))rest.set(name,{head:o.slice()});
      if((id+1)*12<=matrices.length)
        matrices.set(I.palette(axes(R),point(o),point(p)).map(numberValue),id*12);
    }
    function J(parent,R,o,p){
      const rotation=parent?M.mul(parent.R,R):R;
      const destination=p||(parent?parent.at(o):o);
      return {R:rotation,o,p:destination,at:v=>result(I.at(axes(rotation),point(o),point(destination),point(v)))};
    }
    const use=(name,j)=>set(name,j.R,j.o,j.p);
    const split=(name,fn)=>splits.push({name,fn});
    function spine(name,C0){
      const n=C0.length,JT=[];
      const chord=(points,i)=>V.sub(points[Math.min(n-1,i+1)],points[Math.max(0,i-1)]);
      const T0=C0.map((_,i)=>norm(chord(C0,i)));
      const key=i=>name+'#'+i;
      function distribute(points){
        return I.influences(C0.slice(0,n).map(point),points).map(({primary,secondary,weight})=>
          [key(primary),key(secondary),weight]);
      }
      splits.push({name,fn:(x,y,z)=>distribute([{x,y,z}])[0],distribute});
      for(let i=0;i<n;i++){
        if(i)parents.set(key(i),key(i-1));
        rest.set(key(i),{head:C0[i].slice(),tail:result(I.tail(point(C0[i]),point(T0[i]),point(chord(C0,i))))});
      }
      function pose(PT,twist,orient){
        let tangent=T0[n-1];
        for(let i=0;i<n;i++){
          tangent=norm(chord(PT,i));
          const R=orient?orient(i,tangent):M.aim(T0[i],tangent);
          JT[i]=J(null,R,C0[i],PT[i]);
          set(key(i),twist?M.mul(R,twist(i)):R,C0[i],PT[i]);
        }
        return tangent;
      }
      return {n,C0,T0,JT,pose};
    }
    function limb(upper,lower,L,hip,foot){
      const leg=I.leg(point(L.h),point(L.k),point(L.f),point(hip),point(foot));
      const knee=result(I.knee(leg,point(norm(result(leg.offset)))));
      const a=M.aim(norm(result(leg.upper)),norm(V.sub(knee,hip))).map(numberValue);
      const b=M.aim(norm(V.sub(L.f,L.k)),norm(V.sub(result(leg.foot),knee))).map(numberValue);
      set(upper,a,L.h,hip);
      set(lower,b,L.k,knee);
      return {R:b,o:L.k,p:knee};
    }
    function assign(i,value){
      if(Array.isArray(value)){
        owners[i]=bone(value[0]);secondary[i]=bone(value[1]);weights[i]=value[2];
      }else owners[i]=bone(value);
    }
    function distribute(data){
      for(const {name,fn,distribute} of splits){
        const id=names[name];
        if(!id)continue;
        // Authored callbacks can change later splats. Only the built-in spine
        // splitter is pure and can consume a bounded page of positions at once.
        if(!distribute){
          for(let i=0;i<owners.length;i++)if(owners[i]===id)
            assign(i,fn(data[i*16],data[i*16+1],data[i*16+2]));
          continue;
        }
        for(let start=0;start<owners.length;start+=page){
          const ids=[],points=[];
          for(let i=start;i<Math.min(start+page,owners.length);i++)if(owners[i]===id){
            ids.push(i);
            points.push({x:data[i*16],y:data[i*16+1],z:data[i*16+2]});
          }
          if(ids.length)distribute(points).forEach((value,k)=>assign(ids[k],value));
        }
      }
    }
    function bind(world,pose){
      poseAt=pose;
      distribute(world.data);
      const ids=[];
      for(let i=0;i<owners.length;i++)if(owners[i])ids.push(i);
      const bid=Uint16Array.from(ids,i=>owners[i]);
      const bid2=new Uint16Array(ids.length),w2=new Float32Array(ids.length);
      for(let start=0;start<ids.length;start+=page){
        const batch=ids.slice(start,start+page).map(i=>+(weights[i]??0));
        I.blends(batch).forEach((mix,k)=>{
          if(!mix.active)return;
          bid2[start+k]=secondary[ids[start+k]];
          w2[start+k]=numberValue(mix.secondary);
        });
      }
      const count=Object.keys(names).length,identity=M.id();
      matrices=new Float32Array((count+1)*12);
      for(let i=0;i<=count;i++)matrices.set(identity,i*12);
      world.note='animated '+ids.length+' of '+world.count+' in '+count+' parts';
      if(ids.length)bones.bind(world,{ids,bid,bid2,w2,M:matrices,pose});
      return world;
    }
    function modelWeights(tag,p){
      let primary=tag,other,weight=0;
      for(const {name,fn} of splits)if(primary===name){
        const result=fn(...p);
        if(Array.isArray(result))[primary,other,weight]=result;
        else primary=result;
      }
      if(!primary)return [];
      const mix=I.blend(+weight);
      return mix.active?[[primary,numberValue(mix.primary)],[other,weight]]:[[primary,1]];
    }
    function modelFrame(t,dt,pose=poseAt){
      if(!matrices)throw Error('Bind the creature before sampling its model pose');
      capturing=true;
      try{if(pose)pose(t,dt);}finally{capturing=false;}
      return Object.fromEntries(Object.entries(names).map(([name,id])=>
        [name,Array.from(matrices.subarray(id*12,(id+1)*12))]));
    }
    const modelJoint=name=>({...rest.get(name),parent:parents.get(name)});
    return {modelWeights,modelFrame,modelJoint,bone,part,set,J,use,split,spine,limb,bind,
      dot:V.dot,cross:V.cross,sub:V.sub,add:(a,b,s)=>V.mad(a,b,+s).map(numberValue),
      lerp:V.lerp,len:V.len,rot:M.rot,mul:M.mul,app:M.app,
      scl:(x,y,z)=>raised.creature_scale(+x,+y,+z).map(numberValue),aim:M.aim,
      ease:x=>numberValue(ease.smooth(x)),frac:x=>numberValue(frac(x)),
      kf:(p,keys)=>keys.length?numberValue(I.beat(p,keys)):undefined,
      AX:[1,0,0],AY:[0,1,0],AZ:[0,0,1],I3:M.id()};
  };
}

export function cutaways(I){
  return function makeRot(B,S,list,rim){
    const n3=B.n3;
    function query(x,y,z,inside,reach){
      // Artists can move and resize openings in place between texture calls.
      const openings=list.map(w=>({center:point(w),radius:{x:+w[3],y:+(w[4]||w[3]),z:+(w[5]||w[3])}}));
      const {distance,sample}=I.cut(openings,{x,y,z});
      return I.material(distance,+n3(...result(sample)),inside,reach);
    }
    const at=(x,y,z)=>numberValue(query(x,y,z,false,0).value);
    function wrap(material,inside,reach){
      return Object.assign({},material,{tex:(x,y,z,ny,t,nx,nz)=>{
        const patch=query(x,y,z,inside,reach);
        if(patch.remove)return -1;
        if(patch.rim)return S.pick(rim,t);
        return material.tex?material.tex(x,y,z,ny,t,nx,nz):undefined;
      }});
    }
    return {at,skin:m=>wrap(m,false,0),under:(m,reach)=>wrap(m,true,reach||.7),
      near:(points,reach)=>points.some(([x,y,z])=>query(x,y,z,false,reach||.9).near),list};
  };
}
