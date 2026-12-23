module StudioSplatsCodec;
import "js_math.ink" as math;
import "js_number.ink" as number;

pub fn maxEncodedBytes(count:f64)->f64 {
    return 8f64+16f64*(4f64*count-floor(-count/2048f64));
}

fn wrap(value:f64)->f64 { return value-65536f64*floor(value/65536f64); }
fn abs(x:f64)->f64 { return if x<0f64 { -x } else { x }; }
fn zigzag(q:f64,previous:f64)->f64 {
    let delta=wrap(q-previous+32768f64)-32768f64;
    return if delta<0f64 { -2f64*delta-1f64 } else { 2f64*delta };
}
fn positionFits(x:f64,decoded:f64,tolerance:f64)->Bool {
    return f64_bits(x)!=9223372036854775808 && abs(math.fround(decoded)-x)<=tolerance;
}

// Empty means the entire column must be stored exactly.
pub fn quantize(values:List<f64>,lo:f64,hi:f64,tolerance:f64)->List<f64> {
    let step=(hi-lo)/65535f64;
    if step<=0f64 || step*0.5f64>tolerance { return []; }
    var codes:Buffer<f64>=Buffer.empty();
    var previous:f64=0f64;
    var valid:Bool=true;
    for x in values {
        let q=number.round((x-lo)/step);
        if !positionFits(x,lo+q*step,tolerance) { valid=false; }
        codes=codes.push(zigzag(q,previous));
        previous=q;
    }
    let result=codes.freeze();
    return if valid { result } else { [] };
}

pub fn positions(codes:List<f64>,lo:f64,hi:f64)->List<f64> {
    let step=(hi-lo)/65535f64;
    var values:Buffer<f64>=Buffer.empty();
    var q:f64=0f64;
    for code in codes {
        let half=floor(code/2f64);
        let delta=if code==2f64*half { half } else { -half-1f64 };
        q=wrap(q+delta);
        values=values.push(lo+q*step);
    }
    return values.freeze();
}

record Direction { x:f64,y:f64,z:f64, }
fn sign(x:f64)->f64 { return if x<0f64 { -1f64 } else { 1f64 }; }
fn direction(u:f64,v:f64)->Direction {
    let a=u*(2f64/2047f64)-1f64;
    let b=v*(2f64/2047f64)-1f64;
    let z=1f64-abs(a)-abs(b);
    let x=if z<0f64 { (1f64-abs(b))*sign(a) } else { a };
    let y=if z<0f64 { (1f64-abs(a))*sign(b) } else { b };
    let k=1f64/sqrt(x*x+y*y+z*z);
    return Direction{x:x*k,y:y*k,z:z*k};
}
fn variance(code:f64)->f64 {
    let whole=floor(code/512f64);
    return math.pow(2f64,whole-64f64)*math.pow(2f64,code/512f64-whole);
}
record Cov { a:f64,b:f64,c:f64,d:f64,e:f64,f:f64, }
fn expand(n:Direction,across:f64,along:f64)->Cov {
    let t=along-across;
    return Cov{
        a:math.fround(across+t*n.x*n.x),b:math.fround(t*n.x*n.y),
        c:math.fround(t*n.x*n.z),d:math.fround(across+t*n.y*n.y),
        e:math.fround(t*n.y*n.z),f:math.fround(across+t*n.z*n.z)
    };
}
pub fn covariance(u:f64,v:f64,lp:f64,la:f64)->List<f64> {
    let m=expand(direction(u,v),variance(lp),variance(la));
    return [m.a,m.b,m.c,m.d,m.e,m.f];
}
fn norm2(a:f64,b:f64,c:f64,d:f64,e:f64,f:f64)->f64 {
    return a*a+d*d+f*f+2f64*(b*b+c*c+e*e);
}
fn column(x:f64,b:f64,c:f64,y:f64,e:f64,z:f64)->Direction {
    if abs(y)>abs(x) && abs(y)>=abs(z) { return Direction{x:b,y:y,z:e}; }
    if abs(z)>abs(x) { return Direction{x:c,y:e,z:z}; }
    return Direction{x:x,y:b,z:c};
}

fn centeredSign(m:Cov,mean:f64)->f64 {
    let aa=m.a-mean;
    let dd=m.d-mean;
    let ff=m.f-mean;
    let p=aa*(dd*ff-m.e*m.e);
    let q=m.b*(m.b*ff-m.c*m.e);
    let r=m.c*(m.b*m.e-m.c*dd);
    return sign(p-q+r);
}
fn projectedVariance(m:Cov,n:Direction)->f64 {
    let x=m.a*n.x+m.b*n.y+m.c*n.z;
    let y=m.b*n.x+m.d*n.y+m.e*n.z;
    let z=m.c*n.x+m.e*n.y+m.f*n.z;
    return n.x*x+n.y*y+n.z*z;
}
fn accepted(m:Cov,n:Direction,lp:f64,la:f64,limit:f64)->Bool {
    let along=variance(la);
    let t=expand(n,variance(lp),along);
    let err=norm2(t.a-m.a,t.b-m.b,t.c-m.c,t.d-m.d,t.e-m.e,t.f-m.f);
    if !(err<=limit) { return false; }
    let projected=projectedVariance(m,n);
    let smaller=if along<projected { along } else { projected };
    return !(abs(along-projected)>smaller*0.01f64);
}
fn coordinate(value:f64)->f64 {
    return number.round((value*0.5f64+0.5f64)*2047f64);
}
fn packAxis(m:Cov,col:Direction,lp:f64,la:f64,limit:f64)->List<f64> {
    let sum=abs(col.x)+abs(col.y)+abs(col.z);
    let scale=if sum==0f64 { 1f64 } else { sum };
    let flip=sign(col.z/scale);
    let u=coordinate(flip*(col.x/scale));
    let v=coordinate(flip*(col.y/scale));
    if !accepted(m,direction(u,v),lp,la,limit) { return []; }
    return [u+2048f64*v,lp,la];
}
fn logCode(value:f64)->f64 {
    return number.round((math.log2(value)+64f64)*512f64);
}
fn fit(m:Cov,plane:f64,axis:f64,limit:f64)->List<f64> {
    if !(plane>0f64 && axis>0f64) { return []; }
    let lp=logCode(plane);
    let la=logCode(axis);
    if !(lp>=0f64 && lp<=65535f64 && la>=0f64 && la<=65535f64) { return []; }
    let col=column(m.a-plane,m.b,m.c,m.d-plane,m.e,m.f-plane);
    return packAxis(m,col,lp,la,limit);
}
// Fit an isolated eigenvalue and a repeated eigenvalue, then test the
// reconstructed binary32 tensor before accepting the compact representation.
pub fn axial(a:f64,b:f64,c:f64,d:f64,e:f64,f:f64,tolerance:f64)->List<f64> {
    let m=Cov{a:a,b:b,c:c,d:d,e:e,f:f};
    let trace=a+d+f;
    let mean=trace/3f64;
    let norm=norm2(a,b,c,d,e,f);
    let gap=1.5f64*(norm-trace*mean);
    let spread=centeredSign(m,mean)*sqrt(if gap<0f64 { 0f64 } else { gap });
    return fit(m,mean-spread/3f64,mean+spread*(2f64/3f64),tolerance*tolerance*norm);
}
