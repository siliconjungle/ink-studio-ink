module StudioLogistics;
import "js_math.ink" as m;
import "portagents_flowmath.ink" as f;
import "portagents_contract.ink" as c;

record Account {limit:f64,integral:Bool,resource:u32,initial:f64,}
record Part {account:u32,amount:f64,}
record Block {account:u32,amount:f64,available:f64,reason:String,}
record Batch {stocks:List<f64>,blocked:List<Block>,}
record Value {ok:Bool,value:f64,}
record Recipe {inputs:List<Part>,outputs:List<Part>,duration:f64,}
record Books {consumed:List<f64>,produced:List<f64>,complete:f64,}
record Balance {stored:f64,inProgress:f64,inTransit:f64,total:f64,initial:f64,produced:f64,consumed:f64,received:f64,sent:f64,error:f64,}

fn indices(n:u32)->List<u32> {return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(v)=>i);}
pub fn zeros(n:u32)->List<f64> {return buffer_fill(n,0f64).freeze();}
pub fn coordinate(n:f64)->Bool {return n>=-1000000f64&&n<=1000000f64;}
fn inf()->f64 {return f64_from_bits(9218868437227405312);}
fn account(rows:List<Account>,i:u32)->Account {
    return rows.at_or(i,Account{limit:inf(),integral:false,resource:0,initial:0f64});
}
fn copy(values:List<f64>)->Buffer<f64> {
    var out:Buffer<f64>=Buffer.empty();
    for v in values {out=out.push(v);}
    return out;
}
fn delta(row:Account,before:f64,amount:f64)->Value {
    let raw=before+amount;
    let boundary=if raw<0f64 {0f64} else {if raw>row.limit {row.limit} else {raw}};
    let ok=(boundary==raw||f.rounded(boundary-before,amount))&&is_finite(boundary)&&
        (!row.integral||c.integer(boundary,0f64,9007199254740991f64))&&
        (amount==0f64||(f.close(boundary-before,amount)&&boundary!=before));
    return Value{ok:ok,value:boundary};
}
// Validate against the same starting balances for every part. A failed
// batch publishes all blockers, never a partially modified stock list.
fn batch(accounts:List<Account>,stocks:List<f64>,parts:List<Part>,take:Bool)->Batch {
    var draft:Buffer<f64>=copy(stocks);
    var blocked:Buffer<Block>=Buffer.empty();
    for part in parts {
        let i=part.account;
        let row=account(accounts,i);
        let before=stocks.at_or(i,0f64);
        let amount=part.amount;
        let next=delta(row,before,if take {-amount} else {amount});
        if next.ok {draft=draft.set(i,next.value);} else {
            let available=if take {before} else {row.limit-before};
            let reason=if available<amount {if take {"missing-stock"} else {"output-full"}} else {"precision"};
            blocked=blocked.push(Block{account:i,amount:amount,available:available,reason:reason});
        }
    }
    let issues=blocked.freeze();
    return Batch{stocks:if length(issues)==0 {draft.freeze()} else {stocks},blocked:issues};
}
pub fn quote(accounts:List<Account>,stocks:List<f64>,inputs:List<Part>,outputs:List<Part>,active:Bool)->List<Block> {
    let start=if active {Batch{stocks:stocks,blocked:[]}} else {batch(accounts,stocks,inputs,true)};
    if length(start.blocked)>0 {return start.blocked;}
    return batch(accounts,start.stocks,outputs,false).blocked;
}
record Refund {stocks:List<f64>,blocked:List<Block>,clear:Bool,status:String,batches:u32,labor:f64,reason:String,}
pub fn refund(accounts:List<Account>,stocks:List<f64>,inputs:List<Part>,active:Bool)->Refund {
    let result=if active {batch(accounts,stocks,inputs,false)} else {Batch{stocks:stocks,blocked:[]}};
    return Refund{stocks:result.stocks,blocked:result.blocked,clear:length(result.blocked)==0,
        status:"disabled",batches:0,labor:0f64,reason:"site-retired"};
}
fn addParts(accounts:List<Account>,values:List<f64>,parts:List<Part>)->List<f64> {
    var result:Buffer<f64>=copy(values);
    for part in parts {
        let i=account(accounts,part.account).resource;
        let next=result.at_or(i,0f64)+part.amount;
        result=result.set(i,next);
    }
    return result.freeze();
}
pub fn finish(accounts:List<Account>,books:Books,recipe:Recipe)->Books {
    return Books{consumed:addParts(accounts,books.consumed,recipe.inputs),
        produced:addParts(accounts,books.produced,recipe.outputs),complete:books.complete+1f64};
}
record Sums {stored:List<f64>,initial:List<f64>,}
fn sums(n:u32,accounts:List<Account>,stocks:List<f64>)->Sums {
    var stored:Buffer<f64>=buffer_fill(n,0f64);
    var initial:Buffer<f64>=buffer_fill(n,0f64);
    var index:u32=0;
    for row in accounts {
        let stock=stored.at_or(row.resource,0f64)+stocks.at_or(index,0f64);
        let start=initial.at_or(row.resource,0f64)+row.initial;
        stored=stored.set(row.resource,stock);
        initial=initial.set(row.resource,start);
        index=index+1;
    }
    return Sums{stored:stored.freeze(),initial:initial.freeze()};
}
fn balance(a:f64,b:f64,d:f64,start:f64,p:f64,used:f64,incoming:f64,outgoing:f64)->Balance {
    let total=a+b+d;
    return Balance{stored:a,inProgress:b,inTransit:d,total:total,initial:start,produced:p,
        consumed:used,received:incoming,sent:outgoing,error:f.residual(total,start,p,used,incoming,outgoing)};
}
pub fn ledger(n:u32,accounts:List<Account>,stocks:List<f64>,jobs:List<List<Part>>,shipments:List<List<Part>>,
    produced:List<f64>,consumed:List<f64>,received:List<f64>,sent:List<f64>)->List<Balance> {
    let stock=sums(n,accounts,stocks);
    var progress:List<f64>=zeros(n);
    var transit:List<f64>=zeros(n);
    for parts in jobs {progress=addParts(accounts,progress,parts);}
    for parts in shipments {transit=addParts(accounts,transit,parts);}
    var rows:Buffer<Balance>=Buffer.empty();
    for i in indices(n) {
        rows=rows.push(balance(stock.stored.at_or(i,0f64),progress.at_or(i,0f64),transit.at_or(i,0f64),
            stock.initial.at_or(i,0f64),produced.at_or(i,0f64),consumed.at_or(i,0f64),received.at_or(i,0f64),sent.at_or(i,0f64)));
    }
    return rows.freeze();
}

record Process {stocks:List<f64>,books:Books,job:f64,left:f64,batches:u32,blocked:List<Block>,status:String,}
fn speedLimit(speed:f64)->f64 {return m.min(64f64,m.max(0f64,speed));}
// A negative remaining duration represents a null job. Zero is distinct:
// its materials are reserved and output may still be blocked.
fn step(accounts:List<Account>,recipe:Recipe,s:Process)->Process {
    if s.job<0f64&&s.left<=0f64 {return s;}
    let start=if s.job<0f64 {batch(accounts,s.stocks,recipe.inputs,true)} else {Batch{stocks:s.stocks,blocked:[]}};
    if length(start.blocked)>0 {
        return Process{stocks:s.stocks,books:s.books,job:s.job,left:s.left,batches:s.batches,blocked:start.blocked,status:"blocked"};
    }
    let job=if s.job<0f64 {recipe.duration} else {s.job};
    let same=f.rounded(job,s.left);
    if job>s.left&&!same {
        return Process{stocks:start.stocks,books:s.books,job:job-s.left,left:0f64,batches:s.batches,blocked:[],status:"working"};
    }
    let left=if same {0f64} else {s.left-job};
    let output=batch(accounts,start.stocks,recipe.outputs,false);
    if length(output.blocked)>0 {
        return Process{stocks:start.stocks,books:s.books,job:0f64,left:left,batches:s.batches,blocked:output.blocked,status:"blocked"};
    }
    return Process{stocks:output.stocks,books:finish(accounts,s.books,recipe),job:-1f64,left:left,batches:s.batches+1,
        blocked:[],status:if left<=0f64 {"completed"} else {"idle"}};
}
pub fn process(accounts:List<Account>,recipe:Recipe,stocks:List<f64>,books:Books,job:f64,dt:f64,speed:f64,enabled:Bool,limit:u32)->Process {
    let rate=speedLimit(speed);
    let status=if !enabled {"disabled"} else {if rate==0f64||is_nan(rate) {"paused"} else {"idle"}};
    let start=Process{stocks:stocks,books:books,job:job,left:dt*rate,batches:0,blocked:[],status:status};
    let done=repeat_until(limit,start,fn(s)=>s.status!="idle"||(s.job<0f64&&s.left<=0f64),fn(i)=>fn(s)=>step(accounts,recipe,s));
    if done.batches==limit&&done.left>0f64&&status=="idle" {
        return Process{stocks:done.stocks,books:done.books,job:done.job,left:done.left,batches:limit,blocked:done.blocked,status:"batch-limit"};
    }
    return done;
}

record Work {stocks:List<f64>,draft:List<f64>,job:f64,blocked:List<Block>,labor:f64,status:String,reason:String,effect:Bool,}
record Crew {rates:List<f64>,minimum:u32,arrived:Bool,dt:f64,speed:f64,enabled:Bool,completed:f64,goal:f64,}
fn stopped(stocks:List<f64>,job:f64,status:String,reason:String,blocked:List<Block>)->Work {
    return Work{stocks:stocks,draft:[],job:job,blocked:blocked,labor:0f64,status:status,reason:reason,effect:false};
}
fn effort(rates:List<f64>,dt:f64,speed:f64)->f64 {
    var total:f64=0f64;
    for rate in rates {total=total+rate;}
    return dt*speed*total;
}
pub fn work(accounts:List<Account>,recipe:Recipe,stocks:List<f64>,job:f64,crew:Crew)->Work {
    let speed=speedLimit(crew.speed);
    if crew.completed>=crew.goal {return stopped(stocks,job,"completed","",[]);}
    if !crew.enabled||speed==0f64||is_nan(speed) {
        return stopped(stocks,job,if crew.enabled {"paused"} else {"disabled"},"disabled",[]);
    }
    if !crew.arrived {return stopped(stocks,job,"paused","worksite-missing",[]);}
    if length(crew.rates)<crew.minimum {return stopped(stocks,job,"paused","workers",[]);}
    let start=if job<0f64 {batch(accounts,stocks,recipe.inputs,true)} else {Batch{stocks:stocks,blocked:[]}};
    if length(start.blocked)>0 {return stopped(stocks,job,"blocked","materials",start.blocked);}
    let time=if job<0f64 {recipe.duration} else {job};
    let amount=effort(crew.rates,crew.dt,speed);
    let labor=m.min(amount,time);
    let left=if amount>=time||f.rounded(amount,time) {0f64} else {time-amount};
    if left!=0f64 {
        return Work{stocks:start.stocks,draft:[],job:left,blocked:[],labor:labor,status:"working",reason:"",effect:false};
    }
    let out=batch(accounts,start.stocks,recipe.outputs,false);
    let ok=length(out.blocked)==0;
    return Work{stocks:start.stocks,draft:out.stocks,job:left,blocked:out.blocked,labor:labor,status:"blocked",
        reason:if ok {""} else {"output"},effect:ok};
}

record Route {src:u32,dst:u32,exact:Bool,travel:f64,slots:u32,rate:f64,amount:f64,}
record Transfer {stocks:List<f64>,amount:f64,reason:String,}
record Shipment {amount:f64,at:f64,}
record Delivery {stocks:List<f64>,count:u32,remainder:f64,arrived:f64,status:String,reason:String,}
record Plan {amount:f64,credit:f64,status:String,reason:String,check:Bool,}
record Posting {stocks:List<f64>,arrived:f64,dispatched:f64,at:f64,enqueue:Bool,status:String,reason:String,}
fn transfer(accounts:List<Account>,stocks:List<f64>,row:Route,requested:f64,arrival:Bool)->Transfer {
    let dispatch=!arrival&&row.travel!=0f64;
    let available=if arrival {inf()} else {stocks.at_or(row.src,0f64)};
    let room=if dispatch {inf()} else {account(accounts,row.dst).limit-stocks.at_or(row.dst,0f64)};
    let possible=m.min(requested,m.min(available,room));
    let amount=if possible>0f64&&f.rounded(requested,possible) {requested} else {possible};
    if amount==0f64||is_nan(amount)||(row.exact&&amount<requested) {
        return Transfer{stocks:stocks,amount:0f64,reason:if available<=room {"source-empty"} else {"destination-full"}};
    }
    let debit=delta(account(accounts,row.src),stocks.at_or(row.src,0f64),-amount);
    let credit=delta(account(accounts,row.dst),stocks.at_or(row.dst,0f64),amount);
    if (!arrival&&!debit.ok)||(!dispatch&&!credit.ok) {return Transfer{stocks:stocks,amount:0f64,reason:"precision"};}
    var next:Buffer<f64>=copy(stocks);
    if !arrival {next=next.set(row.src,debit.value);}
    if !dispatch {next=next.set(row.dst,credit.value);}
    return Transfer{stocks:next.freeze(),amount:amount,reason:""};
}
pub fn deliver(accounts:List<Account>,stocks:List<f64>,row:Route,queue:List<Shipment>,time:f64)->Delivery {
    var current:List<f64>=stocks;
    var arrived:f64=0f64;
    var count:u32=0;
    var reason:String="";
    var left:f64=0f64;
    var pending:Bool=true;
    for item in queue {
        if pending&&(item.at<=time||f.rounded(item.at,time)) {
            let post=transfer(accounts,current,row,item.amount,true);
            current=post.stocks;
            arrived=arrived+post.amount;
            if post.amount<item.amount {
                pending=false;
                left=item.amount-post.amount;
                reason=if post.reason=="" {"destination-full"} else {post.reason};
            } else {count=count+1;}
        } else {pending=false;}
    }
    let status=if reason!="" {"blocked"} else {if length(queue)==0 {"idle"} else {
        if arrived!=0f64&&count==length(queue) {"delivered"} else {"in-transit"}}};
    return Delivery{stocks:current,count:count,remainder:left,arrived:arrived,status:status,reason:reason};
}
pub fn plan(row:Route,integral:Bool,credit:f64,dt:f64,enabled:Bool,size:u32,status:String,reason:String)->Plan {
    if !enabled {
        return Plan{amount:0f64,credit:credit,status:if status=="blocked" {status} else {"disabled"},reason:reason,check:false};
    }
    let total=credit+row.rate*dt;
    let amount=if row.rate<0f64 {row.amount} else {if integral {floor(total+0.000000000001f64)} else {total}};
    let next=if row.rate<0f64 {credit} else {m.max(0f64,total-amount)};
    let full=size>=row.slots;
    if full&&amount!=0f64&&status!="blocked" {
        return Plan{amount:amount,credit:next,status:"blocked",reason:"in-transit-full",check:false};
    }
    return Plan{amount:amount,credit:next,status:status,reason:reason,check:amount!=0f64&&!is_nan(amount)&&!full};
}
pub fn dispatch(accounts:List<Account>,stocks:List<f64>,row:Route,plan:Plan,arrived:f64,time:f64,closed:Bool)->Posting {
    if closed {return Posting{stocks:stocks,arrived:arrived,dispatched:0f64,at:0f64,enqueue:false,status:"blocked",reason:"route-closed"};}
    let post=transfer(accounts,stocks,row,plan.amount,false);
    let send=post.amount!=0f64&&row.travel!=0f64;
    let status=if plan.status=="blocked"||post.amount==0f64 {"blocked"} else {if send {"in-transit"} else {"delivered"}};
    return Posting{stocks:post.stocks,arrived:if send {arrived} else {arrived+post.amount},dispatched:post.amount,
        at:time+row.travel,enqueue:send,status:status,reason:if plan.status=="blocked" {plan.reason} else {post.reason}};
}

// Authoring constraints and stable priority ordering.
pub fn name(key:String)->Bool {return string_byte_len(key)<=40&&c.identifier(key,false);}
pub fn range(x:f64,lo:f64,hi:f64)->Bool {return x>=lo&&x<=hi;}
pub fn integer(x:f64,lo:f64,hi:f64)->Bool {return c.integer(x,lo,hi);}
pub fn quantity(x:f64,integral:Bool,lo:f64)->Bool {
    return range(x,lo,1000000000000f64)&&(!integral||x==floor(x));
}
pub fn capacity(initial:f64,limit:f64,integral:Bool)->Bool {
    return quantity(initial,integral,0f64)&&(limit==inf()||quantity(limit,integral,initial));
}
pub fn validRoute(same:Bool,amount:f64,rate:f64,integral:Bool,travel:f64,slots:f64,mode:String)->Bool {
    return !same&&((rate==inf()&&quantity(amount,integral,0.00000001f64))||
        (amount==inf()&&range(rate,0.00000001f64,1000000000000f64)))&&
        range(travel,0f64,1000000000f64)&&integer(slots,1f64,64f64)&&(mode=="partial"||mode=="exact");
}
pub fn order(priorities:List<f64>)->List<u32> {
    let all=indices(length(priorities));
    var result:Buffer<u32>=buffer_fill(length(priorities),0);
    for i in all {
        let value=priorities.at_or(i,0f64);
        var rank:u32=0;
        for j in all {
            let other=priorities.at_or(j,0f64);
            if other>value||(other==value&&j<i) {rank=rank+1;}
        }
        result=result.set(rank,i);
    }
    return result.freeze();
}
