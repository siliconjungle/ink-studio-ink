module Studio.GeometryRoutesNetworkTests;
import "../src/geometry_routes_network.ink" as t;
import "../src/geometry_sites.ink" as sites;
import "../src/js_math.ink" as js;
import "../src/rig.ink" as v;

fn q(x:f64,z:f64)->v.Point {return v.point(x,0f64,z);}
fn square()->List<v.Point> {
    return [v.zero(),q(2f64,0f64),q(0f64,2f64),q(2f64,2f64)];
}
fn edge(a:u32,b:u32)->sites.Edge {return sites.Edge{a:a,b:b};}
fn net(value:Result<t.Network,String>)->t.Network {
    return value.fold(fn(x)=>x,fn(err)=>t.Network{status:"invalid",points:[],edges:[],candidates:[],triangulation:None,
        work:t.Work{checks:0,loops:0}});
}
fn pairs(n:t.Network)->List<sites.Edge> {return n.edges.map(fn(e)=>edge(e.a,e.b));}
fn test_loop_order()->Bool {
    let o=t.Options{..t.defaults(),loops:1};
    let result=net(t.network(square(),o));
    let loops=result.edges.filter(fn(e)=>e.loop);
    let tree=result.edges.filter(fn(e)=> !e.loop);
    let mesh=result.triangulation.map(fn(x)=>x.edges);
    return length(result.edges)==4 && result.status=="ok" && length(loops)==1 &&
        result.work==t.Work{checks:10,loops:1} && foldl(tree,0f64,fn(e)=>fn(sum)=>sum+e.cost)==6f64 &&
        foldl(result.edges,true,fn(e)=>fn(ok)=>ok && e.route.length==e.cost) &&
        pairs(result)==[edge(0,1),edge(0,2),edge(1,3),edge(2,3)] && pairs(result)==pairs(net(t.network(square(),o))) &&
        mesh==Some([edge(0,1),edge(0,2),edge(0,3),edge(1,3),edge(2,3)]);
}
fn test_custom_cost()->Bool {
    let o=t.Options{..t.defaults(),constraints:[edge(1,2)]};
    let result=t.weightedNetwork(square(),o,fn(a,b,i,j)=>if j==i+1 {1f64} else {2f64});
    let chosen=net(result);
    let fixed=chosen.triangulation.map(fn(x)=>x.constraints);
    return pairs(chosen)==[edge(0,1),edge(1,2),edge(2,3)] && fixed==Some([edge(1,2)]) &&
        chosen.triangulation.map(fn(x)=>x.work.checks)==Some(17) &&
        foldl(chosen.edges,true,fn(e)=>fn(ok)=>ok && e.cost==1f64 && e.route.length>=2f64);
}
fn test_graph_budget()->Bool {
    let limited=net(t.network(square(),t.Options{..t.defaults(),loops:2,maxChecks:1}));
    let extra=net(t.network(square(),t.Options{..t.defaults(),loops:3,minStretch:1f64}));
    let isolated=net(t.weightedNetwork(square(),t.defaults(),fn(a,b,i,j)=>js.infinity()));
    return limited.status=="budget" && limited.work==t.Work{checks:1,loops:0} && limited.edges==[] &&
        isolated.status=="unreachable" && isolated.points==square() && isolated.triangulation==None &&
        extra.work==t.Work{checks:16,loops:2} && pairs(extra).drop(3)==[edge(2,3),edge(0,3)];
}
fn test_sites_and_constraints()->Bool {
    let isolated=net(t.network([v.zero()],t.defaults()));
    let projected=t.network([v.zero(),v.point(0f64,2f64,0f64)],t.defaults());
    let crossing=t.network(square(),t.Options{..t.defaults(),constraints:[edge(1,2),edge(0,3)]});
    let invalid=t.network(square(),t.Options{..t.defaults(),constraints:[edge(0,4)]});
    return isolated.status=="ok" && isolated.edges==[] &&
        projected==Err("Delaunay needs distinct planar points") &&
        crossing==Err("Delaunay constraint segments cross away from a shared point") &&
        invalid==Err("Delaunay needs finite planar points, valid constraint indices and work limits");
}
fn test_network_weights()->Bool {
    let bad=t.weightedNetwork(square(),t.defaults(),fn(a,b,i,j)=>0f64);
    let tall=[v.zero(),v.point(3f64,4f64,0f64)];
    let line=net(t.network(tall,t.defaults()));
    return bad==Err("Network edge costs must be positive or infinity") &&
        line.edges.map(fn(e)=>e.cost)==[5f64] && line.edges.map(fn(e)=>e.route.vertices)==[tall] &&
        t.network(tall,t.Options{..t.defaults(),minStretch:0.99f64}).fold(fn(x)=>false,fn(err)=>true);
}
fn nodes()->List<v.Point> {return [q(-1f64,0f64),q(1f64,0f64),q(0f64,1f64),v.zero(),q(0f64,-1f64)];}
fn costly(a:u32,b:u32)->t.Link {return t.Link{a:a,b:b,cost:Some(2.5f64)};}
fn links()->List<t.Link> {
    return [t.link(0,3),t.link(1,3),t.link(2,3),t.link(4,3),costly(0,1),costly(0,2),costly(1,2)];
}
fn graph(value:Result<t.Steiner,String>)->t.Steiner {
    return value.fold(fn(x)=>x,fn(err)=>t.Steiner{status:"invalid",checks:0,nodes:[],edges:[],cost:None});
}
fn test_steiner_junction()->Bool {
    let result=graph(t.steiner(nodes(),links(),[0,1,2],8000000));
    return result.nodes==[0,1,2,3] && result.status=="ok" && result.cost==Some(3f64) && result.checks==42 &&
        result.edges.map(fn(e)=>e.index)==[0,1,2] &&
        foldl(result.edges,true,fn(e)=>fn(ok)=>ok && e.b==3 && e.route.length==1f64);
}
fn test_steiner_failures()->Bool {
    let limited=graph(t.steiner(nodes(),links(),[0,1,2],1));
    let island=graph(t.steiner(nodes(),links().take(2),[0,1,2],8000000));
    return limited.status=="budget" && limited.checks==1 && limited.cost==None && limited.edges==[] &&
        island.status=="unreachable" && island.checks==8 && island.nodes==[];
}
fn test_steiner_validation()->Bool {
    let invalid=t.Link{a:1,b:0,cost:Some(js.infinity())};
    let repeated=t.steiner(nodes(),links(),[0,1,1],100);
    let reversed=graph(t.steiner(nodes(),[t.link(3,0),t.link(4,3)],[4,0],100));
    return repeated==Err("Steiner paths need world sites, graph links, distinct terminal indices and a work budget") &&
        t.steiner(nodes(),[invalid],[0,1],100)==Err("Steiner edges need finite positive costs") &&
        t.steiner(nodes(),[t.link(0,0)],[0,1],100)==Err("Invalid Steiner graph edge") &&
        t.steiner(nodes(),[t.link(0,5)],[0,1],100)==Err("Invalid Steiner graph edge") &&
        reversed.edges.map(fn(e)=>edge(e.a,e.b))==[edge(0,3),edge(3,4)];
}
