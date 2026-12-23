module StudioPortfieldRules;
import "geometry_profile.ink" as g;
import "portfield_sample.ink" as s;
record Edge {a:u32,b:u32,kind:u32,data:u32,}
record Pattern {kinds:List<u32>,edges:List<Edge>,weight:f64,}
pub fn label(chars:List<u32>)->u32 {
    let initial:u32=2166136261;
    return foldl(chars,initial,fn(c)=>fn(v)=>(v^c)*16777619);
}
record Board {kinds:List<u32>,edges:List<List<Edge>>,}
record Search {rule:u32,picks:List<u32>,sum:f64,checks:u32,cursor:u32,}
record Step {depth:u32,slot:u32,path:List<u32>,search:Search,done:Bool,}
record Fit {ok:Bool,checks:u32,}
fn id(xs:List<u32>,i:u32)->u32 {return xs.at_or(i,0);}
fn matches(p:Edge,a:u32,b:u32,e:Edge)->Bool {
    return e.a==a && e.b==b && (p.kind==0 || e.kind==p.kind);
}
fn test(q:Fit,p:Edge,depth:u32,path:List<u32>,edges:List<List<Edge>>,limit:u32)->Fit {
    if !q.ok || (p.a!=depth && p.b!=depth) || p.a>depth || p.b>depth {return q;}
    let a=id(path,p.a);
    let b=id(path,p.b);
    var checks:u32=q.checks+1;
    var found:Bool=false;
    for e in edges.at_or(a,[]) {
        if !found && e.a==a && e.b==b && checks<=limit {
            checks=checks+1;
            found=p.kind==0 || p.kind==e.kind;
        }
    }
    return Fit{ok:found && checks<=limit,checks:checks};
}
fn candidate(board:Board,r:Pattern,q:Step,limit:u32)->Step {
    let depth=q.depth;
    let slot=q.slot;
    let k=id(r.kinds,depth);
    let attempt=Search{..q.search,checks:q.search.checks+1};
    let skip=Step{..q,slot:slot+1,search:attempt};
    if (k!=0 && k!=id(board.kinds,slot)) || attempt.checks>limit {return skip;}
    let used=foldl(g.indices(depth),false,fn(i)=>fn(hit)=>hit || id(q.path,i)==slot);
    if used {return skip;}
    let path=q.path.map_indexed(fn(i)=>fn(x)=>if i==depth {slot} else {x});
    let start=Fit{ok:true,checks:attempt.checks};
    let result=foldl(r.edges,start,fn(p)=>fn(v)=>test(v,p,depth,path,board.edges,limit));
    let search=Search{..attempt,checks:result.checks};
    if !result.ok {return Step{..skip,search:search};}
    return Step{..q,depth:depth+1,slot:0,path:path,search:search};
}
fn advance(board:Board,r:Pattern,q:Step,key:u32,index:u32,limit:u32)->Step {
    if q.depth==length(r.kinds) {
        let old=q.search;
        let total=old.sum+r.weight;
        let choose=s.random(key,old.cursor)*total<r.weight;
        let search=Search{..old,sum:total,cursor:old.cursor+1,rule:if choose {index} else {old.rule},picks:if choose {q.path} else {old.picks}};
        return Step{..q,depth:q.depth-1,slot:id(q.path,q.depth-1)+1,search:search};
    }
    if q.slot==length(board.kinds) {
        if q.depth==0 {return Step{..q,done:true};}
        return Step{..q,depth:q.depth-1,slot:id(q.path,q.depth-1)+1};
    }
    return candidate(board,r,q,limit);
}
fn find(board:Board,r:Pattern,saved:Search,key:u32,index:u32,limit:u32)->Search {
    let start=Step{depth:0,slot:0,path:r.kinds,search:saved,done:false};
    let result=repeat_until(2*limit+4,start,fn(q)=>q.done || q.search.checks>limit,fn(i)=>fn(q)=>advance(board,r,q,key,index,limit));
    return result.search;
}
pub fn pickRule(board:Board,rules:List<Pattern>,key:u32,checks:u32,cursor:u32,limit:u32)->Search {
    let start=Search{rule:length(rules),picks:[],sum:0f64,checks:checks,cursor:cursor};
    let blank=Pattern{kinds:[],edges:[],weight:0f64};
    return foldl(g.indices(length(rules)),start,fn(i)=>fn(q)=>find(board,rules.at_or(i,blank),q,key,i,limit));
}
record Node {id:u32,kind:u32,data:u32,}
record Graph {nodes:List<Node>,edges:List<Edge>,}
record Action {nodes:List<Node>,edges:List<Edge>,matched:List<u32>,remaining:List<u32>,checks:u32,error:u32,}
record Limits {nodes:u32,edges:u32,checks:u32,}
fn node(rows:List<Node>,i:u32)->Node {return rows.at_or(i,Node{id:0,kind:0,data:0});}
fn has(xs:List<u32>,v:u32)->Bool {return foldl(xs,false,fn(i)=>fn(ok)=>ok || i==v);}
fn replacement(old:Node,new:Node)->Node {
    return Node{id:old.id,kind:if new.kind==0 {old.kind} else {new.kind},data:if new.data==0 {old.data} else {new.data}};
}
fn drop(e:Edge,pattern:Pattern,picks:List<u32>,removed:List<u32>)->Bool {
    if has(removed,e.a) || has(removed,e.b) {return true;}
    return foldl(pattern.edges,false,fn(p)=>fn(ok)=>ok || matches(p,id(picks,p.a),id(picks,p.b),e));
}
fn place(edges:List<Edge>,e:Edge)->List<Edge> {
    let before=edges.filter(fn(t)=>t.a==e.a && t.b==e.b && t.kind==e.kind);
    if length(before)==0 {return edges.concat([e]);}
    return edges.map(fn(t)=>if t.a==e.a && t.b==e.b && t.kind==e.kind {e} else {t});
}
fn update(v:Node,rows:List<Node>)->Node {
    return foldl(rows,v,fn(w)=>fn(q)=>if w.id==q.id {replacement(q,w)} else {q});
}
pub fn editGraph(input:Graph,pattern:Pattern,picks:List<u32>,replace:Graph,checks:u32,limit:Limits)->Action {
    let cost=length(input.edges)*2+length(replace.nodes)+length(replace.edges)+length(pattern.edges);
    let blank=Action{nodes:[],edges:[],matched:[],remaining:[],checks:checks,error:1};
    if checks+cost>limit.checks {return blank;}
    let kept=replace.nodes.map(fn(v)=>v.id);
    let removed=picks.filter(fn(i)=>!has(kept,i));
    let fresh=replace.nodes.filter(fn(v)=>!has(picks,v.id));
    if length(input.nodes)+length(fresh)-length(removed)>limit.nodes {return Action{..blank,error:2};}
    let existing=input.nodes.filter(fn(v)=>!has(removed,v.id)).map(fn(v)=>update(v,replace.nodes));
    let surviving=input.edges.filter(fn(e)=>!drop(e,pattern,picks,removed));
    let edges=foldl(replace.edges,surviving,fn(e)=>fn(q)=>place(q,e));
    if length(edges)>limit.edges {return Action{..blank,error:3};}
    return Action{nodes:existing.concat(fresh),edges:edges,matched:picks,remaining:kept,checks:checks+cost,error:0};
}
