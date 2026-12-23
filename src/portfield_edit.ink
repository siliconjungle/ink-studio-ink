module StudioPortfieldEdit;
import "portfield_contour.ink" as c;
import "portfield_vector.ink" as v;
import "geometry_profile.ink" as g;

// Canonical command codes follow M L C Q A Z. H V S T are lexical only.
record Token {kind:u32,relative:Bool,values:List<f64>,}
fn at(row:c.Command)->g.UV {return c.xy(row.values,length(row.values)-2);}
fn none()->c.Command {return c.Command{kind:5,values:[]};}
fn absolute(t:Token,p:g.UV,i:u32)->g.UV {
    let q=c.xy(t.values,i);
    return if t.relative {g.uv(p.x+q.x,p.y+q.y)} else {q};
}
fn reflection(last:c.Command,p:g.UV,k:u32,index:u32)->g.UV {
    if last.kind!=k {return p;}
    let a=c.xy(last.values,index);
    return g.uv(2f64*p.x-a.x,2f64*p.y-a.y);
}
fn canonical(t:Token,p:g.UV,last:c.Command)->c.Command {
    let row=t.values;
    let k=t.kind;
    if k==5 {return none();}
    if k==6 {return c.line(absolute(t,p,0).x,p.y);}
    if k==7 {return c.line(p.x,row.at_or(0,0f64)+(if t.relative {p.y} else {0f64}));}
    let end=absolute(t,p,length(row)-2);
    if k==0 {return c.move(end.x,end.y);}
    if k==1 {return c.line(end.x,end.y);}
    if k==4 {
        return c.Command{kind:4,values:[row.at_or(0,0f64),row.at_or(1,0f64),row.at_or(2,0f64),row.at_or(3,0f64),row.at_or(4,0f64),end.x,end.y]};
    }
    if k==3 || k==9 {
        let ctrl=if k==3 {absolute(t,p,0)} else {reflection(last,p,3,0)};
        return c.Command{kind:3,values:[ctrl.x,ctrl.y,end.x,end.y]};
    }
    let a=if k==2 {absolute(t,p,0)} else {reflection(last,p,2,2)};
    let b=absolute(t,p,length(row)-4);
    return c.Command{kind:2,values:[a.x,a.y,b.x,b.y,end.x,end.y]};
}
pub fn normalize(tokens:List<Token>)->List<c.Command> {
    var out:Buffer<c.Command>=Buffer.empty();
    var p:g.UV=c.origin();
    var start:g.UV=p;
    var last:c.Command=none();
    for token in tokens {
        let row=canonical(token,p,last);
        out=out.push(row);
        p=if row.kind==5 {start} else {at(row)};
        if row.kind==0 {start=p;}
        last=row;
    }
    return out.freeze();
}
record Change {index:u32,offset:u32,point:g.UV,}
fn change(index:u32,offset:u32,p:g.UV)->Change {return Change{index:index,offset:offset,point:p};}
fn twin(rows:List<c.Command>,index:u32)->u32 {
    let n=length(rows);
    var start:u32=n;
    var found:u32=n;
    var i:u32=0;
    for row in rows {
        if row.kind==0 {start=i;}
        if row.kind==5 {
            if start<n && i>start+1 && c.same(at(rows.at_or(start,none())),at(rows.at_or(i-1,none()))) {
                if index==start {found=i-1;}
                if index==i-1 {found=start;}
            }
            start=n;
        }
        i=i+1;
    }
    return found;
}
fn translated(row:c.Command,index:u32,offset:u32,d:g.UV)->Change {
    let p=c.xy(row.values,offset);
    return change(index,offset,g.uv(p.x+d.x,p.y+d.y));
}
fn endpoint(rows:List<c.Command>,i:u32,p:g.UV,d:g.UV,translate:Bool)->List<Change> {
    if i>=length(rows) {return [];}
    let current=rows.at_or(i,none());
    let next=rows.at_or(i+1,none());
    var out:Buffer<Change>=Buffer.empty();
    out=out.push(change(i,length(current.values)-2,p));
    if translate && current.kind==2 {out=out.push(translated(current,i,2,d));}
    if translate && next.kind==2 {out=out.push(translated(next,i+1,0,d));}
    return out.freeze();
}
fn opposite(rows:List<c.Command>,index:u32,first:Bool)->u32 {
    let other=if first {index-1} else {index+1};
    if rows.at_or(other,none()).kind==2 {return other;}
    return if first {twin(rows,index-1)} else {twin(rows,index)+1};
}
pub fn edit(rows:List<c.Command>,index:u32,handle:u32,p:g.UV,tangent:u32,translate:Bool)->List<Change> {
    let row=rows.at_or(index,none());
    if handle==0 {
        let old=at(row);
        let delta=g.uv(p.x-old.x,p.y-old.y);
        return endpoint(rows,index,p,delta,translate).concat(endpoint(rows,twin(rows,index),p,delta,translate));
    }
    let update=change(index,if handle==2 {2} else {0},p);
    if tangent==0 {return [update];}
    let first=handle==1;
    let i=opposite(rows,index,first);
    let other=rows.at_or(i,none());
    if other.kind!=2 {return [update];}
    let offset:u32=if first {2} else {0};
    let prior=c.xy(other.values,offset);
    let anchor=if first {at(rows.at_or(index-1,none()))} else {at(row)};
    let pair=v.paired(anchor.x,anchor.y,p.x,p.y,prior.x,prior.y,tangent==2);
    if length(pair)==0 {return [update];}
    return [update,change(i,offset,c.xy(pair,0))];
}
record Move {cycle:Bool,limit:u32,}
pub fn move(parents:List<u32>,id:u32,target:u32,count:u32)->Move {
    let n=length(parents);
    let end=repeat_until(n,target,fn(i)=>i==id || i==n,fn(k)=>fn(i)=>parents.at_or(i,n));
    return Move{cycle:end==id,limit:if parents.at_or(id,n)==target {count-1} else {count}};
}
