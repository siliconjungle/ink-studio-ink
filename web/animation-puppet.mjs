import {axes,point,rows,xyz} from './geometry-values.mjs';

const identity=[1,0,0,0,1,0,0,0,1],origin=[0,0,0],forward=[0,0,1];
const value=(v,fallback)=>v===undefined?fallback:v;
const frame=p=>({axes:axes(p.A),offset:point(p.t)});
const onPlane=p=>p.length===2?{x:p[0],y:0,z:p[1]}:point(p);
const channel=(pose,name,fallback)=>pose?value(pose[name],fallback):fallback;

function buildPart(I,D,V,data,world,name,s,first){
  const ids=Array.from(s.ids),axis=V.norm(s.axis||[0,1,0]);
  const skin=D.skin(world,ids,{slices:s.slices,grid:s.grid,pieces:s.pieces,axis,from:s.from,to:s.to});
  let state=I.blank();
  for(let start=0;start<ids.length;start+=256){
    const positions=ids.slice(start,start+256).map(id=>{
      const k=id*16;
      return {x:data[k],y:data[k+1],z:data[k+2]};
    });
    state=I.profile(state,positions,point(axis),ids.length);
  }
  const center=xyz(state.center),pivot=s.pivot||center,rest=I.rest(state,point(pivot),point(axis));
  return {name,parent:s.parent||null,ids,pivot,axis,side:s.side,base:xyz(rest.base),height:rest.height,
    center,skin,first,maps:(s.maps||[]).slice(),frame:[],visual:[],A:identity.slice(),rotation:identity.slice(),
    t:origin.slice(),P:identity.slice(),Pt:origin.slice(),D:null,body:null,morph:null,fold:null};
}

// Mutable deformation maps are public. Reuse their identities while Ink
// decides which channels contribute and composes the rest-space transforms.
function shapes(I,D,p,pose){
  const stretch=channel(pose,'stretch',1),waist=channel(pose,'waist',0);
  const bend=channel(pose,'bend',null),inflate=channel(pose,'inflate',0);
  const taper=channel(pose,'taper',0),arc=channel(pose,'arc',0),twist=channel(pose,'twist',0);
  const fold=channel(pose,'fold',null);
  const c=I.channels({stretch,waist,bx:bend?.[0]??0,bz:bend?.[1]??0,inflate,taper,arc,twist,fold:fold?.angle??0},p.height);
  const maps=[],spec=()=>({base:p.base,up:p.axis,side:p.side,height:p.height});
  if(c.body)maps.push(Object.assign(p.body??=D.body(spec()),{stretch,waist,bend:bend||[0,0]}));
  if(c.morph)maps.push(Object.assign(p.morph??=D.morph(spec()),{inflate,taper,arc,twist:c.radians}));
  if(c.fold){
    p.fold??=D.fold({origin:p.base,x:xyz(I.side(point(p.axis),point(p.side||origin),!!p.side)),y:p.axis});
    maps.push(Object.assign(p.fold,{angle:fold.angle,axis:fold.axis||0,offset:value(fold.offset,c.offset),
      width:value(fold.width,c.width)}));
  }
  maps.push(...p.maps,...p.frame);
  return maps.length?D.chain(...maps):null;
}

export function puppets(I,D,skinning,{V},load){
  return (world,definition)=>{
    const data=world.data,names=Object.keys(definition.parts),parts={},bindings=[];
    let count=0;
    for(const name of names){
      const p=parts[name]=buildPart(I,D,V,data,world,name,definition.parts[name],count),{skin}=p;
      p.ids.forEach((id,j)=>bindings.push([id,count+skin.bid[j],count+skin.bid2[j],skin.w2[j]]));
      count+=skin.n;
    }
    const index=new Map(names.map((name,i)=>[name,i]));
    const ids=I.order(names.map(name=>{
      const {parent}=parts[name];
      if(!parent)return names.length;
      if(!index.has(parent))throw new Error('puppet: '+name+' hangs from '+parent+', which is not a part');
      return index.get(parent);
    }));
    if(ids.length!==names.length)throw new RangeError('puppet: cyclic parent chain');
    const order=ids.map(i=>names[i]),bones=new Float32Array(count*12);
    bindings.sort((a,b)=>a[0]-b[0]);
    const pup={parts,names,order,pose:{},bones,count,time:0};
    const corrective=load('KIT.poseCorrectives.bind')(world,pup,data);
    pup.correctives=corrective.editor;
    let sampler;
    pup.setPoseSampler=sample=>{
      if(typeof sample!=='function')throw new TypeError('A puppet pose sampler must be a function');
      sampler=sample;
      return pup;
    };
    pup.solve=()=>{
      for(const name of order){
        const p=parts[name],pose=pup.pose[name],pivot=point(p.pivot),par=p.parent?parts[p.parent]:null;
        const rot=channel(pose,'rot',null),sc=channel(pose,'scale',null);
        const turn=channel(pose,'turn',null),pos=channel(pose,'pos',null);
        const local=I.relative({pivot,rot:point(rot||origin),rotate:!!rot,turn:axes(turn||identity),turned:!!turn,
          scale:point(typeof sc==='number'?[sc,sc,sc]:sc||origin),scaled:sc!==null,pos:point(pos||origin),moved:!!pos});
        p.rotation=rows(local.rotation);
        let parent=par?frame(par):{axes:axes(identity),offset:point(origin)};
        if(par?.D){
          const jacobian=axes(D.jac(par.D,p.pivot)),mapped=point(par.D(p.pivot));
          parent=I.ride(parent,pivot,jacobian,mapped);
        }
        const world=I.solve(parent,local.transform);
        p.P=par&&!par.D?par.A:rows(parent.axes);
        p.Pt=par&&!par.D?par.t:xyz(parent.offset);
        p.A=rows(world.axes);
        p.t=xyz(world.offset);
        p.D=shapes(I,D,p,pup.pose[name]);
      }
      return pup;
    };
    pup.point=(name,q)=>{
      const p=parts[name];
      return xyz(I.world(frame(p),point(p.D?p.D(q):q)));
    };
    const mounted=name=>pup.point(name,parts[name].pivot);
    const turnWorld=(name,q)=>{
      const pose=pup.pose[name]||={};
      pose.turn=rows(I.turn(axes(parts[name].P),q,axes(pose.turn||identity),!!pose.turn));
      pup.solve();
    };
    const moveWorld=(name,delta)=>{
      const pose=pup.pose[name]||={};
      pose.pos=xyz(I.move(axes(parts[name].P),delta,point(pose.pos||origin),!!pose.pos));
      pup.solve();
    };
    const applyTurn=(name,action)=>{if(action.active)turnWorld(name,action.matrix);};
    pup.rotate=(name,turn)=>{pup.solve();turnWorld(name,axes(turn));return pup;};
    pup.deform=(name,map)=>{parts[name].frame.push(map);return pup;};
    pup.deformVisual=(name,map)=>{parts[name].visual.push(map);return pup;};
    pup.look=(name,target,o)=>{
      pup.solve();
      applyTurn(name,I.look(axes(parts[name].A),point(o?.forward||forward),point(mounted(name)),point(target),
        value(o?.limit,70),value(o?.w,1)));
      return pup;
    };
    pup.pin=(name,at,target,w)=>{
      pup.solve();
      moveWorld(name,I.pin(point(pup.point(name,at)),point(target),value(w,1)));
      return pup;
    };
    pup.reach=(upper,lower,tip,target,o)=>{
      pup.solve();
      const effector=o?.effector??lower,end=()=>pup.point(effector,tip);
      const reach=I.reach(point(mounted(upper)),point(mounted(lower)),point(end()),point(target),
        value(o?.w,1),point(o?.pole||origin),!!o?.pole);
      applyTurn(upper,reach.upper);
      applyTurn(lower,I.lower(point(mounted(lower)),point(end()),reach.tip));
      return V.dist(end(),xyz(reach.goal));
    };
    pup.distance=(name,target,dist,o)=>{
      pup.solve();
      const action=I.distance(point(mounted(name)),point(target),dist,typeof o?.mode==='string'?o.mode:'',value(o?.w,1));
      if(action.active)moveWorld(name,action.delta);
      return pup;
    };
    pup.onPath=(name,path,dist,o)=>{
      pup.solve();
      const w=value(o?.w,1),sample=path.at(dist),target=onPlane(sample.p),tangent=onPlane(sample.tan);
      moveWorld(name,I.path(point(mounted(name)),target,point(o?.offset||origin),!!o?.offset,w));
      if(o?.orient)applyTurn(name,I.orient(axes(parts[name].A),point(o.forward||forward),tangent,w));
      return pup;
    };
    pup.clear=()=>{
      for(const key in pup.pose)delete pup.pose[key];
      for(const name of names){parts[name].frame.length=0;parts[name].visual.length=0;}
      return pup;
    };
    const inactive=I.hidden(),hidden=rows(inactive.axes).concat(xyz(inactive.offset));
    function writeBones(output){
      pup.solve();
      for(const name of order){
        const p=parts[name];
        if(channel(pup.pose[name],'show',1)===0){
          for(let i=0;i<p.skin.n;i++)output.set(hidden,(p.first+i)*12);
        }else{
          const shape=p.visual.length?D.chain(p.D,...p.visual):p.D;
          p.skin.fill(output,p.first,shape,{A:p.A,t:p.t});
        }
      }
      return output;
    }
    pup.flush=()=>{
      writeBones(bones);
      if(pup.correctives.size||corrective.hasMeshes())corrective.refresh(bones);
      return pup;
    };
    const stage=world.anim?.systems?world.anim:null;
    pup.anim=skinning.bind(world,{
      ids:bindings.map(row=>row[0]),bid:Uint16Array.from(bindings,row=>row[1]),bid2:Uint16Array.from(bindings,row=>row[2]),
      w2:Float32Array.from(bindings,row=>row[3]),M:bones,correctPose:corrective.frame,react:definition.react===true,
      pose(t,dt){
        pup.time=t;
        pup.clear();
        const sample=sampler??definition.pose;
        if(sample)sample(t,dt,pup);
        writeBones(bones);
      }
    });
    pup.splats=bindings.length;
    for(let i=0;i<count;i++)bones.set(identity,i*12);
    if(stage){
      const own=pup.anim;
      world.anim=stage;
      stage.bones=own.bones;
      stage.boned=own.boned;
      pup.system=stage.add({update(dt,t){
        own.update(dt,t);
        for(let i=0;i<own.rows.length;i++)if(own.rows[i]){stage.rows[i]=1;own.rows[i]=0;}
      }});
      pup.anim=stage;
    }
    pup.viewPoses=load('KIT.viewPoses.bind')(world,pup,writeBones,corrective);
    if(definition.viewPoses)pup.viewPoses.set(definition.viewPoses);
    return pup;
  };
}
