// A conservative schema specialization. Custom style, prefab, procedural and
// animated scenes need the full host resolver before their fields can be checked.
const keys=new Set(['id','solids','seed','style']);
const common={id:'str',mat:'mat',res:'pos',turn:'vec3'};
const primitive=new Set(['ground','ball','rock','box','torus']);
const codes=s=>Array.from({length:s.length},(_,i)=>s.charCodeAt(i));
const vector=v=>Array.isArray(v)&&v.length===3&&v.every(Number.isFinite);
const descriptions={str:'text',num:'a number',pos:'a number above 0',vec3:'three numbers [x, y, z]'};
const tests={str:v=>typeof v==='string',num:Number.isFinite,pos:v=>Number.isFinite(v)&&v>0,vec3:vector};

export function checkPrimitive(I,load,spec){
  if(!spec||typeof spec!=='object'||Object.keys(spec).some(k=>!keys.has(k))||
    !Array.isArray(spec.solids)||spec.seed!==undefined&&!Number.isSafeInteger(spec.seed)||
    spec.style!==undefined&&typeof spec.style!=='string')return;
  const kinds=load('KIT.diorama.kinds'),styles=load('KIT.diorama.styles');
  const style=styles[spec.style??'slate'];
  if(!style?.roles)return;
  const problems=[],seen=new Set(),areas=[];
  const add=(path,problem,hint='',level='error')=>problems.push({level,path,problem,hint});
  function suggest(key,table,label){
    const choices=Object.keys(table);
    const nearest=choices[I.nearest(codes(String(key)),choices.map(codes))];
    return nearest?'did you mean "'+nearest+'"?':label+': '+choices.join(', ');
  }
  if(typeof spec.id!=='string'||!/^[a-z0-9-]+$/.test(spec.id))
    add('id','a diorama needs an id of small letters, digits and dashes','for example "old-shrine"');
  for(const [i,s] of spec.solids.entries()){
    if(!s||typeof s!=='object'||typeof s.kind!=='string')return;
    const path='solids['+i+']';
    if(!Object.hasOwn(kinds,s.kind)){
      add(path+'.kind','no kind of solid called "'+s.kind+'"',suggest(s.kind,kinds,'kinds'));
      continue;
    }
    if(!primitive.has(s.kind))return;
    const {need,may}=kinds[s.kind],fields={...common,...need,...may};
    if(Object.keys(s).some(key=>key!=='kind'&&!Object.hasOwn(fields,key)))return;
    for(const key of Object.keys(need))if(s[key]===undefined)
      add(path+'.'+key,'missing','a '+s.kind+' needs: '+Object.keys(need).join(', '));
    for(const [key,type] of Object.entries(fields)){
      const v=s[key];
      if(v===undefined)continue;
      if(type==='mat'){
        if(typeof v!=='string')return;
        if(!style.roles[v])add(path+'.mat','no role called "'+v+'" in this style',suggest(v,style.roles,'roles'));
      }else{
        const choices=type.split('|');
        if(!choices.some(t=>tests[t](v)))
          add(path+'.'+key,'this should be '+choices.map(t=>descriptions[t]).join(' or '),'it is '+JSON.stringify(v));
      }
    }
    if(s.id!==undefined){
      if(seen.has(s.id))add(path+'.id','two solids are called "'+s.id+'"');
      seen.add(s.id);
    }
    if(Number.isFinite(s.res)&&s.res<.03)
      add(path+'.res','a grain of '+s.res+' is very fine','most solids want 0.06 to 0.15; the count goes up with the square','warning');
    const ground=s.kind==='ground';
    areas.push({radius:Number.isFinite(s.r)?s.r:ground?Number(s.rad||8):1,vector:vector(s.r)?s.r:[],
      half:vector(s.half)?s.half:[],ground,res:Number.isFinite(s.res)?s.res:style.finish.res||.09});
  }
  const thousands=I.estimate(areas);
  if(thousands)add('solids','about '+thousands+',000 splats by a rough count: heavy on a phone',
    'coarser "res" on the big solids brings it down fastest','warning');
  return problems;
}
