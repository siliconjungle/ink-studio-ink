import {point,axes,xyz,rows} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

const format='ink-studio/pose-corrective',page=128,maxRows=4096;
const record=o=>o&&Object.getPrototypeOf(o)===Object.prototype;
const name=s=>typeof s==='string'&&s.trim().length>0&&s.length<=128;
const vector=(a,n)=>Array.isArray(a)&&a.length===n&&Array.from(a).every(Number.isFinite);
const bounded=a=>a.every(x=>Math.abs(x)<=1000);
const stroke=s=>({at:point(s.at),move:point(s.move),radius:s.radius});
function check(ok,message){if(!ok)throw new RangeError('Pose corrective: '+message);}
function read(bones,id){
  const i=id*12;
  return {axes:axes(bones.subarray(i,i+9)),offset:point(bones.subarray(i+9,i+12))};
}
function write(bones,id,f){
  bones.set(rows(f.axes),id*12);
  bones.set(xyz(f.offset),id*12+9);
}
function sample(bones,rest){
  const primary=read(bones,rest[3]);
  return {p:point(rest),primary,secondary:rest[5]?read(bones,rest[4]):primary,blend:rest[5]};
}

export function correctives(I,skinning,load){
  const rigs=new WeakMap();
  const rotation=a=>vector(a,9)&&I.rotation(axes(a));
  const driver=part=>rows(I.driver(axes(part.rotation)));
  const weight=(joints,motions)=>numberValue(I.weight(Array.from(joints,j=>({
    pose:axes(motions.get(j.part)),at:axes(j.at),radius:j.radius
  }))));
  function brush(strokes){
    check(Array.isArray(strokes)&&strokes.length>0&&strokes.length<=64,'provide 1–64 posed sculpt strokes');
    return Array.from(strokes,s=>{
      check(record(s)&&vector(s.at,3)&&vector(s.move,3)&&Number.isFinite(s.radius)&&I.stroke(point(s.move),s.radius),
        'brush needs at, move and a radius; move must fit inside it');
      return {at:s.at.slice(),move:s.move.slice(),radius:s.radius};
    });
  }
  function sculpt(at,strokes){
    const f=I.sculpt(point(at),Array.from(strokes,stroke));
    return f.touched?{delta:xyz(f.delta),change:rows(f.change)}:null;
  }
  function bind(world,puppet,data){
    let layers=[],active=new Map(),driverNames=[],weights=[],base=puppet.bones,buffer;
    const meshes=new Map(),skinned=id=>I.skinned(data[id*16+11]);
    function rest(id){
      const k=id*16;
      return active.get(id)?.rest??[data[k],data[k+1],data[k+2],data[k+12],data[k+13],data[k+14]];
    }
    function mapping(joints,slots){
      check(Array.isArray(joints)&&joints.every(joint=>puppet.names.includes(joint)||Object.hasOwn(slots??{},joint)),
        'mesh joints need a named puppet part or an explicit bone slot');
      const order=joints.map(joint=>Object.hasOwn(slots??{},joint)?slots[joint]:puppet.parts[joint].first);
      check(order.every(i=>Number.isSafeInteger(i)&&i>=0&&i<puppet.bones.length/12),'invalid mesh bone slot');
      return order;
    }
    const rotations=()=>Object.fromEntries(puppet.names.map(name=>[name,driver(puppet.parts[name])]));
    const matrices=(bones,order)=>order.flatMap(i=>Array.from(bones.subarray(i*12,i*12+12)));
    const meshPose=(joints,{bones}={})=>({matrices:matrices(puppet.bones,mapping(joints,bones)),rotations:rotations()});
    function attachMesh(binding,{bones}={}){
      check(binding?.mesh&&Array.isArray(binding.drivers)&&Array.isArray(binding.joints)&&typeof binding.pose==='function'&&
        binding.drivers.every(key=>puppet.names.includes(key))&&![...meshes.keys()].some(b=>b.mesh===binding.mesh),
        'attach a distinct mesh shape-key binding driven by named puppet parts');
      const order=mapping(binding.joints,bones);
      binding.pose(matrices(puppet.bones,order),{rotations:rotations()});
      meshes.set(binding,order);
      return ()=>meshes.delete(binding);
    }
    function joints(authored,capturing){
      const known=new Set();
      check(Array.isArray(authored)&&authored.length>0&&authored.length<=8,'provide 1–8 driving joints');
      return Array.from(authored,row=>{
        check(record(row)&&name(row.part)&&puppet.names.includes(row.part)&&!known.has(row.part)&&
          Number.isFinite(row.radius)&&row.radius>0&&row.radius<=180,'drivers need distinct part names and radii in degrees');
        known.add(row.part);
        const at=capturing?driver(puppet.parts[row.part]):row.at;
        check(rotation(at),'invalid captured joint rotation');
        return {part:row.part,radius:row.radius,at:Array.from(at)};
      });
    }
    function capture(definition={}){
      check(record(definition)&&name(definition.id),'capture needs a corrective name');
      const {id,drivers,select}=definition;
      const selector=select===undefined?null:load('TargetSelectors.prepare')(select);
      const strokes=brush(definition.strokes),labels=selector&&load('TargetSelectors.index')(world);
      const matches=selector&&load('TargetSelectors.matches'),paint=strokes.map(stroke),edits=[];
      puppet.flush();
      const captured=joints(drivers,true),bound=puppet.anim.boned;
      for(let start=0;start<bound.length;start+=page){
        const ids=Array.from(bound.slice(start,start+page));
        const mask=I.mask(ids.map(i=>data[i*16+11]));
        const selected=ids.filter((i,j)=>mask[j]&&!puppet.anim.physicsOwned?.[i]&&(!selector||matches(selector,labels.row(i))));
        if(!selected.length)continue;
        const original=selected.map(rest),fields=I.capture_rows(original.map(v=>sample(puppet.bones,v)),paint);
        fields.forEach((field,i)=>{
          if(!field.status)return;
          check(field.status!==2,'the selected shape needs an invertible bone at the target pose');
          check(field.status!==3,'the sculpt folds geometry over; increase the brush radius or reduce its move');
          edits.push({index:selected[i],rest:original[i].slice(),delta:xyz(field.delta),gradient:rows(field.gradient)});
          check(edits.length<=maxRows,'a corrective can affect up to '+maxRows+' splats');
        });
      }
      check(edits.length,'the sculpt did not reach a selected skinned splat');
      return {format,version:1,id,joints:captured,rows:edits,sculpt:{...(selector&&{select:{...selector}}),strokes}};
    }
    function retag(id,first,second){
      data[id*16+12]=first;
      data[id*16+13]=second;
      puppet.anim.rows[id>>9]=1;
    }
    function set(authored){
      check(Array.isArray(authored)&&authored.length<=32,'provide up to 32 correction layers');
      for(const {index,first,second} of active.values())
        check(skinned(index)&&!puppet.anim.physicsOwned?.[index]&&data[index*16+12]===first&&data[index*16+13]===second,
          'restore detached or re-bound splats before replacing their correction layers');
      const known=new Set(),editable=new Set(puppet.anim.boned),next=new Map();
      let cursor=puppet.bones.length/12;
      const compiled=Array.from(authored,(asset,slot)=>{
        check(record(asset)&&asset.format===format&&asset.version===1&&name(asset.id)&&!known.has(asset.id),
          'invalid or duplicate correction asset');
        known.add(asset.id);
        const captured=joints(asset.joints,false),seen=new Set();
        check(Array.isArray(asset.rows)&&asset.rows.length>0&&asset.rows.length<=maxRows,'invalid correction rows');
        for(const entry of asset.rows){
          check(record(entry)&&Number.isSafeInteger(entry.index)&&editable.has(entry.index)&&skinned(entry.index)&&
            !puppet.anim.physicsOwned?.[entry.index]&&!seen.has(entry.index)&&vector(entry.rest,6)&&
            vector(entry.delta,3)&&vector(entry.gradient,9)&&bounded(entry.delta)&&bounded(entry.gradient),
            'invalid or unavailable skinned correction row');
          const index=entry.index,original=rest(index);
          check(original.every((v,k)=>v===entry.rest[k]),'the saved sculpt belongs to a different bake or skin binding at row '+index);
          seen.add(index);
          if(!next.has(index)){
            const first=cursor++,second=original[5]?cursor++:0;
            next.set(index,{index,rest:original,first,second,edits:[]});
          }
          next.get(index).edits.push({slot,delta:point(entry.delta),gradient:axes(entry.gradient)});
        }
        return {...structuredClone(asset),joints:captured};
      });
      // Mutate public skin bindings only once the entire replacement passes.
      check(next.size<=maxRows&&cursor<=65535,'combined corrective skin exceeds its row or bone budget');
      const table=next.size?new Float32Array(cursor*12):undefined;
      for(const row of active.values())retag(row.index,row.rest[3],row.rest[4]);
      for(const row of next.values())retag(row.index,row.first,row.second);
      layers=compiled;
      active=next;
      buffer=table;
      driverNames=[...new Set(layers.flatMap(layer=>layer.joints.map(j=>j.part)))];
      refresh(base);
      return editor;
    }
    function apply(bones,output){
      output.set(bones);
      const pending=[];
      function flush(){
        const items=pending.map(row=>({skin:sample(bones,row.rest),edits:puppet.anim.physicsOwned?.[row.index]?[]:row.edits}));
        const results=I.apply_rows(items,weights);
        pending.forEach((row,i)=>{
          write(output,row.first,results[i].first);
          if(row.rest[5])write(output,row.second,results[i].second);
        });
        pending.length=0;
      }
      for(const row of active.values()){pending.push(row);if(pending.length===page)flush();}
      if(pending.length)flush();
      return output;
    }
    function frame(bones){
      base=bones;
      if(meshes.size){
        const pose=rotations();
        for(const [binding,order] of meshes)binding.pose(matrices(bones,order),{rotations:pose});
      }
      if(!buffer){weights=[];return bones;}
      const snapshots=new Map(driverNames.map(key=>[key,driver(puppet.parts[key])]));
      weights=layers.map(layer=>weight(layer.joints,snapshots));
      return apply(bones,buffer);
    }
    function refresh(bones){
      puppet.anim.bones=frame(bones);
      if(world.rest===data&&world.data!==data)
        world.data=world.posedBuf=skinning.posed({data,anim:puppet.anim,posedBuf:world.posedBuf});
    }
    const editor=Object.freeze({capture,set,meshPose,attachMesh,get size(){return layers.length;},
      assets:()=>structuredClone(layers),state:()=>layers.map(({id,rows},i)=>({id,rows:rows.length,weight:weights[i]??0}))});
    rigs.set(world,editor);
    return {editor,frame,refresh,viewFrame:bones=>buffer?apply(bones,new Float32Array(buffer.length)):bones,
      hasMeshes:()=>meshes.size>0};
  }
  return {bind,forWorld:world=>rigs.get(world),kernel:{rotation,weight,brush,sculpt}};
}
