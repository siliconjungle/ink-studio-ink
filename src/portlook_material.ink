module StudioMaterials;
import "js_math.ink" as m;
import "js_number.ink" as js;

record Field {key:String,option:String,value:f64,tag:u32,}
fn field(key:String,n:f64)->Field {return Field{key:key,option:key,value:n,tag:0};}
fn special(key:String,option:String,tag:u32)->Field {return Field{key:key,option:option,value:0f64,tag:tag};}
// The adapter preserves the identity of arbitrary ramp, core and comb objects.
// Tags distinguish a numeric default from null, false, true and undefined.
pub fn recipe(name:String)->List<Field> {
    if name=="glass" {return [field("a",0.1f64),special("glass","",3)];}
    if name=="fur" {
        return [field("len",0.3f64),special("comb","comb",1),field("lay",0.5f64),field("droop",0.35f64),
            field("clump",0.6f64),field("n",2f64),field("w",0f64),special("rim","rim",1),special("still","still",2)];
    }
    let jelly=name=="jelly";
    let depth=field("depth",if jelly {1.2f64} else {0.6f64});
    let k=field("k",if jelly {0.5f64} else {0.6f64});
    let glow=special("ramp","glow",1);
    let at=field("at",0.22f64);
    let core=special("core","core",1);
    let gloss=special("gloss","gloss",4);
    return if jelly {[field("a",3f64),depth,k,glow,at,core,gloss]} else {[depth,k,glow,at,core,gloss]};
}
record Paint {remaining:f64,weight:f64,rank:f64,background:f64,hit:Bool,}
pub fn paint(remaining:f64,coverage:f64,rank:f64,background:f64,erase:Bool)->Paint {
    let w=remaining*coverage;
    return Paint{remaining:remaining-w,weight:w,rank:rank-w,background:if erase {background+w} else {background},hit:rank<w};
}
pub fn background(s:Paint)->f64 {return s.background+s.remaining;}
record Mask {kind:u32,width:u32,height:u32,y:u32,min:List<f64>,max:List<f64>,feather:f64,}
record Layer {mask:Mask,relief:f64,pigment:List<f64>,roughness:f64,sheen:f64,}
record Plan {layers:List<Layer>,width:u32,bitmap:List<u32>,}
record State {amounts:List<f64>,active:Bool,relief:Bool,}
record Material {color:List<f64>,roughness:f64,sheen:f64,height:f64,}
fn clamp(x:f64)->f64 {return m.max(0f64,m.min(1f64,x));}
fn mix(a:f64,b:f64,t:f64)->f64 {return a+(b-a)*t;}
pub fn resolve(raw:List<f64>,relief:List<f64>)->State {
    let amounts=raw.map(fn(n)=>clamp(n));
    var active:Bool=false;
    var raised:Bool=false;
    var i:u32=0;
    for v in amounts {
        active=active || v>0f64;
        raised=raised || (v>0f64 && relief.at_or(i,0f64)!=0f64);
        i=i+1;
    }
    return State{amounts:amounts,active:active,relief:raised};
}
pub fn rgb(c:u32)->List<f64> {
    return [f64_from_u32(wrapping_shr(c,16))/255f64,f64_from_u32(wrapping_shr(c,8) & 255)/255f64,f64_from_u32(c & 255)/255f64];
}
pub fn offsets(width:u32,rows:u32,y:u32)->List<u32> {
    return buffer_fill(rows,0).freeze().map_indexed(fn(i)=>fn(v)=>(y+i)*width);
}
fn texel(p:Plan,row:u32,x:u32)->f64 {return f64_from_u32(p.bitmap.at_or(row*p.width+x,0));}
fn sample(p:Plan,mask:Mask,uv:List<f64>)->f64 {
    let u=uv.at_or(0,0f64);
    let v=uv.at_or(1,0f64);
    if u<0f64 || u>1f64 || v<0f64 || v>1f64 {return 0f64;}
    let x=u*f64_from_u32(mask.width-1);
    let y=v*f64_from_u32(mask.height-1);
    let i=js.uint32(floor(x));
    let j=js.uint32(floor(y));
    let a=mask.y+j;
    let b=if j+1<mask.height {a+1} else {a};
    let c=if i+1<mask.width {i+1} else {i};
    let t=x-floor(x);
    return mix(mix(texel(p,a,i),texel(p,a,c),t),mix(texel(p,b,i),texel(p,b,c),t),y-floor(y))/255f64;
}
fn weight(plan:Plan,mask:Mask,uv:List<f64>,rest:List<f64>)->f64 {
    if mask.kind==0 {return 1f64;}
    if mask.kind==3 {return sample(plan,mask,uv);}
    let p=if mask.kind==1 {uv} else {rest};
    var d:f64=1f64/0f64;
    var i:u32=0;
    for x in p {
        d=m.min(d,m.min(x-mask.min.at_or(i,0f64),mask.max.at_or(i,0f64)-x));
        i=i+1;
    }
    if d<=0f64 {return 0f64;}
    if mask.feather==0f64 {return 1f64;}
    let t=clamp(d/mask.feather);
    return t*t*(3f64-2f64*t);
}
pub fn weights(plan:Plan,amounts:List<f64>,uv:List<f64>,rest:List<f64>)->List<f64> {
    return plan.layers.map_indexed(fn(i)=>fn(l)=>amounts.at_or(i,0f64)*weight(plan,l.mask,uv,rest));
}
pub fn needsColor(layers:List<Layer>,weights:List<f64>)->Bool {
    var i:u32=0;
    var needed:Bool=false;
    for l in layers {
        needed=needed || (length(l.pigment)>0 && weights.at_or(i,0f64)>0f64);
        i=i+1;
    }
    return needed;
}
fn blend(s:Material,l:Layer,w:f64)->Material {
    if w==0f64 {return s;}
    let c=if length(l.pigment)>0 {s.color.map_indexed(fn(i)=>fn(x)=>mix(x,l.pigment.at_or(i,0f64),w))} else {s.color};
    let rough=if l.roughness<0f64 {s.roughness} else {mix(s.roughness,l.roughness,w)};
    let sheen=if l.sheen<0f64 {s.sheen} else {mix(s.sheen,l.sheen,w)};
    return Material{color:c,roughness:rough,sheen:sheen,height:s.height+l.relief*w};
}
pub fn apply(layers:List<Layer>,weights:List<f64>,base:Material)->Material {
    var out:Material=base;
    var i:u32=0;
    for l in layers {
        out=blend(out,l,weights.at_or(i,0f64));
        i=i+1;
    }
    return out;
}
fn shift(p:List<f64>,d:List<f64>,s:f64)->List<f64> {
    return p.map_indexed(fn(i)=>fn(x)=>x+s*d.at_or(i,0f64)*0.25f64);
}
fn height(plan:Plan,amounts:List<f64>,uv:List<f64>,rest:List<f64>)->f64 {
    var h:f64=0f64;
    var i:u32=0;
    for l in plan.layers {
        h=h+l.relief*amounts.at_or(i,0f64)*weight(plan,l.mask,uv,rest);
        i=i+1;
    }
    return h;
}
pub fn slope(plan:Plan,amounts:List<f64>,uv:List<f64>,rest:List<f64>,du:List<f64>,dr:List<f64>)->f64 {
    let a=height(plan,amounts,shift(uv,du,-1f64),shift(rest,dr,-1f64));
    let b=height(plan,amounts,shift(uv,du,1f64),shift(rest,dr,1f64));
    return (b-a)*2f64;
}

record Binding {i:u32,authored:Bool,mapped:Bool,}
pub fn bindings(values:List<Bool>,maps:List<Bool>)->List<Binding> {
    return values.map_indexed(fn(i)=>fn(v)=>Binding{i:i,authored:v,mapped:maps.at_or(i,false)});
}
pub fn mapRange(data:List<f64>,channels:u32,full:f64,min:f64,max:f64,alpha:Bool)->Bool {
    var ok:Bool=true;
    var i:u32=0;
    for value in data {
        let lane=rem_or(i,channels,0);
        if lane<3 {
            let a=data.at_or(i-lane+3,1f64);
            let divisor=if alpha {if a==0f64 {1f64} else {a}} else {full};
            let v=value/divisor;
            ok=ok && v>=min && v<=max;
        }
        i=i+1;
    }
    return ok;
}
pub fn inputRange(values:List<f64>,min:f64,max:f64,direction:Bool)->Bool {
    var ok:Bool=true;
    var nonzero:Bool=false;
    for v in values {
        ok=ok && v>=min && v<=max;
        nonzero=nonzero || v!=0f64;
    }
    return ok && (!direction || nonzero);
}
