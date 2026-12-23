module StudioPortfieldSubstitution;
import "portfield_plane.ink" as p;
import "geometry_profile.ink" as g;
import "js_math.ink" as m;
record Piece {kind:u32,points:List<List<f64>>,address:List<u32>,}
record Rules {square:List<Piece>,rhomb:List<Piece>,}
record Config {penrose:Bool,depth:u32,center:List<f64>,radius:f64,rotation:f64,budget:u32,}
record Level {depth:u32,pieces:f64,visited:f64,feature:f64,}
fn q()->f64 {return 0.7071067811865476f64;}
fn cos8()->f64 {return m.cos(3.141592653589793f64/8f64);}
fn sin8()->f64 {return m.sin(3.141592653589793f64/8f64);}
fn factor(penrose:Bool)->f64 {return if penrose {(1f64+sqrt(5f64))/2f64} else {1f64+sqrt(2f64)};}
pub fn levels(penrose:Bool,depth:u32,radius:f64)->List<Level> {
    let thin=if penrose {m.sin(3.141592653589793f64/5f64)} else {q()/(2f64*cos8())};
    var a:f64=if penrose {10f64} else {8f64};
    var b:f64=0f64;
    var visited:f64=0f64;
    var levelsOut:Buffer<Level>=Buffer.empty();
    for i in g.indices(depth+1) {
        let count=a+b;
        visited=visited+count;
        levelsOut=levelsOut.push(Level{depth:i,pieces:count,visited:visited,feature:radius*thin/m.pow(factor(penrose),f64_from_u32(i))});
        let next=if penrose {a+b} else {3f64*a+2f64*b};
        b=if penrose {a+2f64*b} else {4f64*a+3f64*b};
        a=next;
    }
    return levelsOut.freeze();
}
fn zero()->List<f64> {return [0f64,0f64];}
fn x(a:List<f64>)->f64 {return a.at_or(0,0f64);}
fn y(a:List<f64>)->f64 {return a.at_or(1,0f64);}
fn piece(k:u32,v:List<List<f64>>)->Piece {return Piece{kind:k,points:v,address:[]};}
fn ray(a:f64,penrose:Bool)->List<f64> {
    let v=p.unit(a);
    return if penrose {v} else {[x(v)/(2f64*cos8()),y(v)/(2f64*cos8())]};
}
fn seed(i:u32,penrose:Bool,n:u32)->Piece {
    let u=ray((2f64*f64_from_u32(i)-1f64)*3.141592653589793f64/f64_from_u32(n),penrose);
    let v=ray((2f64*f64_from_u32(i)+1f64)*3.141592653589793f64/f64_from_u32(n),penrose);
    if penrose {
        return Piece{kind:0,points:if rem_or(i,2,0)==1 {[zero(),u,v]} else {[zero(),v,u]},address:[i]};
    }
    return Piece{kind:3,points:[v,p.add(u,v),u,zero()],address:[i]};
}
fn roots(penrose:Bool)->List<Piece> {
    let n:u32=if penrose {10} else {8};
    return g.indices(n).map(fn(i)=>seed(i,penrose,n));
}
fn relative(a:List<f64>,u:List<f64>,v:List<f64>,point:List<f64>)->List<f64> {
    let d=p.sub(point,a);
    let det=p.cross(u,v);
    return [p.cross(d,v)/det,p.cross(u,d)/det];
}
fn rule(a:List<f64>,b:List<f64>,c:List<f64>,rows:List<Piece>)->List<Piece> {
    let u=p.sub(b,a);
    let v=p.sub(c,a);
    return rows.map(fn(row)=>piece(row.kind,row.points.map(fn(point)=>relative(a,u,v,point))));
}
fn square()->List<Piece> {
    let a=zero();
    let b=[1f64+q(),1f64+q()];
    let c=[2f64+2f64*q(),0f64];
    let u=[1f64,0f64];
    let v=[1f64+q(),q()];
    let w=[1f64+2f64*q(),0f64];
    let d=[1f64,1f64];
    let e=[2f64+q(),q()];
    return rule(a,b,c,[piece(2,[w,v,u]),piece(2,[e,v,b]),piece(2,[d,u,a]),piece(3,[e,c,w,v]),piece(3,[v,u,d,b])]);
}
fn rhomb()->List<Piece> {
    let h=factor(false)*sin8();
    let w=factor(false)*cos8();
    let r=sqrt(2f64)*cos8();
    let s=sin8();
    let bottom=[0f64,h];
    let right=[w,0f64];
    let top=[0f64,-h];
    let left=[-w,0f64];
    let lt=[-r,-s];
    let lb=[-r,s];
    let rt=[r,-s];
    let rb=[r,s];
    let l=[-s,0f64];
    let u=[s,0f64];
    return rule(bottom,right,top,[piece(3,[lt,left,lb,l]),piece(3,[rb,right,rt,u]),piece(2,[lt,l,top]),
        piece(2,[lb,l,bottom]),piece(2,[rt,u,top]),piece(2,[rb,u,bottom]),piece(3,[u,top,l,bottom])]);
}
fn rules()->Rules {return Rules{square:square(),rhomb:rhomb()};}
fn affine(a:List<f64>,u:List<f64>,v:List<f64>,z:List<f64>)->List<f64> {
    return [x(a)+x(z)*x(u)+y(z)*x(v),y(a)+x(z)*y(u)+y(z)*y(v)];
}
fn children(row:Piece,templates:Rules)->List<Piece> {
    let a=row.points.at_or(0,zero());
    let b=row.points.at_or(1,zero());
    let c=row.points.at_or(2,zero());
    let k=1f64/factor(true);
    if row.kind==0 {
        let z=p.mix(a,b,k);
        return [piece(0,[c,z,b]),piece(1,[z,c,a])];
    }
    if row.kind==1 {
        let u=p.mix(b,a,k);
        let v=p.mix(b,c,k);
        return [piece(1,[v,c,a]),piece(1,[u,v,b]),piece(0,[v,u,a])];
    }
    let u=p.sub(b,a);
    let v=p.sub(c,a);
    let template=if row.kind==3 {templates.rhomb} else {templates.square};
    return template.map(fn(child)=>piece(child.kind,child.points.map(fn(z)=>affine(a,u,v,z))));
}
fn deflate(row:Piece,templates:Rules)->List<Piece> {
    return children(row,templates).map_indexed(fn(i)=>fn(child)=>Piece{..child,address:row.address.concat([i])});
}
record Population {leaves:List<Piece>,visited:u32,}
fn step(q:Population,templates:Rules,budget:u32)->Population {
    var out:Buffer<Piece>=Buffer.empty();
    var count:u32=0;
    for row in q.leaves {
        if count<=budget {
            let sub=deflate(row,templates);
            count=count+length(sub);
            for child in sub {out=out.push(child);}
        }
    }
    return Population{leaves:out.freeze(),visited:q.visited+count};
}
fn generate(c:Config)->Population {
    let seedRows=roots(c.penrose);
    let templates=rules();
    let start=Population{leaves:seedRows,visited:length(seedRows)};
    return repeat_until(c.depth,start,fn(q)=>length(q.leaves)>c.budget,fn(i)=>fn(q)=>step(q,templates,c.budget));
}
fn world(v:List<f64>,c:Config)->List<f64> {
    let phase=p.unit(c.rotation);
    return p.add(c.center,p.scale(p.mul(phase,v),c.radius));
}
fn ccw(points:List<List<f64>>)->List<List<f64>> {
    let a=points.at_or(0,zero());
    var area:f64=0f64;
    var previous:List<f64>=zero();
    for point in points {
        let delta=p.sub(point,a);
        area=area+p.cross(previous,delta);
        previous=delta;
    }
    if area*0.5f64>=0f64 {return points;}
    return g.indices(length(points)).map(fn(i)=>points.at_or(length(points)-i-1,zero()));
}
pub fn lookup(c:Config,address:List<u32>)->Piece {
    let templates=rules();
    let missing=piece(4,[]);
    var rows:List<Piece>=roots(c.penrose);
    var row:Piece=missing;
    for i in address {
        row=rows.at_or(i,missing);
        rows=if row.kind==4 {[]} else {deflate(row,templates)};
    }
    return Piece{..row,points:ccw(row.points.map(fn(v)=>world(v,c)))};
}
