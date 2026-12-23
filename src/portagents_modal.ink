module StudioModalMesh;
import "rig.ink" as r;
import "geometry_math.ink" as v;
import "js_math.ink" as m;
import "portagents_modalmath.ink" as f;

fn indices(n:u32)->List<u32> {return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(unused)=>i);}
fn positive(x:f64)->Bool {return is_finite(x)&&x>0f64;}
fn finite(p:r.Point)->Bool {return is_finite(p.x)&&is_finite(p.y)&&is_finite(p.z);}
record Simplex {normal:r.Point,tails:List<r.Point>,gradients:List<r.Point>,measure:f64,error:u32,}
fn finish(normal:r.Point,tails:List<r.Point>,measure:f64,valid:Bool)->Simplex {
    let sum=foldl(tails,r.zero(),fn(p)=>fn(a)=>r.add(a,p));
    var gradients:Buffer<r.Point>=buffer([r.scale(sum,-1f64)]);
    for p in tails {gradients=gradients.push(p);}
    let values=gradients.freeze();
    let ok=positive(measure)&&foldl(values,true,fn(p)=>fn(a)=>a&&finite(p));
    return Simplex{normal:normal,tails:tails,gradients:values,measure:measure,error:if !valid {1} else {if ok {0} else {2}}};
}
pub fn simplex(points:List<r.Point>,triangle:Bool)->Simplex {
    let base=points.at_or(0,r.zero());
    let u=r.sub(points.at_or(1,r.zero()),base);
    let w=r.sub(points.at_or(2,r.zero()),base);
    if triangle {
        let cross=r.cross(u,w);
        let size=v.len(cross);
        let inv=1f64/size;
        let normal=r.scale(cross,inv);
        return finish(normal,[r.scale(r.cross(w,normal),inv),r.scale(r.cross(normal,u),inv)],size/2f64,positive(size));
    }
    let z=r.sub(points.at_or(3,r.zero()),base);
    let dual=r.cross(w,z);
    let det=r.dot(u,dual);
    let inv=1f64/det;
    return finish(r.zero(),[r.scale(dual,inv),r.scale(r.cross(z,u),inv),r.scale(r.cross(u,w),inv)],
        m.abs(det)/6f64,positive(m.abs(det)));
}
record Face {vertices:List<u32>,fixed:Bool,}
record Geometry {elements:List<List<u32>>,pins:List<u32>,indexed:List<u32>,n:u32,valid:Bool,}
fn element(ids:List<u32>,faces:List<Face>)->List<u32> {
    var all:Buffer<u32>=Buffer.empty();
    for i in ids {
        for j in faces.at_or(i,Face{vertices:[],fixed:false}).vertices {all=all.push(j);}
    }
    var result:Buffer<u32>=Buffer.empty();
    var prior:u32=4096;
    for j in all.freeze().sort() {
        if j!=prior {result=result.push(j);prior=j;}
    }
    return result.freeze();
}
pub fn geometry(size:u32,faces:List<Face>,cells:List<List<u32>>,fixed:List<u32>,dimension:u32)->Geometry {
    var mask:Buffer<Bool>=buffer_fill(size,false);
    for i in fixed {mask=mask.set(i,true);}
    for face in faces {
        if face.fixed {for i in face.vertices {mask=mask.set(i,true);}}
    }
    let blocked=mask.freeze();
    let elements=cells.map(fn(ids)=>element(ids,faces));
    let valid=foldl(elements,true,fn(row)=>fn(ok)=>ok&&length(row)==dimension+1);
    var n:u32=0;
    var indexed:Buffer<u32>=Buffer.empty();
    for pinned in blocked {
        indexed=indexed.push(if pinned {size} else {n});
        if !pinned {n=n+1;}
    }
    return Geometry{elements:elements,pins:indices(size).filter(fn(i)=>blocked.at_or(i,false)),indexed:indexed.freeze(),n:n,valid:valid};
}
record Assembly {mass:Buffer<f64>,matrix:Buffer<f64>,error:u32,}
fn accumulate(matrix:Buffer<f64>,i:u32,x:f64)->Buffer<f64> {
    let next=matrix.at_or(i,0f64)+x;
    return matrix.set(i,next);
}
fn localRow(data:Buffer<f64>,n:u32,local:List<u32>,grad:List<r.Point>,i:u32,weight:f64)->Buffer<f64> {
    let a=local.at_or(i,n);
    var matrix:Buffer<f64>=data;
    for j in indices(i+1) {
        let b=local.at_or(j,n);
        if b<n {
            let entry=weight*r.dot(grad.at_or(i,r.zero()),grad.at_or(j,r.zero()));
            matrix=accumulate(matrix,a*n+b,entry);
            if a!=b {matrix=accumulate(matrix,b*n+a,entry);}
        }
    }
    return matrix;
}
fn assemble(vertices:List<r.Point>,g:Geometry,density:f64)->Assembly {
    let n=g.n;
    var mass:Buffer<f64>=buffer_fill(n,0f64);
    var matrix:Buffer<f64>=buffer_fill(n*n,0f64);
    var error:u32=0;
    for ids in g.elements {
        let cell=simplex(ids.map(fn(i)=>vertices.at_or(i,r.zero())),length(ids)==3);
        let local=ids.map(fn(i)=>g.indexed.at_or(i,n));
        if error==0 {error=cell.error;}
        let weight=cell.measure*density;
        for i in indices(length(local)) {
            let a=local.at_or(i,n);
            if a<n {
                mass=accumulate(mass,a,weight/f64_from_u32(length(local)));
                matrix=localRow(matrix,n,local,cell.gradients,i,weight);
            }
        }
    }
    return Assembly{matrix:matrix,mass:mass,error:error};
}
record Matrix {n:u32,inverse:List<f64>,data:List<f64>,scale:f64,error:u32,}
pub fn stiffness(vertices:List<r.Point>,g:Geometry,density:f64)->Matrix {
    let raw=assemble(vertices,g,density);
    let mass=raw.mass.freeze();
    let inv=mass.map(fn(x)=>1f64/sqrt(x));
    let valid=foldl(mass,true,fn(x)=>fn(ok)=>ok&&positive(x));
    let n=g.n;
    let data=raw.matrix.freeze().map_indexed(fn(i)=>fn(x)=>x*(inv.at_or(quot_or(i,n,0),0f64)*inv.at_or(rem_or(i,n,0),0f64)));
    let scale=foldl(indices(n),0f64,fn(i)=>fn(s)=>m.max(s,data.at_or(i*n+i,0f64)));
    let error:u32=if !valid {3} else {if positive(scale) {0} else {4}};
    return Matrix{n:n,inverse:inv,data:data.map(fn(x)=>x/scale),scale:scale,error:if raw.error>0 {raw.error} else {error}};
}

// One sweep visits all upper triangular pairs in row-major order.
// Keep matrix and eigenvectors in separate mutable, row-major buffers.
record Rotation {i:u32,j:u32,c:f64,s:f64,}
record Arrays {a:Buffer<f64>,vectors:Buffer<f64>,}
record RotationResult {turn:Rotation,a:Buffer<f64>,}
fn diagonal(data:Buffer<f64>,n:u32,i:u32,j:u32,b:f64)->RotationResult {
    let p=data.at_or(i*n+i,0f64);
    let q=data.at_or(j*n+j,0f64);
    let t=f.coefficientT(f.tau(p,q,b));
    let c=f.coefficientC(t);
    let turn=Rotation{i:i,j:j,c:c,s:f.coefficientS(t,c)};
    let a=data.set(i*n+i,p-t*b).set(j*n+j,q+t*b).set(i*n+j,0f64).set(j*n+i,0f64);
    return RotationResult{turn:turn,a:a};
}
fn rotate(data:Buffer<f64>,rows:List<u32>,turn:Rotation,symmetric:Bool)->Buffer<f64> {
    let n=length(rows);
    var values:Buffer<f64>=data;
    for k in rows {
        if !symmetric||(k!=turn.i&&k!=turn.j) {
            let x=values.at_or(k*n+turn.i,0f64);
            let y=values.at_or(k*n+turn.j,0f64);
            let u=f.rotateX(x,y,turn.c,turn.s);
            let w=f.rotateY(x,y,turn.c,turn.s);
            values=values.set(k*n+turn.i,u).set(k*n+turn.j,w);
            if symmetric {values=values.set(turn.i*n+k,u).set(turn.j*n+k,w);}
        }
    }
    return values;
}
fn applyTurn(state:Arrays,rows:List<u32>,i:u32,j:u32,b:f64)->Arrays {
    let d=diagonal(state.a,length(rows),i,j,b);
    return Arrays{a:rotate(d.a,rows,d.turn,true),vectors:rotate(state.vectors,rows,d.turn,false)};
}
record Settings {maxSweeps:u32,maxWork:u32,tolerance:f64,}
record Sweep {state:Arrays,work:u32,rotations:u32,sweeps:u32,done:Bool,}
fn sweep(s:Sweep,rows:List<u32>,settings:Settings)->Sweep {
    let n=length(rows);
    var state:Arrays=s.state;
    var work:u32=s.work;
    var rotations:u32=s.rotations;
    for i in rows {
        for j in rows {
            if i<j&&work<=settings.maxWork {
                let b=state.a.at_or(i*n+j,0f64);
                work=work+1;
                if !(m.abs(b)<=settings.tolerance) {
                    work=work+n*2;
                    if work<=settings.maxWork {
                        state=applyTurn(state,rows,i,j,b);
                        rotations=rotations+1;
                    }
                }
            }
        }
    }
    let done=rotations==s.rotations||work>settings.maxWork;
    return Sweep{state:state,work:work,rotations:rotations,sweeps:if done {s.sweeps} else {s.sweeps+1},done:done};
}
record Eigen {vectors:List<f64>,values:List<f64>,sweeps:u32,rotations:u32,workUsed:u32,off:f64,error:u32,}
fn maximum(data:List<f64>,rows:List<u32>)->f64 {
    var off:f64=0f64;
    for i in rows {
        for j in rows {if j>i {off=m.max(off,m.abs(data.at_or(i*length(rows)+j,0f64)));}}
    }
    return off;
}
pub fn diagonalize(matrix:Matrix,settings:Settings)->Eigen {
    let n=matrix.n;
    let rows=indices(n);
    var identity:Buffer<f64>=buffer_fill(n*n,0f64);
    for i in rows {identity=identity.set(i*n+i,1f64);}
    let state=Arrays{a:buffer(matrix.data),vectors:identity};
    var s:Sweep=Sweep{state:state,work:0,rotations:0,sweeps:0,done:false};
    for pass in indices(settings.maxSweeps) {
        if !s.done {s=sweep(s,rows,settings);}
    }
    let data=s.state.a.freeze();
    let off=maximum(data,rows);
    let error:u32=if s.work>settings.maxWork {5} else {if off<=settings.tolerance {0} else {6}};
    return Eigen{vectors:s.state.vectors.freeze(),values:rows.map(fn(i)=>data.at_or(i*n+i,0f64)),sweeps:s.sweeps,
        rotations:s.rotations,workUsed:s.work,off:off,error:error};
}

record Selected {columns:List<u32>,skipped:u32,error:u32,}
fn rank(values:List<f64>,i:u32)->u32 {
    let value=values.at_or(i,0f64);
    var count:u32=0;
    var j:u32=0;
    for x in values {
        if x<value||(x==value&&j<i) {count=count+1;}
        j=j+1;
    }
    return count;
}
fn selectModes(values:List<f64>,cut:f64,count:u32)->Selected {
    var columns:Buffer<u32>=buffer_fill(length(values),0);
    var skipped:u32=0;
    var error:u32=0;
    for i in indices(length(values)) {
        let x=values.at_or(i,0f64);
        if !is_finite(x)||x< -cut {error=7;}
        if x<=cut {skipped=skipped+1;}
        columns=columns.set(rank(values,i),i);
    }
    return Selected{columns:columns.freeze().drop(skipped).take(count),skipped:skipped,
        error:if error==0&&skipped==length(values) {8} else {error}};
}
fn normal(eigen:Eigen,column:u32)->List<f64> {
    let n=length(eigen.values);
    let values=indices(n).map(fn(i)=>eigen.vectors.at_or(i*n+column,0f64));
    var peak:f64=0f64;
    for x in values {if m.abs(x)>m.abs(peak) {peak=x;}}
    return if peak<0f64 {values.map(fn(x)=>x*(-1f64))} else {values};
}
fn product(a:List<f64>,offset:u32,b:List<f64>)->f64 {
    var sum:f64=0f64;
    var i:u32=offset;
    for x in b {sum=sum+a.at_or(i,0f64)*x;i=i+1;}
    return sum;
}
fn residual(mtx:Matrix,axis:List<f64>,value:f64,norm:f64)->f64 {
    var sum:f64=0f64;
    for j in indices(mtx.n) {
        let delta=product(mtx.data,j*mtx.n,axis)-value*axis.at_or(j,0f64);
        sum=sum+delta*delta;
    }
    return f.relative(sum,norm,value);
}
record Mode {hz:f64,decay:f64,relativeResidual:f64,shape:List<f64>,}
record Parameters {count:u32,speed:f64,decay:f64,decayPerHz:f64,tolerance:f64,residualTolerance:f64,}
record Modes {modes:List<Mode>,skippedZeroModes:u32,maxRelativeResidual:f64,maxOrthonormalError:f64,error:u32,}
fn mode(axis:List<f64>,value:f64,indexed:List<u32>,mtx:Matrix,params:Parameters)->Mode {
    let hz=f.frequency(value,mtx.scale,params.speed);
    let relative=residual(mtx,axis,value,product(axis,0,axis));
    let shape=indexed.map(fn(i)=>if i>=mtx.n {0f64} else {axis.at_or(i,0f64)*mtx.inverse.at_or(i,0f64)});
    return Mode{hz:hz,decay:params.decay+params.decayPerHz*hz,relativeResidual:relative,shape:shape};
}
fn orthogonal(axes:List<List<f64>>)->f64 {
    var error:f64=0f64;
    var i:u32=0;
    for axis in axes {
        error=m.max(error,m.abs(product(axis,0,axis)-1f64));
        for previous in axes.take(i) {error=m.max(error,m.abs(product(axis,0,previous)));}
        i=i+1;
    }
    return error;
}
pub fn modes(mtx:Matrix,indexed:List<u32>,eigen:Eigen,params:Parameters)->Modes {
    let selected=selectModes(eigen.values,f.threshold(f64_from_u32(mtx.n),params.tolerance),params.count);
    let axes=selected.columns.map(fn(i)=>normal(eigen,i));
    let orth=orthogonal(axes);
    var results:Buffer<Mode>=Buffer.empty();
    var error:u32=selected.error;
    var worst:f64=0f64;
    var i:u32=0;
    for axis in axes {
        let value=eigen.values.at_or(selected.columns.at_or(i,0),0f64);
        let row=mode(axis,value,indexed,mtx,params);
        if error==0&& !(row.relativeResidual<=params.residualTolerance) {error=100+i;}
        if error==0&& !(positive(row.hz)&&is_finite(row.decay)) {error=9;}
        worst=m.max(worst,row.relativeResidual);
        results=results.push(row);
        i=i+1;
    }
    if error==0&&orth>params.residualTolerance {error=10;}
    return Modes{modes:results.freeze(),skippedZeroModes:selected.skipped,maxRelativeResidual:worst,maxOrthonormalError:orth,error:error};
}

record Solution {result:Modes,sweeps:u32,rotations:u32,workUsed:u32,off:f64,}
fn failure(code:u32)->Solution {
    let result=Modes{modes:[],skippedZeroModes:0,maxRelativeResidual:0f64,maxOrthonormalError:0f64,error:code};
    return Solution{result:result,sweeps:0,rotations:0,workUsed:0,off:0f64};
}
pub fn solve(vertices:List<r.Point>,g:Geometry,density:f64,settings:Settings,params:Parameters)->Solution {
    let mtx=stiffness(vertices,g,density);
    if mtx.error!=0 {return failure(mtx.error);}
    let eigen=diagonalize(mtx,settings);
    if eigen.error!=0 {return failure(eigen.error);}
    return Solution{result:modes(mtx,g.indexed,eigen,params),sweeps:eigen.sweeps,rotations:eigen.rotations,
        workUsed:eigen.workUsed,off:eigen.off};
}
