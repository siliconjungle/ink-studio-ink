import {all} from './portgraph-abi.mjs';
import {numberValue} from './numeric-values.mjs';

export function installConversions({ink,load,provide}){
  const I=ink('portfield_grid');
  const prefix='KIT.procedural.conversions.';
  const count=n=>Number.isSafeInteger(n)&&n>0;
  function validate(grid){
    const {width,height,view,tangent,ortho,clipNear,clipFar}=grid;
    if(!count(width)||!count(height)||!count(width*height)||view?.length!==16||!all(view,Number.isFinite)||
      typeof ortho!=='boolean'||![tangent,clipNear,clipFar].every(Number.isFinite)||!I.valid(tangent,clipNear,clipFar))
      throw new TypeError('Expected camera grid with view and viewport');
    return grid;
  }
  function fromCameraFrame(frame,width,height){
    const {ortho,clipNear,clipFar}=frame,view=frame.view.slice();
    const tangent=ortho?numberValue(I.tangent(+frame.tangent,+frame.dist,true)):frame.tangent;
    return validate({width,height,view,tangent,ortho,clipNear,clipFar});
  }
  function cameraGrid(camera,{width,height},radius=14){
    if(!count(width)||!count(height))throw new TypeError('Expected positive integer pixel count');
    if(!Number.isFinite(radius)||radius<=0)throw new RangeError('Camera grid needs a positive scene radius');
    const cam=load('KIT.procedural.sceneGraph.camera')(camera);
    return fromCameraFrame(load('CameraLens.frame')({cam,radius},{},width,height),width,height);
  }
  function renderGrid(report){
    const camera=report?.camera;
    if(!camera)throw new RangeError('Render report has no captured camera grid');
    const {tangent,ortho,clipNear,clipFar}=camera;
    return validate({width:camera.width??report.width,height:camera.height??report.height,
      view:Array.from(camera.view??[]),tangent,ortho,clipNear,clipFar});
  }
  // Bind the positional API to the same Ink operations as the typed graph.
  const run=(key,args)=>load('KIT.procedural.graph.operations.'+key+'.run')(args);
  const api={fromCameraFrame,cameraGrid,renderGrid,
    pixelToUV:(point,{width,height})=>run('coord%2EpixelToUV',{point,width,height}).value,
    uvToPixel:(point,{width,height})=>run('coord%2EuvToPixel',{point,width,height}).value,
    project:(point,grid)=>run('coord%2Eproject',{point,grid}),
    unproject:(point,depth,grid)=>run('coord%2Eunproject',{point,depth,grid}).value,
    toSeconds:(frame,fps)=>run('time%2EtoSeconds',{frame,fps}).value,
    toFrames:(time,fps,rounding)=>run('time%2EtoFrames',{time,fps,rounding}).value};
  for(const key of ['fromRGB8','toRGB8','toLinear','toDisplay','rasterToLinear','rasterToDisplay'])
    api[key]=(source,outOfRange)=>run('color%2E'+key,{source,outOfRange}).value;
  for(const [key,fn] of Object.entries(api))provide(prefix+key,fn);
  provide(prefix+'operations.coord%2EcameraGrid.run',({camera,radius,...size})=>({value:cameraGrid(camera,size,radius)}));
  provide(prefix+'operations.coord%2ErenderGrid.run',({report})=>({value:renderGrid(report)}));
}
