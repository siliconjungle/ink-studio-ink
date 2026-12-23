module StudioArtStability;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "portcolor_artraised.ink" as k;

pub fn valid_pattern(name:String,spacing:f64,point:List<f64>)->Bool {
    let valid=name=="object"||name=="world"||name=="screen"||name=="view";
    return valid&&spacing>0f64&&is_finite(spacing)&&length(point)==3&&foldl(point,true,fn(x)=>fn(ok)=>ok&&is_finite(x));
}
pub fn anchors(names:List<String>)->List<String> {
    var result:Buffer<String>=Buffer.empty();
    var world:Bool=false;var object:Bool=false;var view:Bool=false;
    for key in names {
        if key=="world"&&!world {result=result.push(key);world=true;}
        if key=="object"&&!object {result=result.push(key);object=true;}
        if key=="view"&&!view {result=result.push(key);view=true;}
    }
    return result.freeze();
}
pub fn snap(x:f64,y:f64,z:f64,a:f64,b:f64,c:f64,offset:f64,scale:f64)->f64 {
    let position=x*a+y*b+z*c+offset;
    return offset+(n.round(position*scale)/scale-position);
}
pub fn camera(x:f64,y:f64,z:f64)->List<f64> {
    let unit=3.141592653589793f64/4f64;
    let pitch=n.round(m.atan2(y,m.hypot(x,z))/unit);
    if m.abs(pitch)==2f64 {return [m.sign(pitch)];}
    let yaw=k.modulo(n.round(m.atan2(x,z)/unit),8f64)*unit;
    return [m.sin(yaw),m.cos(yaw),m.sin(pitch*unit),m.cos(pitch*unit)];
}
pub fn project(basis:List<f64>,x:f64,y:f64,z:f64)->List<f64> {
    let sy=basis.at_or(0,0f64);
    if length(basis)==1 {return [x,sy*z,0f64];}
    let cy=basis.at_or(1,0f64);
    return [cy*x-sy*z,basis.at_or(2,0f64)*(sy*x+cy*z)-basis.at_or(3,0f64)*y,0f64];
}
// Host names are either strings or safe integer IDs. Empty string denotes an omitted selector.
pub fn matching(objects:List<String>,materials:List<String>,object:String,material:String)->u32 {
    var i:u32=0;var selected:u32=0;
    for key in objects {
        let other=materials.at_or(i,"");
        i=i+1;
        if (key==""||key==object)&&(other==""||other==material) {selected=i;}
    }
    return selected;
}
pub fn point(space:String,rest:Bool,view:Bool)->u32 {
    if space=="object" {return if rest {1} else {2};}
    return if space=="world"||(space=="view"&&view) {3} else {0};
}
pub fn relative(x:f64,y:f64,z:f64,a:f64,b:f64,c:f64)->List<f64> {return [x-a,y-b,z-c];}
pub fn screen(x:f64,y:f64,scale:f64)->List<f64> {return [x/scale,y/scale];}
pub fn coords(x:f64,y:f64,scale:f64,spacing:f64,a:f64,b:f64,c:f64,view:Bool)->List<f64> {
    let span=spacing*scale;
    let i=floor(a/span+1e-5f64);let j=floor(b/span+1e-5f64);let k0=floor(c/span+1e-5f64);
    if !is_finite(i)||!is_finite(j)||(!view&&!is_finite(k0)) {return screen(x,y,scale);}
    if view {return [i,j];}
    return [i+3f64*j+2f64*k0,2f64*i+j+3f64*k0];
}
pub fn offsets(p:f64)->List<f64> {return [p*3f64,p*3f64+3f64];}
pub fn protected_pixel(object:f64,material:f64,locked_object:Bool,locked_material:Bool)->Bool {
    return (object>0f64&&locked_object)||(material>0f64&&locked_material);
}
pub fn addresses(x:f64,y:f64,w:f64,h:f64,sw:f64)->List<f64> {
    let p=y*w+x;let s=(y*sw+x)*2f64;let reverse=(h-1f64-y)*w+x;
    return [p,s,s+1f64,s+sw,s+sw+1f64,p*3f64,reverse,reverse*3f64];
}
pub fn coverage(a:f64,b:f64,c:f64,d:f64)->f64 {return (a+b+c+d)*0.25f64;}
pub fn detail(locked:Bool,r:f64,g:f64,b:f64)->Bool {return locked||m.max(r,m.max(g,b))>0.12f64;}
pub fn resolve_mode(clusters:Bool,threshold:f64,amount:f64,detail:Bool,local:Bool,
                    left:f64,right:f64,top:f64,bottom:f64)->u32 {
    if local&&(detail||amount>=threshold) {return 3;}
    let adjacent=left>=threshold||right>=threshold||top>=threshold||bottom>=threshold;
    let adjustment=if adjacent {-0.12f64} else {0.10f64};
    let cutoff=if clusters&&amount>0f64&&amount<1f64 {threshold+adjustment} else {threshold};
    if detail {return 1;}
    if !(amount>=cutoff) {return 0;}
    return if amount<0.98f64 {2} else {1};
}
pub fn bias(rank:f64,dither:f64)->f64 {return (rank-0.5f64)*dither;}
pub fn sample_offset(j:f64,sw:f64,sh:f64)->f64 {
    return (sw*(sh-1f64-floor(j/sw))+n.remainder(j,sw))*3f64;
}
pub fn foreground(value:f64,bg:f64,weight:f64,bias:f64,alpha:Bool)->f64 {
    let x=value/255f64;
    let a=if n.truthy(weight) {weight} else {1f64};
    let f=if alpha {x} else {(x-bg*(1f64-a))/a};
    return m.max(0f64,m.min(1f64,f+bias));
}
pub fn shade(r:f64,g:f64,b:f64,bias:f64)->List<f64> {
    return [r/255f64+bias,g/255f64+bias,b/255f64+bias];
}
fn votes(keys:List<u32>,weights:List<f64>,id:u32)->f64 {
    var total:f64=0f64;var i:u32=0;
    for key in keys {
        if key==id {total=(if n.truthy(total) {total} else {0f64})+weights.at_or(i,0f64);}
        i=i+1;
    }
    return total;
}
pub fn winner(keys:List<u32>,weights:List<f64>,native:u32)->u32 {
    var chosen:u32=native;let initial=votes(keys,weights,native);
    var best:f64=if n.truthy(initial) {initial} else {0f64};
    for key in keys {
        let total=votes(keys,weights,key);
        if total>best {chosen=key;best=total;}
    }
    return chosen;
}
pub fn bytes(r:f64,g:f64,b:f64)->List<f64> {return [n.round(r*255f64),n.round(g*255f64),n.round(b*255f64)];}
pub fn unpack(color:u32)->List<u32> {return [wrapping_shr(color,16),wrapping_shr(color,8)&255,color&255];}

pub fn surface(has_depth:Bool,finite_depth:Bool,has_splat:Bool)->Bool {
    return if has_depth {finite_depth} else {has_splat};
}
pub fn buffer_source(dither:String,has_rest:Bool)->u32 {
    if dither=="screen" {return 0;}
    if dither=="object" {return if has_rest {1} else {2};}
    return 3;
}
pub fn eligible(weight:f64)->Bool {return !(weight<0.06f64);}

record Lookup {sample:Bool,offset:f64,weight:f64,allow:Bool,}
pub fn lookups(mode:u32,positions:List<f64>,weights:List<f64>,sw:f64,sh:f64,locked:Bool)->List<Lookup> {
    var calls:Buffer<Lookup>=Buffer.empty();
    if mode==2 {
        var i:u32=0;
        for pos in positions {
            let weight=weights.at_or(i,0f64);
            if eligible(weight) {
                calls=calls.push(Lookup{sample:true,offset:sample_offset(pos,sw,sh),weight:weight,allow:true});
            }
            i=i+1;
        }
    }
    if mode==1||mode==2 {
        calls=calls.push(Lookup{sample:false,offset:0f64,weight:0f64,allow:!locked});
    }
    return calls.freeze();
}

record Decision {chosen:u32,source:u32,method:String,ordered:Bool,offset:u32,}
pub fn decision(mode:u32,keys:List<u32>,weights:List<f64>,native:u32,tone:Bool,dither:Bool)->Decision {
    let chosen=winner(keys,weights,native);
    // Repeated votes retain the last shade and dither trace for the winning key.
    var source:u32=0;
    var i:u32=0;
    for key in keys {
        i=i+1;
        if key==chosen&&chosen!=native {source=i;}
    }
    let method=if mode==0 {"coverage-background"} else {if source>0 {"coverage-vote"} else {""}};
    return Decision{chosen:chosen,source:source,method:method,ordered:mode!=0&&!tone&&dither,offset:chosen*3};
}
