module Studio.GeometryRoutesCostsTests;
import "../src/geometry_routes_costs.ink" as t;
import "../src/js_math.ink" as js;

fn seeds()->List<t.Cost> {
    return [t.cost(9,1f64),t.cost(9,0f64),t.cost(2,99f64),t.cost(8,js.infinity()),t.cost(4,js.nan())];
}
fn neighbors(i:u32)->List<t.Cost> {
    if i==9 {return [t.cost(4,1f64),t.cost(3,1f64),t.cost(2,8f64)];}
    if i==3 {return [t.cost(2,1f64),t.cost(5,4f64)];}
    if i==4 {return [t.cost(2,1f64),t.cost(6,2f64)];}
    if i==2 {return [t.cost(5,1f64)];}
    if i==6 || i==5 {return [t.cost(7,1f64)];}
    return [];
}
fn visit(field:t.Field,limit0:f64)->t.Progress<List<u32>> {
    return t.advance<List<u32>>(field,[],fn(i)=>neighbors(i),fn(d,ids)=>d>limit0,fn(ids,e)=>ids.concat([e.i]));
}
fn test_resume()->Bool {
    let start=t.travelCosts(seeds(),20);
    let first=visit(start,1f64);
    let second=visit(first.field,2f64);
    let rest=visit(second.field,js.infinity());
    return start.settled==0 && t.at(start,9)==None && first.status=="ready" && first.state==[9,3,4] &&
        first.field.settled==3 && t.at(first.field,2)==None && second.state==[2] && second.status=="ready" &&
        t.at(second.field,2)==Some(t.Entry{i:2,value:2f64,next:Some(3)}) && rest.status=="exhausted" &&
        rest.state==[5,6,7] && rest.field.settled==7 && t.at(rest.field,7)==Some(t.Entry{i:7,value:4f64,next:Some(5)});
}
fn test_ready_before_budget()->Bool {
    let start=t.travelCosts(seeds(),3);
    let first=visit(start,1f64);
    let blocked=visit(first.field,9f64);
    let exact=visit(t.travelCosts(seeds(),7),js.infinity());
    return first.status=="ready" && first.field.settled==3 && blocked.status=="budget" &&
        blocked.field==first.field && blocked.state==[] && exact.status=="exhausted" && exact.state==[9,3,4,2,5,6,7];
}
fn test_ignored_seeds()->Bool {
    let empty=t.travelCosts([t.cost(3,js.nan()),t.cost(2,js.infinity())],10);
    let limited=t.travelCosts(seeds(),0);
    return visit(empty,js.infinity()).status=="exhausted" && t.at(empty,2)==None &&
        visit(limited,-1f64).status=="ready" && visit(limited,1f64).status=="budget";
}
// The navigation consumer lowers its route bound on each settled
// candidate and still considers equal-cost alternatives.
record Best {cost:f64,first:u32,}
fn candidate(best:Best,e:t.Entry)->Best {
    let lead=if e.i==4 {0.5f64} else {if e.i==3 {2f64} else {js.infinity()}};
    let value=e.value+lead;
    return if value<best.cost {Best{cost:value,first:e.i}} else {best};
}
fn test_origin_bound()->Bool {
    let field=t.travelCosts(seeds(),10);
    let initial=Best{cost:6f64,first:0};
    let front=t.advance<Best>(field,initial,fn(i)=>neighbors(i),fn(d,b)=>d>b.cost,fn(b,e)=>candidate(b,e));
    return front.status=="ready" && front.state==Best{cost:1.5f64,first:4} && front.field.settled==3 &&
        t.at(front.field,4)==Some(t.Entry{i:4,value:1f64,next:Some(9)}) && t.at(front.field,2)==None;
}
