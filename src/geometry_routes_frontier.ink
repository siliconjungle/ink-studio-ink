module Studio.GeometryRoutesFrontier;
import "geometry_routes_sight.ink" as s;
import "geometry_routes_obstacles.ink" as obs;
import "geometry_profile.ink" as p;
import "rig.ink" as v;
import "js_math.ink" as js;

// Dense visibility graphs are scanned in vertex order. Strict improvement
// preserves insertion order on equal estimates, including at the two pins.
record Mark {guess:f64,cost:f64,parent:u32,tunnel:u32,visited:Bool,}
record Queue {marks:Buffer<Mark>,current:u32,cost:f64,target:u32,}
fn blank()->Mark {return Mark{guess:0f64,cost:js.infinity(),parent:0,tunnel:0,visited:false};}
fn initial(guesses:List<f64>)->Queue {
    var marks:Buffer<Mark>=Buffer.empty();
    for dist in guesses {
        let cost=if marks.len()==0 {0f64} else {js.infinity()};
        marks=marks.push(Mark{..blank(),guess:dist,cost:cost});
    }
    return Queue{marks:marks,current:0,cost:0f64,target:1};
}
fn select(front:Queue,n:u32)->Queue {
    var best:f64=js.infinity();
    var id:u32=n;
    var chosen:Mark=blank();
    for i in p.indices(n) {
        let item=front.marks.at_or(i,blank());
        let score=item.cost+item.guess;
        if !item.visited && score<best {
            best=score;
            id=i;
            chosen=item;
        }
    }
    let marks=if id<n {front.marks.set(id,Mark{..chosen,visited:true})} else {front.marks};
    return Queue{marks:marks,current:id,cost:chosen.cost,target:1};
}
fn skip(front:Queue)->Queue {return Queue{..front,target:front.target+1};}
fn relax(front:Queue,target:u32,cost:f64,tunnel:u32)->Queue {
    let item=front.marks.at_or(target,blank());
    let update=Mark{..item,cost:cost,parent:front.current,tunnel:tunnel};
    return Queue{..front,marks:front.marks.set(target,update)};
}
fn chain(front:Queue)->List<Mark> {
    var out:Buffer<Mark>=Buffer.empty();
    var id:u32=1;
    for i in p.indices(front.marks.len()) {
        if id!=0 {
            let node=front.marks.at_or(id,blank());
            out=out.push(node);
            id=node.parent;
        }
    }
    return out.freeze();
}
record Path {points:Buffer<v.Point>,links:Buffer<s.Crossing>,distance:f64,}
fn begin(start:v.Point)->Path {
    var rows:Buffer<v.Point>=Buffer.empty();
    rows=rows.push(start);
    return Path{points:rows,links:Buffer.empty(),distance:0f64};
}
fn crossing(path:Path,id:u32,from:u32)->Path {
    let to=path.points.len()-1;
    return Path{..path,links:path.links.push(s.Crossing{link:id,from:from,to:to})};
}
fn leg(prog:s.Program,total:f64,path:Path,ids:List<u32>,last:Bool)->Path {
    var points:Buffer<v.Point>=path.points;
    var dist:f64=path.distance;
    var a:p.UV=p.get(prog.points,ids.at_or(0,0));
    var i:u32=1;
    for id in ids.drop(1) {
        let pt=p.get(prog.points,id);
        dist=dist+obs.span(a,pt);
        let y=prog.start.y+(prog.end.y-prog.start.y)*dist/total;
        points=points.push(if last && i+1==length(ids) {prog.end} else {s.point(pt,y)});
        a=pt;
        i=i+1;
    }
    return Path{points:points,links:path.links,distance:dist};
}
fn arc()->s.Arc {return s.Arc{from:0,to:0,index:0,path:[],bypass:[],length:0f64};}
fn append(prog:s.Program,total:f64,path:Path,mark:Mark,target:u32)->Path {
    let last=target==1;
    if mark.tunnel!=0 {
        let link=prog.arcs.at_or(mark.tunnel-1,arc());
        let from=path.points.len()-1;
        return crossing(leg(prog,total,path,link.path,last),link.index,from);
    }
    let a=p.get(prog.points,mark.parent);
    let b=p.get(prog.points,target);
    if obs.near(a,b) {
        if !last {return path;}
        let i=path.points.len()-1;
        return Path{..path,points:path.points.set(i,prog.end)};
    }
    return leg(prog,total,path,[mark.parent,target],last);
}
fn pathResult(path:Path,work:s.Work)->s.Found {
    return s.Found{status:"ok",points:path.points.freeze(),links:path.links.freeze(),work:work};
}
fn reconstruct(prog:s.Program,front:Queue,work:s.Work)->s.Found {
    let total=front.cost;
    let nodes=chain(front);
    var path:Path=begin(prog.start);
    for i in p.indices(length(nodes)) {
        let index=length(nodes)-1-i;
        let item=nodes.at_or(index,blank());
        let target=if index==0 {1} else {nodes.at_or(index-1,blank()).parent};
        path=append(prog,total,path,item,target);
    }
    return pathResult(path,work);
}
