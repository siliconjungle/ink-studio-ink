module Studio.AuthorPlacement;
import "../src/portauthor_placement.ink" as a;
import "../src/portauthor_prefabs.ink" as p;
import "../src/portauthor_document.ink" as d;
import "std:json" as j;

// Pinned Node probe from studio. Print the calls below.
// const read=n=>require('child_process').execFileSync('git',['-C','../../ink-studio','show','ee23e527e767bd90a47edc8a817c6774dbfd7a83:src/kit/'+n+'.js'],{encoding:'utf8'});
// const m=read('k0-math');
// const A=Function('const KIT={};\n'+[m.slice(m.indexOf('(function (K)')),...['p00-procedural','p23-authoring-document','p77-retained-groups','p23-construction-plane','pu0-world-data','kc-data','p23-scene-prefabs'].map(read)].join('\n')+'\nreturn KIT.authoring')();
// const P=A.constructionPlane,S=A.scenePrefabs;
// const f=P.resolve({origin:[10,2,4],right:[0,0,2],up:[0,3,0],grid:[.5,2],lock:'x'});
fn plane()->a.Plane {
    return a.Plane{..a.defaults(),origin:[10f64,2f64,4f64],right:[0f64,0f64,2f64],up:[0f64,3f64,0f64],grid:[0.5f64,2f64],lock:"x"};
}
fn test_axes_and_grid_point()->Bool {
    let f=a.resolve(plane());
    return f.error=="" && f.axes==[[0f64,0f64,1f64],[0f64,1f64,0f64],[-1f64,0f64,0f64]] &&
        a.point(f,[-1.5f64,0.25f64])==[10f64,2.5f64,3.25f64] && length(a.point(f,[1f64]))==0 &&
        a.resolve(a.Plane{..plane(),lock:"y"}).error=="Construction plane normal must match its Y lock" &&
        a.resolve(a.Plane{..plane(),up:plane().right}).error=="Construction plane right and up must be perpendicular";
}
fn test_project()->Bool {
    let f=a.resolve(plane());
    let pos=[20f64,5f64,3.25f64];
    let flat=a.project(f,pos,"plane");
    let snapped=a.project(f,pos,"grid");
    return flat.point==[10f64,5f64,3.25f64] && flat.gridAt==[-1.5f64,1.5f64] &&
        snapped.point==[10f64,6f64,3.5f64] && snapped.gridAt==[-1f64,2f64] &&
        a.project(f,pos,"world").error!="";
}
fn test_quantize()->Bool {
    let low=a.resolve(a.Plane{..a.defaults(),rounding:"floor"});
    let high=a.resolve(a.Plane{..a.defaults(),rounding:"ceiling"});
    return a.quantize(a.resolve(plane()),[-0.5f64,2.5f64],0f64)==[0f64,3f64] &&
        a.quantize(low,[2.9999999999999996f64,-1.1f64],0f64)==[3f64,-2f64] &&
        a.quantize(high,[1.00000001f64,-1.2f64],1e9f64)==[1f64,-1f64];
}
// const t={translation:[10,2,4],rotation:[Math.PI/2,0,0],pivot:[1,0,0],scale:2};
// const frames=S.placements({hall:{transform:t},lamp:{parent:'hall',transform:{translation:[1,0,0]}},east:{mirror:{source:'lamp',plane:{origin:[1,0,0],normal:[2,0,0]}}}});
// console.log(S.origin(t),[...frames].map(([n,f])=>[n,S.placedOrigin({origin:[0,2,1]},f)]));
fn test_mirror_after_parent()->Bool {
    let t=plane().origin;
    let rot=[1.5707963267948966f64,0f64,0f64];
    let x=[1f64,0f64,0f64];
    let hall=a.Instance{..a.instance("hall"),transform:Some(p.authored(t,rot,2f64,x))};
    let lamp=a.Instance{..a.instance("lamp"),parent:"hall",transform:Some(p.authored(x,a.zero(),1f64,a.zero()))};
    let east=a.Instance{..a.instance("east"),mirror:"lamp",origin:x,normal:[2f64,0f64,0f64]};
    let result=a.placements([east,lamp,hall]);
    let positions=result.frames.map(fn(f)=>a.placedOrigin(Some([0f64,2f64,1f64]),Some(f.value)));
    let cycle=a.placements([east,lamp,a.Instance{..hall,parent:"east"}]);
    return result.error=="" && p.origin(t,rot,2f64,x)==[11f64,2f64,6f64] &&
        length(p.origin(t,rot,0.01f64,x))==0 && length(p.origin([2f64,3f64],rot,1f64,x))==0 &&
        positions==[[-11f64,6f64,4f64],[13f64,6f64,4f64],[13f64,6f64,6f64]] &&
        a.placedOrigin(Some(x),None)==x && a.placedOrigin(None,None)==a.zero() &&
        cycle.error=="Prefab parent cycle (including mirror links)";
}
fn test_provenance()->Bool {
    let row=j.object([d.member("prefab",j.text("hut")),d.member("instance",j.text("p-1")),d.member("revision",j.number("1"))]);
    let mesh=d.overlay(row,[d.member("member",j.text("pane")),d.member("meshRevision",j.text("v1"))]);
    return a.checkProvenance(row,false) && !a.checkProvenance(row,true) && a.checkProvenance(mesh,true) &&
        !a.checkProvenance(mesh,false) && !a.checkProvenance(d.overlay(row,[d.member("library",j.text(""))]),false);
}
