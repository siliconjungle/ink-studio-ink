module StudioPortfieldRewrite;
import "geometry_profile.ink" as g;
import "portfield_sample.ink" as s;
import "js_number.ink" as n;
record Rule {id:u32,weight:f64,w:u32,h:u32,find:List<u32>,replace:List<u32>,}
record Config {w:u32,h:u32,wrap:Bool,keep:u32,wild:u32,key:u32,budget:u32,}
record Match {x:u32,z:u32,rule:u32,}
record Candidate {checks:u32,failed:Bool,changing:Bool,}
record Board {cells:List<u32>,locked:List<Bool>,}
record Draw {checks:u32,cursor:u32,sum:f64,winner:Match,}
record Game {board:Board,history:Buffer<Match>,steps:u32,checks:u32,cursor:u32,status:String,}
record Output {rows:List<List<u32>>,history:List<Match>,steps:u32,checks:u32,status:String,}
fn div(a:u32,b:u32)->u32 {return n.uint32(floor(f64_from_u32(a)/f64_from_u32(b)));}
fn addr(c:Config,r:Rule,m:Match,j:u32)->u32 {
    return rem_or(m.x+rem_or(j,r.w,0),c.w,0)+c.w*rem_or(m.z+div(j,r.w),c.h,0);
}
fn test(c:Config,b:Board,r:Rule,m:Match,j:u32,q:Candidate)->Candidate {
    let i=addr(c,r,m,j);
    let old=b.cells.at_or(i,0);
    let v=r.replace.at_or(j,0);
    let target=r.find.at_or(j,0);
    let change=v!=c.keep && v!=old;
    let bad=(target!=c.wild && target!=old) || (change && b.locked.at_or(i,false));
    return Candidate{checks:q.checks+1,failed:bad,changing:q.changing || change};
}
fn offer(c:Config,b:Board,r:Rule,m:Match,d:Draw)->Draw {
    let init=Candidate{checks:d.checks,failed:false,changing:false};
    let q=repeat_until(length(r.find),init,fn(v)=>v.failed || v.checks>c.budget,fn(i)=>fn(v)=>test(c,b,r,m,i,v));
    if q.failed || !q.changing || q.checks>c.budget {return Draw{..d,checks:q.checks};}
    let sum=d.sum+r.weight;
    let accept=s.random(c.key,d.cursor)*sum<r.weight;
    return Draw{sum:sum,checks:q.checks,cursor:d.cursor+1,winner:if accept {m} else {d.winner}};
}
fn scan(c:Config,b:Board,r:Rule,d:Draw)->Draw {
    let w=if c.wrap {c.w} else {c.w-r.w+1};
    let h=if c.wrap {c.h} else {c.h-r.h+1};
    return repeat_until(w*h,d,fn(q)=>q.checks>c.budget,fn(i)=>fn(q)=>offer(c,b,r,Match{x:rem_or(i,w,0),z:div(i,w),rule:r.id},q));
}
fn apply(c:Config,r:Rule,m:Match,b:Board)->Board {
    var cells:Buffer<u32>=Buffer.empty();
    for v in b.cells {cells=cells.push(v);}
    for j in g.indices(length(r.replace)) {
        let v=r.replace.at_or(j,0);
        if v!=c.keep {cells=cells.set(addr(c,r,m,j),v);}
    }
    return Board{..b,cells:cells.freeze()};
}
fn step(c:Config,rules:List<Rule>,q:Game)->Game {
    let init=Draw{sum:0f64,cursor:q.cursor,checks:q.checks,winner:Match{x:0,z:0,rule:0}};
    let b=q.board;
    let d=foldl(rules,init,fn(r)=>fn(v)=>scan(c,b,r,v));
    if d.checks>c.budget {return Game{..q,status:"budget",checks:c.budget};}
    if d.sum==0f64 {return Game{..q,status:"complete",checks:d.checks};}
    let r=rules.at_or(d.winner.rule,Rule{id:0,w:1,h:1,find:[],replace:[],weight:1f64});
    return Game{board:apply(c,r,d.winner,b),history:q.history.push(d.winner),steps:q.steps+1,checks:d.checks,cursor:d.cursor,status:"limit"};
}
pub fn rewrite(c:Config,cells:List<u32>,pins:List<List<u32>>,rules:List<Rule>,steps:u32)->Output {
    var locked:Buffer<Bool>=buffer_fill(c.w*c.h,false);
    for p in pins {locked=locked.set(p.at_or(1,0)*c.w+p.at_or(0,0),true);}
    let init=Game{board:Board{cells:cells,locked:locked.freeze()},steps:0,checks:0,cursor:0,history:Buffer.empty(),status:"limit"};
    let q=repeat_until(steps,init,fn(v)=>v.status!="limit",fn(i)=>fn(v)=>step(c,rules,v));
    let data=q.board.cells;
    let rows=g.indices(c.h).map(fn(j)=>g.indices(c.w).map(fn(i)=>data.at_or(j*c.w+i,0)));
    return Output{rows:rows,history:q.history.freeze(),steps:q.steps,checks:q.checks,status:q.status};
}
record Child {socket:Bool,index:u32,}
pub fn children(parts:u32,sockets:u32)->List<Child> {
    return g.indices(parts+sockets).map(fn(i)=>Child{socket:i>=parts,index:if i>=parts {i-parts} else {i}});
}
