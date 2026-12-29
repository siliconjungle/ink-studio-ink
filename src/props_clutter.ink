module Studio.PropsClutter;
import "props_library.ink" as p;
import "props_ground.ink" as g;
import "props_area.ink" as a;
import "props_layout.ink" as l;
import "props_starter.ink" as starter;

// Assign the finder's own seed to both phases of each rule. A rule's
// weights override the library only for that rule. Pass the rule's
// chance function to find(), where it applies only to area centers.
record Path {points:List<p.XZ>,options:l.Along,}
enum Finder {Area(a.Area),Along(Path),Wall(l.Wall),Around(l.Around),}
record Rule {finder:Finder,weights:List<p.Value>,}
pub fn area(o:a.Area)->Rule {return Rule{finder:Finder.Area(o),weights:[]};}
pub fn along(path:List<p.XZ>,o:l.Along)->Rule {
    return Rule{finder:Finder.Along(Path{points:path,options:o}),weights:[]};
}
pub fn wall(o:l.Wall)->Rule {return Rule{finder:Finder.Wall(o),weights:[]};}
pub fn around(o:l.Around)->Rule {return Rule{finder:Finder.Around(o),weights:[]};}
fn seed(which:Finder)->f64 {
    return match which {
        Finder.Area(o)=>o.settings.seed,
        Finder.Along(o)=>o.options.settings.seed,
        Finder.Wall(o)=>o.settings.seed,
        Finder.Around(o)=>o.settings.seed,
    };
}
pub fn find(which:Finder,chance:fn(p.XZ)->f64,sample:fn(g.Target)->Option<p.Site>)->List<p.Site> {
    return match which {
        Finder.Area(o)=>a.area(o,chance,sample),
        Finder.Along(o)=>l.along(o.points,o.options,sample),
        Finder.Wall(o)=>l.wallBase(o,sample),
        Finder.Around(o)=>l.around(o,sample),
    };
}
fn select(lib:p.Library,style:p.Look,r:Rule,sites:List<p.Site>)->List<p.Frame> {
    let options=p.Selection{seed:seed(r.finder),weights:r.weights};
    return p.frames(lib,sites,style,options);
}

// The caller's scene can accumulate commands or retain added geometry.
// Project an entire rule against the same snapshot. A later rule sees
// the changes made by every preceding maker, including custom makers.
// Give locate a named adapter to find(), as in flat() below, keeping
// scene preparation and callback specialization outside the rule loop.
pub fn clutter<T>(initial:T,lib:p.Library,style:p.Look,rules:List<Rule>,
    locate:fn(T,u32,Finder)->List<p.Site>,make:fn(T,p.Frame)->T)->T {
    var state:T=initial;
    var index:u32=0;
    for rule in rules {
        let before=state;
        let sites=locate(before,index,rule.finder);
        let frames=select(lib,style,rule,sites);
        state=foldl(frames,before,fn(f)=>fn(acc)=>make(acc,f));
        index=index+1;
    }
    return state;
}
record Plane {y:f64,out:List<starter.Built>,}
fn add(state:Plane,f:p.Frame)->Plane {return Plane{..state,out:state.out.concat([starter.make(f)])};}
fn onGround(s:Plane,t:g.Target)->Option<p.Site> {return g.plane(t,s.y);}
fn flat(s:Plane,which:Finder)->List<p.Site> {return find(which,fn(x)=>1f64,fn(q)=>onGround(s,q));}
pub fn onPlane(y:f64,lib:p.Library,style:p.Look,rules:List<Rule>)->List<starter.Built> {
    let empty=Plane{y:y,out:[]};
    let result=clutter<Plane>(empty,lib,style,rules,fn(s,i,which)=>flat(s,which),fn(s,f)=>add(s,f));
    return result.out;
}
