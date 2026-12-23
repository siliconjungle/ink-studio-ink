import {axes,point,rows,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

const vector=v=>Array.isArray(v)&&v.length===3&&Array.from(v).every(Number.isFinite);
const record=v=>v&&Object.getPrototypeOf(v)===Object.prototype;
const name=v=>typeof v==='string'&&v.trim().length>0&&v.length<=96;
const zero=[0,0,0];
function check(ok,message){if(!ok)throw new RangeError('View poses: '+message);}

// Compile names to stable joint and prop slots once. The native blend
// separately reports the order in which props become active for a view.
function compile(I,puppet,asset){
  if(asset==null||asset===false)return null;
  const part=id=>name(id)&&Object.hasOwn(puppet.parts,id);
  check(record(asset)&&asset.format==='ink-studio/view-poses'&&asset.version===1&&part(asset.anchor),
    'expected a version 1 asset with a named puppet anchor');
  const {anchor,chains:arms={},locks:contacts={},sectors}=asset;
  check(record(arms)&&record(contacts)&&Array.isArray(sectors)&&sectors.length>0&&sectors.length<=24,
    'expected named chains and locks and 1–24 sectors');
  function under(id,ancestor){
    for(let p=id;p;p=puppet.parts[p].parent)if(p===ancestor)return true;
    return false;
  }
  const chains=[],props=[],locks=[],indices=new Map();
  for(const [id,chain] of Object.entries(arms)){
    const {upper,lower,wrist,point:at,grip}=chain??{};
    check(name(id)&&record(chain)&&part(upper)&&part(lower)&&part(wrist)&&vector(at)&&
      puppet.parts[lower].parent===upper&&puppet.parts[wrist].parent===lower,
      'chain '+id+' needs an upper, lower and separate wrist in order, with a contact point');
    check(!under(anchor,upper)&&chains.every(other=>!under(upper,other.upper)&&!under(other.upper,upper)),
      'chains must be independent of each other and the anchor');
    if(grip!==undefined){
      check(part(grip)&&!puppet.parts[grip].parent&&grip!==anchor&&!under(anchor,grip),'grips need a separate top-level prop');
      if(!props.includes(grip))props.push(grip);
    }
    indices.set(id,chains.length);
    chains.push({id,upper,lower,wrist,at:at.slice(),grip});
  }
  for(const {id,upper} of chains)check(props.every(prop=>!under(upper,prop)),
    'chain '+id+' cannot hang from an edited prop');
  for(const [id,lock] of Object.entries(contacts)){
    check(name(id)&&!indices.has(id)&&record(lock)&&part(lock.part)&&vector(lock.point),
      'invalid or duplicate contact lock '+id);
    check(chains.every(arm=>!under(lock.part,arm.upper))&&props.every(prop=>!under(lock.part,prop)),
      'lock '+id+' must be independent of the edited chains and props');
    locks.push({id,part:lock.part,at:lock.point.slice()});
  }
  const ids=new Set(),layers=Array.from(sectors,row=>{
    const {id,yaw,width,elbows={},props:moves={}}=row??{};
    check(record(row)&&name(id)&&!ids.has(id)&&Number.isFinite(yaw)&&Number.isFinite(width)&&width>0&&width<=360&&
      record(elbows)&&record(moves),'invalid sector '+id);
    ids.add(id);
    const edits=Object.entries(elbows),placed=Object.entries(moves);
    check(edits.length+placed.length>0,'sector '+id+' needs an elbow or prop edit');
    return {yaw,width,elbows:edits.map(([key,bend])=>{
      check(indices.has(key)&&Number.isFinite(bend)&&Math.abs(bend)<=180,'invalid elbow edit on '+key);
      return {id:indices.get(key),angle:bend};
    }),props:placed.map(([key,edit])=>{
      const {move=zero,rotation=zero}=edit??{},index=props.indexOf(key);
      check(index>=0&&record(edit)&&vector(move)&&vector(rotation)&&I.valid_prop(point(move),point(rotation)),
        'invalid or ungripped prop edit on '+key);
      return {id:index,move:point(move),rotation:point(rotation)};
    })};
  });
  return {anchor,chains,props,locks,layers,ids:[...ids],asset:structuredClone(asset)};
}

function solve(I,puppet,definition,camera){
  puppet.solve();
  const {anchor,chains,props,locks,layers,ids}=definition;
  const mounted=name=>puppet.point(name,puppet.parts[name].pivot);
  const view=I.camera(axes(puppet.parts[anchor].A),point(mounted(anchor)),point(camera.ortho?camera.back:camera.eye),!!camera.ortho);
  const edit=I.blend(view,layers,chains.length,props.length);
  const weights=edit.weights.map((weight,i)=>({id:ids[i],weight}));
  const report={yaw:view.hasYaw?view.yaw:null,weights,gain:1,elbows:Object.create(null),props:Object.create(null),
    contacts:Object.create(null),applied:false};
  const locked=locks.map(lock=>({...lock,from:puppet.point(lock.part,lock.at)}));
  const limbs=chains.map(({upper,lower,wrist,at})=>({
    shoulder:point(mounted(upper)),elbow:point(mounted(lower)),hand:point(mounted(wrist)),
    contact:point(puppet.point(wrist,at)),rotation:axes(puppet.parts[wrist].A)
  }));
  const held=new Map(),poses=new Map();
  for(const slot of edit.order){
    const id=props[slot],grips=limbs.filter((_,j)=>chains[j].grip===id);
    const hold=I.hold(view.frame,point(mounted(id)),edit.props[slot],grips,report.gain);
    report.gain=hold.gain;
    held.set(id,hold);
  }
  for(const [id,hold] of held){
    const prop=I.prop(view.frame,hold,report.gain),to=xyz(prop.at);
    poses.set(id,prop);
    if(prop.changed){
      puppet.rotate(id,rows(prop.delta));
      puppet.pin(id,puppet.parts[id].pivot,to);
      report.applied=true;
    }
    report.props[id]={from:xyz(prop.pivot),to};
  }
  let valid=true;
  function contact(id,from,target,actual,kind){
    const result=I.contact(point(target),point(actual));
    valid&&=result.valid;
    report.contacts[id]={from,target,actual,error:numberValue(result.error),kind};
  }
  const fixed=I.still();
  chains.forEach(({id,upper,lower,wrist,at,grip},i)=>{
    const limb=limbs[i],arm=I.arm(limb,poses.get(grip)??fixed,edit.elbows[i]);
    // Re-evaluate child mounts after each world turn. User deformation
    // callbacks can move a child pivot, including between two joints.
    if(arm.active){
      puppet.rotate(upper,rows(arm.upper));
      puppet.rotate(lower,rows(I.lower(point(mounted(lower)),point(mounted(wrist)),arm.target)));
      puppet.rotate(wrist,rows(I.wrist(arm.wrist,axes(puppet.parts[wrist].A))));
      report.applied=true;
    }
    const actual=puppet.point(wrist,at);
    report.elbows[id]={from:xyz(limb.elbow),to:mounted(lower)};
    const from=xyz(limb.contact),target=poses.get(grip)?.changed?xyz(arm.goal):from;
    contact(id,from,target,actual,grip?'grip':'wrist');
  });
  for(const {id,from,part,at} of locked)contact(id,from,from,puppet.point(part,at),'lock');
  if(!valid){report.applied=false;report.limited='contact could not be retained';}
  else if(report.gain<1)report.limited='prop reach';
  return report;
}

export function viewPoses(I,skinning){
  const bindings=new WeakMap(),key=Symbol('view pose source');
  function bind(world,puppet,writeBones,correctives){
    let definition;
    function sample(camera){
      check(camera&&vector(camera.back)&&(camera.ortho||vector(camera.eye)),'expected a resolved camera');
      if(!definition)return null;
      const previous=puppet.pose;
      puppet.pose=Object.fromEntries(Object.entries(previous).map(([id,pose])=>[id,{...pose}]));
      try{
        const report=solve(I,puppet,definition,camera);
        const bones=report.applied?correctives.viewFrame(writeBones(new Float32Array(puppet.bones.length))):null;
        return {report,bones};
      }finally{
        puppet.pose=previous;
        puppet.solve();
      }
    }
    const editor=Object.freeze({
      set(asset){definition=compile(I,puppet,asset);return editor;},
      get active(){return definition!=null;},
      asset(){return definition&&structuredClone(definition.asset);},
      sample
    });
    bindings.set(world,editor);
    return editor;
  }
  const source=world=>world[key]??world,forWorld=world=>bindings.get(source(world));
  function frame(world,camera,{enabled=true,headless=false}={}){
    const editor=forWorld(world),canonical=source(world);
    if(!editor?.active)return world;
    const bones=enabled&&editor.sample(camera)?.bones;
    if(!headless&&!bones&&!world[key])return world;
    const anim=bones||world[key]?{...world.anim,bones:bones||canonical.anim.bones}:world.anim;
    if(!headless)return {...world,anim,[key]:canonical};
    const rest=world.rest??canonical.data;
    if(!bones&&!world[key]&&world.rest===rest&&world.data!==rest)return world;
    return {...world,anim,rest,[key]:canonical,data:skinning.posed({data:rest,anim,posedBuf:undefined})};
  }
  return {bind,frame,forWorld,source};
}
