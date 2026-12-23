module StudioWorldPhysics;
import "js_math.ink" as m;
import "rig.ink" as r;
import "js_number.ink" as number;
import "portworld_raised.ink" as raised;
import "portworld_core.ink" as core;

pub fn identifier(s:String)->Bool {return core.identifier(s);}
pub fn allowed(keys:List<String>,names:List<String>)->Bool {return core.allowed(keys,names);}
pub fn path_key(s:String)->Bool {return core.path_key(s);}
pub fn child_path(p:String,key:String,array:Bool)->String {return core.child_path(p,key,array);}
pub fn comparable(a:Bool,b:Bool,same:Bool,n:u32,k:u32)->Bool {return core.comparable(a,b,same,n,k);}

// The air balance and tracer equations use unscaled partial pivoting.
// Store the multipliers below the diagonal and reuse the same factor for
// all species, preserving the order of the forward and backward passes.
record Factor {matrix:List<f64>,order:List<u32>,indices:List<u32>,}
record Pivot {a:Buffer<f64>,order:Buffer<u32>,}
fn zeros(n:u32)->Buffer<f64> {return buffer_fill(n,0f64);}
fn range(n:u32)->List<u32> {return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(x)=>i);}
fn eliminate(p:Pivot,rows:List<u32>,i:u32,selected:u32)->Pivot {
    let n=length(rows);
    let top=p.order.at_or(selected,0);
    let old=p.order.at_or(i,0);
    let order=p.order.set(i,top).set(selected,old);
    var a:Buffer<f64>=p.a;
    let diagonal=a.at_or(top*n+i,0f64);
    for j in rows {
        let offset=order.at_or(j,0)*n;
        let value=a.at_or(offset+i,0f64);
        if j>i&&value!=0f64 {
            let weight=value/diagonal;
            a=a.set(offset+i,weight);
            for k in rows {
                if k>i {
                    let updated=a.at_or(offset+k,0f64)-weight*a.at_or(top*n+k,0f64);
                    a=a.set(offset+k,updated);
                }
            }
        }
    }
    return Pivot{a:a,order:order};
}
fn pivot(p:Pivot,rows:List<u32>,i:u32)->Pivot {
    let n=length(rows);
    var selected:u32=i;
    for j in rows {
        if j>i&&m.abs(p.a.at_or(p.order.at_or(j,0)*n+i,0f64))>m.abs(p.a.at_or(p.order.at_or(selected,0)*n+i,0f64)) {
            selected=j;
        }
    }
    return eliminate(p,rows,i,selected);
}
fn factor(a:Buffer<f64>,rows:List<u32>)->Factor {
    var state:Pivot=Pivot{a:a,order:buffer(rows)};
    for i in rows {state=pivot(state,rows,i);}
    return Factor{matrix:state.a.freeze(),order:state.order.freeze(),indices:rows};
}
fn solve(lu:Factor,rhs:List<f64>)->List<f64> {
    let n=length(lu.order);
    var values:Buffer<f64>=zeros(n);
    for i in lu.indices {
        let row=lu.order.at_or(i,0);
        var sum:f64=rhs.at_or(row,0f64);
        for j in lu.indices {
            if j<i {sum=sum-lu.matrix.at_or(row*n+j,0f64)*values.at_or(j,0f64);}
        }
        values=values.set(i,sum);
    }
    for k in lu.indices {
        let i=n-1-k;
        let offset=lu.order.at_or(i,0)*n;
        var sum:f64=values.at_or(i,0f64);
        for j in lu.indices {
            if j>i {sum=sum-lu.matrix.at_or(offset+j,0f64)*values.at_or(j,0f64);}
        }
        values=values.set(i,sum/lu.matrix.at_or(offset+i,0f64));
    }
    return values.freeze();
}
record Vent {a:u32,b:u32,g:f64,open:f64,drive:f64,}
record Balance {a:Buffer<f64>,rhs:Buffer<f64>,}
fn include(state:Balance,n:u32,i:u32,j:u32,g:f64,drive:f64)->Balance {
    if i>=n {return state;}
    let diag=state.a.at_or(i*n+i,0f64)+g;
    let rhs=state.rhs.at_or(i,0f64)-drive;
    var a:Buffer<f64>=state.a.set(i*n+i,diag);
    if j<n {
        let next=a.at_or(i*n+j,0f64)-g;
        a=a.set(i*n+j,next);
    }
    return Balance{a:a,rhs:state.rhs.set(i,rhs)};
}
fn pin(state:Balance,rows:List<u32>,groups:List<u32>)->Balance {
    let n=length(rows);
    var used:Buffer<Bool>=buffer_fill(n+1,false).set(groups.at_or(n,n),true);
    var a:Buffer<f64>=state.a;
    var rhs:Buffer<f64>=state.rhs;
    for i in rows {
        let group=groups.at_or(i,n);
        if !used.at_or(group,true) {
            for j in rows {a=a.set(i*n+j,if j==i {1f64} else {0f64});}
            rhs=rhs.set(i,0f64);
            used=used.set(group,true);
        }
    }
    return Balance{a:a,rhs:rhs};
}
fn pressures(rows:List<u32>,vents:List<Vent>)->List<f64> {
    let n=length(rows);
    var state:Balance=Balance{a:zeros(n*n),rhs:zeros(n)};
    var groups:List<u32>=range(n+1);
    for v in vents {
        if v.open!=0f64&&!is_nan(v.open) {
            let left=groups.at_or(v.a,groups.at_or(n,n));
            let right=groups.at_or(v.b,groups.at_or(n,n));
            if left!=right {groups=groups.map(fn(x)=>if x==right {left} else {x});}
            let g=raised.conductance(v.open,v.g);
            state=include(state,n,v.a,v.b,g,v.drive);
            state=include(state,n,v.b,v.a,g,-v.drive);
        }
    }
    let anchored=pin(state,rows,groups);
    return solve(factor(anchored.a,rows),anchored.rhs.freeze());
}
record Airflow {pressure:List<f64>,flow:List<f64>,}
fn vent_flow(v:Vent,p:List<f64>)->f64 {
    let value=v.drive+raised.conductance(v.open,v.g)*(p.at_or(v.a,0f64)-p.at_or(v.b,0f64));
    return if m.abs(value)<1e-10f64 {0f64} else {value};
}
pub fn airflow(n:u32,vents:List<Vent>)->Airflow {
    let pressure=pressures(range(n),vents);
    return Airflow{pressure:pressure,flow:vents.map(fn(v)=>vent_flow(v,pressure))};
}

record Exchange {a:u32,b:u32,amount:f64,}
record Mixing {matrix:Buffer<f64>,external:Buffer<Exchange>,}
fn pass(state:Mixing,n:u32,a:u32,b:u32,rate:f64,dt:f64)->Mixing {
    if rate==0f64||is_nan(rate) {return state;}
    let amount=raised.passAmount(rate,dt);
    var matrix:Buffer<f64>=state.matrix;
    var external:Buffer<Exchange>=state.external;
    if a<n {
        let diag=matrix.at_or(a*n+a,0f64)+amount;
        matrix=matrix.set(a*n+a,diag);
        if b<n {
            let value=matrix.at_or(b*n+a,0f64)-amount;
            matrix=matrix.set(b*n+a,value);
        }
    }
    if a>=n||b>=n {external=external.push(Exchange{a:a,b:b,amount:amount});}
    return Mixing{matrix:matrix,external:external};
}
record Tracer {stock:List<f64>,emissions:List<f64>,decay:f64,storage:String,}
record Ledger {stock:List<f64>,emitted:f64,imported:f64,exported:f64,removed:f64,}
// The JS source uses stock.map() for the right-hand side, so array
// element conversion also occurs after each exterior contribution.
fn store(x:f64,storage:String)->f64 {
    if storage=="double" {return x;}
    if storage=="Float32Array" {return f64_from_f32(f32_from_f64(x));}
    if storage=="Uint8ClampedArray" {
        if is_nan(x)||x<=0f64 {return 0f64;}
        if x>=255f64 {return 255f64;}
        let lower=floor(x);
        if x-lower==0.5f64&&rem_or(number.uint32(lower),2,0)==0 {return lower;}
        return number.round(x);
    }
    if storage=="Int32Array" {return f64_from_i32(number.int32(x));}
    let word=number.uint32(x);
    if storage=="Uint32Array" {return f64_from_u32(word);}
    let size:u32=if storage=="Int8Array"||storage=="Uint8Array" {256} else {65536};
    let low=rem_or(word,size,0);
    let signed=storage=="Int8Array"||storage=="Int16Array";
    return if signed&&low>=wrapping_shr(size,1) {f64_from_u32(low)-f64_from_u32(size)} else {f64_from_u32(low)};
}
record Supply {rhs:List<f64>,imported:f64,}
fn supply(t:Tracer,n:u32,external:List<Exchange>,outside:List<List<f64>>,j:u32)->Supply {
    var rhs:Buffer<f64>=buffer(t.stock.map_indexed(fn(i)=>fn(v)=>store(v+t.emissions.at_or(i,m.nan()),t.storage)));
    var imported:f64=0f64;
    for e in external {
        if e.a>=n {
            let amount=e.amount*outside.at_or(e.a-n,[]).at_or(j,m.nan());
            if e.b<n {
                let value=store(rhs.at_or(e.b,0f64)+amount,t.storage);
                rhs=rhs.set(e.b,value);
            }
            imported=imported+amount;
        }
    }
    return Supply{rhs:rhs.freeze(),imported:imported};
}
fn tracer(lu:Factor,volumes:List<f64>,external:List<Exchange>,outside:List<List<f64>>,t:Tracer,j:u32,dt:f64)->Ledger {
    let n=length(volumes);
    let source=supply(t,n,external,outside,j);
    let concentration=solve(lu,source.rhs);
    var exported:f64=0f64;
    for e in external {
        if e.b>=n {exported=exported+e.amount*concentration.at_or(e.a,m.nan());}
    }
    let loss=raised.decayLoss(t.decay,dt);
    var next:Buffer<f64>=Buffer.empty();
    var removed:f64=0f64;
    for i in lu.indices {
        let amount=m.max(0f64,concentration.at_or(i,0f64))*volumes.at_or(i,0f64);
        let deposit=raised.deposit(amount,loss);
        removed=removed+deposit;
        next=next.push(amount-deposit);
    }
    let emitted=foldl(t.emissions,0f64,fn(value)=>fn(total)=>total+value);
    return Ledger{stock:next.freeze(),emitted:emitted,imported:source.imported,exported:exported,removed:removed};
}
pub fn transport(volumes:List<f64>,outside:List<List<f64>>,vents:List<Vent>,tracers:List<Tracer>,dt:f64)->List<Ledger> {
    let n=length(volumes);
    let indices=range(n);
    var matrix:Buffer<f64>=zeros(n*n);
    for i in indices {matrix=matrix.set(i*n+i,volumes.at_or(i,0f64));}
    var state:Mixing=Mixing{matrix:matrix,external:Buffer.empty()};
    for v in vents {
        let exchange=v.g*v.open;
        state=pass(state,n,v.a,v.b,exchange+m.max(0f64,v.drive),dt);
        state=pass(state,n,v.b,v.a,exchange+m.max(0f64,-v.drive),dt);
    }
    let lu=factor(state.matrix,indices);
    let external=state.external.freeze();
    return tracers.map_indexed(fn(j)=>fn(t)=>tracer(lu,volumes,external,outside,t,j,dt));
}

// The diagnostics recorder stores user-defined evidence in the host.
// Rank and replacement decisions are made before copying that evidence.
record Rank {severity:String,weight:f64,value:f64,}
record Decision {replace:Bool,retain:Bool,skip:Bool,weight:f64,}
fn priority(s:String)->u32 {
    if s=="error" {return 2;}
    return if s=="warning" {1} else {0};
}
pub fn outranks(a:Rank,b:Rank)->Bool {
    return priority(a.severity)>priority(b.severity)||(a.severity==b.severity&&
        (a.weight>b.weight||(a.weight==b.weight&&m.abs(a.value)>m.abs(b.value))));
}
pub fn classify(value:f64,bound:f64,limit:Bool,near:f64)->String {
    if m.abs(value)>bound {return "error";}
    return if limit&&bound>0f64&&value>=bound*near {"warning"} else {"pass"};
}
pub fn decide(severity:String,value:f64,bound:f64,previous:List<Rank>,tail:List<Rank>,full:Bool,first:Bool)->Decision {
    let weight=raised.weight(bound,value);
    let rank=Rank{severity:severity,weight:weight,value:value};
    let replace=length(previous)==0||outranks(rank,previous.at_or(0,rank));
    let retain=severity!="pass"&&(!full||outranks(rank,tail.at_or(0,rank)));
    return Decision{replace:replace,retain:retain,skip:!replace&&!retain&&(first||severity=="pass"),weight:weight};
}
pub fn insert_at(rank:Rank,rows:List<Rank>)->u32 {
    var i:u32=0;
    var index:u32=length(rows);
    for row in rows {
        if index==length(rows)&&outranks(rank,row) {index=i;}
        i=i+1;
    }
    return index;
}
pub fn status(severities:List<String>,first:Bool)->String {
    var failed:Bool=false;
    for s in severities {failed=failed||s=="error";}
    if failed {return "error";}
    return if first {"warning"} else {"pass"};
}
pub fn threshold(absolute:f64,relative:f64,scale:f64)->f64 {return m.max(absolute,relative*scale);}
record Remap {source:f64,target:f64,sourceScale:f64,targetScale:f64,}
pub fn remap(input:f64,moved:f64,escaped:f64,initialized:f64,output:f64)->Remap {
    let base=m.max(m.abs(input),m.abs(escaped));
    return Remap{source:raised.sourceBalanceError(input,moved,escaped,initialized,output),
        target:raised.balanceError(input,moved,escaped,initialized,output),
        sourceScale:m.max(base,m.abs(moved)),targetScale:m.max(base,m.max(m.abs(output),m.abs(initialized)))};
}
pub fn within(value:f64,lo:f64,hi:f64)->Bool {return is_finite(value)&&value>=lo&&value<=hi;}
pub fn nonnegative(value:f64)->Bool {return is_finite(value)&&value>=0f64;}
pub fn coupling(active:Bool,iterations:f64,links:u32)->Bool {
    return if active {iterations>0f64&&links>0} else {iterations==0f64&&links==0};
}
pub fn atmosphere_options(factor:f64,strength:f64,frequency:f64,flow:f64,budget:f64)->Bool {
    return within(factor,2f64,4f64)&&factor==floor(factor)&&within(strength,0f64,1f64)&&
        within(frequency,0.1f64,10f64)&&within(flow,0f64,2f64)&&within(budget,1f64,260000f64)&&budget==floor(budget);
}

// Follow each distinct target upstream. Check cycles before chain length,
// then fill cached costs from the upstream end so failure names are stable.
record Link {source:u32,count:f64,}
record Path {nodes:List<u32>,cursor:u32,error:u32,}
record Budget {depth:u32,cost:f64,}
record Check {error:u32,index:u32,}
fn upstream(links:List<Link>,budgets:List<Budget>,target:u32)->Path {
    var nodes:Buffer<u32>=Buffer.empty();
    var cursor:u32=target;
    var error:u32=0;
    var count:u32=0;
    for i in 0..13 {
        if error==0&&cursor<length(links)&&budgets.at_or(cursor,Budget{depth:0,cost:1f64}).depth==0 {
            var cycle:Bool=false;
            for j in 0..12 {
                if j<count&&nodes.at_or(j,0)==cursor {cycle=true;}
            }
            if cycle {error=1;} else {
                if count==12 {error=2;} else {
                    nodes=nodes.push(cursor);
                    count=count+1;
                    cursor=links.at_or(cursor,Link{source:0,count:0f64}).source;
                }
            }
        }
    }
    return Path{nodes:nodes.freeze(),cursor:cursor,error:error};
}
record BudgetState {budgets:List<Budget>,failure:Check,}
fn check_path(links:List<Link>,state:BudgetState,target:u32)->BudgetState {
    let path=upstream(links,state.budgets,target);
    if path.error!=0 {
        let failure=Check{error:path.error,index:if path.error==1 {path.cursor} else {target}};
        return BudgetState{budgets:state.budgets,failure:failure};
    }
    if length(path.nodes)==0 {return state;}
    var budget:Budget=state.budgets.at_or(path.cursor,Budget{depth:0,cost:1f64});
    var next:Buffer<Budget>=buffer(state.budgets);
    var failure:Check=state.failure;
    var k:u32=length(path.nodes);
    for node in path.nodes {
        k=k-1;
        let index=path.nodes.at_or(k,0);
        let count=links.at_or(index,Link{source:0,count:0f64}).count;
        budget=Budget{depth:budget.depth+1,cost:budget.cost*count};
        if failure.error==0&&!(budget.depth<=12&&budget.cost<=4096f64) {failure=Check{error:3,index:index};}
        next=next.set(index,budget);
    }
    return BudgetState{budgets:next.freeze(),failure:failure};
}
pub fn relay_check(links:List<Link>)->Check {
    let blank=Budget{depth:0,cost:1f64};
    let start=BudgetState{budgets:buffer_fill(length(links),blank).freeze(),failure:Check{error:0,index:0}};
    let end=repeat_until(length(links),start,fn(s)=>s.failure.error!=0,fn(i)=>fn(s)=>check_path(links,s,i));
    return end.failure;
}
record Axis {present:Bool,padded:Bool,low:f64,high:f64,min:f64,max:f64,}
record Area {min:List<f64>,max:List<f64>,valid:Bool,}
pub fn affected(axes:List<Axis>,radius:f64,domain:Bool)->Area {
    var lo:Buffer<f64>=Buffer.empty();
    var hi:Buffer<f64>=Buffer.empty();
    var valid:Bool=true;
    for axis in axes {
        let padding=if axis.padded {radius} else {0f64};
        let a=if axis.present {axis.low-padding} else {-m.infinity()};
        let b=if axis.present {axis.high+padding} else {m.infinity()};
        let left=if domain {m.max(axis.min,a)} else {a};
        let right=if domain {m.min(axis.max,b)} else {b};
        valid=valid&&!(left>right);
        lo=lo.push(left);
        hi=hi.push(right);
    }
    return Area{min:lo.freeze(),max:hi.freeze(),valid:valid};
}

// Sparse volume refinement operates on seven channels: density, heat
// relative to ambient, fuel, vapor, and the three velocity components.
record Refinement {factor:f64,strength:f64,frequency:f64,flow:f64,time:f64,width:f64,phase:List<f64>,}
record Child {address:List<f64>,offset:List<f64>,}
record Sample {fine:List<f64>,density:f64,id:f64,}
record FineCell {id:f64,row:List<f64>,}
record Detail {sum:f64,count:f64,peak:f64,}
record Refined {cells:List<FineCell>,detail:Detail,}
fn phase(key:String,seed:f64)->f64 {
    var h:u32=number.uint32(seed);
    for i in 0..8 {
        let ch=string_byte_at(key,i).fold(fn(x)=>x,fn(unit)=>0);
        h=word_narrow_u64_to_u32(word_widen_u32_to_u64(h^ch)*16777619);
    }
    return f64_from_u32(h)/4294967296f64*6.283185307179586f64;
}
pub fn phases(seed:f64)->List<f64> {return [phase("detail/0",seed),phase("detail/1",seed),phase("detail/2",seed)];}
fn get(row:List<f64>,k:u32)->f64 {return row.at_or(k,0f64);}
fn address(key:f64,nx:f64,ny:f64)->List<f64> {
    let y=floor(key/nx);
    return [key-floor(key/nx)*nx,y-floor(y/ny)*ny,floor(key/(nx*ny))];
}
fn flat(p:List<f64>,size:List<f64>)->f64 {
    return get(p,0)+get(size,0)*(get(p,1)+get(size,1)*get(p,2));
}
pub fn brick_key(slot:f64,b:f64,at:List<f64>,size:List<f64>)->f64 {
    let local=address(slot,b,b);
    return flat(local.map_indexed(fn(i)=>fn(x)=>x+b*get(at,i)),size);
}
pub fn coarse_position(key:f64,size:List<f64>)->List<f64> {return address(key,get(size,0),get(size,1));}
pub fn child_count(count:f64,factor:f64)->f64 {return count*factor*factor*factor;}
pub fn children(factor:f64)->List<Child> {
    let n=number.uint32(child_count(1f64,factor));
    return range(n).map(fn(i)=>child(f64_from_u32(i),factor));
}
fn child(key:f64,factor:f64)->Child {
    let pos=address(key,factor,factor);
    return Child{address:pos,offset:pos.map(fn(x)=>(x+0.5f64)/factor-0.5f64)};
}
fn slope(row:List<f64>,before:List<f64>,after:List<f64>)->List<f64> {
    return row.map_indexed(fn(k)=>fn(x)=>raised.minmod(x-get(before,k),get(after,k)-x));
}
fn reconstruct(row:List<f64>,slopes:List<List<f64>>,offset:List<f64>,k:u32)->f64 {
    var total:f64=0f64;
    for i in 0..3 {total=total+get(offset,i)*get(slopes.at_or(i,[]),k);}
    return get(row,k)+total;
}
fn perturb(row:List<f64>,base:List<f64>,strength:f64,angles:List<f64>)->List<f64> {
    let x=m.sin(get(angles,0));
    let y=m.sin(get(angles,1));
    let z=m.sin(get(angles,2));
    let n=raised.turbulence(x,y,z,angles);
    let amount=strength*n*(0.58f64+0.42f64*(1f64-raised.scale(get(row,0),0f64,1f64)));
    let fuel=m.min(1f64,get(row,0)+get(row,2)+get(row,3));
    return [get(base,0)*(1f64+amount),get(base,1)+get(row,1)*amount*0.30f64,
        get(base,2)*(1f64+amount*0.55f64),get(base,3)*(1f64+amount*0.37f64),
        get(base,4)+strength*(z-y)*0.18f64*fuel,get(base,5)+strength*(x-z)*0.18f64*fuel,
        get(base,6)+strength*(y-x)*0.18f64*fuel];
}
fn child_sample(settings:Refinement,p:List<f64>,size:List<f64>,row:List<f64>,slopes:List<List<f64>>,c:Child)->Sample {
    let angles=p.map_indexed(fn(i)=>fn(x)=>(x+get(c.offset,i)-get(row,i+4)*settings.time*settings.flow/settings.width)
        *settings.frequency+get(settings.phase,i));
    let base=row.map_indexed(fn(k)=>fn(value)=>reconstruct(row,slopes,c.offset,k));
    let index=c.address.map_indexed(fn(i)=>fn(x)=>get(p,i)*settings.factor+x);
    return Sample{fine:perturb(row,base,settings.strength,angles),density:m.max(0f64,get(base,0)),id:flat(index,size)};
}
fn conserve(x:f64,base:f64,mean:f64,k:u32)->f64 {
    if k==0||k==2||k==3 {return if mean>0f64 {m.max(0f64,x*base/mean)} else {0f64};}
    return x+base-mean;
}
fn normalize(samples:List<Sample>,row:List<f64>,initial:Detail)->Refined {
    let count=f64_from_u32(length(samples));
    var sums:List<f64>=zeros(7).freeze();
    for sample in samples {
        sums=sums.map_indexed(fn(k)=>fn(x)=>x+get(sample.fine,k)/count);
    }
    let means=sums;
    var detail:Detail=initial;
    var out:Buffer<FineCell>=Buffer.empty();
    for sample in samples {
        let fine=sample.fine.map_indexed(fn(k)=>fn(x)=>conserve(x,get(row,k),get(means,k),k));
        if get(row,0)!=0f64 {
            let diff=get(fine,0)-sample.density;
            detail=Detail{sum:detail.sum+diff*diff,count:detail.count+1f64,peak:m.max(detail.peak,get(fine,0))};
        }
        if foldl(fine,false,fn(x)=>fn(any)=>any||x!=0f64) {out=out.push(FineCell{id:sample.id,row:fine});}
    }
    return Refined{cells:out.freeze(),detail:detail};
}
pub fn refine(settings:Refinement,p:List<f64>,size:List<f64>,row:List<f64>,neighbors:List<List<f64>>,
    children:List<Child>,initial:Detail)->Refined {
    let slopes=range(3).map(fn(i)=>slope(row,neighbors.at_or(i*2,[]),neighbors.at_or(i*2+1,[])));
    let samples=children.map(fn(c)=>child_sample(settings,p,size,row,slopes,c));
    return normalize(samples,row,initial);
}
record Mass {coarse:f64,refined:f64,absoluteError:f64,relativeError:f64,}
pub fn mass(from:f64,to:f64,before:f64,after:f64)->Mass {
    let coarse=from*m.pow(before,3f64);
    let refined=to*m.pow(after,3f64);
    let delta=refined-coarse;
    return Mass{coarse:coarse,refined:refined,absoluteError:delta,relativeError:if coarse!=0f64 {delta/coarse} else {0f64}};
}
pub fn rms(sum:f64,count:f64)->f64 {return sqrt(sum/m.max(1f64,count));}
pub fn totals(rows:List<List<f64>>)->List<f64> {
    var sums:List<f64>=zeros(4).freeze();
    for row in rows {sums=sums.map_indexed(fn(k)=>fn(x)=>x+get(row,k));}
    return sums;
}

// Audio travel times are evaluated at emission and reception. The session
// owns its clock entries in JS so IDs and caller-provided velocities keep
// their object identities.
pub fn medium(scale:f64,speed:f64)->f64 {return speed/scale;}
pub fn audio_valid(delay:f64,doppler:f64,seconds:f64,cents:f64)->Bool {
    return within(delay,0f64,4f64)&&within(doppler,0f64,4f64)&&within(seconds,0f64,30f64)&&within(cents,0f64,2400f64);
}
record Sound {delayScale:f64,dopplerScale:f64,maxDelay:f64,maxShiftCents:f64,}
record Motion {delta:r.Point,vs:r.Point,vl:r.Point,}
record Route {first:r.Point,last:r.Point,depart:Bool,arrive:Bool,timed:Bool,seconds:f64,}
record Reading {motion:Motion,delaySeconds:f64,travelSeconds:f64,rateScale:f64,cents:f64,apparent:r.Point,}
fn advance(p:r.Point,v:r.Point,dt:f64)->r.Point {return r.add(p,r.scale(v,dt));}
fn bounded(v:r.Point,speed:f64)->r.Point {
    let size=core.magnitude(v);
    let maximum=speed*0.9f64;
    return if size>maximum {r.scale(v,maximum/size)} else {v};
}
fn unit(v:r.Point)->r.Point {
    let size=core.magnitude(v);
    return if size>1e-9f64 {r.point(v.x/size,v.y/size,v.z/size)} else {r.zero()};
}
fn travel(delta:r.Point,v:r.Point,speed:f64)->f64 {
    return raised.travelRoot(r.dot(delta,v),speed*speed-r.dot(v,v),r.dot(delta,delta));
}
fn delay(seconds:f64,config:Sound)->f64 {
    return raised.delay(seconds,raised.Shape_delay_0{maxDelay:config.maxDelay,delayScale:config.delayScale});
}
pub fn delay_at(motion:Motion,route:Route,seconds:f64,speed:f64,config:Sound)->f64 {
    let earlier=advance(motion.delta,r.sub(motion.vs,motion.vl),seconds);
    let elapsed=if route.timed {route.seconds} else {travel(earlier,motion.vl,speed)};
    return delay(elapsed,config);
}
fn shift(speed:f64,vs:r.Point,vl:r.Point,departure:r.Point,arrival:r.Point,config:Sound)->f64 {
    let raw=(speed-r.dot(vl,arrival))/(speed-r.dot(vs,departure));
    return m.max(-config.maxShiftCents,m.min(config.maxShiftCents,1200f64*m.log2(raw)*config.dopplerScale));
}
pub fn sound(speed:f64,config:Sound,source:r.Point,ear:r.Point,emitter:r.Point,listener:r.Point,route:Route,lag:f64,receiving:Bool)->Reading {
    let vs=bounded(emitter,speed);
    let vl=bounded(listener,speed);
    let delta=r.sub(advance(ear,vl,-lag),advance(source,vs,-lag));
    let v=if receiving {vs} else {vl};
    let flight=travel(delta,v,speed);
    let elapsed=if route.timed {route.seconds} else {flight};
    let direction=advance(delta,v,flight);
    let departure=unit(if route.depart {r.sub(route.first,source)} else {direction});
    let arrival=unit(if route.arrive {r.sub(ear,route.last)} else {direction});
    let cents=shift(speed,vs,vl,departure,arrival,config);
    let seconds=delay(elapsed,config);
    return Reading{motion:Motion{delta:delta,vs:vs,vl:vl},delaySeconds:seconds,travelSeconds:elapsed,
        rateScale:raised.rateScale(cents),cents:cents,apparent:advance(source,vs,-seconds)};
}
record Estimate {valid:Bool,v:r.Point,}
pub fn estimate(speed:f64,now:f64,previous:f64,p:r.Point,prior:r.Point)->Estimate {
    let dt=now-previous;
    let offset=r.sub(p,prior);
    let valid=dt>0f64&&dt<=1f64&&core.magnitude(offset)<=speed*0.9f64*dt;
    return Estimate{valid:valid,v:if valid {r.scale(offset,1f64/dt)} else {r.zero()}};
}
record Clock {first:f64,offset:f64,time:f64,rate:f64,}
pub fn initial_clock(first:f64,offset:f64,now:f64,base:f64,rate:f64,cents:f64,flight:f64,config:Sound)->Clock {
    let physical=config.delayScale==1f64&&config.dopplerScale==1f64&&m.abs(cents)<config.maxShiftCents&&flight<=config.maxDelay;
    let phase=if physical {m.max(0f64,now-flight)*base} else {m.max(0f64,now-first)*rate};
    return Clock{first:first,offset:offset+phase,time:now,rate:rate};
}
pub fn advance_clock(c:Clock,now:f64,rate:f64)->Clock {
    let delta=m.max(0f64,now-m.max(c.time,c.first));
    return Clock{first:c.first,offset:c.offset+c.rate*delta,time:now,rate:rate};
}
pub fn remaining(first:f64,now:f64)->f64 {return m.max(0f64,first-now);}

// Water blocks conserve column volume and horizontal momentum. During
// expansion each elevation opens a new wet cell and its capped elevation
// removes one. Merge the two ordered lists to solve the water level.
record Grid {width:u32,height:u32,across:u32,rows:u32,factor:u32,count:u32,area:f64,blockArea:f64,maxDepth:f64,}
pub fn grid(width:u32,height:u32,factor:u32,dx:f64,dz:f64,maximum:f64)->Grid {
    return Grid{width:width,height:height,across:quot_or(width,factor,0),rows:quot_or(height,factor,0),
        factor:factor,count:factor*factor,area:dx*dz,blockArea:dx*dz*f64_from_u32(factor)*f64_from_u32(factor),maxDepth:maximum};
}
fn block(g:Grid,i:u32)->u32 {
    return quot_or(rem_or(i,g.width,0),g.factor,0)+quot_or(i,g.width*g.factor,0)*g.across;
}
fn detail_index(g:Grid,at:u32,i:u32)->u32 {
    let row=quot_or(at,g.across,0)*g.factor+quot_or(i,g.factor,0);
    let col=rem_or(at,g.across,0)*g.factor+rem_or(i,g.factor,0);
    return row*g.width+col;
}
pub fn coarse(g:Grid,values:List<f64>)->List<f64> {
    var out:Buffer<f64>=zeros(g.across*g.rows);
    var i:u32=0;
    for value in values {
        let at=block(g,i);
        let sum=out.at_or(at,0f64)+value;
        out=out.set(at,sum);
        i=i+1;
    }
    return out.freeze().map(fn(x)=>x/f64_from_u32(g.count));
}
fn water_level(heights:List<f64>,target:f64,cap:f64)->f64 {
    let sorted=heights.map(fn(v)=>f64_bits(v)).sort().map(fn(bits)=>f64_from_bits(bits));
    var wet:f64=0f64;
    var rest:f64=target;
    var level:f64=0f64;
    var starts:u32=0;
    var ends:u32=0;
    var finished:Bool=false;
    for unused in range(length(sorted)*2) {
        if !finished {
            let start=sorted.at_or(starts,m.infinity());
            let end=sorted.at_or(ends,m.infinity())+cap;
            let top=m.min(start,end);
            let room=(top-level)*wet;
            if wet!=0f64&&rest<=room {
                level=level+rest/wet;
                finished=true;
            } else {
                rest=rest-room;
                level=top;
                if start<=end {starts=starts+1;wet=wet+1f64;} else {ends=ends+1;wet=wet-1f64;}
            }
        }
    }
    return level;
}
fn total(values:List<f64>)->f64 {return foldl(values,0f64,fn(x)=>fn(sum)=>sum+x);}
fn clamp_depth(v:f64,cap:f64)->f64 {return m.min(cap,m.max(0f64,v));}
fn levels(bed:List<f64>,target:f64,cap:f64)->List<f64> {
    let base=foldl(bed,m.infinity(),fn(x)=>fn(lo)=>m.min(lo,x));
    let highest=foldl(bed,-m.infinity(),fn(x)=>fn(hi)=>m.max(hi,x));
    let n=f64_from_u32(length(bed));
    if base==highest||target>=n*cap {return buffer_fill(length(bed),m.min(cap,target/n)).freeze();}
    let relative=bed.map(fn(x)=>x-base);
    let level=water_level(relative,target,cap);
    let depth=relative.map(fn(x)=>clamp_depth(level-x,cap));
    var difference:f64=target-total(depth);
    var result:Buffer<f64>=Buffer.empty();
    for x in depth {
        let next=if difference==0f64 {x} else {clamp_depth(x+difference,cap)};
        difference=difference-(next-x);
        result=result.push(next);
    }
    return result.freeze();
}
record Water {depth:List<f64>,mx:List<f64>,mz:List<f64>,}
record Columns {depth:Buffer<f64>,mx:Buffer<f64>,mz:Buffer<f64>,}
fn expand_one(g:Grid,bed:List<f64>,fluid:Water,at:u32,columns:Columns)->Columns {
    let mean=get(fluid.depth,at);
    if mean==0f64||is_nan(mean) {return columns;}
    let indices=range(g.count).map(fn(i)=>detail_index(g,at,i));
    let values=levels(indices.map(fn(i)=>get(bed,i)),mean*f64_from_u32(g.count),g.maxDepth);
    let vx=get(fluid.mx,at)/mean;
    let vz=get(fluid.mz,at)/mean;
    var depth:Buffer<f64>=columns.depth;
    var mx:Buffer<f64>=columns.mx;
    var mz:Buffer<f64>=columns.mz;
    var k:u32=0;
    for i in indices {
        let h=get(values,k);
        depth=depth.set(i,h);
        mx=mx.set(i,h*vx);
        mz=mz.set(i,h*vz);
        k=k+1;
    }
    return Columns{depth:depth,mx:mx,mz:mz};
}
pub fn expand(g:Grid,bed:List<f64>,fluid:Water)->Water {
    let n=g.width*g.height;
    var columns:Columns=Columns{depth:zeros(n),mx:zeros(n),mz:zeros(n)};
    for at in range(length(fluid.depth)) {columns=expand_one(g,bed,fluid,at,columns);}
    return Water{depth:columns.depth.freeze(),mx:columns.mx.freeze(),mz:columns.mz.freeze()};
}
record Measure {volume:f64,momentum:List<f64>,}
pub fn measure(g:Grid,fluid:Water,aggregate:Bool)->Measure {
    let scale=if aggregate {g.blockArea} else {g.area};
    return Measure{volume:total(fluid.depth)*scale,momentum:[total(fluid.mx)*scale,total(fluid.mz)*scale]};
}
pub fn water_volume(g:Grid,depth:List<f64>)->f64 {return total(depth)*g.blockArea;}
pub fn water_error(volume:f64,initial:f64,added:f64,drained:f64)->f64 {return volume-initial-added+drained;}
record WaterSample {cell:List<u32>,bed:f64,depth:f64,surface:f64,velocity:List<f64>,flow:f64,wet:Bool,}
pub fn water_sample(g:Grid,i:u32,bed:List<f64>,fluid:Water)->WaterSample {
    let n=block(g,i);
    let h=get(fluid.depth,n);
    let y=get(bed,n);
    let wet=h>1e-6f64;
    let x=if wet {get(fluid.mx,n)/h} else {0f64};
    let z=if wet {get(fluid.mz,n)/h} else {0f64};
    return WaterSample{cell:[rem_or(n,g.across,0),quot_or(n,g.across,0)],bed:y,depth:h,surface:h+y,
        velocity:[x,z],flow:h*m.hypot(x,z),wet:wet};
}

// Aggregate logistics retains the detailed stock, job and shipment tables.
record RouteState {checkRoute:Bool,closed:Bool,dispatched:f64,shipments:u32,}
pub fn closed_routes(routes:List<RouteState>)->List<Bool> {
    return routes.map(fn(row)=>row.checkRoute&&(row.closed||!(row.dispatched>0f64||row.shipments>0)));
}
record RouteSummary {routes:u32,cachedRoutes:u32,blockedRoutes:u32,}
fn flags(values:List<Bool>)->u32 {
    let start:u32=0;
    return foldl(values,start,fn(v)=>fn(n)=>if v {n+1} else {n});
}
pub fn route_summary(cached:List<Bool>,closed:List<Bool>)->RouteSummary {
    return RouteSummary{routes:length(cached),cachedRoutes:flags(cached),blockedRoutes:flags(closed)};
}
record Entry {resource:u32,amount:f64,}
record Account {stored:f64,initial:f64,resource:u32,}
record BalanceSheet {stored:f64,inProgress:f64,inTransit:f64,total:f64,initial:f64,produced:f64,consumed:f64,received:f64,sent:f64,error:f64,}
record Movements {produced:List<f64>,consumed:List<f64>,received:List<f64>,sent:List<f64>,}
fn accumulate(n:u32,entries:List<Entry>)->List<f64> {
    var sums:Buffer<f64>=zeros(n);
    for row in entries {
        let value=sums.at_or(row.resource,0f64)+row.amount;
        sums=sums.set(row.resource,value);
    }
    return sums.freeze();
}
fn sheet(stored:f64,job:f64,shipment:f64,initial:f64,moves:Movements,i:u32)->BalanceSheet {
    let total=stored+job+shipment;
    let produced=get(moves.produced,i);
    let consumed=get(moves.consumed,i);
    let received=get(moves.received,i);
    let sent=get(moves.sent,i);
    return BalanceSheet{stored:stored,inProgress:job,inTransit:shipment,total:total,initial:initial,produced:produced,
        consumed:consumed,received:received,sent:sent,error:total-initial-produced+consumed-received+sent};
}
pub fn ledger(n:u32,accounts:List<Account>,jobs:List<Entry>,shipments:List<Entry>,moves:Movements)->List<BalanceSheet> {
    let stored=accumulate(n,accounts.map(fn(a)=>Entry{resource:a.resource,amount:a.stored}));
    let initial=accumulate(n,accounts.map(fn(a)=>Entry{resource:a.resource,amount:a.initial}));
    let progress=accumulate(n,jobs);
    let transit=accumulate(n,shipments);
    return range(n).map(fn(i)=>sheet(get(stored,i),get(progress,i),get(transit,i),get(initial,i),moves,i));
}

// Grid boundary bindings and volumetric disturbances. Preserve the cell
// ordering so repeated source additions round in their authored order.
record Cell {center:List<f64>,measure:f64,}
record Selection {indices:List<u32>,measure:f64,}
record Drive {indices:List<u32>,level:f64,factor:f64,}
fn inside(center:List<f64>,lo:List<f64>,hi:List<f64>)->Bool {
    var selected:Bool=true;
    var i:u32=0;
    for x in center {
        selected=selected&&x>=lo.at_or(i,m.nan())&&x<=hi.at_or(i,m.nan());
        i=i+1;
    }
    return selected;
}
pub fn select_cells(cells:List<Cell>,lo:List<f64>,hi:List<f64>)->Selection {
    var indices:Buffer<u32>=Buffer.empty();
    var measure:f64=0f64;
    var i:u32=0;
    for cell in cells {
        if length(lo)==0||inside(cell.center,lo,hi) {
            indices=indices.push(i);
            measure=measure+cell.measure;
        }
        i=i+1;
    }
    return Selection{indices:indices.freeze(),measure:measure};
}
pub fn disturbance(n:u32,drives:List<Drive>)->List<f64> {
    var out:Buffer<f64>=zeros(n);
    for drive in drives {
        let level=drive.level*drive.factor;
        for i in drive.indices {
            let value=out.at_or(i,0f64)+level;
            out=out.set(i,value);
        }
    }
    return out.freeze();
}
pub fn wall_normal(v:r.Point)->r.Point {return unit(v);}
pub fn wall_point(p:r.Point,v:r.Point,offset:f64)->r.Point {return advance(p,v,offset);}
pub fn area_sum(a:f64,b:f64)->f64 {return a+b;}
pub fn total_work(values:List<f64>)->f64 {return total(values);}

pub fn signalMean(integral:f64,end:f64,time:f64)->f64 {return raised.signalMean(integral,end,time);}
pub fn wallRate(before:f64,after:f64,end:f64,time:f64)->f64 {return raised.wallRate(before,after,end,time);}
pub fn wallCost(points:f64,triangles:f64)->f64 {return raised.wallCost(points,triangles);}
pub fn signalAmount(average:f64,dt:f64)->f64 {return raised.signalAmount(average,dt);}
pub fn distributed(scale:f64,measure:f64)->f64 {return raised.distributed(scale,measure);}
pub fn normalFlux(level:f64,divisor:f64)->f64 {return raised.normalFlux(level,divisor);}

record FineGrid {size:List<f64>,spacing:List<f64>,}
pub fn fine_grid(size:List<f64>,spacing:List<f64>,factor:f64)->FineGrid {
    return FineGrid{size:size.map(fn(x)=>x*factor),spacing:spacing.map(fn(x)=>x/factor)};
}
pub fn adjacent(key:f64,p:List<f64>,size:List<f64>)->List<f64> {
    let strides=[1f64,get(size,0),get(size,0)*get(size,1)];
    var result:Buffer<f64>=Buffer.empty();
    for i in 0..3 {
        let stride=get(strides,i);
        let axis=get(p,i);
        result=result.push(if axis>0f64 {key-stride} else {-1f64});
        result=result.push(if axis+1f64<get(size,i) {key+stride} else {-1f64});
    }
    return result.freeze();
}
pub fn unpack_cell(row:List<f64>,values:List<f64>,channel:u32,background:f64)->List<f64> {
    var out:Buffer<f64>=buffer(row);
    var index:u32=channel;
    for value in values {
        out=out.set(index,value-background);
        index=index+1;
    }
    return out.freeze();
}
pub fn cell_field(row:List<f64>,channel:u32,ambient:f64)->List<f64> {
    if channel==4 {return [get(row,4),get(row,5),get(row,6)];}
    return [if channel==1 {get(row,1)+ambient} else {get(row,channel)}];
}
