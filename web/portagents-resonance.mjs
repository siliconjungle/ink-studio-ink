import {point,xyz,vector} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

export function resonance(I,load){
  const record=x=>x!==null&&typeof x==='object'&&!Array.isArray(x);
  const id=name=>typeof name==='string'&&/^[A-Za-z0-9_][A-Za-z0-9_.-]{0,95}$/.test(name)&&
    !['__proto__','prototype','constructor'].includes(name);
  const own=Object.hasOwn;
  const copy=value=>load('KIT.world.data.copy')(value);
  const freeze=value=>load('KIT.procedural.data.freeze')(value);
  const check=(ok,message)=>{if(!ok)throw Error(message);};
  const planFormat='ink-studio/resonant-mode-plan', assetFormat='ink-studio/resonant-modes';
  const finite=Number.isFinite, positive=n=>finite(n)&&n>0, nonnegative=n=>finite(n)&&n>=0;
  const integer=(n,min,max)=>Number.isSafeInteger(n)&&n>=min&&n<=max;
  const fields=(v,keys)=>record(v)&&Object.keys(v).every(key=>keys.includes(key));
  const inputKinds=['authored','string','rectangle','mesh'];
  const originDefault=[0,0,0], axesDefault=[[1,0,0],[0,1,0]];
  const meshSettings=['count','speed','density','fixed','fixedVertices','decay','decayPerHz',
    'maxSweeps','tolerance','residualTolerance','maxWork'];

  function analytic(source){
    const {kind,count=12,speed,density=1,decay=4,decayPerHz=0,origin=originDefault}=source;
    const line=kind==='string';
    const sizes=line?[source.length]:source.size, rawAxes=line?[source.axis??axesDefault[0]]:source.axes??axesDefault;
    check(fields(source,['kind','count','speed','density','decay','decayPerHz','origin',...(line?['axis','length']:['axes','size'])])&&
      integer(count,1,64)&&positive(speed)&&positive(density)&&nonnegative(decay)&&nonnegative(decayPerHz)&&vector(origin)&&
      vector(sizes,line?1:2)&&sizes.every(positive)&&Array.isArray(rawAxes)&&rawAxes.length===sizes.length,
    'Invalid analytic modal settings');
    check(Array.from(rawAxes).every(p=>vector(p)),'Modal axis must be a finite direction');
    const result=I.analytic(rawAxes.map(point),sizes,count,speed,density,decay,decayPerHz);
    check(!result.error,[null,'Modal axis must be a finite direction','Modal rectangle axes must be orthogonal',
      'Analytic modal mass normalization exceeded range'][result.error]);
    const axes=result.axes.map(xyz),normalization=result.normalization;
    const modes=result.modes.map(({hz,decay,order},i)=>({id:'mode-'+(i+1),hz:numberValue(hz),decay:numberValue(decay),order}));
    return {modes,geometry:{kind,origin,axes,sizes,normalization},evidence:{algorithm:'analytic-pinned-'+kind}};
  }

  function validateModes(modes,geometry){
    const kind=geometry.kind, seen=new Set();
    check(Array.isArray(modes)&&integer(modes.length,1,64),'Modal asset needs 1–64 modes');
    for(const mode of modes){
      const fieldsByKind=kind==='mesh'?['shape','relativeResidual']:kind==='authored'?[]:['order'];
      check(fields(mode,['id','hz','decay',...fieldsByKind])&&id(mode.id)&&!seen.has(mode.id)&&positive(mode.hz)&&nonnegative(mode.decay),
        'Invalid or duplicate resonant mode');
      seen.add(mode.id);
      if(kind==='mesh')check(vector(mode.shape,geometry.vertices.length)&&nonnegative(mode.relativeResidual),'Invalid mesh mode shape');
      else if(kind!=='authored')check(vector(mode.order,geometry.sizes.length)&&mode.order.every(n=>integer(n,1,64)),
        'Invalid analytic mode order');
    }
  }

  function locator(geometry,modes){
    const {kind}=geometry;
    check(inputKinds.includes(kind),'Unknown modal geometry');
    let sample;
    if(kind==='mesh'){
      const {dimension,vertices,elements}=geometry;
      check([2,3].includes(dimension)&&Array.isArray(vertices)&&integer(vertices.length,dimension+1,4096)&&
        Array.from(vertices).every(v=>vector(v))&&Array.isArray(elements)&&integer(elements.length,1,4096),
      'Invalid modal asset mesh geometry');
      for(const indices of elements)
        check(Array.isArray(indices)&&indices.length===dimension+1&&indices.every(i=>integer(i,0,vertices.length-1)),
          'Invalid modal asset simplex indices');
      const loc=I.locator(vertices.map(point),elements);
      check(!loc.error,loc.error===2?'Modal simplex exceeded its numeric range':
        dimension===2?'Degenerate modal triangle':'Degenerate modal tetrahedron');
      sample=value=>{
        const gains=I.meshSite(loc,modes.map(row=>row.shape),point(value));
        check(gains.length,'Modal site lies outside the mesh');
        return gains.map(numberValue);
      };
    }else if(kind!=='authored'){
      const {origin,axes,sizes,normalization}=geometry, dim=kind==='string'?1:2;
      check(vector(origin)&&Array.isArray(axes)&&axes.length===dim&&Array.from(axes).every(axis=>vector(axis))&&
        I.validAxes(axes.map(point))&&vector(sizes,dim)&&sizes.every(positive)&&positive(normalization),'Invalid analytic modal geometry');
      sample=value=>{
        const gains=I.analyticSite(point(origin),axes.map(point),sizes,normalization,modes.map(row=>row.order),point(value));
        check(gains.length,'Modal site lies outside the analytic resonator');
        return gains.map(numberValue);
      };
    }
    validateModes(modes,geometry);
    function site(row,name){
      check(fields(row,kind==='authored'?['point','gains']:['point'])&&vector(row.point)&&
        (kind!=='authored'||vector(row.gains,modes.length)),'Invalid modal site '+name);
      const gains=sample?sample(row.point):row.gains.slice();
      check(gains.every(finite),'Modal site gain exceeded numeric range '+name);
      return {point:row.point.slice(),gains};
    }
    return {site,sample};
  }

  function siteTable(table,location,label){
    check(record(table)&&integer(Object.keys(table).length,1,32)&&Object.keys(table).every(id),'Invalid modal '+label+' table');
    return Object.fromEntries(Object.entries(table).map(([name,row])=>[name,location.site(row,name)]));
  }

  function bake(plan){
    check(fields(plan,['format','version','id','revision','source','excitations','pickups'])&&plan.format===planFormat&&
      plan.version===1&&id(plan.id)&&integer(plan.revision??1,1,Number.MAX_SAFE_INTEGER)&&record(plan.source)&&
      inputKinds.includes(plan.source.kind),'Expected a version 1 resonant mode plan');
    const {source,excitations,pickups}=plan, {kind}=source;
    let result;
    if(kind==='authored'){
      check(fields(source,['kind','modes']),'Invalid authored modal settings');
      result={modes:source.modes,geometry:{kind},evidence:{algorithm:'authored'}};
    }else if(kind==='mesh'){
      check(fields(source,['kind','domain','mesh',...meshSettings])&&own(source,'domain')!==own(source,'mesh'),
        'Mesh modes need a compiled domain or inline simplex mesh');
      const domain=source.domain??load('KIT.world.discretization.compile')({format:'ink-studio/discretization-plan',version:1,
        id:plan.id,revision:plan.revision??1,source:{kind:'mesh',mesh:source.mesh}});
      result=load('KIT.world.modalMesh.solve')(domain,source);
      result.evidence.domain={id:domain.id,revision:domain.revision};
    }else result=analytic(source);
    const loc=locator(result.geometry,result.modes);
    siteTable(excitations,loc,'excitation');
    siteTable(pickups,loc,'pickup');
    return freeze(copy({format:assetFormat,version:1,id:plan.id,revision:plan.revision??1,
      ...result,excitations,pickups}));
  }

  function bind(asset,{excitations,pickups}={}){
    check(asset?.format===assetFormat&&asset.version===1&&id(asset.id)&&integer(asset.revision,1,Number.MAX_SAFE_INTEGER)&&
      record(asset.geometry)&&record(asset.excitations)&&record(asset.pickups)&&
      (excitations===undefined||record(excitations))&&(pickups===undefined||record(pickups)),'Expected a version 1 resonant mode asset');
    const location=locator(asset.geometry,asset.modes);
    return {modes:asset.modes.map(({id,hz,decay})=>({id,hz,decay})),
      excitations:siteTable({...asset.excitations,...excitations},location,'excitation'),
      pickups:siteTable({...asset.pickups,...pickups},location,'pickup')};
  }

  function shape(asset,point){
    check(asset?.format===assetFormat&&asset.version===1&&record(asset.geometry)&&vector(point),
      'Expected a resonant mode asset and XYZ sample point');
    const {sample}=locator(asset.geometry,asset.modes);
    check(sample,'Authored modes need explicit site gains');
    const gains=sample(point);
    check(gains.every(finite),'Modal point sample exceeded numeric range');
    return gains;
  }

  return {bake,bind,shape};
}
