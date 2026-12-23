import {numberValue} from './numeric-values.mjs';
const check=(ok,message)=>{if(!ok)throw Error(message);};
const integer=(n,lo,hi)=>Number.isSafeInteger(n)&&n>=lo&&n<=hi;
const tolerance=n=>Number.isFinite(n)&&n>=0;
const unitTolerance=n=>tolerance(n)&&n<=1;
function vector(v,n,label){
  check((Array.isArray(v)||ArrayBuffer.isView(v))&&v.length===n,label+' needs '+n+' entries');
  for(let i=0;i<n;i++)if(!Number.isFinite(v[i]))throw Error('Non-finite '+label+' entry '+i);
  return Array.from(v);
}

export function direct(I){
  function solve(method,a,b,options){
    const {absoluteTolerance:absolute=0,relativeTolerance:relative=1e-10,maxWork:limit=40000000}=options;
    check(tolerance(absolute)&&unitTolerance(relative)&&integer(limit,1,250000000),'Invalid solve tolerances or work limit');
    const {pivotTolerance:pivot=1e-14}=options;
    check(unitTolerance(pivot),'Invalid pivot tolerance');
    const r=I.solve(a,b,{absolute,relative,limit,pivot},method==='tridiagonal');
    const {status,absolute:abs,threshold,row,signed,used,steps,swaps:pivotSwaps}=r;
    const ratio=numberValue(r.relative),converged=status==='converged';
    const residual=converged||status==='residual'?{absolute:abs,relative:Number.isFinite(ratio)?ratio:null,threshold,row,signed}:null;
    return {method,size:b.length,status,converged,solution:r.solution.length?Float64Array.from(r.solution):null,
      residual,work:{used,limit,steps,pivotSwaps}};
  }
  function dense(matrix,b,options={}){
    const n=b?.length;
    check(integer(n,1,512)&&Array.isArray(matrix)&&matrix.length===n,'Dense solve requires a square matrix of up to 512 rows');
    const rhs=vector(b,n,'right-hand side');
    return solve('dense',Array.from(matrix,row=>vector(row,n,'dense row')),rhs,options);
  }
  function tridiagonal(matrix,b,options={}){
    const n=b?.length;
    check(integer(n,1,65536),'Tridiagonal solve supports 1–65536 rows');
    const rhs=vector(b,n,'right-hand side');
    const a=[vector(matrix?.lower,n-1,'lower diagonal'),vector(matrix?.diagonal,n,'main diagonal'),
      vector(matrix?.upper,n-1,'upper diagonal')];
    return solve('tridiagonal',a,rhs,options);
  }
  return {dense,tridiagonal};
}

export function rootSolver(I){
  return function root(fn,bracket,options={}){
    const [left,right]=vector(bracket,2,'root bracket');
    const {xTolerance=1e-10,relativeXTolerance=4*Number.EPSILON,fTolerance=0,maxEvaluations=128,history=false}=options;
    check(typeof fn==='function'&&left<right&&Number.isFinite(right-left)&&tolerance(xTolerance)&&
      unitTolerance(relativeXTolerance)&&tolerance(fTolerance)&&integer(maxEvaluations,2,4096)&&typeof history==='boolean',
      'Invalid root bracket, tolerances, or evaluation limit');
    const opts={xTolerance,relativeXTolerance,fTolerance,maxEvaluations},trace=history?[]:null;
    let state=I.startRoot(left,right);
    while(!state.status){
      const {x}=state,value=fn(x);
      if(Number.isFinite(value))trace?.push({x,value});
      state=I.advanceRoot(state,Number.isFinite(value)?value:NaN,opts);
    }
    const {bounds,phase,evaluations,status,reason,bestX,bestY}=state;
    return {method:'root',status,converged:status==='converged',reason,root:phase?bestX:null,
      value:phase?bestY:null,residual:phase?I.residual(bestY):null,bracket:[bounds.left,bounds.right],
      bracketValues:[phase?bounds.a:null,phase===2?bounds.b:null],
      work:{used:evaluations,limit:maxEvaluations,evaluations},...(trace&&{history:trace})};
  };
}

export function sparseSolver(I){
  const array=v=>Array.isArray(v)||ArrayBuffer.isView(v)&&typeof v.length==='number';
  function validate(matrix,n){
    const {rowPointers,columns,values}=matrix??{}, nnz=values?.length;
    check(integer(nnz,0,1000000)&&array(rowPointers)&&rowPointers.length===n+1&&
      array(columns)&&columns.length===nnz&&rowPointers[0]===0&&rowPointers[n]===nnz,
    'Sparse solve needs bounded CSR rowPointers, columns, and values');
    vector(values,nnz,'sparse value');
    for(let i=0;i<n;i++)
      if(!integer(rowPointers[i+1],rowPointers[i],nnz))throw Error('Invalid CSR row pointer at '+(i+1));
    for(let i=0;i<n;i++){
      let previous=-1;
      for(let j=rowPointers[i];j<rowPointers[i+1];j++){
        const column=columns[j];
        check(integer(column,previous+1,n-1),'CSR columns must be unique and sorted within each row');
        previous=column;
      }
    }
    return {rowPointers,columns,values,nnz};
  }

  function sparse(matrix,b,options={}){
    const n=b?.length;
    check(integer(n,1,65536),'Sparse solve supports 1–65536 rows');
    vector(b,n,'right-hand side');
    const {rowPointers,columns,values,nnz}=validate(matrix,n);
    const {absoluteTolerance:absolute=0,relativeTolerance:relative=1e-10,maxWork:limit=40000000}=options;
    check(tolerance(absolute)&&unitTolerance(relative)&&integer(limit,1,250000000),'Invalid solve tolerances or work limit');
    const {restart=24,maxIterations=Math.min(1000,n*4),initial,history=false}=options;
    check(integer(restart,1,64)&&integer(maxIterations,0,10000)&&typeof history==='boolean','Invalid GMRES controls');
    const x=initial===undefined?new Float64Array(n):Float64Array.from(vector(initial,n,'initial solution'));
    const a={p:Array.from(rowPointers),cols:Array.from(columns),values:Array.from(values)};
    const r=I.sparse(a,Array.from(b),Array.from(x),{absolute,relative,limit,restart,iterations:maxIterations,history});
    const {status,best,used,threshold,iterations,products:matrixProducts}=r;
    const {absolute:largest,row,signed}=best,ratio=numberValue(r.relative);
    return {method:'sparse',algorithm:'gmres',size:n,status,converged:status==='converged',solution:Float64Array.from(best.x),
      residual:largest<0?null:{absolute:largest,relative:Number.isFinite(ratio)?ratio:null,threshold,row,signed},
      work:{used,limit,iterations,matrixProducts,nonzeros:nnz,restart:r.restart},
      ...(history&&{history:r.history})};
  }
  return sparse;
}
