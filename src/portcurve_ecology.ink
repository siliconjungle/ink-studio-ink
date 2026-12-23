module StudioEcology;
import "js_math.ink" as m;
import "js_number.ink" as js;
import "noise.ink" as noise;
import "portcurve_neural.ink" as hashes;

fn ids(n:u32)->List<u32> {return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(v)=>i);}
record Offset {x:f64,z:f64,weight:f64,}
record Kernel {radius:u32,spread:f64,aspect:f64,angle:f64,drift:List<f64>,gaussian:Bool,}
fn exponent(k:Kernel,x:f64,z:f64,c:f64,s:f64)->f64 {
    let a=x-k.drift.at_or(0,0f64);
    let b=z-k.drift.at_or(1,0f64);
    let d=m.hypot_all([(a*c+b*s)/k.aspect,b*c-a*s])/k.spread;
    return if k.gaussian {-0.5f64*d*d} else {-d};
}
fn offsets(k:Kernel)->List<Offset> {
    let c=m.cos(k.angle);
    let s=m.sin(k.angle);
    let r=f64_from_u32(k.radius);
    let rows=ids(k.radius*2+1).map(fn(i)=>f64_from_u32(i)-r);
    var out:Buffer<Offset>=Buffer.empty();
    for z in rows {
        for x in rows {
            if x*x+z*z<=r*r {out=out.push(Offset{x:x,z:z,weight:exponent(k,x,z,c,s)});}
        }
    }
    return out.freeze();
}
fn normalize(rows:List<Offset>,total:f64)->List<Offset> {
    return rows.map(fn(o)=>Offset{x:o.x,z:o.z,weight:o.weight/total});
}
pub fn dispersal(k:Kernel)->List<Offset> {
    let input=offsets(k);
    var peak:f64=-m.infinity();
    for row in input {peak=m.max(peak,row.weight);}
    var weights:Buffer<Offset>=Buffer.empty();
    var total:f64=0f64;
    for row in input {
        let w=m.exp(row.weight-peak);
        if w>=0.000000000001f64 {weights=weights.push(Offset{x:row.x,z:row.z,weight:w});total=total+w;}
    }
    return normalize(weights.freeze(),total);
}

record Species {rates:List<f64>,maturity:u32,lifespan:u32,survival:f64,fecundity:f64,competition:f64,immigration:f64,offsets:List<Offset>,}
record Grid {width:u32,height:u32,available:List<u32>,kinds:List<Species>,origin:u32,limit:u32,}
record Year {cells:List<u32>,ages:List<u32>,draws:u32,work:u32,budget:Bool,}
record History {cells:List<u32>,ages:List<u32>,timeline:List<List<u32>>,work:u32,budget:Bool,}
fn empty()->Species {
    return Species{rates:[],maturity:0,lifespan:0,survival:0f64,fecundity:0f64,competition:0f64,immigration:0f64,offsets:[]};
}
fn totals(cells:List<u32>,kinds:u32)->List<u32> {
    var out:Buffer<u32>=buffer_fill(kinds,0);
    for id in cells {
        if id>0 {
            let n=out.at_or(id-1,0);
            out=out.set(id-1,n+1);
        }
    }
    return out.freeze();
}
fn fertile(s:Species,age:u32)->Bool {return age>=s.maturity && s.fecundity!=0f64;}
fn effort(g:Grid,y:Year)->u32 {
    var total:u32=length(y.cells)*(2*length(g.kinds)+3);
    var i:u32=0;
    for id in y.cells {
        if id>0 {
            let s=g.kinds.at_or(id-1,empty());
            if fertile(s,y.ages.at_or(i,0)) {total=total+length(s.offsets);}
        }
        i=i+1;
    }
    return total;
}
fn deposit(pressure:Buffer<f64>,g:Grid,s:Species,cell:u32)->Buffer<f64> {
    let x=f64_from_u32(rem_or(cell,g.width,0));
    let z=f64_from_u32(quot_or(cell,g.width,0));
    var values:Buffer<f64>=pressure;
    for offset in s.offsets {
        let u=x+offset.x;
        let v=z+offset.z;
        if u>=0f64 && u<f64_from_u32(g.width) && v>=0f64 && v<f64_from_u32(g.height) {
            let i=js.uint32(v)*g.width+js.uint32(u);
            let next=values.at_or(i,0f64)+s.fecundity*offset.weight;
            values=values.set(i,next);
        }
    }
    return values;
}
fn pressure(g:Grid,y:Year,id:u32,s:Species)->List<f64> {
    var values:Buffer<f64>=buffer_fill(length(y.cells),s.immigration);
    var i:u32=0;
    for kind in y.cells {
        if kind==id && fertile(s,y.ages.at_or(i,0)) {values=deposit(values,g,s,i);}
        i=i+1;
    }
    return values.freeze();
}
fn roll(g:Grid,index:u32)->f64 {return noise.fraction(noise.random_word(g.origin,index));}
record Survivor {id:u32,age:u32,draws:u32,resistance:f64,}
fn survive(g:Grid,y:Year,i:u32,draws:u32)->Survivor {
    let id=y.cells.at_or(i,0);
    let age=y.ages.at_or(i,0)+1;
    let s=if id==0 {empty()} else {g.kinds.at_or(id-1,empty())};
    let canLive=id>0 && age<s.lifespan;
    let live=canLive && roll(g,draws)<s.survival*s.rates.at_or(i,0f64);
    return Survivor{id:if live {id} else {0},age:if live {age} else {0},draws:if canLive {draws+1} else {draws},resistance:if live {s.competition} else {0f64}};
}
record Resident {id:u32,age:u32,draws:u32,}
fn compete(g:Grid,fields:List<List<f64>>,p:Survivor,i:u32)->Resident {
    var incoming:f64=0f64;
    var winner:u32=0;
    var draws:u32=p.draws;
    var j:u32=0;
    for rival in g.kinds {
        let amount=fields.at_or(j,[]).at_or(i,0f64)*rival.rates.at_or(i,0f64)*rival.competition;
        if p.id!=j+1 && amount!=0f64 {
            incoming=incoming+amount;
            if roll(g,draws)*incoming<amount {winner=j+1;}
            draws=draws+1;
        }
        j=j+1;
    }
    let replace=winner>0 && roll(g,draws)< -m.expm1(-incoming)*incoming/(incoming+p.resistance);
    return Resident{id:if replace {winner} else {p.id},age:if replace {0} else {p.age},draws:if winner>0 {draws+1} else {draws}};
}
fn resident(g:Grid,y:Year,fields:List<List<f64>>,i:u32,draws:u32)->Resident {
    if g.available.at_or(i,0)==0 {return Resident{id:0,age:0,draws:draws};}
    return compete(g,fields,survive(g,y,i,draws),i);
}
fn advance(g:Grid,y:Year)->Year {
    let work=y.work+effort(g,y);
    if work>g.limit {return Year{cells:y.cells,ages:y.ages,draws:y.draws,work:y.work,budget:true};}
    let fields=g.kinds.map_indexed(fn(j)=>fn(s)=>pressure(g,y,j+1,s));
    var draws:u32=y.draws;
    var cells:Buffer<u32>=Buffer.empty();
    var ages:Buffer<u32>=Buffer.empty();
    for i in ids(length(y.cells)) {
        let p=resident(g,y,fields,i,draws);
        cells=cells.push(p.id);
        ages=ages.push(p.age);
        draws=p.draws;
    }
    return Year{cells:cells.freeze(),ages:ages.freeze(),draws:draws,work:work,budget:false};
}
pub fn seed(units:List<u32>,value:f64)->u32 {
    let h=hashes.signature(units,js.uint32(value));
    return if h==0 {1} else {h};
}
pub fn succession(g:Grid,cells:List<u32>,ages:List<u32>,years:u32)->History {
    var state:Year=Year{cells:cells,ages:ages,draws:0,work:length(cells)*length(g.kinds),budget:false};
    var timeline:Buffer<List<u32>>=Buffer.empty();
    timeline=timeline.push(totals(cells,length(g.kinds)));
    for year in ids(years) {
        if !state.budget {
            state=advance(g,state);
            if !state.budget {timeline=timeline.push(totals(state.cells,length(g.kinds)));}
        }
    }
    return History{cells:state.cells,ages:state.ages,timeline:timeline.freeze(),work:state.work,budget:state.budget};
}
