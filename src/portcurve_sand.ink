module StudioSandpile;
import "portcurve_neural.ink" as hashes;

fn ids(n:u32)->List<u32> {return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(v)=>i);}
pub fn signature(units:List<u32>)->u32 {return hashes.signature(units,2166136261);}
pub fn hex(x:f64,y:f64)->List<f64> {return [x+0.5f64*y,sqrt(3f64)/2f64*y,0f64];}
record Grid {w:u32,h:u32,d:u32,wrap:Bool,hexagonal:Bool,threshold:u32,}
fn neighbor(g:Grid,i:u32,j:u32,allowed:List<u32>)->u32 {
    let x=rem_or(i,g.w,0)+1;
    let y=rem_or(quot_or(i,g.w,0),g.h,0)+1;
    let z=quot_or(i,g.w*g.h,0)+1;
    let a=if j==0 || (g.hexagonal && j==4) {x+1} else {if j==2 || (g.hexagonal && j==5) {x-1} else {x}};
    let b=if j==1 || (g.hexagonal && j==4) {y-1} else {if j==3 || (g.hexagonal && j==5) {y+1} else {y}};
    let c=if g.hexagonal || j<4 {z} else {if j==4 {z+1} else {z-1}};
    if !g.wrap && (a==0 || b==0 || c==0 || a>g.w || b>g.h || c>g.d) {return length(allowed);}
    let target=rem_or(a+g.w-1,g.w,0)+g.w*(rem_or(b+g.h-1,g.h,0)+g.h*rem_or(c+g.d-1,g.d,0));
    return if allowed.at_or(target,0)==1 {target} else {length(allowed)};
}

record Drop {i:u32,amount:f64,}
record Deposit {grains:List<f64>,frontier:List<u32>,placed:f64,drained:f64,}
pub fn deposit(prior:List<f64>,allowed:List<u32>,drops:List<Drop>,threshold:f64)->Deposit {
    var grains:Buffer<f64>=Buffer.empty();
    for amount in prior {grains=grains.push(amount);}
    var placed:f64=0f64;
    var drained:f64=0f64;
    for drop in drops {
        if allowed.at_or(drop.i,0)==1 {
            let value=grains.at_or(drop.i,0f64)+drop.amount;
            grains=grains.set(drop.i,value);
            placed=placed+drop.amount;
        } else {drained=drained+drop.amount;}
    }
    let values=grains.freeze();
    return Deposit{grains:values,frontier:unstable(values,threshold),placed:placed,drained:drained};
}
pub fn links(g:Grid,allowed:List<u32>)->List<List<u32>> {
    let slots=ids(g.threshold);
    return ids(length(allowed)).map(fn(i)=>slots.map(fn(j)=>neighbor(g,i,j,allowed)));
}
pub fn unstable(grains:List<f64>,threshold:f64)->List<u32> {
    var frontier:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for amount in grains {
        if amount>=threshold {frontier=frontier.push(i);}
        i=i+1;
    }
    return frontier.freeze();
}
record Cell {grains:f64,topplings:f64,last:f64,marked:Bool,}
fn blank()->Cell {return Cell{grains:0f64,topplings:0f64,last:0f64,marked:false};}
record Ledger {grains:List<f64>,topplings:List<f64>,lastToppled:List<f64>,frontier:List<u32>,tick:f64,totalTopplings:f64,}
record Avalanche {state:Ledger,lost:f64,waves:u32,budget:Bool,valid:Bool,}
fn collect(rows:List<Cell>,frontier:List<u32>,tick:f64,total:f64)->Ledger {
    return Ledger{grains:rows.map(fn(c)=>c.grains),topplings:rows.map(fn(c)=>c.topplings),
        lastToppled:rows.map(fn(c)=>c.last),frontier:frontier,tick:tick,totalTopplings:total};
}
fn initialize(s:Ledger)->List<Cell> {
    return s.grains.map_indexed(fn(i)=>fn(amount)=>Cell{grains:amount,topplings:s.topplings.at_or(i,0f64),
        last:s.lastToppled.at_or(i,0f64),marked:false});
}
record Progress {used:u32,done:u32,total:f64,budget:Bool,valid:Bool,}
fn nextProgress(p:Progress,n:u32,threshold:u32,maxWork:u32,tick:f64)->Progress {
    if p.budget || !p.valid || n==0 {return p;}
    let cost=n*(threshold+1);
    if p.used+cost>maxWork {return Progress{..p,budget:true};}
    let total=p.total+f64_from_u32(n);
    return Progress{..p,used:p.used+cost,done:p.done+1,total:total,valid:tick<=9007199254740991f64 && total<=9007199254740991f64};
}
record Run {cells:Buffer<Cell>,frontier:List<u32>,lost:f64,progress:Progress,}
record Work {cells:Buffer<Cell>,changed:Buffer<u32>,lost:f64,}
fn touch(work:Work,i:u32,cell:Cell)->Work {
    let changed=if cell.marked {work.changed} else {work.changed.push(i)};
    return Work{changed:changed,cells:work.cells.set(i,Cell{..cell,marked:true}),lost:work.lost};
}
fn distribute(work:Work,i:u32,size:u32)->Work {
    if i>=size {return Work{..work,lost:work.lost+1f64};}
    let c=work.cells.at_or(i,blank());
    return touch(work,i,Cell{..c,grains:c.grains+1f64});
}
fn topple(work:Work,i:u32,links:List<List<u32>>,threshold:u32,tick:f64)->Work {
    let c=work.cells.at_or(i,blank());
    let first=touch(work,i,Cell{..c,grains:c.grains-f64_from_u32(threshold),topplings:c.topplings+1f64,last:tick});
    return foldl(links.at_or(i,[]),first,fn(j)=>fn(w)=>distribute(w,j,length(links)));
}
fn wave(run:Run,links:List<List<u32>>,threshold:u32,maxWork:u32,tick:f64)->Run {
    let progress=nextProgress(run.progress,length(run.frontier),threshold,maxWork,tick);
    if progress.budget || !progress.valid {return Run{..run,progress:progress};}
    let start=Work{cells:run.cells,changed:Buffer.empty(),lost:run.lost};
    let result=foldl(run.frontier,start,fn(i)=>fn(w)=>topple(w,i,links,threshold,tick));
    var cells:Buffer<Cell>=result.cells;
    var active:Buffer<u32>=Buffer.empty();
    for i in result.changed.freeze() {
        let cell=cells.at_or(i,blank());
        cells=cells.set(i,Cell{..cell,marked:false});
        if cell.grains>=f64_from_u32(threshold) {active=active.push(i);}
    }
    return Run{cells:cells,frontier:active.freeze(),lost:result.lost,progress:progress};
}
pub fn advance(s:Ledger,links:List<List<u32>>,threshold:u32,waves:u32,maxWork:u32)->Avalanche {
    var cells:Buffer<Cell>=Buffer.empty();
    for cell in initialize(s) {cells=cells.push(cell);}
    let p=Progress{used:0,done:0,total:s.totalTopplings,budget:false,valid:true};
    let initial=Run{cells:cells,frontier:s.frontier,lost:0f64,progress:p};
    let final=repeat_until(waves,initial,fn(r)=>length(r.frontier)==0 || r.progress.budget || !r.progress.valid,
        fn(i)=>fn(r)=>wave(r,links,threshold,maxWork,s.tick+f64_from_u32(i)+1f64));
    let progress=final.progress;
    let state=collect(final.cells.freeze(),final.frontier,s.tick+f64_from_u32(progress.done),progress.total);
    return Avalanche{state:state,lost:final.lost,waves:progress.done,budget:progress.budget,valid:progress.valid};
}
