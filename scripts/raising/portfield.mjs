// Raise the pinned sample operators. Keep the raster host responsible for storage.
import ts from 'typescript';
import {readFileSync,writeFileSync} from 'node:fs';
import {emitClosureInk} from './closures.mjs';
import {emitScalarInk} from './scalar.mjs';

const code=['module StudioPortfieldOps;', 'import "js_math.ink" as numeric;', 'import "js_number.ink" as number;'];
for(const [file,prefix] of [['channel-math','channel'],['blend-modes','blend'],['geometry-image-filters','height']]){
  const path='node_modules/ink-studio/src/kit/paq-'+file+'.js';
  const source=ts.createSourceFile(path,readFileSync(path,'utf8')
    .replace(/\+\((a (?:>|<|===) b|difference >= 0)\)/g,'($1 ? 1 : 0)')
    .replace('a ** b','Math.pow(a,b)'),ts.ScriptTarget.Latest,true);
  function visit(node){
    if(ts.isVariableDeclaration(node)||ts.isPropertyAssignment(node)){
      const key=node.name.getText(),fn=node.initializer;
      if(fn&&ts.isArrowFunction(fn)&&fn.parameters.length===2){
        if(prefix==='height'&&key!=='RasterHeightWeight'||prefix==='blend'&&['hardLight','divide','addSub'].includes(key))return;
        code.push(emitScalarInk(fn,prefix+'_'+key).source);
        return;
      }
    }
    ts.forEachChild(node,visit);
  }
  ts.forEachChild(source,visit);
}
writeFileSync('src/portfield_ops.ink',code.join('\n')+'\n');

// Capture destructured matrices and scanline edge records from the pinned SVG sources.
const affine=['module StudioPortfieldAffine;', 'import "js_vectors.ink" as vectors;', 'import "js_math.ink" as numeric;', 'import "js_number.ink" as number;'];
const root='node_modules/ink-studio/src/';
const doc=ts.createSourceFile('vector-resources.js',readFileSync(root+'vector-resources.js','utf8'),ts.ScriptTarget.Latest,true);
function collect(node){
  if(ts.isFunctionDeclaration(node)&&['multiply','point'].includes(node.name.text)){
    const name=node.name.text;
    affine.push(emitScalarInk(node,name,{types:['number[6]',name==='point'?'number[2]':'number[6]']}).source);
  }
  ts.forEachChild(node,collect);
}
collect(doc);
const host=readFileSync(root+'kit/paq-vector-resources.js','utf8');
const crossing=host.match(/const crossings=active\.map\((.+)\)\.sort/)[1];
const fn=ts.createSourceFile('crossing.js','const sample='+crossing.replace('})=>','},scan)=>')+';',ts.ScriptTarget.Latest,true)
  .statements[0].declarationList.declarations[0].initializer;
affine.push(emitScalarInk(fn,'crossing',{types:['{x:number,direction:number,dx:number,dy:number,y:number}','number']}).source);
writeFileSync('src/portfield_affine.ink',affine.join('\n')+'\n');

// Shared sampling primitives for Voronoi sites and directed plumes.
const helpers=['module StudioPortfieldGeneratorMath;', 'import "js_math.ink" as numeric;', 'import "js_number.ink" as number;'];
for(const file of ['par-generate-base','par-generate-flow-shapes']){
  const src=ts.createSourceFile(file+'.js',readFileSync(root+'kit/'+file+'.js','utf8'),ts.ScriptTarget.Latest,true);
  function visit(node){
    if(ts.isFunctionDeclaration(node)&&node.name?.text==='hash')helpers.push(emitScalarInk(node,'hash').source);
    if(ts.isVariableDeclaration(node)&&['unit','wrap'].includes(node.name.getText())&&ts.isArrowFunction(node.initializer))
      helpers.push(emitScalarInk(node.initializer,node.name.getText()).source);
    ts.forEachChild(node,visit);
  }
  ts.forEachChild(src,visit);
}
writeFileSync('src/portfield_generator_math.ink',helpers.join('\n')+'\n');

// Read the complex and planar arithmetic from both tiling families.
const plane=['module StudioPortfieldPlane;', 'import "js_vectors.ink" as vectors;', 'import "js_math.ink" as numeric;', 'import "js_number.ink" as number;'];
const xy='number[2]';
for(const [file,signatures] of [
  ['hyperbolic',{add:[xy,xy],mul:[xy,xy],scale:[xy,'number'],conjugate:[xy],unit:['number'],divide:[xy,xy],denominator:[xy,xy]}],
  ['quasiperiodic',{sub:[xy,xy],cross:[xy,xy],mix:[xy,xy,'number']}]
]){
  const path=root+'kit/p39-'+file+'-tiling.js';
  const src=ts.createSourceFile(path,readFileSync(path,'utf8'),ts.ScriptTarget.Latest,true);
  const statements=src.statements[0].expression.expression.expression.body.statements;
  for(const node of statements){
    const list=ts.isVariableStatement(node)?node.declarationList.declarations:[node];
    for(const declaration of list){
      const name=declaration.name?.getText();
      if(!Object.hasOwn(signatures,name))continue;
      const fn=declaration.initializer??declaration;
      plane.push(emitScalarInk(fn,name,{types:signatures[name],link:true}).source);
    }
  }
}
writeFileSync('src/portfield_plane.ink',plane.join('\n')+'\n');

// Lift the grid center and shoreline closures with their lexical captures.
const wet=['module StudioPortfieldWetMath;', 'import "js_vectors.ink" as vectors;',
  'import "js_math.ink" as numeric;', 'import "js_number.ink" as number;'];
for(const [file,key,environment] of [
  ['pcu-vertical-spans','center',{min:'number[3]',dx:'number',dz:'number'}],
  ['p83-water-bodies','edge',{min:'number[2]',max:'number[2]',dx:'number',dz:'number'}]
]){
  const path=root+'kit/'+file+'.js';
  const src=ts.createSourceFile(path,readFileSync(path,'utf8'),ts.ScriptTarget.Latest,true);
  function visit(node){
    if((ts.isVariableDeclaration(node)||ts.isPropertyAssignment(node))&&node.name.getText()===key&&
       ts.isArrowFunction(node.initializer)){
      const fn=node.initializer;
      const raised=emitClosureInk(fn,key,{types:fn.parameters.map(()=>'number'),environment});
      wet.push(raised.source);
    }
    ts.forEachChild(node,visit);
  }
  ts.forEachChild(src,visit);
}
writeFileSync('src/portfield_wet_math.ink',wet.join('\n').trimEnd()+'\n');
