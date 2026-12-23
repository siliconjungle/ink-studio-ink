module StudioCurveSampling;
import "js_number.ink" as number;
import "js_vectors.ink" as vectors;
import "js_math.ink" as numeric;
import "rig.ink" as r;

// Five-point Gauss-Legendre integration with a turn-limited step.
pub fn integrate(k:f64,rate:f64,angle:f64,s:f64)->List<f64> {
    let parts=numeric.max(1f64,ceil(s*numeric.max(numeric.abs(k),numeric.abs(k+rate*s))/0.35f64));
    let half=s/(parts*2f64);
    let xs=nodes();
    let ws=weights();
    return repeat_until(number.uint32(parts),[0f64,0f64],fn(v)=>false,
        fn(j)=>fn(v)=>piece(v,(f64_from_u32(j)+0.5f64)*s/parts,half,xs,ws,angle,k,rate));
}
fn piece(v:List<f64>,mid:f64,half:f64,xs:List<f64>,ws:List<f64>,angle:f64,k:f64,rate:f64)->List<f64> {
    var acc:List<f64>=v;
    for i in 0..5 {
        acc=quadrature(mid,half,xs.at_or(i,0f64),ws.at_or(i,0f64),angle,k,rate,acc.at_or(0,0f64),acc.at_or(1,0f64));
    }
    return acc;
}

// Traverse low digits first, mirroring the smaller tile before translation.
pub fn hilbert(index:f64,side:f64)->List<f64> {
    var x:f64=0f64;
    var y:f64=0f64;
    var bits:u32=number.uint32(index);
    var span:f64=1f64;
    for i in 0..6 {
        if span<side {
            let right=wrapping_shr(bits,1) & 1;
            let up=(bits ^ right) & 1;
            if up==0 {
                let prior=x;
                x=if right==1 {span-1f64-y} else {y};
                y=if right==1 {span-1f64-prior} else {prior};
            }
            x=x+f64_from_u32(right)*span;
            y=y+f64_from_u32(up)*span;
            bits=wrapping_shr(bits,2);
            span=span*2f64;
        }
    }
    return [x,y];
}
pub fn peano(index:f64,side:f64)->List<f64> {
    var x:f64=0f64;
    var y:f64=0f64;
    var digits:f64=index;
    var span:f64=1f64;
    for i in 0..3 {
        if span<side {
            let tile=number.remainder(digits,9f64);
            let col=floor(tile/3f64);
            let step=number.remainder(tile,3f64);
            let row=if col==1f64 {2f64-step} else {step};
            x=col*span+(if step==1f64 {span-1f64-x} else {x});
            y=row*span+(if col==1f64 {span-1f64-y} else {y});
            digits=floor(digits/9f64);
            span=span*3f64;
        }
    }
    return [x,y];
}
fn vec(a:List<f64>)->r.Point {return r.point(a.at_or(0,0f64),a.at_or(1,0f64),a.at_or(2,0f64));}
fn len(v:r.Point)->f64 {return numeric.hypot_all([v.x,v.y,v.z]);}
fn unit(v:r.Point)->r.Point {
    let d=len(v);
    return if d>0f64 {r.scale(v,1f64/d)} else {r.zero()};
}
fn clamp(x:f64)->f64 {return numeric.max(0f64,numeric.min(1f64,x));}
fn chordError(p:r.Point,v:r.Point,chord:r.Point,square:f64)->f64 {
    let f=if square>0f64 {clamp(r.dot(r.sub(v,p),chord)/square)} else {0f64};
    return len(r.sub(v,r.add(p,r.scale(chord,f))));
}
fn turn(x:r.Point,y:r.Point)->f64 {
    if len(x)<=1e-12f64 || len(y)<=1e-12f64 {return 0f64;}
    return numeric.acos(numeric.max(-1f64,numeric.min(1f64,r.dot(unit(x),unit(y)))));
}
record Refinement {error:f64,turn:f64,span:f64,}
pub fn assess(a:List<f64>,b:List<f64>,c:List<f64>,d:List<f64>,e:List<f64>)->Refinement {
    let p=vec(a);
    let q=vec(e);
    let chord=r.sub(q,p);
    let sq=r.dot(chord,chord);
    let err=numeric.max(chordError(p,vec(b),chord,sq),numeric.max(chordError(p,vec(c),chord,sq),chordError(p,vec(d),chord,sq)));
    let x=r.sub(vec(b),p);
    let y=r.sub(vec(c),vec(b));
    let z=r.sub(vec(d),vec(c));
    let w=r.sub(q,vec(d));
    return Refinement {error:err,turn:numeric.max(turn(x,y),numeric.max(turn(y,z),turn(z,w))),span:len(chord),};
}
record Projection {fraction:f64,p:List<f64>,square:f64,along:f64,tan:List<f64>,}
pub fn project(query:List<f64>,start:List<f64>,delta:List<f64>,size:f64,offset:f64)->Projection {
    let v=vec(query);
    let a=vec(start);
    let d=vec(delta);
    let f=clamp(r.dot(r.sub(v,a),d)/(size*size));
    let p=r.add(a,r.scale(d,f));
    let diff=r.sub(v,p);
    let t=r.scale(d,1f64/size);
    return Projection {fraction:f,p:[p.x,p.y,p.z],square:r.dot(diff,diff),along:offset+f*size,tan:[t.x,t.y,t.z],};
}
pub fn arcPosition(distance:f64,total:f64,closed:Bool)->f64 {
    if closed {return number.remainder(number.remainder(distance,total)+total,total);}
    return numeric.max(0f64,numeric.min(total,distance));
}
pub fn power(x:f64,y:f64)->f64 {return numeric.pow(x,y);}
pub fn root(x:f64)->f64 {return sqrt(x);}
pub fn coord(x:f64,a:f64,b:f64)->f64 {return (x-a)/(b-a);}
pub fn blend(a:f64,b:f64,t:f64)->f64 {return a+(b-a)*t;}

record Curvature {defined:Bool,value:f64,normal:List<f64>,tan:List<f64>,}
fn asList(v:r.Point)->List<f64> {return [v.x,v.y,v.z];}
fn curvature(valid:Bool,value:f64,t:r.Point,a:r.Point)->Curvature {
    let n=unit(r.sub(a,r.scale(t,r.dot(a,t))));
    return Curvature {defined:valid,value:value,normal:asList(n),tan:asList(t),};
}
pub fn circumcircle(a:List<f64>,b:List<f64>,c:List<f64>)->Curvature {
    let ab=r.sub(vec(b),vec(a));
    let bc=r.sub(vec(c),vec(b));
    let ac=r.sub(vec(c),vec(a));
    let den=len(ab)*len(bc)*len(ac);
    if len(ac)<=1e-10f64*(len(ab)+len(bc)) {return curvature(false,0f64,r.zero(),r.zero());}
    return curvature(true,2f64*len(r.cross(ab,bc))/den,unit(ac),r.sub(unit(bc),unit(ab)));
}
fn divide(v:r.Point,d:f64)->r.Point {return r.point(v.x/d,v.y/d,v.z/d);}
pub fn derivatives(samples:List<List<f64>>,position:List<f64>,first:List<f64>,second:List<f64>,h:f64)->Curvature {
    var a:r.Point=r.zero();
    var b:r.Point=r.zero();
    var largest:f64=0f64;
    for i in 0..5 {
        let d=r.sub(vec(samples.at_or(i,position)),vec(position));
        largest=numeric.max(largest,len(d));
        a=r.add(a,r.scale(d,first.at_or(i,0f64)));
        b=r.add(b,r.scale(d,second.at_or(i,0f64)));
    }
    let d1=divide(a,12f64*h);
    let d2=divide(b,12f64*h*h);
    let speed=len(d1);
    if speed<=1e-8f64*largest/h || !is_finite(speed) {return curvature(false,0f64,r.zero(),r.zero());}
    return curvature(true,len(r.cross(d1,d2))/numeric.pow(speed,3f64),unit(d1),d2);
}
pub fn knotDerivative(prev:List<f64>,p:List<f64>,next:List<f64>,a:f64,b:f64,tension:f64)->List<f64> {
    let left=r.sub(vec(p),vec(prev));
    let right=r.sub(vec(next),vec(p));
    if a==0f64 {return asList(r.scale(right,(1f64-tension)/b));}
    if b==0f64 {return asList(r.scale(left,(1f64-tension)/a));}
    return asList(r.scale(r.add(r.scale(left,b/a),r.scale(right,a/b)),(1f64-tension)/(a+b)));
}
pub fn boxDistance(p:List<f64>,lo:List<f64>,hi:List<f64>)->f64 {
    var sum:f64=0f64;
    for i in 0..3 {
        let v=p.at_or(i,0f64);
        let d=numeric.max(numeric.max(lo.at_or(i,0f64)-v,0f64),v-hi.at_or(i,0f64));
        sum=sum+d*d;
    }
    return sum;
}

// The uniform schedule reserves at least one interval on each side of a cusp.
fn ids(n:u32)->List<u32> {return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(v)=>i);}
pub fn uniform(n:u32,cusps:List<f64>)->List<f64> {
    let segments=f64_from_u32(n);
    if length(cusps)<=2 {return ids(n+1).map(fn(i)=>f64_from_u32(i)/segments);}
    var result:Buffer<f64>=Buffer.empty();
    result=result.push(0f64);
    var used:f64=0f64;
    var i:u32=1;
    for b in cusps.drop(1) {
        let a=cusps.at_or(i-1,0f64);
        let stop=cuspEnd(segments,f64_from_u32(length(cusps)-1-i),used,b);
        let size=stop-used;
        for j in ids(number.uint32(size)) {
            if j>0 {result=result.push(sampleBetween(a,b,f64_from_u32(j),size));}
        }
        result=result.push(b);
        used=stop;
        i=i+1;
    }
    return result.freeze();
}
record Basis {origin:List<f64>,scale:f64,x:List<f64>,y:List<f64>,z:List<f64>,}
fn world(b:Basis,p:List<f64>)->List<f64> {return worldSample(b.origin,b.scale,b.x,b.y,b.z,p);}
fn seamParameter(t:f64,closed:Bool)->f64 {return if closed && t==1f64 {0f64} else {t};}
pub fn lattice(n:u32,side:f64,isHilbert:Bool)->List<List<f64>> {
    return ids(n).map(fn(i)=>if isHilbert {hilbert(f64_from_u32(i),side)} else {peano(f64_from_u32(i),side)});
}
pub fn latticePositions(grid:List<List<f64>>,side:f64)->List<List<f64>> {
    return grid.map(fn(p)=>gridSample(p,side));
}
pub fn transformPoints(b:Basis,points:List<List<f64>>)->List<List<f64>> {
    return points.map(fn(p)=>world(b,p));
}
pub fn cumulative(points:List<List<f64>>)->List<f64> {
    var result:Buffer<f64>=Buffer.empty();
    result=result.push(0f64);
    var previous:r.Point=vec(points.at_or(0,[]));
    var total:f64=0f64;
    for row in points.drop(1) {
        let p=vec(row);
        total=total+len(r.sub(p,previous));
        result=result.push(total);
        previous=p;
    }
    return result.freeze();
}
// BEGIN generated sampling
// Generated by scripts/raising/portcurve.mjs from Ink Studio p01, p02 and p03.
pub fn spiralSample(web_local_0:f64,web_local_1:f64,web_local_2:f64,web_local_3:f64,web_local_4:f64,web_local_5:f64,web_local_6:Bool)->List<f64> {
let web_local_7:f64=choose(web_local_6,numeric.hypot_all([number.multiply(web_local_1,sqrt(number.subtract(f64_from_bits(4607182418800017408),web_local_0))),number.multiply(web_local_2,sqrt(web_local_0))]),number.add(number.multiply(web_local_1,number.subtract(f64_from_bits(4607182418800017408),web_local_0)),number.multiply(web_local_2,web_local_0)));
let web_local_8:f64=number.add(web_local_4,number.multiply(number.multiply(f64_from_bits(4618760256179416344),web_local_3),web_local_0));
return [number.multiply(web_local_7,numeric.cos(web_local_8)),number.multiply(web_local_7,numeric.sin(web_local_8)),number.multiply(web_local_5,web_local_0)];
}
pub fn spiralSampleBatch(frame:Basis,parameters:List<f64>,closed:Bool,a0:f64,a1:f64,a2:f64,a3:f64,a4:f64,a5:Bool)->List<List<f64>> {
    return parameters.map(fn(u)=>world(frame,spiralSample(seamParameter(u,closed),a0,a1,a2,a3,a4,a5)));
}
pub fn cycloidSample(web_local_0:f64,web_local_1:f64,web_local_2:f64,web_local_3:f64,web_local_4:f64)->List<f64> {
let web_local_5:f64=number.multiply(number.multiply(f64_from_bits(4618760256179416344),web_local_3),web_local_0);
let web_local_6:f64=number.add(web_local_4,web_local_5);
return [number.subtract(number.multiply(web_local_1,web_local_5),number.multiply(web_local_2,numeric.sin(web_local_6))),number.subtract(web_local_1,number.multiply(web_local_2,numeric.cos(web_local_6))),f64_from_bits(0)];
}
pub fn cycloidSampleBatch(frame:Basis,parameters:List<f64>,closed:Bool,a0:f64,a1:f64,a2:f64,a3:f64)->List<List<f64>> {
    return parameters.map(fn(u)=>world(frame,cycloidSample(seamParameter(u,closed),a0,a1,a2,a3)));
}
pub fn gearSample(web_local_0:f64,web_local_1:f64,web_local_2:f64,web_local_3:f64,web_local_4:f64,web_local_5:f64,web_local_6:f64)->List<f64> {
let web_local_7:f64=number.add(web_local_1,number.multiply(number.multiply(f64_from_bits(4618760256179416344),web_local_3),web_local_0));
let web_local_8:f64=number.add(number.add(web_local_1,web_local_2),number.multiply(number.multiply(f64_from_bits(4618760256179416344),web_local_4),web_local_0));
return [number.add(number.multiply(web_local_5,numeric.cos(web_local_7)),number.multiply(web_local_6,numeric.cos(web_local_8))),number.add(number.multiply(web_local_5,numeric.sin(web_local_7)),number.multiply(web_local_6,numeric.sin(web_local_8))),f64_from_bits(0)];
}
pub fn gearSampleBatch(frame:Basis,parameters:List<f64>,closed:Bool,a0:f64,a1:f64,a2:f64,a3:f64,a4:f64,a5:f64)->List<List<f64>> {
    return parameters.map(fn(u)=>world(frame,gearSample(seamParameter(u,closed),a0,a1,a2,a3,a4,a5)));
}
pub fn torusSample(web_local_0:f64,web_local_1:f64,web_local_2:f64,web_local_3:f64,web_local_4:f64,web_local_5:f64)->List<f64> {
let web_local_6:f64=number.add(number.multiply(web_local_0,f64_from_bits(4618760256179416344)),web_local_5);
let web_local_7:f64=number.add(web_local_3,number.multiply(web_local_4,numeric.cos(number.multiply(web_local_2,web_local_6))));
return [number.multiply(web_local_7,numeric.cos(number.multiply(web_local_1,web_local_6))),number.multiply(web_local_7,numeric.sin(number.multiply(web_local_1,web_local_6))),number.multiply(web_local_4,numeric.sin(number.multiply(web_local_2,web_local_6)))];
}
pub fn torusSampleBatch(frame:Basis,parameters:List<f64>,closed:Bool,a0:f64,a1:f64,a2:f64,a3:f64,a4:f64)->List<List<f64>> {
    return parameters.map(fn(u)=>world(frame,torusSample(seamParameter(u,closed),a0,a1,a2,a3,a4)));
}
pub fn lissajousSample(web_local_0:f64,web_local_1:List<f64>,web_local_2:List<f64>,web_local_3:List<f64>,web_local_4:f64)->List<f64> {
return [number.multiply(vectors.atNumber(web_local_1,0),numeric.sin(number.add(number.divide(number.multiply(number.multiply(vectors.atNumber(web_local_2,0),f64_from_bits(4618760256179416344)),web_local_0),web_local_4),vectors.atNumber(web_local_3,0)))),number.multiply(vectors.atNumber(web_local_1,1),numeric.sin(number.add(number.divide(number.multiply(number.multiply(vectors.atNumber(web_local_2,1),f64_from_bits(4618760256179416344)),web_local_0),web_local_4),vectors.atNumber(web_local_3,1)))),number.multiply(vectors.atNumber(web_local_1,2),numeric.sin(number.add(number.divide(number.multiply(number.multiply(vectors.atNumber(web_local_2,2),f64_from_bits(4618760256179416344)),web_local_0),web_local_4),vectors.atNumber(web_local_3,2))))];
}
pub fn lissajousSampleBatch(frame:Basis,parameters:List<f64>,closed:Bool,a0:List<f64>,a1:List<f64>,a2:List<f64>,a3:f64)->List<List<f64>> {
    return parameters.map(fn(u)=>world(frame,lissajousSample(seamParameter(u,closed),a0,a1,a2,a3)));
}
pub fn logSample(web_local_0:f64,web_local_1:f64,web_local_2:f64,web_local_3:f64,web_local_4:f64,web_local_5:f64)->List<f64> {
let web_local_6:f64=numeric.exp(number.add(numeric.log(web_local_1),number.multiply(number.subtract(numeric.log(web_local_2),numeric.log(web_local_1)),web_local_0)));
let web_local_7:f64=number.add(web_local_4,number.multiply(number.multiply(f64_from_bits(4618760256179416344),web_local_3),web_local_0));
return [number.multiply(web_local_6,numeric.cos(web_local_7)),number.multiply(web_local_6,numeric.sin(web_local_7)),number.multiply(web_local_5,web_local_0)];
}
pub fn logSampleBatch(frame:Basis,parameters:List<f64>,closed:Bool,a0:f64,a1:f64,a2:f64,a3:f64,a4:f64)->List<List<f64>> {
    return parameters.map(fn(u)=>world(frame,logSample(seamParameter(u,closed),a0,a1,a2,a3,a4)));
}
pub fn ellipseSample(web_local_0:f64,web_local_1:List<f64>,web_local_2:f64,web_local_3:f64)->List<f64> {
let web_local_4:f64=number.add(number.multiply(f64_from_bits(4618760256179416344),web_local_0),web_local_3);
return [number.multiply(vectors.atNumber(web_local_1,0),choose((numeric.abs(numeric.cos(web_local_4))<f64_from_bits(4397347889687374747)),f64_from_bits(0),number.multiply(numeric.sign(numeric.cos(web_local_4)),numeric.pow(numeric.abs(numeric.cos(web_local_4)),number.divide(f64_from_bits(4611686018427387904),web_local_2))))),number.multiply(vectors.atNumber(web_local_1,1),choose((numeric.abs(numeric.sin(web_local_4))<f64_from_bits(4397347889687374747)),f64_from_bits(0),number.multiply(numeric.sign(numeric.sin(web_local_4)),numeric.pow(numeric.abs(numeric.sin(web_local_4)),number.divide(f64_from_bits(4611686018427387904),web_local_2))))),f64_from_bits(0)];
}
pub fn ellipseSampleBatch(frame:Basis,parameters:List<f64>,closed:Bool,a0:List<f64>,a1:f64,a2:f64)->List<List<f64>> {
    return parameters.map(fn(u)=>world(frame,ellipseSample(seamParameter(u,closed),a0,a1,a2)));
}
pub fn flowerSample(web_local_0:f64,web_local_1:f64,web_local_2:f64,web_local_3:f64,web_local_4:f64,web_local_5:f64)->List<f64> {
let web_local_6:f64=number.multiply(web_local_0,f64_from_bits(4618760256179416344));
let web_local_7:f64=number.multiply(web_local_1,number.add(f64_from_bits(4607182418800017408),number.multiply(web_local_2,numeric.cos(number.add(number.multiply(web_local_3,web_local_6),web_local_4)))));
return [number.multiply(web_local_7,numeric.cos(web_local_6)),number.multiply(web_local_7,numeric.sin(web_local_6)),number.multiply(web_local_5,numeric.sin(number.add(number.multiply(web_local_3,web_local_6),web_local_4)))];
}
pub fn flowerSampleBatch(frame:Basis,parameters:List<f64>,closed:Bool,a0:f64,a1:f64,a2:f64,a3:f64,a4:f64)->List<List<f64>> {
    return parameters.map(fn(u)=>world(frame,flowerSample(seamParameter(u,closed),a0,a1,a2,a3,a4)));
}
pub fn worldSample(web_local_0:List<f64>,web_local_1:f64,web_local_2:List<f64>,web_local_3:List<f64>,web_local_4:List<f64>,web_local_5:List<f64>)->List<f64> {
return [number.add(vectors.atNumber(web_local_0,0),number.multiply(web_local_1,number.add(number.add(number.multiply(vectors.atNumber(web_local_2,0),vectors.atNumber(web_local_5,0)),number.multiply(vectors.atNumber(web_local_3,0),vectors.atNumber(web_local_5,1))),number.multiply(vectors.atNumber(web_local_4,0),vectors.atNumber(web_local_5,2))))),number.add(vectors.atNumber(web_local_0,1),number.multiply(web_local_1,number.add(number.add(number.multiply(vectors.atNumber(web_local_2,1),vectors.atNumber(web_local_5,0)),number.multiply(vectors.atNumber(web_local_3,1),vectors.atNumber(web_local_5,1))),number.multiply(vectors.atNumber(web_local_4,1),vectors.atNumber(web_local_5,2))))),number.add(vectors.atNumber(web_local_0,2),number.multiply(web_local_1,number.add(number.add(number.multiply(vectors.atNumber(web_local_2,2),vectors.atNumber(web_local_5,0)),number.multiply(vectors.atNumber(web_local_3,2),vectors.atNumber(web_local_5,1))),number.multiply(vectors.atNumber(web_local_4,2),vectors.atNumber(web_local_5,2)))))];
}
pub fn cuspEnd(web_local_0:f64,web_local_1:f64,web_local_2:f64,web_local_3:f64)->f64 {
return numeric.min(number.subtract(web_local_0,web_local_1),numeric.max(number.add(web_local_2,f64_from_bits(4607182418800017408)),number.round(number.multiply(web_local_3,web_local_0))));
}
pub fn sampleBetween(web_local_0:f64,web_local_1:f64,web_local_2:f64,web_local_3:f64)->f64 {
return number.add(web_local_0,number.divide(number.multiply(number.subtract(web_local_1,web_local_0),web_local_2),web_local_3));
}
pub fn quadrature(web_local_0:f64,web_local_1:f64,web_local_2:f64,web_local_3:f64,web_local_4:f64,web_local_5:f64,web_local_6:f64,web_local_7:f64,web_local_8:f64)->List<f64> {
let web_local_9:f64=number.add(web_local_0,number.multiply(web_local_2,web_local_1));
let web_local_10:f64=number.add(number.add(web_local_4,number.multiply(web_local_5,web_local_9)),number.multiply(number.multiply(number.multiply(f64_from_bits(4602678819172646912),web_local_6),web_local_9),web_local_9));
return [number.add(web_local_7,number.multiply(number.multiply(web_local_3,web_local_1),numeric.cos(web_local_10))),number.add(web_local_8,number.multiply(number.multiply(web_local_3,web_local_1),numeric.sin(web_local_10)))];
}
fn nodes()->List<f64> {return [0f64,-0.5384693101056831f64,0.5384693101056831f64,-0.906179845938664f64,0.906179845938664f64];}
fn weights()->List<f64> {return [0.5688888888888889f64,0.4786286704993665f64,0.4786286704993665f64,0.2369268850561891f64,0.2369268850561891f64];}
pub fn peakSample(web_local_0:List<f64>,web_local_1:List<f64>,web_local_2:Bool,web_local_3:f64)->List<f64> {
let web_local_4:f64=number.subtract(vectors.atNumber(web_local_1,0),vectors.atNumber(web_local_0,0));
let web_local_5:f64=number.subtract(vectors.atNumber(web_local_1,1),vectors.atNumber(web_local_0,1));
let web_local_6:f64=choose(web_local_2,number.multiply(f64_from_bits(4602678819172646912),web_local_3),number.divide(sqrt(f64_from_bits(4613937818241073152)),f64_from_bits(4618441417868443648)));
let web_local_7:List<f64>=[number.subtract(number.divide(number.add(vectors.atNumber(web_local_0,0),vectors.atNumber(web_local_1,0)),f64_from_bits(4611686018427387904)),number.multiply(web_local_5,web_local_6)),number.add(number.divide(number.add(vectors.atNumber(web_local_0,1),vectors.atNumber(web_local_1,1)),f64_from_bits(4611686018427387904)),number.multiply(web_local_4,web_local_6)),f64_from_bits(0)];
return web_local_7;
}
pub fn gridSample(web_local_0:List<f64>,web_local_1:f64)->List<f64> {
return [number.subtract(number.divide(vectors.atNumber(web_local_0,0),number.subtract(web_local_1,f64_from_bits(4607182418800017408))),f64_from_bits(4602678819172646912)),number.subtract(number.divide(vectors.atNumber(web_local_0,1),number.subtract(web_local_1,f64_from_bits(4607182418800017408))),f64_from_bits(4602678819172646912)),f64_from_bits(0)];
}
pub fn hermiteSample(web_local_0:f64,web_local_1:List<f64>,web_local_2:List<f64>,web_local_3:List<f64>,web_local_4:List<f64>)->List<f64> {
let web_local_5:f64=number.multiply(web_local_0,web_local_0);
let web_local_6:f64=number.multiply(web_local_5,web_local_0);
return [number.add(number.add(number.add(number.multiply(number.add(number.subtract(number.multiply(f64_from_bits(4611686018427387904),web_local_6),number.multiply(f64_from_bits(4613937818241073152),web_local_5)),f64_from_bits(4607182418800017408)),vectors.atNumber(web_local_1,0)),number.multiply(number.add(number.subtract(web_local_6,number.multiply(f64_from_bits(4611686018427387904),web_local_5)),web_local_0),vectors.atNumber(web_local_3,0))),number.multiply(number.add(number.multiply(number.negate(f64_from_bits(4611686018427387904)),web_local_6),number.multiply(f64_from_bits(4613937818241073152),web_local_5)),vectors.atNumber(web_local_2,0))),number.multiply(number.subtract(web_local_6,web_local_5),vectors.atNumber(web_local_4,0))),number.add(number.add(number.add(number.multiply(number.add(number.subtract(number.multiply(f64_from_bits(4611686018427387904),web_local_6),number.multiply(f64_from_bits(4613937818241073152),web_local_5)),f64_from_bits(4607182418800017408)),vectors.atNumber(web_local_1,1)),number.multiply(number.add(number.subtract(web_local_6,number.multiply(f64_from_bits(4611686018427387904),web_local_5)),web_local_0),vectors.atNumber(web_local_3,1))),number.multiply(number.add(number.multiply(number.negate(f64_from_bits(4611686018427387904)),web_local_6),number.multiply(f64_from_bits(4613937818241073152),web_local_5)),vectors.atNumber(web_local_2,1))),number.multiply(number.subtract(web_local_6,web_local_5),vectors.atNumber(web_local_4,1))),number.add(number.add(number.add(number.multiply(number.add(number.subtract(number.multiply(f64_from_bits(4611686018427387904),web_local_6),number.multiply(f64_from_bits(4613937818241073152),web_local_5)),f64_from_bits(4607182418800017408)),vectors.atNumber(web_local_1,2)),number.multiply(number.add(number.subtract(web_local_6,number.multiply(f64_from_bits(4611686018427387904),web_local_5)),web_local_0),vectors.atNumber(web_local_3,2))),number.multiply(number.add(number.multiply(number.negate(f64_from_bits(4611686018427387904)),web_local_6),number.multiply(f64_from_bits(4613937818241073152),web_local_5)),vectors.atNumber(web_local_2,2))),number.multiply(number.subtract(web_local_6,web_local_5),vectors.atNumber(web_local_4,2)))];
}
pub fn strokeCount(web_local_0:List<f64>,web_local_1:List<f64>,web_local_2:f64,web_local_3:f64)->f64 {
return numeric.max(f64_from_bits(4607182418800017408),ceil(number.divide(number.multiply(numeric.hypot_all([number.subtract(vectors.atNumber(web_local_0,0),vectors.atNumber(web_local_1,0)),number.subtract(vectors.atNumber(web_local_0,1),vectors.atNumber(web_local_1,1))]),web_local_2),web_local_3)));
}
pub fn strokeSample(web_local_0:List<f64>,web_local_1:List<f64>,web_local_2:f64)->List<f64> {
return [number.add(vectors.atNumber(web_local_0,0),number.multiply(number.subtract(vectors.atNumber(web_local_1,0),vectors.atNumber(web_local_0,0)),web_local_2)),number.add(vectors.atNumber(web_local_0,1),number.multiply(number.subtract(vectors.atNumber(web_local_1,1),vectors.atNumber(web_local_0,1)),web_local_2))];
}
