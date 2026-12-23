module StudioPortfieldBoundary;
import "geometry_profile.ink" as g;
import "js_math.ink" as m;

record Plane {a:g.UV,dx:f64,dy:f64,}
record Shape {vertices:List<g.UV>,planes:List<Plane>,error:u32,}
record Piece {index:u32,polygon:List<List<f64>>,}
record Clipped {pieces:List<Piece>,error:u32,}

fn at(p:List<g.UV>,i:u32)->g.UV {return p.at_or(rem_or(i,length(p),0),g.uv(0f64,0f64));}
fn cross(a:g.UV,b:g.UV,c:g.UV)->f64 {return (b.x-a.x)*(c.y-a.y)-(b.y-a.y)*(c.x-a.x);}
fn area(p:List<g.UV>)->f64 {
    if length(p)<3 {return 0f64;}
    let a=at(p,0);
    return foldl(g.indices(length(p)-2),0f64,fn(i)=>fn(sum)=>sum+cross(a,at(p,i+1),at(p,i+2)))/2f64;
}
fn side(s:Plane,p:g.UV)->f64 {return s.dx*(p.y-s.a.y)-s.dy*(p.x-s.a.x);}
fn check(s:Plane,p:List<g.UV>,index:u32,i:u32,err:u32)->u32 {
    let v=at(p,i);
    if i<index && v.x==s.a.x && v.y==s.a.y {return 2;}
    if err!=0 {return err;}
    return if side(s,v)< -1e-8f64 {4} else {0};
}
fn convex(raw:List<List<f64>>)->Shape {
    let points=raw.map(fn(p)=>g.uv(p.at_or(0,0f64),p.at_or(1,0f64)));
    let signed=area(points);
    if m.abs(signed)<=1e-8f64*1e-8f64 {return Shape{vertices:[],planes:[],error:1};}
    let ids=g.indices(length(raw));
    let p=if signed<0f64 {ids.map(fn(i)=>at(points,length(points)-1-i))} else {points};
    var planes:Buffer<Plane>=Buffer.empty();
    var err:u32=0;
    for i in ids {
        let a=at(p,i);
        let b=at(p,i+1);
        let len=m.hypot(b.x-a.x,b.y-a.y);
        let s=Plane{a:a,dx:(b.x-a.x)/len,dy:(b.y-a.y)/len};
        let initial:u32=if len<=1e-8f64 {3} else {0};
        if err==0 {err=foldl(ids,initial,fn(j)=>fn(e)=>check(s,p,i,j,e));}
        planes=planes.push(s);
    }
    return Shape{vertices:p,planes:planes.freeze(),error:err};
}
fn cut(p:List<g.UV>,s:Plane)->List<g.UV> {
    var inside:Buffer<g.UV>=Buffer.empty();
    for i in g.indices(length(p)) {
        let a=at(p,i);
        let b=at(p,i+1);
        let d=side(s,a);
        let next=side(s,b);
        if d>= -1e-8f64 {inside=inside.push(a);}
        if (d< -1e-8f64 && next>1e-8f64) || (d>1e-8f64 && next< -1e-8f64) {
            let t=d/(d-next);
            inside=inside.push(g.uv(a.x+(b.x-a.x)*t,a.y+(b.y-a.y)*t));
        }
    }
    let result=inside.freeze();
    return if area(result)>1e-8f64*1e-8f64 {result} else {[]};
}
pub fn clip(boundary:List<List<f64>>,raw:List<List<List<f64>>>)->Clipped {
    let domain=convex(boundary);
    var err:u32=domain.error;
    var used:u32=0;
    var out:Buffer<Piece>=Buffer.empty();
    for i in g.indices(length(raw)) {
        if err==0 {
            let cell=convex(raw.at_or(i,[]));
            err=cell.error;
            var p:List<g.UV>=cell.vertices;
            for s in domain.planes {
                if length(p)>0 && err==0 {
                    used=used+length(p);
                    if used>4000000 {err=5;} else {p=cut(p,s);}
                }
            }
            if length(p)>0 {out=out.push(Piece{index:i,polygon:p.map(fn(v)=>[v.x,v.y])});}
        }
    }
    return Clipped{pieces:out.freeze(),error:err};
}
