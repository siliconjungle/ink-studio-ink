import {installPigment} from './portcolor-pigment.mjs';
import {installAnchors} from './portcolor-anchors.mjs';
import {installMasks} from './portcolor-masks.mjs';
import {installPbr} from './portcolor-pbr.mjs';
import {installTextures} from './portcolor-tex.mjs';
import {installMaterial} from './portcolor-material.mjs';
import {effects} from './portcolor-effects.mjs';
import {stability} from './portcolor-stability.mjs';
import {installArt} from './portcolor-art.mjs';
import {tracking} from './portcolor-tracking.mjs';
import {recipes} from './portcolor-recipes.mjs';
import {charts,rampReview,plots} from './portcolor-charts.mjs';
import {distributions} from './portcolor-distributions.mjs';
import {dithering,noiseFactory} from './portcolor-dither.mjs';
import {clusters} from './portcolor-clusters.mjs';
import {fields} from './portcolor-fields.mjs';
import {paint} from './portcolor-paint.mjs';
import {stack} from './portcolor-stack.mjs';
import {numberValue} from './numeric-values.mjs';
import {colorSpace} from './portcolor-space.mjs';
import {curves,perceptual} from './portcolor-curves.mjs';
import {lut} from './portcolor-lut.mjs';

export function installCore({ink,provide,original,load=original}){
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
  // data.isImmutable checks Studio's private WeakSet. Deep Object.freeze
  // alone cannot brand results for downstream procedural consumers.
  const freeze=value=>load('KIT.procedural.data.freeze')(value);
  const {ramp,...perception}=perceptual(I,space,curve,freeze);
  for(const [prefix,group] of [['ColorSpace.',space],['ColorLUT.',tables],
    ['ColorStack.',stack(I,curve,tables,space)],
    [materials+'perceptual.',perception]]){
    for(const [name,fn] of Object.entries(group))provide(prefix+name,fn);
  }
  for(const [key,fn] of Object.entries(fields(I,space,curve))){
    provide('PaletteFields.'+key,fn);
    if(key!=='animate')provide('KIT.palette.'+key,fn);
  }
  // Resolve individual linked functions on use, after all installers have run.
  const selectors={
    prepare:value=>load('TargetSelectors.prepare')(value),
    matches:(selector,target)=>load('TargetSelectors.matches')(selector,target),
    index:world=>load('TargetSelectors.index')(world)
  };
  const cluster=clusters(I,selectors);
  provide('ColorClusters.prepare',cluster.prepare);
  provide('ColorClusters.projector',cluster.projector);
  const {marker,...corrections}=paint(I,space);
  for(const [key,fn] of Object.entries(corrections))provide('PaintCorrections.'+key,fn);
  provide(materials+'ramp',ramp,{partial:true});
  for(const key of ['segmentIndex','color','scalar','ramp','rgba','prepare']){
    provide('ColorCurves.'+key,curve[key]);
    provide(materials+'colorCurves.'+key,curve[key]);
  }
  return {I,space,perception,curve,freeze,selectors};
}

export function install(studio){
  const core=installCore(studio);
  const {ink,provide}=studio;
  const tracker=tracking(ink('portcolor_clusters'),core.selectors);
  provide('ColorClusters.apply',tracker.apply,{partial:true});
  // The public history handle only retains opaque host references.
  provide('ColorClusters.history',tracker.history,{partial:true});
  provide('KIT.procedural.materials.blueNoise',noiseFactory(ink('portcolor_noise')));
  installPalette(studio,core);
  installArt(studio);
  installMaterial(studio);
  installTextures(studio);
  installPbr(studio);
  installMasks(studio);
  installAnchors(studio);
  installPigment(studio);
  for(const [key,fn] of Object.entries(effects(ink('portcolor_effects')))){
    provide('ArtEffects.'+key,fn);
  }
  for(const [key,fn] of Object.entries(stability(ink('portcolor_stability')))){
    provide('ArtStability.'+key,fn);
    provide('KIT.artStability.'+key,fn);
  }
}

export function installPalette(studio,{I,space,perception,curve,freeze}){
  const {ink,provide,load}=studio,P=ink('portcolor_palette');
  const palette='KIT.palette.',materials='KIT.procedural.materials.';
  for(const [name,fn] of Object.entries(distributions(I,P,space)))provide(palette+name,fn);
  for(const [name,fn] of Object.entries(recipes(I,P,perception,curve,freeze)))provide(palette+name,fn,{partial:true});
  const aliases={chart:'paletteChart',reviewPairs:'palettePairReview',plot:'palettePlot'};
  const reviews={...charts(I,P,perception,freeze),reviewRamp:rampReview(I,P,perception,freeze),
    plot:plots(I,P,perception,freeze)};
  for(const [name,fn] of Object.entries(reviews)){
    provide(palette+name,fn,{partial:true});
    provide(materials+(aliases[name]??name),fn,{partial:true});
  }
  for(const [name,fn] of Object.entries(dithering(I,P,space,freeze,load,ink('portcolor_noise')))){
    provide(palette+name,fn,{partial:true});
    provide(materials+name,fn,{partial:true});
  }
}
