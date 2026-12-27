module StudioLensFieldSolve;
import "js_math.ink" as m;
import "js_number.ink" as js;

pub fn steps(n:u32)->List<u32> {return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(v)=>i);}
record Level {span:u32,stride:u32,count:u32,angle:List<f64>,}
fn top(n:u32)->List<f64> {
    let size=f64_from_u32(n);
    let step=1f64/(16f64*size);
    var result:Buffer<f64>=buffer_fill(2*n+1,0f64);
    for j in steps(32*n) {
        let s=(f64_from_u32(j)+0.5f64)*step-1f64;
        let u=size*(1f64+s);
        let k=js.uint32(floor(u));
        let mass=2f64*step/((1f64+s*s)*(1f64+(1.4142135623730951f64-1f64)*m.abs(s)));
        let left=result.at_or(k,0f64)+mass*(1f64+f64_from_u32(k)-u);
        let right=result.at_or(k+1,0f64)+mass*(u-f64_from_u32(k));
        result=result.set(k,left).set(k+1,right);
    }
    return result.freeze();
}
fn reduce(a:List<f64>,span:u32)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    for j in steps(span+1) {
        let left=if j==0 {0f64} else {a.at_or(2*j-1,0f64)};
        out=out.push(a.at_or(2*j,0f64)+0.5f64*(left+a.at_or(2*j+1,0f64)));
    }
    return out.freeze();
}
pub fn pyramid(n:u32)->List<Level> {
    var out:Buffer<Level>=Buffer.empty();
    var a:List<f64>=top(n);
    var span:u32=n;
    for i in 0..8 {
        if span>0 {
            let stride=(2*span+1)*(n+1);
            out=out.push(Level{span:span,stride:stride,count:quot_or(stride*n,span,0),angle:a});
            a=reduce(a,span);
            span=quot_or(span,2,0);
        }
    }
    return out.freeze();
}
record Beam {east:f64,west:f64,through:f64,}
record Flux {left:f64,right:f64,}
fn dark()->Beam {return Beam{east:0f64,west:0f64,through:0f64};}
fn empty()->Flux {return Flux{left:0f64,right:0f64};}
fn flag(test:Bool)->f64 {return if test {1f64} else {0f64};}
fn ray(x:f64,y:f64)->Beam {
    return Beam{east:flag(y>0f64 || y==0f64 && x>0f64),west:flag(x>0f64 || x==0f64 && y>0f64),through:flag(x==0f64 && y==0f64)};
}
fn offset(i:u32,p:u32,n:u32,transpose:Bool)->u32 {return if transpose {i*n+p} else {p*n+i};}
fn sample(mask:List<f64>,i:u32,p:u32,n:u32,transpose:Bool)->f64 {
    return if p==n {-1f64} else {mask.at_or(offset(i,p,n,transpose),-1f64)};
}
pub fn pixels(mask:List<f64>,n:u32,transpose:Bool)->List<Beam> {
    let rows=steps(n+1);
    var out:Buffer<Beam>=Buffer.empty();
    for i in steps(n) {
        for j in 0..3 {
            for p in rows {
                let q=rem_or(p+j+n,n+1,0);
                out=out.push(ray(sample(mask,i,p,n,transpose),sample(mask,i,q,n,transpose)));
            }
        }
    }
    return out.freeze();
}
record Pair {x:u32,y:u32,}
fn pair(i:u32,j:u32,a:u32,k:u32,span:u32,rows:u32)->Pair {
    let start=i*2*(span+1);
    let row=rem_or(k+a+rows-quot_or(span,2,0),rows,0);
    return Pair{x:(start+a)*rows+k,y:(start+span+1+j-a)*rows+row};
}
fn combine(out:Beam,child:List<Beam>,key:Pair,share:f64)->Beam {
    let x=child.at_or(key.x,dark());
    let y=child.at_or(key.y,dark());
    return Beam{east:m.fround(out.east+share*(y.east+y.through*x.east)),
        west:m.fround(out.west+share*(x.west+x.through*y.west)),
        through:m.fround(out.through+share*x.through*y.through)};
}
fn forward(child:List<Beam>,i:u32,j:u32,k:u32,span:u32,rows:u32)->Beam {
    let a=quot_or(j,2,0);
    let keys=pair(i,j,a,k,span,rows);
    if (j&1)==0 {return combine(dark(),child,keys,1f64);}
    return combine(combine(dark(),child,keys,0.5f64),child,pair(i,j,a+1,k,span,rows),0.5f64);
}
pub fn join(child:List<Beam>,n:u32,span:u32)->List<Beam> {
    var out:Buffer<Beam>=Buffer.empty();
    let rows=steps(n+1);
    let slopes=steps(2*span+1);
    for i in steps(quot_or(n,span,0)) {
        for j in slopes {
            for k in rows {out=out.push(forward(child,i,j,k,span,n+1));}
        }
    }
    return out.freeze();
}
fn accumulate(current:Flux,left:f64,right:f64)->Flux {
    return Flux{left:m.fround(current.left+left),right:m.fround(current.right+right)};
}
fn scatter(data:Buffer<Flux>,child:List<Beam>,key:Pair,parent:Flux,share:f64,weight:f64)->Buffer<Flux> {
    let x=child.at_or(key.x,dark());
    let y=child.at_or(key.y,dark());
    let u=parent.left*share;
    let v=parent.right*share;
    let first=accumulate(data.at_or(key.x,empty()),u,v*y.through+weight*y.west);
    let second=accumulate(data.at_or(key.y,empty()),u*x.through+weight*x.east,v);
    return data.set(key.x,first).set(key.y,second);
}
record Line {i:u32,j:u32,span:u32,rows:u32,angle:f64,}
fn distribute(initial:Buffer<Flux>,child:List<Beam>,parent:List<Flux>,line:Line,rows:List<u32>)->Buffer<Flux> {
    var data:Buffer<Flux>=initial;
    let j=line.j;
    let a=quot_or(j,2,0);
    let share=if (j&1)==0 {1f64} else {0.5f64};
    let weight=line.angle*share;
    let start=(line.i*(2*line.span+1)+j)*line.rows;
    for k in rows {
        let flux=parent.at_or(start+k,empty());
        data=scatter(data,child,pair(line.i,j,a,k,line.span,line.rows),flux,share,weight);
        if (j&1)!=0 {data=scatter(data,child,pair(line.i,j,a+1,k,line.span,line.rows),flux,share,weight);}
    }
    return data;
}
pub fn reverse(child:List<Beam>,parent:List<Flux>,n:u32,span:u32,angle:List<f64>)->List<Flux> {
    var data:Buffer<Flux>=buffer_fill(length(child),empty());
    let rows=steps(n+1);
    let slopes=steps(length(angle));
    for i in steps(quot_or(n,span,0)) {
        for j in slopes {
            let line=Line{i:i,j:j,span:span,rows:n+1,angle:angle.at_or(j,0f64)};
            data=distribute(data,child,parent,line,rows);
        }
    }
    return data.freeze();
}
fn incoming(x:f64,left:f64,right:f64,angle:f64,chord:f64)->f64 {
    return chord*(left+if x==0f64 {right} else {if x>0f64 {angle} else {0f64}});
}
fn collect(initial:Buffer<f64>,mask:List<f64>,flux:List<Flux>,line:Line,rows:List<u32>,transpose:Bool)->Buffer<f64> {
    var out:Buffer<f64>=initial;
    let n=line.rows-1;
    let chord=if line.j==1 {0.25f64} else {0.25f64*1.4142135623730951f64};
    for p in rows {
        let q=rem_or(p+line.j+n,line.rows,0);
        let x=sample(mask,line.i,p,n,transpose);
        let y=sample(mask,line.i,q,n,transpose);
        let f=flux.at_or((3*line.i+line.j)*line.rows+p,empty());
        if x==0f64 {
            let a=offset(line.i,p,n,transpose);
            let value=out.at_or(a,0f64)+incoming(y,f.left,f.right,line.angle,chord);
            out=out.set(a,m.fround(value));
        }
        if y==0f64 {
            let b=offset(line.i,q,n,transpose);
            let value=out.at_or(b,0f64)+incoming(x,f.right,f.left,line.angle,chord);
            out=out.set(b,m.fround(value));
        }
    }
    return out;
}
pub fn receivers(mask:List<f64>,flux:List<Flux>,n:u32,angle:List<f64>,transpose:Bool,prior:List<f64>)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    for v in prior {out=out.push(v);}
    let rows=steps(n+1);
    for i in steps(n) {
        for j in 0..3 {
            let line=Line{i:i,j:j,span:1,rows:n+1,angle:angle.at_or(j,0f64)};
            out=collect(out,mask,flux,line,rows,transpose);
        }
    }
    return out.freeze();
}

record FieldSolution {out:List<f64>,rays:List<List<Beam>>,flux:List<List<Flux>>,}
fn pass(mask:List<f64>,n:u32,levels:List<Level>,transpose:Bool,prior:List<f64>,retain:Bool)->FieldSolution {
    let zero=Level{span:1,stride:0,count:0,angle:[]};
    let last=length(levels)-1;
    var beams:Buffer<List<Beam>>=Buffer.empty();
    var light:Buffer<List<Flux>>=Buffer.empty();
    var layer:List<Beam>=pixels(mask,n,transpose);
    beams=beams.push(layer);
    for i in steps(last-1) {
        let level=levels.at_or(i+1,zero);
        layer=join(layer,n,level.span);
        beams=beams.push(layer);
    }
    let rays=beams.freeze();
    var incoming:List<Flux>=[];
    for index in steps(last) {
        let i=last-index;
        let parent=levels.at_or(i,zero);
        incoming=reverse(rays.at_or(i-1,[]),incoming,n,parent.span,parent.angle);
        if retain {light=light.push(incoming);}
    }
    let out=receivers(mask,incoming,n,levels.at_or(0,zero).angle,transpose,prior);
    return FieldSolution{out:out,rays:if retain {rays} else {[]},flux:light.freeze()};
}
pub fn solve(mask:List<f64>,n:u32,levels:List<Level>,scratch:Bool)->FieldSolution {
    // Only the diagnostic path needs the final pyramid. The transposed
    // sweep starts with zero incident flux and the first sweep's pixels.
    let first=pass(mask,n,levels,false,buffer_fill(n*n,0f64).freeze(),false);
    return pass(mask,n,levels,true,first.out,scratch);
}
