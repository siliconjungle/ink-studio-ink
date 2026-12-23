import {point,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

const optionsByKind={
  slice:['plane','counts'],
  lic:['plane','counts','length','step','seed','grain','kernel','motion','minSpeed','maxWork'],
  contours:['plane','levels','cell','maxCells'],
  isosurface:['level','inside','resolution','maxCells','maxTriangles','edgeRefinements'],
  streamlines:['seeds','maxChecks','direction','step','minStep','tolerance','normalize','maxLength','maxSteps','closeDistance'],
  glyphs:['points','plane','counts','scale','normalize','minLength','maxLength']
};
const rampDefault=['#192b68','#276f9b','#32bbb3','#dddf8b','#ffad63'];
const validBudget=n=>Number.isSafeInteger(n)&&n>=1&&n<=500000;
const finite=Number.isFinite;
const vector=(p,n=3)=>Array.isArray(p)&&p.length===n&&Array.from(p).every(finite);
const coords=p=>xyz(p).map(numberValue);
const level=value=>({valid:value!=null,value:value??0});
const line=(a,b,value)=>({a:point(a),b:point(b),level:level(value)});
const read=(data,i)=>({x:data[i],y:data[i+1],z:data[i+2]});
const chunk=256;
function check(test,message){
  if(!test)throw new TypeError('Field views: '+message);
}
function encode({origin,u,v,normal,size}){
  return {origin:point(origin),u:point(u),v:point(v),normal:point(normal),width:size[0],height:size[1]};
}

export function fieldVisuals(I,data,load){
  const validId=id=>load('KIT.world.data.id')(id);
  const record=v=>load('KIT.world.data.record')(v);
  const shape=(v,keys)=>record(v)&&Object.keys(v).every(k=>keys.includes(k));
  function rgb(hex){
    check(typeof hex==='string'&&/^#[\da-f]{6}$/i.test(hex),'colors need six-digit RGB hex');
    return coords(I.rgb(parseInt(hex.slice(1),16)));
  }
  function styleOf({color,ramp,domain,opacity=1,width=.018,head=.32,light=[-.35,.7,.6],ambient=.4}={}){
    const sun=vector(light)&&I.light(point(light));
    check((color===undefined||ramp===undefined)&&(ramp===undefined||Array.isArray(ramp)&&ramp.length>=2&&ramp.length<=32)&&
      (domain===undefined||vector(domain,2)&&domain[0]<domain[1]&&finite(domain[1]-domain[0]))&&
      finite(opacity)&&opacity>=0&&opacity<=1&&finite(width)&&width>0&&finite(head)&&head>0&&head<=.8&&
      sun.valid&&finite(ambient)&&ambient>=0&&ambient<=1,'invalid field view style');
    return {colors:color===undefined?Array.from(ramp??rampDefault,rgb):[rgb(color)],domain,opacity,width,head,
      light:coords(sun.direction),ambient};
  }
  function estimate(view){
    if(view.kind==='slice'||view.kind==='lic')return view.values.reduce((sum,v)=>sum+Number(v!==null),0);
    if(view.kind==='isosurface')return view.mesh.positions.length/9;
    if(view.kind==='glyphs')return I.glyphCost(view.arrows.length,!!view.frame);
    return I.estimate(view.paths.map(row=>row.points.length));
  }
  function draw(builder,view,style){
    const {colors,width,head,light,ambient}=style;
    const [lo,hi]=style.domain??view.range??[0,1];
    const settings={colors:colors.map(point),lo,hi,width,head,light:point(light),ambient};
    const density=numberValue(I.density(style.opacity));
    const tint=p=>colors.length===1?colors[0]:coords(p);
    function sticks(rows){
      for(const row of rows){
        const color=tint(row.color);
        for(const stick of row.sticks)if(stick.emit){
          builder.stick(...coords(stick.center),coords(stick.axis),numberValue(stick.extent),
            numberValue(stick.width),color,density);
        }
      }
    }
    function dabs(rows,frame){
      for(const dab of rows){
        builder.dab(...coords(dab.center),frame?.normal??coords(dab.normal),frame?.u??coords(dab.u),
          numberValue(dab.width),numberValue(dab.height),numberValue(dab.depth),frame?tint(dab.color):coords(dab.color),density);
      }
    }
    if(view.kind==='slice'||view.kind==='lic'){
      const frame=encode(view.frame);
      for(let i=0;i<view.values.length;i+=chunk){
        const samples=Array.from(view.values.slice(i,i+chunk),level);
        dabs(I.slice(settings,frame,...view.counts,i,samples),view.frame);
      }
    }else if(view.kind==='isosurface'){
      const {positions,normals}=view.mesh;
      for(let i=0;i<positions.length;){
        const rows=[];
        for(let j=0;j<chunk&&i<positions.length;j++,i+=9){
          rows.push({a:read(positions,i),b:read(positions,i+3),c:read(positions,i+6),normal:read(normals,i)});
        }
        dabs(I.surface(settings,view.level,rows));
      }
    }else if(view.kind==='glyphs'){
      const normal=point(view.frame?.normal??[0,1,0]);
      for(let i=0;i<view.arrows.length;i+=chunk){
        const rows=view.arrows.slice(i,i+chunk).map(({from,to,magnitude})=>line(from,to,magnitude));
        sticks(I.arrows(settings,rows,normal,!!view.frame));
      }
    }else{
      let rows=[];
      for(const path of view.paths){
        for(let i=1;i<path.points.length;i++){
          const value=path.level??path.magnitudes?.[i-1]??path.magnitudes?.[i];
          rows.push(line(path.points[i-1],path.points[i],value));
          if(rows.length===chunk){sticks(I.segments(settings,rows));rows=[];}
        }
      }
      if(rows.length)sticks(I.segments(settings,rows));
    }
  }
  function emit(builder,view,style,id){
    const first=builder.count();
    if(style.opacity>0)draw(builder,view,style);
    const count=builder.count()-first;
    if(count)builder.describeSplats?.(first,builder.count(),{object:'fieldView/'+id,material:'field-'+view.kind,
      target:{surface:'fieldView/'+id,tags:['field-view',view.kind]}});
    return {id,first,count,kind:view.kind,units:view.units,range:view.range};
  }
  function stamp(builder,view,{id='field',style,maxSplats=250000}={}){
    check(Object.hasOwn(optionsByKind,view?.kind)&&validId(id)&&validBudget(maxSplats),'invalid field view stamp');
    const settings=styleOf(style);
    check(settings.opacity===0||estimate(view)<=maxSplats,'visualization exceeds its splat budget');
    return emit(builder,view,settings,id);
  }
  function prepare(layers){
    if(layers===undefined)return [];
    check(Array.isArray(layers)&&layers.length<=16,'expected up to 16 field visualization layers');
    const ids=new Set();
    return Array.from(layers,row=>{
      const {id,kind,field,bounds,args,measure,options={},style}=row??{};
      check(shape(row,['id','kind','field','bounds','args','measure','options','style'])&&validId(id)&&!ids.has(id)&&
        Object.hasOwn(optionsByKind,kind)&&typeof field==='string'&&field.trim().length>0&&field.length<=256&&
        (measure===undefined||measure==='magnitude')&&shape(options,optionsByKind[kind]),'invalid or duplicate field visualization layer');
      if(bounds!==undefined)load('KIT.world.fields.bounds')(bounds);
      check(args===undefined||record(args),'expected a field query argument record');
      check(style===undefined||shape(style,['color','ramp','domain','opacity','width','head','light','ambient']),
        'unexpected field view style property');
      ids.add(id);
      return {id,kind,field,bounds,args,measure,options,style:styleOf(style)};
    });
  }
  function stampQuery(builder,query,layers,{bounds,maxSplats=250000}={}){
    check(validBudget(maxSplats),'invalid field visualization splat budget');
    let remaining=maxSplats;
    // Check every layer before mutating the destination builder.
    const plans=prepare(layers).map(({id,kind,field,bounds:box,args,measure,options,style})=>{
      const input=load('KIT.fieldViews.fromQuery')(query,field,{bounds:box,fallbackBounds:bounds,args});
      const source=measure?load('KIT.fieldViews.magnitude')(input):input;
      const view=load('KIT.fieldViews.'+kind)(source,options);
      if(style.opacity>0)remaining-=estimate(view);
      check(remaining>=0,'visualization exceeds its splat budget');
      return {id,field,view,style};
    });
    const reports=plans.map(({id,field,view,style})=>{
      const {first,...report}=emit(builder,view,style,id);
      return {...report,field};
    });
    return data.freeze(reports);
  }
  return {stamp,prepare,stampQuery};
}
