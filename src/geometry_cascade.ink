module StudioGeometryCascade;
import "js_math.ink" as math;
import "js_number.ink" as number;

// SlateLayout.spill works in horizontal metres. The vertical component
// is a drop, never part of the distance used to reject shallow grades.
record Lip {u:f64,v:f64,drop:f64,}
pub fn lip(dx:f64,dz:f64,drop:f64)->Lip {
    let span=sqrt(dx*dx+dz*dz);
    if drop<2f64 || drop<2f64*span || span<0.001f64 {return Lip{u:0f64,v:0f64,drop:0f64};}
    return Lip{u:f64_div(dx,span),v:f64_div(dz,span),drop:drop};
}
// The ground mesh rounds both signed components before measuring speed.
pub fn speed(u:f64,v:f64,pace:f64)->f64 {
    let x=number.round(u*(256f64*pace));
    let z=number.round(v*(256f64*pace));
    return sqrt(x*x+z*z)*0.00390625f64;
}

// SlateLayout.cascade, from the rolled crest through the optional
// spring toe. A zero scale denotes a free fall, in world metres.
record Node {d:f64,h:f64,a:f64,}
pub fn node(d:f64,h:f64,a:f64)->Node {return Node{d:d,h:h,a:a};}
fn crest()->List<Node> {
    return [node(-0.635f64,-0.092f64,0f64),node(-0.364f64,-0.012f64,0f64),node(-0.229f64,0.027f64,0.008f64),
        node(-0.101f64,0.054f64,0.019f64),node(0.002f64,0.068f64,0.043f64),node(0.129f64,0.072f64,0.105f64),
        node(0.235f64,0.052f64,0.286f64),node(0.333f64,0.011f64,0.533f64),node(0.416f64,-0.059f64,0.85f64),
        node(0.474f64,-0.145f64,1.101f64),node(0.534f64,-0.311f64,1.312f64),node(0.581f64,-0.513f64,1.416f64),
        node(0.615f64,-0.767f64,1.479f64),node(0.639f64,-0.996f64,1.506f64)];
}
pub fn profile(drop:f64,scale:f64)->List<Node> {
    let cave=scale>0f64;
    let h=f64_div(drop,choose(cave,scale,1f64));
    let run=h+choose(cave,-0.35f64,0.19f64)-0.996f64;
    let count=math.max(1f64,ceil(f64_div(run,0.337f64)));
    var out:Buffer<Node>=Buffer.empty();
    var i:u32=0;
    while f64_from_u32(i)<count limit 192 {
        i=i+1;
        let d=0.996f64+f64_div(run*f64_from_u32(i),count);
        out=out.push(node(0.639f64+0.153f64*(1f64-math.exp(-0.411f64*(d-0.996f64))),0f64-d,1.57f64-f64_div(0.064f64,d)));
    }
    let rows=crest().concat(out.freeze());
    if !cave {return rows;}
    return rows.concat([node(0.783f64,0.195f64-h,1.43f64),node(0.836f64,0.103f64-h,1.16f64),
        node(0.924f64,0.072f64-h,0.446f64),node(1.08f64,0.047f64-h,0.144f64),
        node(1.27f64,0.006f64-h,0.09f64),node(1.476f64,-0.179f64-h,0.231f64)]);
}

graphics {
    // SlateEditDraw.splash. The local x axis crosses the lip, y is
    // height above the receiver and z follows the outgoing current.
    record Spray {center:Vec3<f32>,radii:Vec3<f32>,shade:f32,}
    fn spray(index:u32,size:f32,time:f32)->Spray {
        let b=f32(index);
        let mist=b>16.0;
        let f=fract(time*(0.88+0.327*sin(b*3.68))+b*0.676415);
        let pulse=sin(3.14159265*f);
        let side=(fract(b*0.381966)-0.514)*2.602;
        let q=0.801+f*select(0.204,0.49+0.38*cos(4.16*b),mist)+0.076*cos(1.451*b);
        let loft=cos(b*2.25);
        let rise=select(0.018+0.111*pulse,f*(1.0-f)*(0.753+1.638*loft*loft),mist);
        let seed=cos(select(5.0,2.0,mist)*b);
        let radius=select(0.068+0.118*seed*seed,0.009+0.02*seed*seed,mist)*pow(max(0.0,pulse),0.64)*size;
        let r=select(0.0,radius,radius>=0.003);
        let center=Vec3<f32>(side,0.015+rise,q)*size;
        let radii=Vec3<f32>(select(1.68,1.0,mist),select(0.58,1.17+1.92*abs(f-0.5),mist),1.0)*r;
        let shade=select(0.513,0.688,mist)+0.214*pulse;
        return Spray(center,radii,shade);
    }
}
