module Studio.AnimationRetargetProfile;
import "animation_retarget.ink" as rt;
import "animation_playback.ink" as play;
import "rig.ink" as r;

// phh-motion-retarget: profiles retain declaration order. Rig names are
// resolved once, then clips and live puppet parts use their native indices.
record Role {name:String,aim:String,required:Bool,marker:Bool,}
record Profile {id:String,root:u32,roles:List<Role>,chains:List<List<u32>>,}
record Part {name:String,pivot:r.Point,}
record Entry {role:String,part:String,point:Option<r.Point>,axis:Option<r.Point>,up:Option<r.Point>,marker:Option<Bool>,}
record Spec {parts:List<Part>,roles:Option<List<Entry>>,forward:r.Point,up:r.Point,unit:Option<f64>,}
record Missing {role:String,required:Bool,unknown:Bool,}
record Rig {rest:rt.Rig,parts:List<u32>,missing:List<Missing>,}
pub fn role(name:String,aim:String,required:Bool,marker:Bool)->Role {
    return Role{name:name,aim:aim,required:required,marker:marker};
}
fn limb(p:Profile,names:List<String>,support:Bool)->Profile {
    let first=length(p.roles);
    let rows=names.map_indexed(fn(i)=>fn(name)=>role(name,names.at_or(i+1,""),support && i<2,i+1==length(names)));
    let chain=names.map_indexed(fn(i)=>fn(name)=>first+i);
    return Profile{..p,roles:p.roles.concat(rows),chains:if support {p.chains.concat([chain])} else {p.chains}};
}
fn side(p:Profile,left:Bool)->Profile {
    if p.id=="quadruped" {
        let fore=if left {["leftForeUpper","leftForeLower","leftForePaw","leftForePad"]} else {["rightForeUpper","rightForeLower","rightForePaw","rightForePad"]};
        let hind=if left {["leftHindUpper","leftHindLower","leftHindPaw","leftHindPad"]} else {["rightHindUpper","rightHindLower","rightHindPaw","rightHindPad"]};
        return limb(limb(p,fore,true),hind,true);
    }
    let leg=if left {["leftThigh","leftShin","leftFoot","leftSole"]} else {["rightThigh","rightShin","rightFoot","rightSole"]};
    let arm=if left {["leftUpperArm","leftForearm","leftWrist","leftPalm"]} else {["rightUpperArm","rightForearm","rightWrist","rightPalm"]};
    let wing=if left {["leftWing","leftWingFore","leftWingTip"]} else {["rightWing","rightWingFore","rightWingTip"]};
    return limb(limb(p,leg,true),if p.id=="avian" {wing} else {arm},false);
}
pub fn profile(id:String)->Result<Profile,String> {
    let body=role("body","",true,false);
    let hips=role("hips","",true,false);
    let neck=role("neck","head",false,false);
    let head=role("head","",false,false);
    let tip=role("tailTip","",false,true);
    if id=="serpentine" {
        return Ok(Profile{id:id,root:0,roles:[body,neck,Role{..head,required:true},role("spine","tail",false,false),
            role("tail","tailTip",true,false),tip],chains:[[2,0,3,4,5]]});
    }
    if id!="biped" && id!="avian" && id!="quadruped" {return Err("Unknown retarget profile");}
    let quad=[hips,role("chest","neck",false,false),neck,head,role("tail","tailTip",false,false),tip];
    let rows=if id=="biped" {[hips,role("spine","head",false,false),head]} else {
        if id=="avian" {[body,neck,head,role("tail","",false,false)]} else {quad}};
    return Ok(side(side(Profile{id:id,root:0,roles:rows,chains:[]},true),false));
}
pub fn spec(parts:List<Part>)->Spec {
    return Spec{parts:parts,roles:None,forward:r.identity().z,up:r.identity().y,unit:None};
}
pub fn puppet(parts:List<play.Part>,names:List<String>)->Spec {
    return spec(parts.map_indexed(fn(i)=>fn(a)=>Part{name:names.at_or(i,""),pivot:a.group.joint.pivot}));
}
pub fn entry(name:String,part:String)->Entry {
    return Entry{role:name,part:part,point:None,axis:None,up:None,marker:None};
}
fn index(names:List<String>,name:String)->u32 {
    var n:u32=length(names);
    var i:u32=0;
    for a in names {if a==name {n=i;} i=i+1;}
    return n;
}
fn unique(names:List<String>)->Bool {
    var i:u32=0;
    var ok:Bool=true;
    for name in names {ok=ok && name!="" && index(names,name)==i;i=i+1;}
    return ok;
}
fn valid(p:Profile,names:List<String>)->Bool {
    let n=length(names);
    if p.id=="" || p.root>=n || !unique(names) || p.roles.at_or(p.root,role("","",false,true)).marker {return false;}
    var ok:Bool=true;
    for a in p.roles {ok=ok && (a.aim=="" || (a.name!=a.aim && index(names,a.aim)<n));}
    for chain in p.chains {
        ok=ok && length(chain)>=2 && unique(chain.map(fn(i)=>names.at_or(i,"")));
    }
    return ok;
}
fn point(a:r.Point)->Bool {return is_finite(a.x) && is_finite(a.y) && is_finite(a.z);}
fn direction(a:r.Point)->Bool {return point(a) && rt.extent(a);}
fn recordFor(a:Role,aim:u32,b:Entry,parts:List<Part>,i:u32)->rt.Binding {
    let pivot=parts.at_or(i,Part{name:"",pivot:r.zero()}).pivot;
    return rt.Binding{present:i<length(parts),point:b.point.fold(fn(x)=>x,fn(u)=>pivot),aim:aim,
        axis:b.axis.fold(fn(x)=>x,fn(u)=>r.zero()),authored:b.axis!=None,up:b.up.fold(fn(x)=>x,fn(u)=>r.zero()),
        hint:b.up!=None,marker:b.marker.fold(fn(x)=>x,fn(u)=>a.marker)};
}
fn resolve(p:Profile,s:Spec,basis:r.Matrix,names:List<String>,keys:List<String>,bindings:List<Entry>)->Result<Rig,String> {
    var rows:Buffer<rt.Binding>=Buffer.empty();
    var missing:Buffer<Missing>=Buffer.empty();
    var ids:Buffer<u32>=Buffer.empty();
    var claimed:Map<u32,Bool>=Map.empty();
    var ok:Bool=true;
    let aliases=bindings.map(fn(a)=>a.role);
    for a in p.roles {
        let required=a.required || rows.len()==p.root;
        let b=bindings.at_or(index(aliases,a.name),entry(a.name,""));
        let i=index(keys,b.part);
        let v=recordFor(a,index(names,a.aim),b,s.parts,i);
        if !v.present {
            missing=missing.push(Missing{role:a.name,required:required,unknown:b.part!=""});
        } else {
            ok=ok && point(v.point) && (!required || a.marker==v.marker) && (!v.authored || direction(v.axis)) && (!v.hint || direction(v.up));
            if !v.marker {ok=ok && !claimed.get_or(i,false);claimed=claimed.set(i,true);}
        }
        rows=rows.push(v);
        ids=ids.push(i);
    }
    if !ok {return Err("Invalid or duplicate retarget transform");}
    return Ok(Rig{rest:rt.rig(basis,rows.freeze(),p.root),parts:ids.freeze(),missing:missing.freeze()});
}
pub fn readRig(p:Profile,s:Spec)->Result<Rig,String> {
    let basis=rt.basis(s.forward,s.up);
    let names=p.roles.map(fn(a)=>a.name);
    let keys=s.parts.map(fn(a)=>a.name);
    if !basis.valid || !direction(s.forward) || !direction(s.up) || !valid(p,names) || !unique(keys) ||
        !s.unit.fold(fn(x)=>is_finite(x) && x>0f64,fn(u)=>true) {return Err("Invalid retarget rig or profile");}
    let entries=s.roles.fold(fn(v)=>v,fn(u)=>names.filter(fn(k)=>index(keys,k)<length(keys)).map(fn(k)=>entry(k,k)));
    if !unique(entries.map(fn(a)=>a.role)) || !foldl(entries,true,fn(a)=>fn(ok)=>ok && a.part!="" && index(names,a.role)<length(names)) {
        return Err("Invalid role assignment");
    }
    return resolve(p,s,basis.matrix,names,keys,entries);
}
