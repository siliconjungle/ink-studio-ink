import {clusters} from './portcolor-clusters.mjs';
import {fields} from './portcolor-fields.mjs';
import {paint} from './portcolor-paint.mjs';
import {stack} from './portcolor-stack.mjs';
import {numberValue} from './numeric-values.mjs';
import {colorSpace} from './portcolor-space.mjs';
import {curves,perceptual} from './portcolor-curves.mjs';
import {lut} from './portcolor-lut.mjs';

export function install({ink,provide,original}){
  const raw=ink('portcolor_core'),I={...raw};
  for(const key of ['lab','gamut','transform','lch','polar','lattice','rotate','correct','difference','normal','disk','hsv','route','chroma','opposite','project']){
    I[key]=(...args)=>raw[key](...args).map(numberValue);
  }
  for(const key of ['span','fraction','scale','linear','encoded','mix','sat','luminance','axis',
    'tri_sample','tetra','rgba','bezier','cycle','premul','blend','exposure','channel','shift','magnitude','bucket','dot','feather','paint_weight','coverage','turns','distance','playback','boundary']){
    I[key]=(...args)=>numberValue(raw[key](...args));
  }
  const space=colorSpace(I),curve=curves(I,space),tables=lut(I,space);
  const materials='KIT.procedural.materials.';
  const {ramp,...perception}=perceptual(I,space,curve);
  for(const [prefix,group] of [['ColorSpace.',space],['ColorLUT.',tables],
    ['ColorStack.',stack(I,curve,tables,space)],
    [materials+'perceptual.',perception]]){
    for(const [name,fn] of Object.entries(group))provide(prefix+name,fn);
  }
  for(const [key,fn] of Object.entries(fields(I,space,curve))){
    provide('PaletteFields.'+key,fn);
    if(key!=='animate')provide('KIT.palette.'+key,fn);
  }
  const cluster=clusters(I,original('TargetSelectors'));
  provide('ColorClusters.prepare',cluster.prepare,{partial:true});
  provide('ColorClusters.projector',cluster.projector);
  const {marker,...corrections}=paint(I,space);
  for(const [key,fn] of Object.entries(corrections))provide('PaintCorrections.'+key,fn);
  provide(materials+'ramp',ramp);
  for(const key of ['segmentIndex','color','scalar','ramp','rgba','prepare']){
    provide('ColorCurves.'+key,curve[key]);
    provide(materials+'colorCurves.'+key,curve[key]);
  }
}
