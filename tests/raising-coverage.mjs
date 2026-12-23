import {test} from 'node:test';
import assert from 'node:assert/strict';
import {measureSource} from '../scripts/raising/coverage.mjs';

test('nested helpers and mixed lines have unique code-line ownership',()=>{
  const sites=[];
  const {totals:t,issues}=measureSource([
    '// standalone comment',
    'const side = 2;',
    'function parent(x) {',
    '  /* comment */',
    '  function inner(y) {',
    '    return y+1;',
    '  }',
    '  notify(() => 1);',
    '  return x;',
    '}',
    ''
  ].join('\r\n'),'nested.js',s=>sites.push(s));
  assert.equal(t.lines,10);
  assert.equal(t.code,8);
  assert.equal(t.functions,3);
  assert.equal(t.emitted,2);
  assert.equal(t.rejected,1);
  assert.equal(t.outside,1);
  assert.equal(t.mixed,1);
  assert.equal(t.blocked,4);
  assert.equal(t.candidate,3);
  assert.equal(t.firstSites,1);
  assert.equal(sites[0].path,'nested.js');
  assert.equal([...issues.values()].reduce((n,g)=>n+g.lines,0),t.blocked);
});

test('shared diagnostic lines count once and syntax errors stay visible',()=>{
  const {totals:t}=measureSource('const f=()=>unknown(), g=()=>more();');
  assert.equal(t.functions,2);
  assert.equal(t.rejected,2);
  assert.equal(t.firstSites,1);
  assert.equal(t.blocked,1);
  assert.equal(t.lines,1);
  assert.throws(()=>measureSource('function (a){'),/Parse failure/);
  assert.equal(measureSource('/** doc */\n\n// comment\n').totals.code,0);
});
