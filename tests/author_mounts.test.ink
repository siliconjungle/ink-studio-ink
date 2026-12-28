module Studio.AuthorMounts;
import "../src/portauthor_mounts.ink" as m;
import "../src/scene_meshes.ink" as s;
import "../src/scene_mesh.ink" as mesh;
import "../src/portauthor_document.ink" as d;
import "std:json" as j;

// Continue the Node probe in author_imports.test.ink with real SceneMeshes.
// const src=n=>require('child_process').execFileSync('git',['-C','../../ink-studio','show','ee23e527e767bd90a47edc8a817c6774dbfd7a83:src/'+n+'.js'],{encoding:'utf8'});
// const cache={};
// function lib(name){
//  if(cache[name]) return cache[name];
//  const mod={exports:{}};
//  Function('module','require',src(name.replace(/^\.\//,'').replace(/\.js$/,'')))(mod,lib);
//  return cache[name]=mod.exports;
// }
// const M=K.sceneMeshes=lib('scene-meshes');
// const mesh=(id,objectId)=>M.create({id,objectId,partId:'wall',positions:[0,0,0,1,0,0,0,1,0],uvs:[0,0,1,0,0,1],indices:[0,1,2],materials:[{id:'red'}]});
// const world={meshes:[mesh('base','road')]};
// const part=R.resolve('gate',scene.assetParts.gate,current);
// const install=(...ids)=>R.install(world,{gate:{part,meshes:ids.map(id=>mesh(id,'gate'))}}).meshes.map(m=>m.id);
// console.log(install('a','b'),install('b'));
// for(const ids of [['base'],['a','a'],[]])try{install(...ids)}catch(e){console.log(e.message)}
// console.log(R.install(world,{}).meshes.map(m=>m.id));
fn triangle(id:String,owner:String)->Result<s.SceneMesh,String> {
    let raw=mesh.source([0f64,0f64,0f64,1f64,0f64,0f64,0f64,1f64,0f64],[0,1,2]);
    let src=mesh.Mesh{..raw,uvs:[0f64,0f64,1f64,0f64,0f64,1f64]};
    let a=s.input(id,src,[s.solid("red",16777215)]);
    return s.create(s.Input{..a,objectId:owner,partId:Some("wall")});
}
fn reason(result:Result<m.World,String>)->String {return result.fold(fn(w)=>"",fn(e)=>e);}
fn mount()->Result<Bool,String> {
    let base=triangle("base","road")?;
    let a=triangle("a","gate")?;
    let b=triangle("b","gate")?;
    return reinstall(base,a,b);
}
fn reinstall(base:s.SceneMesh,a:s.SceneMesh,b:s.SceneMesh)->Result<Bool,String> {
    let part=j.object([d.member("part",j.text("wall")),d.member("bindings",j.object([]))]);
    let entry=m.Loaded{id:"gate",part:part,meshes:[a,b]};
    let w=m.world([base],[]);
    let first=m.install(w,[entry])?;
    return swap(first,entry,a,b,part);
}
fn swap(first:m.World,entry:m.Loaded,a:s.SceneMesh,b:s.SceneMesh,part:j.Json)->Result<Bool,String> {
    let second=m.install(first,[m.Loaded{..entry,meshes:[b]}])?;
    let cleared=m.install(second,[])?;
    return Ok(m.meshes(first).map(fn(v)=>v.id)==["base","a","b"] && m.meshes(second).map(fn(v)=>v.id)==["base","b"] &&
        d.get(second.assetParts,"gate")==part && m.meshes(cleared).map(fn(v)=>v.id)==["base"] && cleared.assetParts==j.object([]) &&
        rejects(second,entry,a));
}
fn rejects(second:m.World,entry:m.Loaded,a:s.SceneMesh)->Bool {
    return reason(m.install(second,[m.Loaded{..entry,meshes:[a,a]}]))=="Asset part gate collides with scene mesh a" &&
        reason(m.install(second,[m.Loaded{..entry,meshes:[s.SceneMesh{..a,id:"base"}]}]))=="Asset part gate collides with scene mesh base" &&
        reason(m.install(second,[m.Loaded{..entry,meshes:[]}]))=="Invalid loaded asset part gate" &&
        reason(m.install(m.world([],["gate"]),[entry]))=="Asset part gate collides with scene mesh a";
}
fn test_install()->Bool {
    let missing=j.object([d.member("required",j.boolean(true)),d.member("status",j.text("missing"))]);
    let part=j.object([d.member("part",j.text("wall")),d.member("bindings",j.object([d.member("hang",missing)]))]);
    let meshes=triangle("a","gate").fold(fn(v)=>[v],fn(e)=>[]);
    let entry=m.Loaded{id:"gate",part:part,meshes:meshes};
    return reason(m.install(m.world([],[]),[entry]))=="Missing required binding gate/hang" &&
        mount().fold(fn(ok)=>ok,fn(e)=>false);
}
