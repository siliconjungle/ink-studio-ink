// Adapted from pue-simulation-models and pu0-world-data. Keep Studio's
// immutable JSON ownership, graph validators, query and session handles.
import {vector} from './geometry-values.mjs';

export function models(I,K){
  const W=K.world,data=K.procedural.data,{freeze}=data;
  const check=(ok,message)=>{if(!ok)throw Error(message);};
  const own=(obj,key)=>obj!=null&&Object.hasOwn(obj,key);
  const record=obj=>obj!==null&&typeof obj==='object'&&!Array.isArray(obj);
  const id=key=>typeof key==='string'&&I.id(key);
  const revision=value=>typeof value==='number'&&I.revision(value);
  const fields=(value,keys)=>record(value)&&I.allowed(Object.keys(value),keys);
  const validLabel=value=>typeof value==='string'&&I.label(value.trim().length,value.length);
  const copy=W.data.copy;
  const format='ink-studio/simulation-model',version=1;
  const sections=['domain','parameters','initial','boundaries'];

  function selector(path){
    const parsed=I.pointer(Array.from({length:path.length},(_,i)=>path.charCodeAt(i)));
    check(parsed.valid,'Expected a JSON Pointer or path array');
    const parts=parsed.parts.map(units=>{
      let key='';
      for(let i=0;i<units.length;i+=8192)key+=String.fromCharCode(...units.slice(i,i+8192));
      return key;
    });
    check(parts.length>0&&parts.length<=64&&parts.every(key=>I.safe(key)),'Invalid edit path');
    return parts;
  }
  function endpoint(value){
    const parts=typeof value==='string'?value.split('/'):[];
    check(parts.length===2&&parts.every(id),'Expected system/port, got '+value);
  }
  function read(value,path){
    for(const key of path){
      if(!own(value,key))return undefined;
      value=value[key];
    }
    return value;
  }

  function manifest(input) {
    const format='ink-studio/world';
    check(record(input) && (input.format ?? format) === format && (input.version ?? 1) === 1, 'Expected an Ink Studio world manifest');
    const result = {id:'world', seed:1, dt:1/60, systems:{}, entities:{}, connections:[], prefabs:{},
      commands:[], metadata:{}, assetPacks:[], ...(data.isImmutable(input)?input:copy(input)), format, version:1};
    check(typeof result.id==='string'&&typeof result.seed==='number'&&typeof result.dt==='number'&&
      I.worldHeader(result.id,result.seed,result.dt),
      'World needs an ID, integer seed and tick duration in (0, 1]');
    for (const section of ['systems','entities','prefabs']) {
      check(record(result[section]) && Object.keys(result[section]).length <= 10000, 'Invalid world section ' + section);
      for (const [key, item] of Object.entries(result[section]))
        check(id(key) && record(item), 'Invalid record ' + section + '/' + key);
    }
    check(record(result.metadata) && Array.isArray(result.assetPacks) && result.assetPacks.length <= 128,
      'Invalid metadata or asset packs');
    for (const [key, item] of Object.entries(result.entities)) {
      if (item.position !== undefined) check(vector(item.position), 'Invalid position for ' + key);
      if (item.tags !== undefined) check(Array.isArray(item.tags) && item.tags.every(validLabel), 'Invalid tags for ' + key);
      for (const label of ['surfaceId','material','materialId']) if (item.visual?.[label] !== undefined)
        check(validLabel(item.visual[label]), 'Invalid visual ' + label + ' for ' + key);
      if (item.materialAsset!==undefined||item.materialWetness!==undefined)
        K.world.materials.validateEntity(K.world.materials.catalog(result),item);
      if (item.parent !== undefined && item.parent !== null) check(own(result.entities, item.parent), 'Missing parent for ' + key);
      if (item.anchor !== undefined) check(record(item.anchor) && own(result.entities, item.anchor.entity) &&
        (item.anchor.socket === undefined || own(result.entities[item.anchor.entity].sockets, item.anchor.socket)),
        'Unresolved anchor on ' + key);
      if (item.sockets !== undefined) check(record(item.sockets) && Object.entries(item.sockets).every(([name, p]) => id(name) && vector(p)),
        'Invalid sockets for ' + key);
    }
    K.atmosphere.emitters.settings(result.visual?.atmosphereEmitters);
    const names=Object.keys(result.entities),slots=new Map(names.map((key,index)=>[key,index]));
    const cycle=I.cycle(names.map(name=>{
      const entity=result.entities[name],parent=entity.anchor?.entity??entity.parent;
      return parent?[slots.get(String(parent))]:[];
    }));
    if(cycle.length)throw Error('Entity attachment cycle at '+names[cycle.at(-1)]);
    check(Array.isArray(result.connections) && result.connections.length <= 50000 && Array.isArray(result.commands),
      'World connections and commands must be arrays');
    for (const [key, prefab] of Object.entries(result.prefabs)) {
      check(Object.keys(prefab).every(name => ['entities','systems','connections','ports','params','revision','source','packs','lookAsset','sockets','generation'].includes(name)),
        'Unknown prefab property in ' + key);
      check(revision(prefab.revision??1), 'Invalid prefab revision for ' + key);
      check(record(prefab.entities ?? {}) && record(prefab.systems ?? {}) && Array.isArray(prefab.connections ?? []) &&
        record(prefab.ports ?? {}) && record(prefab.params ?? {}) && record(prefab.sockets ?? {}) && Array.isArray(prefab.packs ?? []),
        'Invalid prefab ' + key);
      K.procedural.model.validate(prefab, 'world');
    }
    return data.freeze(result);
  }
  function entries(value, label) {
    check(record(value) && Object.keys(value).every(id), 'Invalid model ' + label + ' names');
    return Object.entries(value);
  }

  function bindings(value, source) {
    const kind=I.binding(Array.isArray(value),record(value),value?.format===format,own(value,'$model'));
    if(kind==='array')return value.map(item=>bindings(item,source));
    if(kind==='literal')return value;
    if(kind==='resolve'){
      check(Object.keys(value).length === 1 && typeof value.$model === 'string',
        'Expected a single $model JSON Pointer');
      const path = selector(value.$model);
      check(I.section(path[0]), 'Unknown model binding section: ' + path[0]);
      const result = read(source, path);
      check(result !== undefined, 'Unresolved model binding: ' + value.$model);
      return result;
    }
    return Object.fromEntries(Object.entries(value).map(([key, item]) => [key, bindings(item, source)]));
  }

  function probeTarget(at) {
    return at === undefined || vector(at) || fields(at, ['point', 'entity', 'socket']) &&
      I.probe(at.entity!==undefined,id(at.entity),at.point!==undefined,vector(at.point),at.socket!==undefined,id(at.socket));
  }

  function parameterValues(source, overrides = {}) {
    const declared = source.parameterSchema === undefined ? {} : source.parameterSchema;
    const exposed = entries(declared, 'parameter schema');
    for (const [name] of entries(overrides, 'parameter override'))
      check(own(declared,name), 'Model ' + source.id + ' does not expose parameter ' + name);
    for (const [name, spec] of exposed) {
      const valid = K.procedural.graphTypes.validator(spec?.type);
      check(fields(spec, ['type','min','max','choices','description']) && valid &&
        (spec.description === undefined || typeof spec.description === 'string') &&
        (spec.min===undefined||typeof spec.min==='number')&&(spec.max===undefined||typeof spec.max==='number')&&
        I.schema(spec.type==='number',spec.min!==undefined,spec.max!==undefined,spec.min??-Infinity,spec.max??Infinity)&&
        (spec.choices === undefined || Array.isArray(spec.choices) &&
          spec.choices.length > 0 && spec.choices.every(valid)),
      'Invalid model parameter schema for ' + name);
      const accepts = value => valid(value) && (spec.type!=='number'||I.accepts(value,spec.min??-Infinity,spec.max??Infinity)) &&
        (spec.choices === undefined || spec.choices.some(choice => W.data.equal(choice,value)));
      check(own(source.parameters,name) && accepts(source.parameters[name]), 'Invalid default model parameter ' + name);
      if (own(overrides,name)) check(accepts(overrides[name]), 'Invalid override for model parameter ' + name);
    }
    return {...source.parameters,...overrides};
  }

  function instantiate(model, {parameters, seed} = {}) {
    check(model?.format === format && model.version === version && record(model.parameters),
      'A module needs an embedded versioned simulation model');
    const source = copy(model), values = parameterValues(source, parameters === undefined ? {} : copy(parameters));
    check(seed === undefined || typeof seed==='number'&&I.seed(seed), 'Model instance seed must be an integer');
    return freeze({...source, parameters:values, ...(seed !== undefined && {seed})});
  }

  function expand(source, scope) {
    if (source?.modules === undefined && source?.instances === undefined) return source;
    const {modules = {}, instances = {}, systems = {}, ...world} = source;
    const definitions = Object.fromEntries(entries(modules, 'module').map(([name, model]) => {
      check(model?.format === format && model.version === version && id(model.id) && revision(model.revision),
        'Module ' + name + ' needs a versioned simulation model');
      return [name,model];
    }));
    check(record(systems), 'Invalid world systems');
    const additions = Object.fromEntries(entries(instances, 'instance').map(([name, declaration]) => {
      const spec = scope ? bindings(declaration,scope) : declaration;
      check(I.moduleName(name,own(systems,name)), 'Duplicate or reserved model instance ' + name);
      check(fields(spec, ['module','parameters','seed','drive','schedule','contract']) &&
        id(spec.module) && own(definitions,spec.module), 'Unknown or invalid module for instance ' + name);
      const {module, schedule, contract, ...options} = spec;
      return [name,{
        ...system(definitions[module],options), operatorRevision:1, module,
        ...(schedule !== undefined && {schedule}), ...(contract !== undefined && {contract})
      }];
    }));
    return {...world,systems:{...systems,...additions}};
  }

  function compile(raw) {
    const source = copy(raw);
    check(fields(source, ['format', 'version', 'id', 'revision', 'seed', 'numerics', ...sections,
      'operators', 'inputs', 'outputs', 'probes', 'connections', 'commands', 'world', 'modules', 'instances', 'parameterSchema']) &&
      source.format === format && source.version === version && id(source.id) && revision(source.revision) &&
      typeof source.seed==='number'&&I.seed(source.seed), 'Expected an Ink Studio simulation model with a supported version, ID, revision and integer seed');
    check(sections.every(key => record(source[key])), 'Model needs domain, parameters, initial and boundaries records');
    parameterValues(source);
    const {numerics} = source;
    check(fields(numerics, ['dt','blockSize']) && typeof numerics.dt==='number'&&I.timestep(numerics.dt),
      'Model numerics needs an explicit timestep in (0, 1]');
    const {blockSize} = numerics;
    check(blockSize === undefined || typeof blockSize==='number'&&I.block(blockSize,W.kernels.maxBlockSize),
      'Model blockSize must be 1–'+W.kernels.maxBlockSize+' samples');
    check(source.world === undefined || fields(source.world, ['entities', 'visual', 'assetPacks', 'metadata']),
      'Model world may supply entities, visual settings, asset packs and metadata');

    const systems = Object.fromEntries(entries(source.operators === undefined ? {} : source.operators, 'operator').map(([name, spec]) => {
      check(fields(spec, ['kind', 'revision', 'config', 'schedule', 'contract', 'portQuantities']) && id(spec.kind) &&
        revision(spec.revision) && record(spec.config ?? {}), 'Model operator ' + name + ' needs a kind and pinned revision');
      const {revision: operatorRevision, ...settings} = bindings(spec, source);
      return [name, {...settings, operatorRevision}];
    }));

    for (const key of ['inputs', 'outputs'])
      for (const [, port] of entries(source[key], key)) endpoint(port);
    for (const [name, probe] of entries(source.probes, 'probe'))
      check(fields(probe, ['field', 'at', 'args']) && typeof probe.field === 'string' && probe.field.length > 0 &&
        probeTarget(probe.at) && (probe.args === undefined || record(probe.args)), 'Invalid model probe ' + name);
    check(Array.isArray(source.commands ?? []), 'Model commands must be an array');
    const commands = (source.commands ?? []).map(command => {
      check(fields(command, ['tick', 'input', 'value', 'id']) && own(command, 'value') &&
        id(command.input) && own(source.inputs, command.input), 'Model command needs a named input and value');
      const {input, value, ...timing} = command;
      const {action,port}=I.command(source.inputs[input]);
      return {...timing,action,args:{port,value:bindings(value,source)}};
    });

    const {id: name, revision: assetRevision, inputs, outputs, probes, modules, instances} = source;
    const exposedParameters = Object.fromEntries(Object.entries(source.parameterSchema ?? {}).map(([key,schema]) =>
      [key,{...schema,value:source.parameters[key]}]));
    const world = expand({
      ...bindings(source.world ?? {}, source), id: name, seed: source.seed, dt: numerics.dt,
      systems, ...(modules !== undefined && {modules}), ...(instances !== undefined && {instances}),
      connections: source.connections ?? [], commands,
      simulationModel: {id: name, version, revision: assetRevision, inputs, outputs, probes,
        ...(blockSize !== undefined && {blockSize}),
        ...(Object.keys(exposedParameters).length && {exposedParameters})}
    }, source);
    check(Object.keys(world.systems).length > 0, 'A model needs at least one operator or module instance');
    return manifest(world);
  }

  function checkInterface(world, ports, incoming, systems) {
    const model = world.simulationModel;
    for(const side of ['input','output']){
      const table=ports[side+'s'],rows=entries(model[side+'s'],side);
      const index=I.firstInvalid(rows.map(([,port])=>({present:own(table,port),connected:side==='input'&&incoming.has(port)})));
      if(index<rows.length){
        const [name,port]=rows[index];
        throw Error(side==='input'?'Model input '+name+' needs an unconnected input port: '+port:
          'Unknown port for model output '+name+': '+port);
      }
    }
    const query = W.query.create({world}, systems);
    for (const [name, probe] of entries(model.probes, 'probe'))
      check(query.field(probe.field), 'Unknown field for model probe ' + name + ': ' + probe.field);
  }

  function sample(run) {
    const {world, tick, time, signals} = run.view(), model = world.simulationModel;
    check(model, 'This run has no simulation model interface');
    const entries=Object.entries(model.outputs),keys=Object.getOwnPropertyNames(signals);
    const table=new Map(keys.map((key,index)=>[key,index]));
    const slots=I.projection([...table.values()],entries.map(([,port])=>table.get(port)??keys.length),keys.length);
    const outputs=Object.fromEntries(entries.map(([name,port],i)=>[name,signals[keys[slots[i]]??port]]));
    return freeze({id: model.id, revision: model.revision, tick, time, outputs, probes: sampleProbes(model, run.query())});
  }

  function sampleProbes(model, query) {
    return Object.fromEntries(Object.entries(model.probes).map(([name, spec]) =>
      [name, query.probe(spec.field, spec.at, spec.args)]));
  }

  function command(world, input, value, tick) {
    const port = world.simulationModel?.inputs;
    check(id(input) && own(port, input), 'Unknown model input ' + input);
    const command=I.command(port[input]);
    return {tick,action:command.action,args:{port:command.port,value:copy(value)}};
  }

  function session(model, {checkpoint, commands = [], checkpointEvery, checkpointCache} = {}) {
    const world = compile(model);
    check(checkpoint === undefined || checkpoint.format === W.runtime.checkpointFormat &&
      W.data.equal(checkpoint.world, world), 'Checkpoint does not match this simulation model');
    check(Array.isArray(commands), 'Expected model input commands');
    const scheduled = commands.map(row => {
      check(fields(row, ['tick', 'input', 'value', 'id']) && own(row, 'value'), 'Invalid model input command');
      return {...command(world, row.input, row.value, row.tick), ...(row.id !== undefined && {id:row.id})};
    });
    return W.scrub.create(checkpoint ?? world, {commands:scheduled, checkpointEvery, checkpointCache});
  }

  function system(model, {drive = [], parameters, seed} = {}) {
    check(model?.format === format, 'A simulation-model system needs an embedded model definition');
    const values={model,drive,parameters,seed};
    const keys=I.config(parameters!==undefined,seed!==undefined);
    return {kind:'simulation-model',config:Object.fromEntries(keys.map(key=>[key,values[key]]))};
  }

  return {manifest,models:{compile,expand,instantiate,checkInterface,sample,command,session,system}};
}
