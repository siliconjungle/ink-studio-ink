import {plain as record} from './portgraph-tracks.mjs';
import {all} from './portgraph-abi.mjs';

export function transforms(K,orientation,operation,expose) {
  const channels=['position','rotation','scale'];
  const name = value => typeof value === 'string' && value.trim().length > 0 && value.length <= 128;
  function channel(row,key) {
    const value=Object.hasOwn(row,key)?row[key]:undefined;
    if(value===undefined)return [];
    if(key==='scale'&&Number.isFinite(value)&&K.channel([value],true))return [value];
    if(value?.length===(key==='rotation'?9:3)&&all(value,Number.isFinite)){
      const list=Array.from(value);
      if(K.channel(list,key==='scale')&&(key!=='rotation'||orientation(list)))return list;
    }
    throw new TypeError('Invalid instance '+key+' for '+row.id);
  }

  function read(row,keys){
    const lanes={position:[],rotation:[],scale:[]};
    for(const key of keys)lanes[key]=channel(row,key);
    return K.capture(lanes.position,lanes.rotation,lanes.scale);
  }
  const unpack=values=>values.length===1?values[0]:values;

  function index(rows) {
    if (!Array.isArray(rows) || rows.length > 65535) throw new RangeError('Expected up to 65535 instance transforms');
    const ids = new Map();
    for (const [i, row] of rows.entries()) {
      if (!record(row) || !name(row.id) || ids.has(row.id)) throw new TypeError('Instance transforms need distinct IDs');
      ids.set(row.id, i+1);
    }
    return ids;
  }

  function captureTransforms(rows) {
    index(rows);
    return Object.freeze(rows.map(row => {
      const pose = { id: row.id };
      const values=read(row,channels);
      for (const key of channels) pose[key] = Object.freeze(unpack(values[key]));
      return Object.freeze(pose);
    }));
  }

  function instanceMatrix(pose) {
    if (!record(pose)) throw new TypeError('Expected an instance pose');
    const {rotation,scale}=read(pose,['rotation','scale']);
    return K.scale(rotation,scale);
  }

  function staleTransforms(rows, edits, { snapshots = {}, missing = 'error' } = {}) {
    if (!Array.isArray(edits) || edits.length > 8192 || !record(snapshots) ||
        !['error', 'skip'].includes(missing))
      throw new TypeError('Stale transforms need a bounded edit list, named snapshots and a missing-ID policy');
    const current = index(rows), value = rows.slice(), banks = new Map(), written = new Map();
    let snapshotRows = 0;
    // Intern dynamic IDs in the ABI. Zero denotes a missing row.
    const sources=[rows],plan=[];
    for (const edit of edits) {
      if (!record(edit) || Object.keys(edit).some(key => !['id', 'from', 'snapshot', 'channels'].includes(key)) ||
          !name(edit.id) || edit.from !== undefined && !name(edit.from) ||
          edit.snapshot !== undefined && !name(edit.snapshot) || edit.from === undefined && edit.snapshot === undefined)
        throw new TypeError('Each stale transform edit needs a target and a donor or snapshot');
      const { id, from = id, snapshot, channels: keys = channels } = edit;
      if (!Array.isArray(keys) || !keys.length || keys.length > 3 ||
          new Set(keys).size !== keys.length || !Array.from(keys).every(key => channels.includes(key)))
        throw new TypeError('Expected distinct position, rotation or scale channels');
      const assigned = written.get(id) ?? new Set();
      for (const key of keys) {
        if (assigned.has(key)) throw new TypeError('Duplicate stale transform channel for ' + id);
        assigned.add(key);
      }
      written.set(id, assigned);

      let bank = 0, ids = current;
      if (snapshot !== undefined) {
        if (!Object.hasOwn(snapshots, snapshot)) throw new RangeError('Unknown instance snapshot ' + snapshot);
        if (!banks.has(snapshot)) {
          const saved = snapshots[snapshot], ids = index(saved);
          snapshotRows += saved.length;
          if (snapshotRows > 262144) throw new RangeError('Instance snapshots exceed the pose budget');
          banks.set(snapshot, {ids,bank:sources.length});
          sources.push(saved);
        }
        ({ids,bank}=banks.get(snapshot));
      }
      const target = current.get(id), donor = ids.get(from);
      if (target === undefined || donor === undefined) {
        if (missing === 'error') throw new RangeError('Missing stale transform instance ' + (target === undefined ? id : from));
      }
      const pose=target&&donor?read(sources[bank][donor-1],keys):{position:[],rotation:[],scale:[]};
      plan.push({target:target??0,donor:donor??0,pose,keys});
    }
    const {writes,applied,skipped}=K.changes(plan);
    for(const {target,key,values} of writes){
      if(value[target]===rows[target])value[target]={...rows[target]};
      value[target][key]=unpack(values);
    }
    return {value,report:{applied,skipped}};
  }

  operation('captureTransforms','run',({source})=>({value:captureTransforms(source)}));
  operation('staleTransforms','run',({source,edits,snapshots,options})=>staleTransforms(source,edits,{...options,snapshots}));
  for(const [name,fn] of Object.entries({captureTransforms,staleTransforms,instanceMatrix}))expose(name,fn);
}
