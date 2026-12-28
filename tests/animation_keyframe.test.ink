module StudioAnimationKeyframeTests;
import "../src/animation_keyframe.ink" as k;
import "../src/js_math.ink" as m;
fn close(a:f64,b:f64)->Bool {return m.abs(a-b)<1e-10f64;}
fn identity()->List<f64> {return [1f64,0f64,0f64,0f64,1f64,0f64,0f64,0f64,1f64];}
fn values(t:k.Track,time:f64)->List<List<f64>> {return k.sample(t,time).fold(fn(v)=>v.fold(fn(row)=>row,fn(unit)=>[]),fn(e)=>[]);}
fn rotations()->Result<Bool,String> {
    let schema=[k.Channel{name:"angle",mode:"radians"},k.Channel{name:"size",mode:"positive"},k.Channel{name:"axis",mode:"orientation"},k.Channel{name:"turn",mode:"quaternion"}];
    let a=k.key(0f64,[[3f64],[2f64],identity(),[0f64,0f64,0f64,1f64]]);
    let b=k.key(1f64,[[-3f64],[8f64],[0f64,-1f64,0f64,1f64,0f64,0f64,0f64,0f64,1f64],[0f64,0f64,-2f64,0f64]]);
    let t=k.create(schema,[b,a])?;
    let mid=values(t,0.5f64);
    let end=values(t,2f64);
    return Ok(close(mid.at_or(0,[]).at_or(0,0f64),3.141592653589793f64)&&close(mid.at_or(1,[]).at_or(0,0f64),4f64)&&
        close(mid.at_or(2,[]).at_or(1,0f64),-0.7071067811865475f64)&&close(mid.at_or(3,[]).at_or(2,0f64),-0.7071067811865475f64)&&
        close(end.at_or(0,[]).at_or(0,0f64),3.2831853071795862f64)&&end.at_or(3,[])==[0f64,0f64,-1f64,0f64]);
}
fn test_rotations()->Bool {return rotations()==Ok(true);}
fn test_orientation()->Bool {
    return k.orientation(identity())&&!k.orientation([1f64])&&!k.orientation([-1f64,0f64,0f64,0f64,1f64,0f64,0f64,0f64,1f64]);
}
fn test_invalid()->Bool {
    let schema=[k.Channel{name:"scale",mode:"positive"}];
    let a=k.key(1f64,[[2f64]]);
    return k.create(schema,[a,a])==Err("Invalid schema, value, easing or duplicate key time")&&
        k.create(schema,[k.key(0f64,[[0f64]])])==Err("Invalid schema, value, easing or duplicate key time")&&
        k.create(schema,[]).fold(fn(t)=>k.sample(t,0f64)==Ok(None),fn(e)=>false);
}
fn test_cubic_vector()->Bool {
    let schema=[k.Channel{name:"x",mode:"number"},k.Channel{name:"pos",mode:"vector"}];
    let a=k.Key{..k.key(0f64,[[0f64],[1f64,2f64]]),handles:Some([0.2f64,1.5f64,0.8f64,1.5f64])};
    let b=k.key(1f64,[[1f64],[3f64,6f64]]);
    return k.create(schema,[a,b]).fold(fn(t)=>values(t,0.5f64)==[[1.25f64],[3.5f64,7f64]],fn(err)=>false);
}
