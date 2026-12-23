import {decodeVector} from './geometry-vectors.mjs';

// Reviewed signatures. Aliases share the generated implementation after
// the generator has checked their independently resolved dependencies.
export const linkedKernels=[
  ['airflowCloth',['KIT.procedural.airflow.isCloth'],['number']],
  ['airflowBend',['KIT.procedural.airflow.bend'],['number','number','number','number']],
  ['artModulo',['ArtStability.modulo','KIT.artStability.modulo'],['number','number']],
  ['boundedInteger',['KIT.world.contactExciterPlans.integer','KIT.world.influenceChoices.integer','KIT.world.modalAssets.integer','KIT.world.populationModel.integer','KIT.world.waveTopology.integer'],['number','number','number'],'validate'],
  ['gestureInteger',['KIT.world.gestureScoreData.integer'],['number','number','number'],'validate'],
  ['materialCoverage',['ContributionRules.materialCoverage','KIT.procedural.contributionRules.materialCoverage'],['number','number']],
  ['materialEdge',['ContributionRules.materialEdge','KIT.procedural.contributionRules.materialEdge'],['number']],
  ['continuousCoverage',['ContributionRules.continuous','KIT.procedural.contributionRules.continuous'],['number','number','number','boolean']],
  ['strandVisible',['KIT.curveSplats.strandLod.visible'],['number','number','number']],
  ['axialUnits',['KIT.curveSplats.renderKernel.axialUnits'],['number','number']],
  ['hardGroup',['KIT.curveSplats.renderKernel.hardGroup'],['number']],
  ['timedOpacity',['KIT.curveSplats.renderKernel.timedOpacity'],['number','number','number']],
  ['protects',['DetailBudgets.protects','KIT.detailBudgets.protects'],['number']],
  ['protectsGap',['DetailBudgets.protectsGap','KIT.detailBudgets.protectsGap'],['number','number','number','number','number']],
  ['changesCleanup',['DetailBudgets.changesCleanup','KIT.detailBudgets.changesCleanup'],['number']],
  ['reach',['KIT.performanceMotion.reach'],['number','number','number']],
  ['rampHsl',['KIT.ramp.hsl'],['number']],
  ['asciiSet',['KIT.ascii.setOf'],['number']],
  ['takeTime',['KIT.procedural.takeTime.compare'],['number[2]','number[2]']],
  ['musicFinite',['KIT.procedural.musicInstruments.finite'],['number','number','number'],'validate'],
  ['musicInteger',['KIT.procedural.musicInstruments.integer'],['number','number','number'],'validate'],
  ['musicDb',['KIT.procedural.musicInstruments.db'],['number']],
  ['midiHz',['KIT.procedural.musicInstruments.hz'],['number']],
  ['pitchClass',['KIT.procedural.musicHarmonicBridge.pitchClass'],['number']],
  ['musicPitch',['KIT.procedural.musicCompositionMoves.pc','KIT.procedural.musicWholeForm.pc'],['number']],
  ['perceptualHex',['KIT.procedural.materials.perceptual.toHex'],['number[3]']],
  ['magnitude',['KIT.world.influenceChoices.magnitude'],['number'],'validate'],
  ['populationTick',['KIT.world.populationModel.tick'],['number'],'validate'],
  ['routePriority',['KIT.world.routeRequests.priority'],['number'],'validate'],
  ['solverInteger',['KIT.world.directSolvers.integer'],['number','number','number'],'validate'],
  ['sitePositive',['KIT.world.worksites.positive'],['number'],'validate'],
  ['siteReach',['KIT.world.worksites.reach'],['number'],'validate'],
  ['siteRate',['KIT.world.worksites.rate'],['number'],'validate'],
  ['acousticAmplitude',['KIT.world.acousticPropagation.amplitude'],['number']],
  ['sensorDecibels',['KIT.world.perceptionSensors.decibels'],['number'],'validate'],
  ['eventLevel',['KIT.world.soundEvents.levelOK'],['number'],'validate'],
  ['populationCount',['KIT.world.populationModel.count'],['number'],'validate'],
  ['lightningShade',['Lightning.shade'],['number','number']],
  ['reflectance',['KIT.material.f0','MaterialControls.f0'],['number']],
  ['encodeNormal',['KIT.pbr.encodeNormal'],['number[3]']],
  ['paintEllipse',['KIT.pixelPaintTools.insideEllipse'],['number','number','number','number']],
  ['paintChecker',['KIT.pixelPaintTools.checkerIndex'],['number','number','number']],
  ['unpackColor',['RenderStages.unpack'],['number']],
  ['sampleVisible',['KIT.procedural.sampleCoverage.visible'],['number','number']],
  ['srgbByte',['SemanticTextureMipmaps.toSRGBByte'],['number']],
  ['spriteHidden',['KIT.sprite.reconstruction.hidden'],['number']],
  ['texturePixels',['KIT.stableDetail.texturePixels','StableDetail.texturePixels'],['number','number','number','number','number']],
  ['geometryPixels',['KIT.stableDetail.geometryPixels','StableDetail.geometryPixels'],['number','number','number','number']],
  ['strokeEligible',['KIT.stableDetail.strokeEligible','StableDetail.strokeEligible'],['number']],
  ['motionChannels',['ArtPasses.needsSurfaceMotion'],['string[]']],
  ['strandChannels',['ArtPasses.needsStrandMotion'],['string[]']],
  ['curveWeight',['ColorCurves.weight','KIT.procedural.materials.colorCurves.weight'],['string','number']],
  ['harvestLift',['KIT.acts.harvestLift'],['number']],
  ['impactKick',['KIT.acts.kick'],['number','number','number']],
  ['noiseWave',['KIT.procedural.musicInstruments.noise'],['number','number']],
  ['paletteAngle',['KIT.procedural.materials.perceptual.angle'],['number','number','string']],
  ['compositionValid',['KIT.timeline.camera.composition.validate'],['number[]']],
  ['projectionValid',['KIT.cameraRig.projectionOK'],['string']],
  ['textureType',['KIT.procedural.graphFunctions.textureType'],['string']],
  ['flowSum',['KIT.world.airTransport.total','KIT.world.enclosedFlow.total','KIT.world.powerDispatch.sum'],['number[]']],
  ['effectHash',['KIT.renderGraph.effects.hash'],['number']],
  ['spriteGeometry',['KIT.sprite.reconstruction.geometry'],['number','number','number']],
  ['typeSmooth',['KIT.typography.smooth','Typography.smooth'],['number']]
];

export function installLinked({ink,provide}){
  const module=ink('studio_linked');
  for(const [name,paths,types,domain] of linkedKernels){
    const fn=module[name];
    if(typeof fn!=='function')throw Error('Missing Studio function '+name);
    const call=(...input)=>{
      const args=types.map((type,i)=>{
        const value=input[i];
        if(type==='string')return typeof value==='string'&&value.isWellFormed()?value:'';
        if(type==='string[]'){
          if(!Array.isArray(value))throw TypeError('Expected a channel list for '+name);
          return value.map(x=>typeof x==='string'&&x.isWellFormed()?x:'');
        }
        if(type==='boolean')return !!value;
        if(type==='number')return domain==='validate'&&i===0&&typeof value!=='number'?NaN:Number(value);
        if(!Array.isArray(value)&&!ArrayBuffer.isView(value))throw TypeError('Expected vector for '+name);
        return Array.from(value,Number);
      });
      return decodeVector(fn(...args));
    };
    for(const path of paths)provide(path,call);
  }
}
