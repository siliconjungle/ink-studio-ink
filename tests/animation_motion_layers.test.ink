module Studio.AnimationMotionLayersTests;
import "../src/animation_motion_layers.ink" as layers;
import "../src/rig.ink" as r;
import "../src/animation_clip.ink" as clip;
import "../src/animation_expression.ink" as e;
import "../src/animation_layers.ink" as motion;
import "../src/animation_timing.ink" as timing;
import "../src/geometry_math.ink" as m;

// kh-animate.js + phi-motion-layers.js at ee23e527. Reference program:
// x=time/duration, [parameters.reach*smooth(x), sin(time), time>.5?1:missing].
fn program()->e.Program {
    let nodes=[e.variable(["time"]),e.variable(["duration"]),e.op("div",[0,1]),
        e.variable(["parameters","reach"]),e.op("smooth",[2]),e.op("mul",[3,4]),e.op("sin",[0]),
        e.constant(0.5f64),e.op("gt",[0,7]),e.constant(1f64),e.variable(["missing"]),e.op("if",[8,9,10])];
    return e.Program{nodes:nodes,parameters:[e.parameter("reach",3f64)],variables:[2],values:[5,6,11]};
}
fn track(name:String,v:List<f64>)->clip.Track {return clip.Track{part:0,channel:name,keys:[timing.key(0f64,v)]};}
fn source()->layers.Source {
    let tracks=[track("rot",[0f64,0f64,-170f64]),track("scale",[1.3f64,0.9f64,1.1f64]),track("show",[0f64])];
    let c=clip.clip("impact",2f64,false,tracks);
    return layers.Source{clip:c,programs:[layers.Track{part:0,channel:"pos",program:program()}]};
}
fn layer()->layers.Layer {
    let window=motion.Interval{start:1f64,stop:3f64,first:0.5f64,last:1.5f64,auto:true,speed:1f64,loop:false};
    return layers.Layer{..layers.layer("hit",source(),4f64),interval:window,parts:Some([0]),weight:[timing.key(0f64,[0.5f64])]};
}
fn base()->List<clip.Value> {
    return [clip.Value{part:0,channel:"rot",v:[0f64,0f64,170f64]},clip.Value{part:0,channel:"scale",v:[2f64]},
        clip.Value{part:0,channel:"pos",v:[0f64,1f64,2f64]},clip.Value{part:0,channel:"show",v:[1f64]}];
}
fn sample()->Result<Bool,String> {
    let a=layer();
    let s=layers.create(4f64,[a])?;
    let st=layers.at(s,2f64,true)?;
    let v=layers.apply(s,base(),2f64)?;
    let full=layers.edit(s,"hit",layers.Layer{..a,weight:[timing.key(0f64,[1f64])]})?;
    let w=layers.apply(full,base(),3f64)?;
    return Ok(st.map(fn(x)=>x.sourceTime)==[Some(1f64)] &&
        clip.get(v,0,"pos",[])==[0.75f64,0.9207354924039483f64,1.5f64] &&
        clip.get(v,0,"scale",[])==[1.65f64,1.45f64,1.55f64] && clip.get(v,0,"show",[])==[0f64] &&
        m.abs(clip.get(v,0,"rot",[]).at_or(2,0f64)-180f64)<1e-9f64 &&
        clip.get(w,0,"pos",[])==[2.53125f64,0.9974949866040544f64,1f64]);
}
fn test_fitted_program_and_rotation()->Bool {return sample().fold(fn(v)=>v,fn(err)=>false);}
fn control()->Result<Bool,String> {
    let a=layer();
    let b=layers.Layer{..a,id:"reverse",parts:Some([1])};
    let s=layers.create(4f64,[a,b])?;
    let t=layers.arrange(s,["reverse","hit"])?;
    let v=layers.apply(s,base(),0f64)?;
    return Ok(v==base() && t.layers.map(fn(l)=>l.id)==["reverse","hit"] &&
        layers.arrange(s,["hit","hit"]).fold(fn(x)=>false,fn(err)=>true) &&
        layers.apply(s,base(),1f64)==Err("unknown variable"));
}
fn test_controls()->Bool {return control().fold(fn(v)=>v,fn(err)=>false);}
fn orientation(rot:List<f64>,a:r.Matrix)->List<clip.Value> {
    let v=[a.x.x,a.x.y,a.x.z,a.y.x,a.y.y,a.y.z,a.z.x,a.z.y,a.z.z];
    return [clip.Value{part:0,channel:"rot",v:rot},clip.Value{part:0,channel:"turn",v:v}];
}
fn test_composed_turn()->Bool {
    let a=orientation([11f64,25f64,-42f64],r.rotate_y(0.32f64));
    let b=orientation([-25f64,90f64,17f64],r.rotate_z(0.14f64));
    let result=layers.mix(a,b,None,0.65f64).fold(fn(v)=>v,fn(err)=>[]);
    let rot=clip.get(result,0,"rot",[]);
    return length(result)==1 && m.abs(rot.at_or(0,0f64)-3.4392936829401606f64)<1e-9f64 &&
        m.abs(rot.at_or(1,0f64)-74.92308445615731f64)<1e-9f64 &&
        m.abs(rot.at_or(2,0f64)+19.78252084102462f64)<1e-9f64;
}
fn test_invalid_keys_and_mirror()->Bool {
    let key=timing.key(1f64,[0.5f64]);
    let a=layers.Layer{..layer(),weight:[key,key]};
    let b=orientation([0f64,0f64,0f64],r.diagonal(-1f64,1f64,1f64));
    return layers.create(4f64,[a]).fold(fn(v)=>false,fn(err)=>true) &&
        layers.mix(base(),b,None,0.5f64).fold(fn(v)=>false,fn(err)=>true) &&
        layers.mix(base(),b,Some([1]),0.5f64)==Ok(base());
}

fn authored()->Result<Bool,String> {
    let other=clip.Track{..track("pos",[9f64,9f64,9f64]),part:1};
    let foot=clip.Track{part:0,channel:"rot",keys:[timing.key(0f64,[0f64,170f64,0f64]),timing.key(2f64,[0f64,190f64,0f64])]};
    let src=layers.source(clip.clip("stride",2f64,true,[foot,other]));
    let library=[layers.LibraryEntry{id:"stride",source:src}];
    let walk=layers.Spec{..layers.spec("walk","stride",4f64),start:1f64,end:3f64,loop:true};
    let p=layers.project(4f64,library,[walk],Some([0,0]))?;
    let seam=layers.apply(p.native,[],3f64)?;
    let past=layers.apply(p.native,[],3.01f64)?;
    let q=layers.replace(p,"walk",layers.Spec{..walk,loop:false})?;
    let end=layers.apply(q.native,[],3f64)?;
    return Ok(length(seam)==1&&clip.get(seam,0,"rot",[])==[0f64,170f64,0f64]&&past==[]&&
        clip.get(end,0,"rot",[])==[0f64,190f64,0f64]&&layers.replace(p,"walk",layers.Spec{..walk,parts:Some([1])})==Err("Part outside rig scope")&&
        layers.replace(p,"walk",layers.Spec{..walk,curve:Some([timing.key(0f64,[1f64])])})==Err("Weight key outside layer interval"));
}
fn test_authored_loop()->Bool {return authored()==Ok(true);}
fn test_reserved_layer()->Bool {
    return layers.create(4f64,[layers.Layer{..layer(),id:"constructor"}])==Err("Duplicate or invalid motion layer");
}
