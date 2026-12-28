module Studio.AnimationDissolve;
import "animation_raised.ink" as fx;
import "geometry_math.ink" as m;
import "rig.ink" as r;

// Apply to already posed (unscaled) splats, before the colour pass.
// Indices for K.dissolve.at are local to the body, even for a subrange.
record Life {dead:f64,born:f64,ground:f64,origin:r.Point,size:f64,goo:f64,facingCos:f64,}
record Control {normal:r.Point,jitter:f64,hidden:Bool,}
record Placed {point:r.Point,variance:f64,hidden:Bool,}
pub fn active(s:Life)->Bool {return s.dead>=0f64 || s.born<0.7f64;}
fn droplets(p:r.Point,c:Control,goo:f64)->r.Point {
    if goo<=0.01f64 {return p;}
    let g=goo*m.abs(c.jitter)*9f64;
    return r.point(p.x+c.normal.x*g,p.y+(m.abs(c.normal.y)*g*0.6f64+g*0.3f64),p.z+c.normal.z*g);
}
fn scaled(s:Life,p:r.Point,k:f64)->Placed {
    if s.size==0f64 || s.size==1f64 {return Placed{point:p,variance:k*k,hidden:false};}
    return Placed{point:m.lerp(s.origin,p,s.size),variance:k*k*(s.size*s.size),hidden:false};
}
pub fn place(s:Life,i:u32,p:r.Point,c:Control)->Placed {
    let hidden=Placed{point:r.point(p.x,-50f64,p.z),variance:0f64,hidden:true};
    if c.hidden {return hidden;}
    let q=droplets(p,c,s.goo);
    if !active(s) {return scaled(s,q,1f64);}
    let t=if s.dead>=0f64 {s.dead} else {(0.7f64-s.born)*0.8f64};
    let nx=if s.facingCos<0f64 {-c.normal.x} else {c.normal.x};
    let delta=fx.dissolve(f64_from_u32(i),t,nx,c.normal.z);
    let k=delta.at_or(3,0f64);
    if k<=0f64 {return hidden;}
    let y=r.max(s.ground+0.03f64,q.y+delta.at_or(1,0f64));
    return scaled(s,r.point(q.x+delta.at_or(0,0f64),y,q.z+delta.at_or(2,0f64)),k);
}

// Read each frame from a fresh pose. Retain the previous output's
// non-position words for hidden splats and never scale a previous result.
fn write(out:Buffer<f32>,q:u32,pose:List<f32>,value:Placed)->Buffer<f32> {
    if value.hidden {return out.set(q+1,-50.0);}
    let p=value.point;
    var data:Buffer<f32>=out.set(q,f32_from_f64(p.x)).set(q+1,f32_from_f64(p.y)).set(q+2,f32_from_f64(p.z));
    let columns:List<u32>=[4,5,6,8,9,10];
    for column in columns {
        let v=f64_from_f32(pose.at_or(q+column,0.0));
        data=data.set(q+column,f32_from_f64(v*value.variance));
    }
    return data;
}
pub fn apply(s:Life,first:u32,controls:List<Control>,pose:List<f32>,previous:List<f32>)->Result<List<f32>,String> {
    let count=wrapping_shr(length(pose),4);
    if length(previous)!=length(pose) || first>count || length(controls)>count-first {return Err("Invalid body range");}
    var out:Buffer<f32>=buffer(previous);
    var i:u32=0;
    for control in controls {
        let q=(first+i)*16;
        let p=r.point(f64_from_f32(pose.at_or(q,0.0)),f64_from_f32(pose.at_or(q+1,0.0)),f64_from_f32(pose.at_or(q+2,0.0)));
        out=write(out,q,pose,place(s,i,p,control));
        i=i+1;
    }
    return Ok(out.freeze());
}
