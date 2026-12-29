module Studio.GeometryRoutesPortalsTests;
import "../src/geometry_routes_volume.ink" as t;
import "../src/geometry_routes_prisms.ink" as c;
import "../src/geometry_routes_elevation.ink" as e;
import "../src/geometry_routes_sight.ink" as s;
import "../src/geometry_profile.ink" as p;
import "../src/geometry_math.ink" as m;
import "../src/rig.ink" as v;
import "../src/js_math.ink" as js;

fn q(x:f64,y:f64)->p.UV {return p.uv(x,y);}
fn pt(x:f64,y:f64,z:f64)->v.Point {return v.point(x,y,z);}
fn box(a:f64,b:f64,z:f64)->List<p.UV> {return [q(a,-z),q(b,-z),q(b,z),q(a,z)];}
fn solid(row:List<p.UV>,lo:f64,hi:f64)->e.Prism {return e.Prism{ring:row,min:lo,max:hi};}
fn opts(lo:f64,hi:f64,grade:f64,len:f64)->c.Options {
    let profile=e.Options{..e.defaults(),minHeight:lo,maxHeight:hi,maxGrade:grade};
    return c.Options{..c.defaults(),profile:profile,maxLength:len};
}
fn unwrap(result:Result<s.Found,String>)->s.Found {return result.fold(fn(x)=>x,fn(err)=>s.result(err,s.zero()));}
fn work(pairs:u32,tests:u32)->s.Work {return s.Work{pairs:pairs,tests:tests};}

fn a()->v.Point {return pt(0f64,0.45f64,0f64);}
fn b()->v.Point {return pt(12f64,0.45f64,0f64);}
fn walls()->List<e.Prism> {
    return [solid(box(3f64,4f64,5f64),-1f64,1.4f64),solid(box(7f64,8f64,5f64),-1f64,5f64)];
}
fn through()->List<v.Point> {return [pt(6.8f64,1.4f64,0.6f64),pt(7.4f64,1.4f64,0.68f64),pt(8.2f64,1.4f64,0.6f64)];}
fn tunnel()->c.Link {return c.link(through(),[1]);}
fn settings(links:List<c.Link>)->c.Options {
    return c.Options{..opts(0.2f64,2f64,0.7f64,14f64),links:links};
}
fn test_bent_passage()->Bool {
    let noLink=unwrap(t.prismVisibility(a(),b(),walls(),settings([])));
    let result=unwrap(t.prismVisibility(a(),b(),walls(),settings([tunnel()])));
    let reverse=unwrap(t.prismVisibility(b(),a(),walls(),settings([tunnel()])));
    let edge=pt(3f64,1.4f64,0f64);
    let path=[a(),edge].concat(through()).concat([b()]);
    let reversed=p.indices(length(path)).map(fn(i)=>c.point(path,length(path)-1-i));
    return result.points.drop(2).take(3)==through() && result.points==path && result.links==[s.Crossing{link:0,from:2,to:4}] &&
        result.work==work(52,286) && reverse.points==reversed && reverse.links==[s.Crossing{link:0,from:1,to:3}] &&
        reverse.work==work(48,277) && noLink.status=="unreachable" && noLink.work==work(34,212);
}
fn test_unpermitted()->Bool {
    let denied=unwrap(t.prismVisibility(a(),b(),walls(),settings([c.link(through(),[])])));
    let extra=solid([q(7.2f64,0.4f64),q(7.7f64,0.4f64),q(7.7f64,0.9f64),q(7.2f64,0.9f64)],1f64,2f64);
    let blocked=unwrap(t.prismVisibility(a(),b(),walls().concat([extra]),settings([tunnel()])));
    let interior=unwrap(t.prismVisibility(a(),b(),walls(),settings([c.link(through().drop(1),[1])])));
    return denied.status=="unreachable" && denied.work==work(35,224) && blocked.status=="unreachable" &&
        blocked.work==work(272,1423) && interior.status=="unreachable" && interior.work==work(34,216);
}
fn obstacle(x:f64,z:f64)->f64 {return if x>=7.2f64 && x<=7.8f64 && z>0.35f64 && z<0.9f64 {1.6f64} else {0f64};}
fn test_floor_inside_passage()->Bool {
    let o=c.Options{..settings([tunnel()]),spacing:0.12f64};
    let blocked=unwrap(t.aboveFloor(a(),b(),walls(),o,fn(x,z)=>obstacle(x,z)));
    return blocked.status=="unreachable" && blocked.work==work(35,362);
}
fn test_direction()->Bool {
    let ring=solid(box(-0.8f64,0.8f64,4f64),-2f64,3f64);
    let start=pt(-2f64,0.45f64,0f64);
    let end=pt(2f64,0.45f64,0f64);
    let pts=[pt(-1f64,0.45f64,0f64),pt(1f64,0.45f64,0f64)];
    let x=c.Link{..c.link(pts,[0]),direction:"forward"};
    let o=c.Options{..opts(0.1f64,1.4f64,0.8f64,5f64),links:[x]};
    let pass=unwrap(t.prismVisibility(start,end,[ring],o));
    let denied=unwrap(t.prismVisibility(end,start,[ring],o));
    let back=c.Options{..o,links:[c.Link{..x,direction:"reverse"}]};
    let result=unwrap(t.prismVisibility(end,start,[ring],back));
    return denied.status=="unreachable" && denied.work==work(12,82) && pass.links==[s.Crossing{link:0,from:1,to:2}] &&
        pass.points==[start].concat(pts).concat([end]) && result.links==pass.links && result.work==work(11,73) && pass.work==result.work;
}
fn test_bad_passage()->Bool {
    let invalid="Prism links need distinct XYZ endpoints, at most sixteen bends and valid prism indices";
    let duplicate=c.link(through().take(1).concat(through()),[1]);
    let bad=c.Link{..tunnel(),direction:"left"};
    return t.prismVisibility(a(),b(),walls(),settings([c.link(through(),[2])]))==Err(invalid) &&
        t.prismVisibility(a(),b(),walls(),settings([bad]))==Err(invalid) &&
        t.prismVisibility(a(),b(),walls(),settings([duplicate]))==Err("Prism links require nonzero spans");
}
