module Studio.GeometryRoutesGrowthTests;
import "../src/geometry_routes_growth.ink" as t;
import "../src/geometry_routes_crossings.ink" as c;
import "../src/geometry_routes_tensor.ink" as tensor;
import "../src/geometry_profile.ink" as p;
import "../src/geometry_math.ink" as m;
import "../src/js_math.ink" as js;
import "../src/rig.ink" as v;

fn seed(x:f64,z:f64,angle:f64)->t.Seed {return t.Seed{point:p.uv(x,z),angle:angle};}
fn seeds()->List<t.Seed> {return [seed(-1.3f64,0f64,0f64),seed(0f64,-1.18f64,1.5707963267948966f64)];}
fn spec()->t.Options {
    let bounds=p.Span{lo:p.uv(-2f64,-2f64),hi:p.uv(2f64,2f64)};
    return t.Options{..t.defaults(bounds,0.38f64),snap:0f64,branchChance:0f64,seed:4f64,maxAge:12};
}
fn surface(pt:p.UV)->t.Surface {return t.Surface{..t.open(),cost:js.min(m.abs(pt.x),m.abs(pt.y))*100f64};}
fn unwrap(r:Result<t.Outcome,String>)->t.Outcome {
    return r.fold(fn(x)=>x,fn(err)=>t.Outcome{status:"invalid",work:t.Work{checks:0,agents:0},points:[],edges:[]});
}
fn grow(o:t.Options)->t.Outcome {return unwrap(t.growStreets(seeds(),o,fn(pt)=>surface(pt)));}
fn pairs(s:t.Outcome)->List<c.Edge> {return s.edges.map(fn(e)=>c.edge(e.a,e.b));}
fn joined(s:t.Outcome)->Bool {
    let center=s.points.at_or(9,v.point(1f64,0f64,0f64));
    let incident=s.edges.filter(fn(e)=>e.a==9 || e.b==9);
    return m.len(center)<1e-8f64 && length(incident)==3 &&
        incident.map(fn(e)=>e.id)==["road-6","road-7","road-8"] && pairs(s).drop(6).take(3)==[c.edge(6,9),c.edge(9,8),c.edge(7,9)];
}
fn validEdges(s:t.Outcome)->Bool {
    return foldl(s.edges,true,fn(e)=>fn(ok)=>ok && e.route.vertices==[s.points.at_or(e.a,v.zero()),s.points.at_or(e.b,v.zero())]);
}
fn test_shared_junction()->Bool {
    let grown=unwrap(t.growStreets(seeds(),spec(),fn(pt)=>surface(pt)));
    let repeated=grow(spec());
    return pairs(grown)==pairs(repeated) && grown.status=="ok" && length(grown.points)==18 && length(grown.edges)==17 &&
        grown.work==t.Work{checks:1151,agents:17} && joined(grown) && validEdges(grown) &&
        m.dist(grown.points.at_or(17,v.zero()),v.point(1.1645998739672456f64,0f64,-0.4764411831630195f64))<1e-10f64;
}
fn test_growth_limits()->Bool {
    let one=t.Options{..spec(),maxSegments:1};
    let limited=unwrap(t.growStreets(seeds(),one,fn(pt)=>surface(pt)));
    let split=grow(t.Options{..spec(),maxSegments:8});
    let budget=grow(t.Options{..spec(),maxChecks:30});
    return limited.status=="limit" && length(limited.edges)==1 && limited.work==t.Work{checks:9,agents:1} &&
        split.status=="limit" && length(split.edges)==7 && length(split.points)==9 && split.work.checks==287 &&
        budget.status=="budget" && budget.work==t.Work{checks:31,agents:3} && pairs(budget)==[c.edge(0,2),c.edge(1,3)];
}
fn test_seeded_branching()->Bool {
    let o=t.Options{..spec(),branchChance:1f64,snap:0.08f64,maxSegments:8,maxAge:4};
    let result=unwrap(t.growStreets(seeds(),o,fn(pt)=>t.open()));
    let expected=[c.edge(0,2),c.edge(1,3),c.edge(2,4),c.edge(3,5),c.edge(4,6),c.edge(4,7),c.edge(5,8),c.edge(5,9)];
    return result.status=="limit" && pairs(result)==expected && result.work==t.Work{checks:296,agents:8} &&
        m.dist(result.points.at_or(9,v.zero()),v.point(-0.48024475190545224f64,0f64,-0.5588258341627973f64))<1e-10f64;
}
fn test_snap()->Bool {
    let roots=[seed(0f64,0f64,0f64),seed(0.4f64,0f64,0f64)];
    let o=t.Options{..spec(),maxAge:3,snap:0.2f64};
    let result=unwrap(t.growStreets(roots,o,fn(pt)=>t.open()));
    return result.status=="ok" && pairs(result)==[c.edge(0,1),c.edge(1,2),c.edge(2,3),c.edge(3,4)] &&
        result.work==t.Work{checks:81,agents:5} && length(result.points)==5;
}
fn biased(field:tensor.Field,pt:p.UV)->t.Surface {
    return t.Surface{..t.open(),major:Some(tensor.axes(field,pt).major)};
}
fn test_bias()->Bool {
    let grid=tensor.Component{..tensor.component("grid"),angle:1.5707963267948966f64};
    let f=tensor.tensor([grid],0f64).fold(fn(x)=>x,fn(err)=>tensor.Field{components:[],fallback:0f64});
    let o=t.Options{..spec(),maxAge:2};
    let result=unwrap(t.growStreets([seed(0f64,0f64,0f64)],o,fn(pt)=>biased(f,pt)));
    let end=v.point(0.5280900271548935f64,0f64,-0.5329728998380244f64);
    return result.status=="ok" && result.work==t.Work{checks:24,agents:3} && m.dist(result.points.at_or(2,v.zero()),end)<1e-10f64;
}
fn test_slope()->Bool {
    let o=t.Options{..spec(),maxSlope:0.1f64};
    let result=unwrap(t.growStreets(seeds(),o,fn(pt)=>t.Surface{..t.open(),height:pt.x+pt.y}));
    return result.status=="ok" && result.edges==[] && result.work==t.Work{checks:14,agents:2} &&
        result.points==[v.point(-1.3f64,-1.3f64,0f64),v.point(0f64,-1.18f64,-1.18f64)];
}
fn constant(sample:t.Surface)->Result<t.Outcome,String> {return t.growStreets(seeds(),spec(),fn(pt)=>sample);}
fn test_invalid_proposals()->Bool {
    let bad=t.growStreets(seeds(),spec(),fn(pt)=>t.Surface{..t.open(),cost: -1f64});
    let toll=unwrap(constant(t.Surface{..t.open(),cost:js.infinity()}));
    return bad==Err("Road growth cost must be nonnegative or infinity") && toll.edges==[] && toll.status=="ok" &&
        constant(t.Surface{..t.open(),height:js.nan()})==Err("Street height must be finite") &&
        constant(t.Surface{..t.open(),mask:false})==Err("Road agent seeds need a passable point and heading") &&
        grow(t.Options{..spec(),branchChance:2f64}).status=="invalid" && grow(t.Options{..spec(),snap:0.39f64}).status=="invalid";
}
