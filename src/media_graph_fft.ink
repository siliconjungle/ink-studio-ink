module Studio.MediaGraphFFT;
import "portmedia_core.ink" as kernel;

// The graph repeatedly scans overlapping windows with the same bit-reversal,
// twiddles and weights. Use indexed scratch for the butterfly loop so each
// read has constant cost in the portable VM even for long transforms.
fn scratch(values:List<f64>)->Buffer<f64> {
    var out:Buffer<f64>=Buffer.empty();
    for value in values {out=out.push(value);}
    return out;
}
fn rotate(z:kernel.Signal,a:u32,b:u32,c:f64,s:f64)->kernel.Signal {
    let x=z.re.at_or(b,0f64);
    let y=z.im.at_or(b,0f64);
    let real=x*c-y*s;
    let imag=x*s+y*c;
    let ar=z.re.at_or(a,0f64);
    let ai=z.im.at_or(a,0f64);
    return kernel.Signal{re:z.re.set(b,ar-real).set(a,ar+real),im:z.im.set(b,ai-imag).set(a,ai+imag)};
}
fn run(p:kernel.Plan,input:kernel.Signal)->kernel.Signal {
    let cos=scratch(p.cosine);
    let sin=scratch(p.sine);
    let half=wrapping_shr(p.n,1);
    let indices=kernel.indices(half);
    var z:kernel.Signal=input;
    var width:u32=1;
    var spacing:u32=half;
    while width<p.n limit 16 {
        for i in indices {
            let j=word_and(i,width-1);
            let a=i+i-j;
            let index=j*spacing;
            z=rotate(z,a,a+width,cos.at_or(index,0f64),sin.at_or(index,0f64));
        }
        width=width*2;
        spacing=wrapping_shr(spacing,1);
    }
    return z;
}
fn reorder(data:List<f64>,p:kernel.Plan,window:Bool)->Buffer<f64> {
    var out:Buffer<f64>=buffer_fill(p.n,0f64);
    let values=scratch(data);
    let weights=scratch(p.weights);
    var i:u32=0;
    for at in p.reverse {
        let value=values.at_or(i,0f64);
        out=out.set(at,if window {value*weights.at_or(i,0f64)} else {value});
        i=i+1;
    }
    return out;
}
pub fn transform(p:kernel.Plan,re:List<f64>,im:List<f64>,window:Bool)->kernel.Signal {
    let real=reorder(re,p,window);
    let imag=if length(im)==0 {buffer_fill(p.n,0f64)} else {reorder(im,p,false)};
    return run(p,kernel.Signal{re:real,im:imag});
}
pub fn spectrum(data:List<f64>,p:kernel.Plan,flux:Bool)->List<f64> {
    let result=transform(p,data,[],true);
    return kernel.magnitudes(result,wrapping_shr(p.n,1),p.total,flux);
}
