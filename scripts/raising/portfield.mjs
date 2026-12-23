// Raise the pinned sample operators. Keep the raster host responsible for storage.
import ts from 'typescript';
import {readFileSync,writeFileSync} from 'node:fs';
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
