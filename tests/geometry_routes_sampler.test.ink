module Studio.GeometryRoutesSamplerTests;
import "../src/geometry_routes_sampler.ink" as s;
import "../src/geometry_math.ink" as m;
import "../src/js_math.ink" as js;
import "../src/rig.ink" as v;

fn options()->s.Limits {return s.Limits{..s.defaults(0.7f64),slopeCost:2f64,maxSlope:0.5f64,maxDeviation:1f64};}
fn price(p:v.Point)->s.Surface {return s.Surface{..s.open(),cost:p.x+0.5f64*p.z};}
fn priced(state:s.Sampler,a:v.Point,b:v.Point)->s.Evaluation {
    return s.edge(state,a,b,fn(x,z)=>0.2f64*x,fn(q)=>price(q));
}
fn flat(state:s.Sampler,end:v.Point)->s.Evaluation {
    return s.edge(state,v.zero(),end,fn(x,z)=>0f64,fn(p)=>s.open());
}
fn test_reversible_cost()->Bool {
    let sampler=s.terrainSampler(options());
    let pin=s.pin(sampler,v.point(1f64,0.2f64,0f64),fn(x,z)=>0.2f64*x,fn(q)=>price(q));
    let end=v.point(4f64,0.8f64,0f64);
    let path=priced(pin.sampler,v.zero(),end);
    let reverse=priced(path.sampler,end,v.zero());
    return pin.cost==1f64 && m.abs(path.cost-13.6f64)<1e-12f64 && path.cost==reverse.cost &&
        path.sampler.samples==8 && reverse.sampler.samples==15 && reverse.sampler.issue=="";
}
fn test_rejections()->Bool {
    let sampler=s.terrainSampler(options());
    let high=s.pin(sampler,v.point(0f64,1.1f64,0f64),fn(x,z)=>0f64,fn(p)=>s.open());
    let bad=s.pin(sampler,v.zero(),fn(x,z)=>0f64,fn(p)=>s.Surface{..s.open(),cost: -1f64});
    let front=s.edge(sampler,v.zero(),v.point(2f64,0f64,0f64),fn(x,z)=>0f64,fn(p)=>s.Surface{..s.open(),keepOut:p.x>0.5f64});
    let steep=flat(sampler,v.point(1f64,2f64,0f64));
    return !is_finite(high.cost) && bad.sampler.issue=="Terrain route cost must be nonnegative" &&
        !is_finite(front.cost) && front.sampler.samples==2 && !is_finite(steep.cost) && steep.sampler.samples==0;
}
fn test_sample_budget()->Bool {
    let sampler=s.terrainSampler(s.Limits{..options(),maxSamples:2});
    let along=flat(sampler,v.point(2f64,0f64,0f64));
    let vertical=flat(sampler,v.point(0f64,1f64,0f64));
    return along.sampler.issue=="samples" && along.sampler.samples==2 &&
        vertical.cost==js.infinity() && vertical.sampler.samples==0;
}
