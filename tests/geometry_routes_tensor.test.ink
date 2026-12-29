module Studio.GeometryRoutesTensorTests;
import "../src/geometry_routes_tensor.ink" as t;
import "../src/geometry_routes.ink" as r;
import "../src/geometry_profile.ink" as p;
import "../src/geometry_plans.ink" as plan;
import "../src/geometry_math.ink" as m;
import "../src/js_math.ink" as js;
import "../src/rig.ink" as v;

fn q(x:f64,z:f64)->p.UV {return p.uv(x,z);}
fn spec()->t.Options {
    let bounds=p.Span{lo:q(-1.3f64,-1.3f64),hi:q(1.3f64,1.3f64)};
    return t.Options{..t.defaults(bounds),step:0.09f64,length:2.5f64};
}
fn field(value:Result<t.Field,String>)->t.Field {return value.fold(fn(x)=>x,fn(err)=>t.Field{components:[],fallback:0f64});}
fn axes(value:Result<t.Axes,String>)->t.Axes {
    return value.fold(fn(x)=>x,fn(err)=>t.Axes{major:q(0f64,0f64),minor:q(0f64,0f64),strength: -1f64});
}
fn test_orthogonal_axes()->Bool {
    let grid=t.Component{..t.component("grid"),angle:0.7853981633974483f64};
    let f=field(t.tensor([grid],0f64));
    let g=axes(t.sample(f,3f64,-2f64));
    return m.abs(g.major.x-0.7071067811865476f64)<1e-10f64 && plan.dot(g.major,g.minor)==0f64 && g.strength==1f64;
}
fn test_falloff_and_singularity()->Bool {
    let grid=t.Component{..t.component("grid"),radius:2f64,strength:4f64};
    let radial=t.Component{..t.component("radial"),radius:2f64,strength:2f64,angle:0.2f64};
    let blend=field(t.tensor([grid,radial],0f64));
    let sample=axes(t.sample(blend,1f64,0f64));
    let center=axes(t.sample(field(t.tensor([radial],0.4f64)),0f64,0f64));
    return m.abs(sample.major.x-0.9978051939858088f64)<1e-10f64 && m.abs(sample.strength-1.4734520670869768f64)<1e-10f64 &&
        axes(t.sample(blend,2f64,2f64)).strength==0f64 && center.strength==0f64 &&
        m.abs(center.major.x-0.9210609940028851f64)<1e-10f64;
}
fn test_component_limits()->Bool {
    let good=t.component("grid");
    let f=field(t.tensor([good],0f64));
    return t.tensor([],0f64)==Err("Street tensors need one or more directional components") &&
        t.tensor([t.component("unknown")],0f64)==Err("Invalid street tensor component") &&
        t.tensor([t.Component{..good,radius:0f64}],0f64)==Err("Invalid street tensor component") &&
        t.sample(f,js.nan(),0f64)==Err("Street tensor coordinates must be finite");
}
fn ring()->t.Field {return field(t.tensor([t.component("ring")],0f64));}
fn loopSeed()->t.Seed {return t.Seed{id:Some("loop"),point:q(1f64,0f64),family:"major"};}
fn streets(value:Result<t.ResultSet,String>)->t.ResultSet {
    return value.fold(fn(x)=>x,fn(err)=>t.ResultSet{streets:[],steps:0});
}
fn at(s:t.ResultSet,i:u32)->t.Street {
    return s.streets.at_or(i,t.Street{id:"",family:"",route:r.invalid(1)});
}
fn radius(pt:v.Point)->Bool {return m.abs(js.hypot(pt.x,pt.z)-1f64)<0.02f64;}
fn test_ring_trace()->Bool {
    let result=streets(t.followTensor(ring(),[loopSeed()],spec(),fn(x,z)=>0f64,fn(x,z)=>true));
    let street=at(result,0);
    let path=street.route;
    return length(result.streets)==1 && result.steps==56 && street.id=="loop" && street.family=="major" &&
        length(path.vertices)==57 && m.abs(path.length-5f64)<1e-10f64 &&
        foldl(path.vertices,true,fn(pt)=>fn(ok)=>ok && radius(pt)) &&
        foldl(path.vertices,false,fn(pt)=>fn(found)=>found || pt.z>0.85f64) &&
        m.dist(r.sample(path,0f64).point,v.point(-0.8016479315375773f64,0f64,-0.597983834407398f64))<1e-10f64;
}
fn test_repeated_cell()->Bool {
    let o=t.Options{..spec(),length:20f64};
    let result=streets(t.followTensor(ring(),[loopSeed()],o,fn(x,z)=>0f64,fn(x,z)=>true));
    let path=at(result,0).route;
    return result.steps==142 && length(path.vertices)==141 && m.abs(path.length-12.6f64)<1e-10f64;
}
fn multiple()->List<t.Seed> {
    let minor=t.Seed{..t.seed(q(0.5f64,0f64)),family:"minor"};
    return [t.seed(q(0f64,0f64)),minor,t.seed(q(1f64,0f64))];
}
fn grid()->t.Field {return field(t.tensor([t.component("grid")],0f64));}
fn straight()->t.Options {return t.Options{..spec(),step:0.25f64,length:1f64};}
fn test_mask_and_minor()->Bool {
    return maskChecks(streets(t.followTensor(grid(),multiple(),straight(),fn(x,z)=>x+z,fn(x,z)=>x<=0.7f64)));
}
fn maskChecks(result:t.ResultSet)->Bool {
    let a=at(result,0);
    let b=at(result,1);
    return result.steps==15 && length(result.streets)==2 && a.id=="street-0" && b.id=="street-1" &&
        a.family=="major" && b.family=="minor" && length(a.route.vertices)==7 && length(b.route.vertices)==9 &&
        r.sample(a.route,1f64).point==v.point(0.5f64,0.5f64,0f64) && r.sample(b.route,0f64).point==v.point(0.5f64,-0.5f64,-1f64);
}
fn fail(seeds:List<t.Seed>,o:t.Options)->Result<t.ResultSet,String> {
    return t.followTensor(ring(),seeds,o,fn(x,z)=>0f64,fn(x,z)=>true);
}
fn test_trace_rejections()->Bool {
    let seeds=[loopSeed()];
    let invalid=t.followSampled(seeds,spec(),fn(pt,family)=>q(0f64,0f64),fn(x,z)=>0f64,fn(x,z)=>true);
    return invalid==Err("Street tensor directions must be finite nonzero vectors") &&
        fail(seeds,t.Options{..spec(),maxSteps:55})==Err("Tensor traces exceed their step budget") &&
        fail([loopSeed(),loopSeed()],spec())==Err("Street seeds need unique IDs, XZ points, and a valid tensor family") &&
        fail([],spec())==Err("Tensor traces need a field, seeded points and bounded step settings");
}
fn test_direction_reversal()->Bool {
    let o=t.Options{..spec(),step:0.25f64,length:1f64};
    let seed=t.seed(q(0f64,0f64));
    let result=t.followSampled([seed],o,fn(pt,family)=>q(if pt.x>0.2f64 {-1f64} else {1f64},0f64),
        fn(x,z)=>0f64,fn(x,z)=>true);
    let path=at(streets(result),0).route;
    return path.length==2f64 && length(path.vertices)==9 && r.sample(path,1f64).point==v.point(1f64,0f64,0f64);
}
