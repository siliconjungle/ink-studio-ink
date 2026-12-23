const fields=['roughness','metalness','ior','transmission','thickness','absorption','color','coating'];
function record(value,keys,name){
  if(!value||typeof value!=='object'||Array.isArray(value)||Object.keys(value).some(k=>!keys.includes(k)))
    throw new TypeError('Invalid '+name+' controls');
}

export function installMaterials({provide,load},I){
  const normalized=new WeakSet();
  function number(value,lo,hi,name){
    if(typeof value!=='number'||!I.valid(value,lo,hi))throw new RangeError(name+' must be in '+lo+'..'+hi);
    return value;
  }
  function color(value,name='Material color'){
    if(typeof value==='string'&&/^#[0-9a-f]{6}$/i.test(value))return Array.from(I.pigment(parseInt(value.slice(1),16),false));
    if(!Array.isArray(value)||value.length!==3)throw new TypeError(name+' needs #rrggbb or normalized RGB');
    return value.map(v=>number(v,0,1,name));
  }
  function describe(input={}){
    if(normalized.has(input))return input;
    record(input,fields,'material');
    const {roughness=.45,metalness=0,ior=1.5,transmission=0,thickness=.1,absorption=0}=input;
    if(Array.isArray(roughness)){
      if(roughness.length!==2)throw new TypeError('Roughness needs a number or along/across pair');
      roughness.forEach(v=>number(v,0,1,'Roughness'));
    }else number(roughness,0,1,'Roughness');
    const result={
      roughness:Array.isArray(roughness)?Object.freeze(roughness.slice()):roughness,
      metalness:number(metalness,0,1,'Metalness'),ior:number(ior,1,4,'IOR'),
      transmission:number(transmission,0,1,'Transmission'),thickness:number(thickness,.0001,1024,'Thickness'),
      absorption:number(absorption,0,32,'Absorption')
    };
    if(input.color!==undefined)result.color=Object.freeze(color(input.color));
    const c=input.coating===undefined||input.coating===false?{weight:0}:
      typeof input.coating==='number'?{weight:input.coating}:input.coating;
    record(c,['weight','roughness','ior','color'],'coating');
    result.coating=Object.freeze({
      weight:number(c.weight??1,0,1,'Coating weight'),roughness:number(c.roughness??.12,0,1,'Coating roughness'),
      ior:number(c.ior??1.5,1,4,'Coating IOR'),color:Object.freeze(color(c.color??'#ffffff','Coating color'))
    });
    normalized.add(result);
    return Object.freeze(result);
  }
  function apply(base,controls){
    if(Array.isArray(base))base={r:base};
    if(!base||typeof base!=='object')throw new TypeError('A controlled material needs a base material or ramp');
    return {...base,controls:describe(controls)};
  }
  function baseColor(c,input,palette,packed){
    if(c.color)return c.color;
    if(typeof input.albedo==='string'||Array.isArray(input.albedo))return color(input.albedo);
    if(palette){
      const entry=palette[Number.isInteger(input.albedo)?input.albedo:input.r?.at(-1)];
      if(Number.isInteger(entry))return Array.from(I.pigment(entry>>>0,!!packed));
      if(Array.isArray(entry)&&entry.length===3)
        return packed?entry.map(v=>I.channel(number(v,0,255,'Palette byte'))):color(entry);
    }
    return input.surface?.materialBaseColor??[1,1,1];
  }
  function resolve(input,options=undefined){
    return resolveMaterial(input,options);
  }
  function resolveMaterial(input,{palette,packed=false}={},diagnostic){
    if(!input||typeof input!=='object'||Array.isArray(input))return input;
    const top=input.top&&resolve(input.top,{palette,packed});
    if(input.controls===undefined)return top===input.top?input:{...input,top};
    const c=describe(input.controls),coat=c.coating;
    const [along,across]=Array.isArray(c.roughness)?c.roughness:[c.roughness,c.roughness];
    const tint=baseColor(c,input,palette,packed);
    const f=I.finish(+along,+across,c.ior,c.metalness,c.transmission,[+tint[0],+tint[1],+tint[2]],coat.weight,coat.ior,coat.roughness);
    if(diagnostic){
      diagnostic.dielectricF0=f.dielectricF0;
      diagnostic.effectiveTransmission=f.transmission;
    }
    const layers={
      'control-diffuse':{type:'tint',blend:'multiply',color:Array.from(f.diffuse),strength:1},
      'control-reflection':{type:'reflection',f0:f.reflectionF0,power:5,strength:f.reflectionStrength,
        sky:Array.from(f.sky),horizon:Array.from(f.horizon),ground:Array.from(f.ground)},
      'control-specular':{type:'specular',roughness:Array.from(f.roughness),color:Array.from(f.specular),strength:f.strength},
      'control-coating':{type:'specular',roughness:f.coatRoughness,color:coat.color,strength:f.coatStrength}
    };
    const prior=input.surface?.materialControls,authored=prior?input.surface.materialOverrides:input.surface;
    const merge=load('SurfaceLook.merge');
    const surface=merge({layers},authored);
    surface.materialControls=c;
    surface.materialOverrides=merge({},authored);
    surface.materialBaseColor=Array.from(tint);
    const override=prior?input.surface.materialOpticalOverride:input.optical;
    if(override)surface.materialOpticalOverride=override;
    const options=f.transmission>0?{coverage:f.coverage,reflection:f.dielectricF0,absorption:c.absorption,
      ...override,depth:{thickness:c.thickness,...override?.depth}}:override;
    const optical=options&&load('KIT.optical.material')(options);
    return {...input,...(top&&{top}),controls:c,surface,...(optical&&{optical,a:input.a??2.6}),
      model:{...input.model,roughness:f.average,metallic:c.metalness}};
  }
  function inspect(input,options){
    const material=input?.controls===undefined?{controls:input}:input;
    const diagnostic={},mapped=resolveMaterial(material,options,diagnostic);
    return {controls:describe(material.controls),...diagnostic,layers:mapped.surface.layers,
      optical:mapped.optical??null,model:mapped.model};
  }
  function update(world,binding,patch,options={}){
    record(options,['replace'],'material update');
    if(options.replace!==undefined&&typeof options.replace!=='boolean')throw new TypeError('Material replacement must be boolean');
    const entry=world?.surfaces?.[binding-1];
    if(!Number.isSafeInteger(binding)||binding<1||!entry?.settings?.materialControls||
       !(world.data instanceof Float32Array)||!(world.surfaceData instanceof Float32Array))
      throw new TypeError('Material update needs a controlled one-based surface binding');
    record(patch,fields,'material');
    const previous=entry.settings.materialControls;
    const controls=describe(options.replace?patch:{...previous,...patch,
      ...(patch.coating&&typeof patch.coating==='object'&&{coating:{...previous.coating,...patch.coating}})});
    const {surface,optical:o}=resolve({controls,surface:entry.settings,albedo:entry.settings.materialBaseColor});
    const profile=o&&I.profile(o.absorption,o.scattering,o.reflection,o.depth.thickness,o.scatteringColor??[],
      o.depth.scale,o.reflectionColor,o.coverage);
    const rows=world.opticalSplats?world.opticalSplats.slice():profile?new Float32Array(world.count*12):null;
    let count=0;
    for(let i=0;i<world.count;i++)if(world.surfaceData[i*8]===binding){
      count++;
      if(!rows)continue;
      if(profile)rows.set(profile,i*12);
      else rows.fill(0,i*12,i*12+12);
    }
    if(!count)throw new RangeError('Material binding has no carrier splats');
    entry.settings=surface;
    if(rows){
      if(rows.some((v,i)=>i%12===3&&v>0))world.opticalSplats=rows;
      else delete world.opticalSplats;
    }
    if(world.anim?.rows)for(let i=0;i<world.count;i++)if(world.surfaceData[i*8]===binding)world.anim.rows[i>>9]=1;
    world.materialRevision=(world.materialRevision??0)+1;
    return {binding,count,controls};
  }
  provide('KIT.pbr.footprint',(x,y,scale,sample)=>{
    const [a,b,c,d]=I.taps(x,y,scale);
    return [sample(a,c),sample(b,c),sample(a,d),sample(b,d)];
  });
  provide('KIT.pbr.restPoint',(affine,point)=>affine?
    affine.map(row=>I.affine(Array.from(row),point[0],point[1],point[2])):point);
  provide('KIT.pbr.finish',(plan,id,position,roughness,metalness)=>{
    const m=plan?.materials[id-1];
    if(!m)return [roughness,metalness];
    let rough=m.roughness<0?roughness??.45:m.roughness;
    let metal=m.metalness<0?metalness??0:m.metalness;
    for(const p of plan.projections){
      if(p.id&&p.id!==id)continue;
      // Mapping on the caller's array keeps Float32 positions rounded before the dot products.
      const [x,y,z]=position.map((v,i)=>I.offset(v,+p.origin[i]));
      const weight=I.projection(x,y,z,Array.from(p.u),Array.from(p.v),
        Array.from(p.normal),p.reach,p.weight,p.feather||0);
      if(!weight)continue;
      if(p.roughness>=0)rough=I.projected(rough,p.roughness,weight);
      if(p.metalness>=0)metal=I.projected(metal,p.metalness,weight);
    }
    return [rough,metal];
  });
  for(const root of ['KIT.material','MaterialControls']){
    provide(root+'.describe',describe);
    provide(root+'.apply',apply);
    // Surface overrides and optical validation still use Studio services.
    provide(root+'.resolve',resolve,{partial:true});
    provide(root+'.inspect',inspect,{partial:true});
    provide(root+'.update',update,{partial:true});
  }
}
