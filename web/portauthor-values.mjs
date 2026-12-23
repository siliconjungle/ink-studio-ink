import {numberValue} from './numeric-values.mjs';

// Studio consumes numeric scalars and flat vectors, including non-finite
// intermediate values used for overflow checks and empty UV bounds.
export function numericKernels(functions){
  return Object.fromEntries(Object.entries(functions).map(([name,fn])=>[name,(...args)=>{
    const result=fn(...args);
    return Array.isArray(result)?result.map(numberValue):numberValue(result);
  }]));
}
