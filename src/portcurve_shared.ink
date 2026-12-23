module StudioShapeFields;
import "js_math.ink" as m;
import "js_number.ink" as js;

fn indices(n:u32)->List<u32> {return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(v)=>i);}
fn mix(a:f64,b:f64,t:f64)->f64 {return a+(b-a)*t;}
fn fade(x:f64)->f64 {return x*x*(3f64-2f64*x);}
fn corner(x:f64,y:f64,z:f64)->f64 {
    let v=m.sin(x*127.1f64+y*311.7f64+z*74.7f64+0f64)*43758.5453f64;
    return v-floor(v);
}
fn plane(x:f64,y:f64,z:f64,a:f64,b:f64)->f64 {
    return mix(mix(corner(x,y,z),corner(x+1f64,y,z),a),
        mix(corner(x,y+1f64,z),corner(x+1f64,y+1f64,z),a),b);
}
fn value(x:f64,y:f64,z:f64)->f64 {
    let i=floor(x);
    let j=floor(y);
    let k=floor(z);
    let a=fade(x-i);
    let b=fade(y-j);
    return mix(plane(i,j,k,a,b),plane(i,j,k+1f64,a,b),fade(z-k));
}
// Shape constructors use two or three octaves of value noise.
pub fn texture(scale:f64,octaves:u32,px:f64,py:f64,pz:f64)->f64 {
    var x:f64=px*scale;
    var y:f64=py*scale;
    var z:f64=pz*scale;
    var sum:f64=0f64;
    var total:f64=0f64;
    var amplitude:f64=0.5f64;
    for i in 0..3 {
        if i<octaves {
            sum=sum+value(x,y,z)*amplitude;
            total=total+amplitude;
            amplitude=amplitude*0.5f64;
            x=x*2.03f64;
            y=y*2.03f64;
            z=z*2.03f64;
        }
    }
    return sum/total;
}
pub fn coordinates(lo:f64,hi:f64,h:f64)->List<f64> {
    let n=m.max(2f64,ceil((hi-lo)/h)+1f64);
    return indices(js.uint32(n)).map(fn(i)=>lo+f64_from_u32(i)*h);
}
fn axis(p:f64,lo:f64,h:f64,n:u32)->f64 {
    return m.max(0f64,m.min(f64_from_u32(n)-1.001f64,(p-lo)/h));
}
record GridLookup {offsets:List<u32>,u:f64,v:f64,w:f64,}
pub fn locate(lo:List<f64>,h:f64,nx:u32,ny:u32,nz:u32,x:f64,y:f64,z:f64)->GridLookup {
    let a=axis(x,lo.at_or(0,0f64),h,nx);
    let b=axis(y,lo.at_or(1,0f64),h,ny);
    let c=axis(z,lo.at_or(2,0f64),h,nz);
    let i=js.uint32(a)+nx*(js.uint32(b)+ny*js.uint32(c));
    let j=i+nx*ny;
    return GridLookup{offsets:[i,i+1,i+nx,i+nx+1,j,j+1,j+nx,j+nx+1],u:a-floor(a),v:b-floor(b),w:c-floor(c)};
}
fn row(values:List<f64>,i:u32,t:f64)->f64 {
    return mix(values.at_or(i,0f64),values.at_or(i+1,0f64),t);
}
pub fn interpolate(values:List<f64>,u:f64,v:f64,w:f64)->f64 {
    return mix(row(values,0,u),row(values,2,u),v)*(1f64-w)+mix(row(values,4,u),row(values,6,u),v)*w;
}
// Parent indices are validated in ascending order before entering this kernel.
pub fn pipe(parents:List<f64>,tip:f64,exponent:f64)->List<f64> {
    let n=length(parents);
    var children:Buffer<Bool>=buffer_fill(n,false);
    for parent in parents {
        if parent>=0f64 {children=children.set(js.uint32(parent),true);}
    }
    var radii:Buffer<f64>=buffer_fill(n,0f64);
    for j in indices(n) {
        let i=n-1-j;
        if !children.at_or(i,false) {radii=radii.set(i,m.fround(tip));}
        let parent=parents.at_or(i,-1f64);
        if parent>=0f64 {
            let p=js.uint32(parent);
            let sum=m.pow(radii.at_or(p,0f64),exponent)+m.pow(radii.at_or(i,0f64),exponent);
            radii=radii.set(p,m.fround(m.pow(sum,1f64/exponent)));
        }
    }
    return radii.freeze();
}
