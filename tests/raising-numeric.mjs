import {test} from 'node:test';
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {mkdirSync,mkdtempSync,rmSync} from 'node:fs';
import {join,resolve} from 'node:path';
import {pathToFileURL} from 'node:url';
import {createHash} from 'node:crypto';
import {numberValue} from '../web/numeric-values.mjs';

async function compile() {
  mkdirSync('build/animation',{recursive:true});
  const dir=mkdtempSync('build/animation/numeric-');
  const output=join(dir,'numeric.mjs');
  try {
    execFileSync(process.env.INK||'ink',['build','src/js_math.ink','--target','javascript','-o',output],
      {stdio:['ignore','ignore','inherit']});
    return (await import(pathToFileURL(resolve(output)))).functions;
  } finally {
    rmSync(dir,{recursive:true,force:true});
  }
}

const I=await compile();
const bits=new DataView(new ArrayBuffer(8));
function adjacent(x,delta) {
  bits.setFloat64(0,x);
  bits.setBigUint64(0,bits.getBigUint64(0)+delta);
  return bits.getFloat64(0);
}
const boundaries=[Number.MIN_VALUE,2**-1022,2**-27,.25,.4375,.5,.6875,Math.PI/4,1,1.1875,
  Math.SQRT2,1.5,Math.PI/2,2,2.4375,Math.PI,Math.E,Math.LN2,22,709.782712893384,
  710.4758600739439,745.1332191019411,1024,1075,2**21,2**32,2**52,2**53,2**64,2**512,Number.MAX_VALUE];
const edge=[NaN,Infinity,-Infinity,0,-0,...boundaries.flatMap(x=>
  [x,adjacent(x,1n),adjacent(x,-1n)].flatMap(v=>[v,-v]))];

test('standards-defined operations preserve signed zero, subnormals, infinities and NaN',()=>{
  for(const a of edge){
    for(const op of ['abs','sign','clz32','fround'])
      assert.equal(numberValue(I[op](a)),Math[op](a),op+' '+a);
    for(const b of edge)for(const op of ['min','max','imul'])
      assert.equal(numberValue(I[op](a,b)),Math[op](a,b),op+' '+a+', '+b);
  }
});

// V8's libm differs by architecture. The oracle for raised Studio code is
// Node 22.22.1 (V8 12.4.254.21-node.35, darwin arm64). Fingerprint the full
// sequence of IEEE words so other platforms still require every bit, including
// signed zeros. The only normalization is the payload of a quiet NaN.
// Each test also runs the local Math implementation and reports differences.
const oracle={
  trig:'d4de977b4e7f2e23257b2320d3715b35cc3ceff6b8eee2a35b5fb5c03dd30dce',
  inverse:'de83effa3c2b5764cf4a19c27b55b0e203bf09e62154970ba7d6abe98755a94c',
  scales:'f5e967c4ae07cf30d54b47717dcbfef546b1e022bc16928d5798de72547fcd85',
  powers:'4908b86ade5b10de4eb98502d18cb8b6ffd546fe11884a9e840b85113da5c3a4',
  hyperbolic:'8e02fd59d7df98b05fcc094f37cb8d539d02e8515667ec2451de2cbd15bd2b00',
  norms:'5500f17046a1e053921c0451d959d9f87a696e5d460a26b0059761bc71cae431'
};
function append(digest,x) {
  if(Number.isNaN(x))bits.setBigUint64(0,0x7ff8000000000000n);
  else bits.setFloat64(0,x);
  digest.update(bits);
}
function group(name,collect) {
  test('Ink numeric lowering matches the complete '+name+' reference vector',t=>{
    const actual=createHash('sha256'),expected=createHash('sha256');
    let count=0,different=0,seed=0x41ef7d;
    const word=()=>seed=(Math.imul(seed,1664525)+1013904223)>>>0;
    const rand=()=>word()/2**31-1;
    const real=()=>{bits.setUint32(0,word());bits.setUint32(4,word());return bits.getFloat64(0);};
    const check=(op,...args)=>{
      const e=op==='hypot_all'?Math.hypot(...args[0]):Math[op](...args);
      const a=numberValue(I[op](...args));
      if(!Object.is(a,e)){
        different++;
        // Other host libraries can contract a different multiply-add or
        // choose another approximation. Keep zero signs and infinities
        // exact, and bound finite differences to four adjacent doubles.
        assert.ok(Number.isFinite(a)&&Number.isFinite(e)&&Math.sign(a)===Math.sign(e)&&a!==0,
          op+'('+args+') '+a+' vs local '+e);
        bits.setFloat64(0,a);
        const left=bits.getBigUint64(0);
        bits.setFloat64(0,e);
        const distance=left-bits.getBigUint64(0);
        assert.ok(distance>=-4n&&distance<=4n,op+'('+args+') '+a+' vs local '+e);
      }
      count++;
      append(actual,a);append(expected,e);
    };
    collect(check,rand,real);
    const local=expected.digest('hex'),raised=actual.digest('hex');
    t.diagnostic(JSON.stringify({name,count,localDifferences:different,local}));
    assert.equal(raised,oracle[name]);
    if(local===oracle[name])assert.equal(different,0);
  });
}
group('trig',(check,rand,real)=>{
  const values=edge.concat([-217.35370379090315,641.4838484488428,2727592.6362304688,2.9886249154381168e35]);
  for(let i=0;i<4096;i++)values.push(real(),rand()*1e4,(i+1)*Math.PI/2+rand()*1e-13);
  for(const x of values)for(const op of ['sin','cos','tan'])check(op,x);
});
group('inverse',(check,rand,real)=>{
  for(const x of edge){
    for(const op of ['asin','acos','atan'])check(op,x);
    for(const y of edge)check('atan2',y,x);
  }
  for(let i=0;i<4096;i++){
    const x=rand();check('asin',x);check('acos',x);check('atan',10*x);
    check('atan2',rand(),rand());check('atan2',real(),real());
  }
});
group('scales',(check,rand,real)=>{
  for(const op of ['exp','expm1','log','log1p','log2','log10','cbrt']){
    for(const x of edge)check(op,x);
    for(let i=0;i<4096;i++){
      check(op,real());check(op,rand()+1);check(op,rand()*740);
    }
  }
});
group('powers',(check,rand,real)=>{
  for(const a of edge)for(const b of edge)check('pow',a,b);
  for(let i=0;i<4096;i++){
    check('pow',Math.abs(rand())*10,rand()*20);
    check('pow',Math.abs(real()),rand()*4);
    check('pow',1+rand()*1e-12,rand()*1e15);
  }
});
group('hyperbolic',(check,rand,real)=>{
  for(const op of ['tanh','sinh','cosh','atanh','asinh','acosh']){
    for(const x of edge)check(op,x);
    for(let i=0;i<4096;i++){
      check(op,rand());check(op,rand()*25);check(op,real());
    }
  }
});
group('norms',(check,rand,real)=>{
  for(const x of edge)for(const y of edge)check('hypot',x,y);
  for(let i=0;i<4096;i++){
    check('hypot_all',Array.from({length:i%11},rand));
    check('hypot_all',Array.from({length:i%8},real));
  }
  check('hypot_all',[NaN,Infinity]);check('hypot_all',[-0,0]);
});
