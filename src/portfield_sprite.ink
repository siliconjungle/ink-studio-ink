module StudioPortfieldSprite;
import "rig.ink" as r;
import "geometry_math.ink" as v;
import "geometry_profile.ink" as g;
import "portfield_generator_math.ink" as base;
import "js_math.ink" as m;
import "js_number.ink" as n;

record Bounds {span:r.Point,center:r.Point,radius:f64,scale:f64,}
pub fn bounds(low:r.Point,high:r.Point,w:f64,h:f64)->Bounds {
    let center=r.scale(r.add(low,high),0.5f64);
    let radius=v.len(r.sub(high,center));
    return Bounds{span:r.sub(high,low),center:center,radius:radius,scale:m.min(w,h)*0.43f64/radius};
}
record Basis {view:r.Point,right:r.Point,up:r.Point,sun:r.Point,}
pub fn basis(a:f64,pitch:f64,roll:f64,light:r.Point)->Basis {
    let yaw=n.remainder(a,6.283185307179586f64);
    let cp=m.cos(pitch);
    let view=r.point(cp*m.sin(yaw),m.sin(pitch),cp*m.cos(yaw));
    let across=r.point(m.cos(yaw),0f64,-m.sin(yaw));
    let vertical=r.cross(view,across);
    let right=r.add(r.scale(across,m.cos(roll)),r.scale(vertical,m.sin(roll)));
    let up=r.sub(r.scale(vertical,m.cos(roll)),r.scale(across,m.sin(roll)));
    return Basis{view:view,right:right,up:up,sun:v.unit(light)};
}
record View {basis:Basis,center:g.UV,pivot:r.Point,radius:f64,scale:f64,epsilon:f64,safety:f64,steps:u32,}
record Ray {origin:r.Point,point:r.Point,limit:f64,distance:f64,remaining:u32,hit:Bool,}
fn ray(c:View,x:f64,y:f64)->Ray {
    let u=(x+0.5f64-c.center.x)/c.scale;
    let w=(c.center.y-y-0.5f64)/c.scale;
    let q=c.radius*c.radius-u*u-w*w;
    let limit=sqrt(m.max(q,0f64))+c.epsilon;
    let origin=v.mad(v.mad(c.pivot,c.basis.right,u),c.basis.up,w);
    return Ray{origin:origin,point:v.mad(origin,c.basis.view,limit),limit:limit,distance:limit,
        remaining:if q<=0f64 {0} else {c.steps},hit:false};
}
pub fn rays(c:View,width:u32,y:f64)->List<Ray> {
    return g.indices(width).map(fn(i)=>ray(c,f64_from_u32(i),y));
}
pub fn advance(q:Ray,c:View,d:f64)->Ray {
    if d<=c.epsilon {return Ray{..q,remaining:0,hit:true};}
    let distance=q.distance-m.max(c.epsilon,d*c.safety);
    let count=if distance< -q.limit {0} else {q.remaining-1};
    return Ray{..q,distance:distance,point:v.mad(q.origin,c.basis.view,distance),remaining:count};
}
pub fn probes(point:r.Point,epsilon:f64)->List<r.Point> {
    let e=2f64*epsilon;
    return [r.Point{..point,x:point.x+e},r.Point{..point,x:point.x-e},r.Point{..point,y:point.y+e},
        r.Point{..point,y:point.y-e},r.Point{..point,z:point.z+e},r.Point{..point,z:point.z-e}];
}
record Light {normal:r.Point,illumination:f64,depth:f64,rgb:List<f64>,}
fn difference(values:List<f64>,i:u32)->f64 {return values.at_or(i,0f64)-values.at_or(i+1,0f64);}
pub fn light(values:List<f64>,sun:r.Point,ambient:f64,bands:f64,d:f64,radius:f64,rgb:List<f64>)->Light {
    let normal=v.unit(r.point(difference(values,0),difference(values,2),difference(values,4)));
    let lambert=base.unit(r.dot(normal,sun));
    let levels=bands-1f64;
    let illumination=ambient+(1f64-ambient)*(if levels==0f64 {lambert} else {n.round(lambert*levels)/levels});
    return Light{normal:normal,illumination:illumination,depth:(d/radius+1f64)*0.5f64,rgb:rgb.map(fn(c)=>n.round(c*illumination))};
}
record Texture {projection:String,scale:g.UV,offset:g.UV,sharpness:f64,}
record Frame {min:r.Point,max:r.Point,span:r.Point,center:r.Point,}
record Plane {u:f64,v:f64,weight:f64,}
fn plane(p:r.Point,f:Frame,c:Texture,mode:String,w:f64)->Plane {
    let x=(p.x-f.min.x)/f.span.x;
    let y=(f.max.y-p.y)/f.span.y;
    let z=(p.z-f.min.z)/f.span.z;
    let u=if mode=="cylinder-y" {base.wrap(m.atan2(p.x-f.center.x,p.z-f.center.z)/6.283185307179586f64+0.5f64,1f64)}
        else {if mode=="yz" {z} else {x}};
    let b=if mode=="xz" {z} else {y};
    return Plane{u:u*c.scale.x+c.offset.x,v:b*c.scale.y+c.offset.y,weight:w};
}
pub fn planes(p:r.Point,normal:r.Point,f:Frame,c:Texture)->List<Plane> {
    if c.projection!="triplanar" {return [plane(p,f,c,c.projection,1f64)];}
    let x=m.pow(m.abs(normal.x),c.sharpness);
    let y=m.pow(m.abs(normal.y),c.sharpness);
    let z=m.pow(m.abs(normal.z),c.sharpness);
    let sum=x+y+z;
    if sum==0f64 {return [plane(p,f,c,"xy",1f64)];}
    var rows:Buffer<Plane>=Buffer.empty();
    if x>0f64 {rows=rows.push(plane(p,f,c,"yz",x/sum));}
    if y>0f64 {rows=rows.push(plane(p,f,c,"xz",y/sum));}
    if z>0f64 {rows=rows.push(plane(p,f,c,"xy",z/sum));}
    return rows.freeze();
}
pub fn texture(planesIn:List<Plane>,inputs:List<List<f64>>)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    for k in g.indices(4) {
        var i:u32=0;
        var sum:f64=0f64;
        for row in planesIn {
            sum=sum+inputs.at_or(i,[]).at_or(k,0f64)*row.weight;
            i=i+1;
        }
        out=out.push(sum);
    }
    return out.freeze();
}
pub fn mask(strength:f64,level:f64,value:f64,feather:f64)->f64 {
    let d=level-value;
    return strength*(if feather>0f64 {base.unit(0.5f64+d/feather)} else {if d>=0f64 {1f64} else {0f64}});
}
fn luma(a:f64,b:f64,c:f64)->f64 {return 0.2126f64*a+0.7152f64*b+0.0722f64*c;}
pub fn stencil(strength:f64,matte:List<f64>)->f64 {
    return strength*base.unit(luma(matte.at_or(0,0f64),matte.at_or(1,0f64),matte.at_or(2,0f64))/255f64);
}
record Paint {alpha:f64,tone:f64,rgb:List<f64>,}
pub fn paint(texel:List<f64>,strength:f64,bias:f64,gain:f64,brightness:f64,textureGain:f64)->Paint {
    let a=texel.at_or(3,0f64);
    let illumination=bias+gain*brightness;
    let color=g.indices(3).map(fn(i)=>texel.at_or(i,0f64));
    let shifted=color.map(fn(x)=>x/a-128f64);
    let tone=luma(shifted.at_or(0,0f64),shifted.at_or(1,0f64),shifted.at_or(2,0f64))/255f64;
    return Paint{alpha:base.unit(strength*a),tone:base.unit(illumination+textureGain*tone),
        rgb:color.map(fn(x)=>255f64*base.unit(x/255f64/a*illumination))};
}
pub fn slot(t:f64,count:f64)->u32 {return n.uint32(m.min(count-1f64,floor(t*count)));}
pub fn tint(rgb:List<f64>)->List<f64> {return rgb.map(fn(x)=>255f64*x);}
pub fn frame(min:r.Point,max:r.Point)->Frame {
    let span=r.sub(max,min);
    return Frame{min:min,max:max,span:span,center:r.add(min,r.scale(span,0.5f64))};
}
record Layer {alpha:f64,rgb:List<f64>,}
record Pixel {id:u32,rgb:List<f64>,}
pub fn blend(rgb:List<f64>,layers:List<Layer>)->Pixel {
    var paint:List<f64>=rgb;
    var id:u32=0;
    var i:u32=0;
    for row in layers {
        i=i+1;
        if row.alpha!=0f64 {
            paint=paint.map_indexed(fn(k)=>fn(value)=>r.mix(value,row.rgb.at_or(k,0f64),row.alpha));
            id=i;
        }
    }
    return Pixel{id:id,rgb:paint.map(fn(value)=>n.round(value))};
}
