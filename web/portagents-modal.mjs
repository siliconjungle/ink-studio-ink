import {point,xyz,vector} from './geometry-values.mjs';

export function modal(I){
  const record=x=>x!==null&&typeof x==='object'&&!Array.isArray(x);
  const finite=Number.isFinite;
  const check=(ok,message)=>{if(!ok)throw Error(message);};
  const integer=(n,min,max)=>Number.isSafeInteger(n)&&n>=min&&n<=max;
  const positive=n=>finite(n)&&n>0;

  function checkResult(error,dimension){
    if(!error)return;
    if(error>=100)throw Error('Mesh eigenpair failed its residual tolerance at mode '+(error-99));
    throw Error([null,dimension===2?'Degenerate modal triangle':'Degenerate modal tetrahedron',
      'Modal simplex exceeded its numeric range','Modal mesh has unused or invalid free vertices',
      'Invalid modal stiffness normalization','Modal eigensolve exceeded its work limit',
      'Modal eigensolve did not converge within its sweep limit','Modal stiffness has an invalid negative eigenvalue',
      'Modal mesh has no positive wave modes','Modal frequency or decay exceeded numeric range',
      'Mesh modes failed mass-orthonormality checks'][error]);
  }
  function simplex(vertices,indices,dimension){
    const points=indices.map(i=>vertices[i]);
    const result=I.simplex(points.map(point),dimension===2);
    checkResult(result.error,dimension);
    const tails=result.tails.map(xyz);
    return {point:points[0],tails,normal:dimension===2?xyz(result.normal):undefined,
      gradients:[xyz(result.gradients[0]),...tails],measure:result.measure};
  }

  function meshGeometry(domain,fixed,fixedVertices){
    check(domain?.format==='ink-studio/compiled-discretization'&&domain.version===1&&domain.kind==='mesh'&&
      [2,3].includes(domain.dimension)&&Array.isArray(domain.cells)&&integer(domain.cells.length,1,4096)&&
      Array.isArray(domain.vertices)&&integer(domain.vertices.length,3,4096)&&Array.from(domain.vertices).every(p=>vector(p))&&
      Array.isArray(domain.faces)&&integer(domain.faces.length,1,16384)&&record(domain.boundaries),'Modal bake needs a compiled triangle or tetrahedron mesh');
    const {dimension,vertices}=domain;
    check(fixed==='boundary'||Array.isArray(fixed)&&fixed.every(tag=>Object.hasOwn(domain.boundaries,tag)),
      'Modal fixed boundary needs boundary or known region tags');
    check(Array.isArray(fixedVertices)&&fixedVertices.every(i=>integer(i,0,vertices.length-1)),'Invalid modal pinned vertices');
    const faces=[];
    for(const face of domain.faces){
      check(record(face)&&Array.isArray(face.vertices)&&face.vertices.length===dimension&&
        face.vertices.every(i=>integer(i,0,vertices.length-1)),'Invalid modal mesh face');
      faces.push({vertices:face.vertices,fixed:face.neighbor===null&&(fixed==='boundary'||fixed.includes(face.region))});
    }
    const cells=Array.from(domain.cells,cell=>{
      check(Array.isArray(cell?.faces)&&cell.faces.length===dimension+1&&
        cell.faces.every(i=>integer(i,0,domain.faces.length-1)),'Invalid modal mesh cell');
      return cell.faces;
    });
    const g=I.geometry(vertices.length,faces,cells,fixedVertices,dimension);
    check(g.valid,'Modal mesh cells must be simplices');
    return {dimension,vertices,g};
  }

  function solve(domain,{count=12,speed,density=1,fixed='boundary',fixedVertices=[],decay=4,decayPerHz=0,
    maxSweeps=32,tolerance=2e-14,residualTolerance=1e-7,maxWork=240000000}={}){
    check(integer(count,1,64)&&positive(speed)&&positive(density)&&finite(decay)&&decay>=0&&
      finite(decayPerHz)&&decayPerHz>=0&&integer(maxSweeps,1,64)&&positive(tolerance)&&tolerance<=1e-8&&
      positive(residualTolerance)&&residualTolerance<=1e-4&&integer(maxWork,1,600000000),'Invalid mesh mode settings');
    const {dimension,vertices,g}=meshGeometry(domain,fixed,fixedVertices);
    check(integer(g.n,1,384),'Modal mesh needs 1–384 free degrees of freedom');
    const {result,sweeps,rotations,workUsed,off}=I.solve(vertices.map(point),g,density,
      {maxSweeps,tolerance,maxWork},{count,speed,decay,decayPerHz,tolerance,residualTolerance});
    checkResult(result.error,dimension);
    const {skippedZeroModes,maxRelativeResidual,maxOrthonormalError}=result;
    const modes=result.modes.map((row,i)=>({id:'mode-'+(i+1),...row}));
    return {modes,geometry:{kind:'mesh',dimension,vertices,elements:g.elements},
      evidence:{algorithm:'mass-lumped-scalar-simplex',dofs:g.n,fixedVertices:g.pins,skippedZeroModes,
        sweeps,rotations,workUsed,off,maxRelativeResidual,maxOrthonormalError,residualTolerance}};
  }
  return {simplex,solve};
}
