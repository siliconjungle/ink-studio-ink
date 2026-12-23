module StudioDioramaBuild;
import "portsky_matrix.ink" as matrix;
import "js_math.ink" as m;

// Authored objects and editable replacements keep their original host identity.
// Slot 0 denotes a fixed solid, slot 1 an editable item absent from the snapshot.
pub fn snapshot(slots:List<u32>,count:u32)->List<u32> {
    var used:Buffer<Bool>=buffer_fill(count,false);
    var out:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for slot in slots {
        if slot==0 {out=out.push(i);}
        if slot>=2&&!used.at_or(slot-2,false) {
            out=out.push(length(slots)+slot-2);
            used=used.set(slot-2,true);
        }
        i=i+1;
    }
    var j:u32=0;
    for taken in used.freeze() {
        if !taken {out=out.push(i+j);}
        j=j+1;
    }
    return out.freeze();
}
pub fn errors(levels:List<String>)->List<u32> {
    return levels.map_indexed(fn(i)=>fn(v)=>if v=="error" {i} else {length(levels)}).filter(fn(i)=>i<length(levels));
}
pub fn style(base:Bool,own:Bool,light:Bool)->u32 {
    if light {return 3;}
    if own {return 2;}
    if base {return 1;}
    return 0;
}
fn at(v:List<f64>,i:u32)->f64 {return v.at_or(i,0f64);}
fn add(a:List<f64>,b:List<f64>,scale:f64)->List<f64> {
    return a.map_indexed(fn(i)=>fn(x)=>x+at(b,i)*scale);
}
pub fn unproject(point:List<f64>,pivot:List<f64>,translation:List<f64>,axes:List<f64>,scale:f64)->List<f64> {
    let diff=add(point,add(pivot,translation,1f64),-1f64);
    return add(pivot,matrix.app(axes,diff),1f64/scale);
}
pub fn normal(axes:List<f64>,v:List<f64>)->List<f64> {return matrix.app(axes,v);}
record Row {i:u32,moving:Bool,held:Bool,carved:Bool,wanted:Bool,trace:Bool,position:List<f64>,}
record Step {i:u32,bounds:Bool,hold:Bool,trace:Bool,}
record Schedule {first:List<Step>,second:List<Step>,target:List<f64>,ready:Bool,bake:Bool,}
pub fn schedule(rows:List<Row>,request:String)->Schedule {
    let bake=request=="world";
    var first:Buffer<Step>=Buffer.empty();
    var second:Buffer<Step>=Buffer.empty();
    var lo:List<f64>=[1e9f64,1e9f64,1e9f64];
    var hi:List<f64>=[-1e9f64,-1e9f64,-1e9f64];
    for r in rows {
        let step=Step{i:r.i,bounds:r.wanted&&!r.held&&!r.carved,hold:r.held||r.trace,trace:r.trace};
        if request!="paintings" {
            if bake&&r.moving {second=second.push(step);} else {first=first.push(step);}
        }
        if length(r.position)==3 {
            lo=lo.map_indexed(fn(i)=>fn(v)=>m.min(v,at(r.position,i)));
            hi=hi.map_indexed(fn(i)=>fn(v)=>m.max(v,at(r.position,i)));
        }
    }
    let upper=hi;
    let target=if at(lo,0)>1e8f64 {[0f64,1.5f64,0f64]} else {
        lo.map_indexed(fn(i)=>fn(v)=>(v+at(upper,i))/2f64+(if i==1 {0.5f64} else {0f64}))
    };
    return Schedule{first:first.freeze(),second:second.freeze(),bake:bake,target:target,ready:request=="field"||request=="receivers"};
}
pub fn joint(lo:List<f64>,hi:List<f64>)->List<f64> {
    return [(at(lo,0)+at(hi,0))/2f64,at(lo,1),(at(lo,2)+at(hi,2))/2f64];
}
fn depth(parents:List<u32>,id:u32)->u32 {
    var parent:u32=parents.at_or(id,0);
    var d:u32=0;
    for k in buffer_fill(20,0).freeze() {
        if parent>0 {d=d+1;parent=parents.at_or(parent-1,0);}
    }
    return d;
}
pub fn order(parents:List<u32>)->List<u32> {
    let depths=parents.map_indexed(fn(i)=>fn(p)=>depth(parents,i));
    var result:Buffer<u32>=Buffer.empty();
    var d:u32=0;
    for k in buffer_fill(21,0).freeze() {
        var i:u32=0;
        for value in depths {
            if value==d {result=result.push(i);}
            i=i+1;
        }
        d=d+1;
    }
    return result.freeze();
}
record Track {kind:String,axis:List<f64>,speed:f64,amount:f64,period:f64,phase:f64,keyed:Bool,key:f64,}
record Pose {basis:List<f64>,point:List<f64>,}
pub fn pose(t:f64,tracks:List<Track>,pivot:List<f64>)->Pose {
    var basis:List<f64>=[1f64,0f64,0f64,0f64,1f64,0f64,0f64,0f64,1f64];
    var off:List<f64>=[0f64,0f64,0f64];
    for a in tracks {
        let wave=if a.keyed {a.key} else {a.amount*m.sin(6.283185307179586f64*(t/a.period+a.phase))};
        if a.kind=="turn" {basis=matrix.mul(matrix.rot(a.axis,wave),basis);}
        if a.kind=="spin" {basis=matrix.mul(matrix.rot(a.axis,a.speed*t),basis);}
        if a.kind=="bob" {off=add(off,a.axis,wave);}
        if a.kind=="squash" {basis=matrix.mul(matrix.stretch(a.axis,1f64+wave,true),basis);}
    }
    return Pose{basis:basis,point:add(pivot,off,1f64)};
}
record Timer {rain:Bool,rate:f64,remaining:f64,every:f64,count:f64,}
record Emission {remaining:f64,count:f64,}
pub fn advance(dt:f64,a:Timer)->Emission {
    if a.rain {
        let total=a.remaining+a.rate*dt;
        return Emission{remaining:total-floor(total),count:floor(total)};
    }
    let next=a.remaining-dt;
    if next>0f64 {return Emission{remaining:next,count:0f64};}
    return Emission{remaining:a.every,count:a.count};
}

record Member {i:u32,ground:Bool,ghost:Bool,separate:Bool,carve:Bool,res:f64,}
record Group {indices:List<u32>,body:Bool,detail:f64,}
pub fn group(rows:List<Member>,resolution:f64,moving:Bool)->Group {
    var indices:Buffer<u32>=Buffer.empty();
    var body:Bool=false;
    var detail:f64=resolution;
    for row in rows {
        if !row.ground&&(!row.ghost||row.separate) {
            indices=indices.push(row.i);
            if !row.separate&&!row.carve {body=true;}
            if moving {detail=m.min(detail,row.res);}
        }
    }
    return Group{indices:indices.freeze(),body:body,detail:detail};
}
pub fn detail(min:List<f64>,max:List<f64>,grain:f64)->f64 {
    var volume:f64=1f64;
    var i:u32=0;
    for value in max {
        volume=volume*(value-at(min,i));
        i=i+1;
    }
    return m.max(grain,m.cbrt(volume/400000f64));
}
pub fn tail(head:List<f64>,height:f64)->List<f64> {
    return add(head,[0f64,1f64,0f64],m.max(0.05f64,height));
}
fn distance(a:List<u32>,b:List<u32>)->u32 {
    if length(a)>length(b)+2||length(b)>length(a)+2 {return 3;}
    var previous:List<u32>=buffer_fill(length(b)+1,0).freeze().map_indexed(fn(i)=>fn(v)=>i);
    var row:u32=0;
    for x in a {
        row=row+1;
        var next:Buffer<u32>=Buffer.empty();
        next=next.push(row);
        var left:u32=row;
        var j:u32=0;
        for y in b {
            let diagonal=previous.at_or(j,0)+(if x==y {0} else {1});
            j=j+1;
            let up=previous.at_or(j,0);
            let adjacent=if left<up {left+1} else {up+1};
            left=if diagonal<adjacent {diagonal} else {adjacent};
            next=next.push(left);
        }
        previous=next.freeze();
    }
    return previous.at_or(length(b),0);
}
pub fn nearest(word:List<u32>,choices:List<List<u32>>)->u32 {
    var best:u32=length(choices);
    var limit:u32=3;
    var i:u32=0;
    for candidate in choices {
        let d=distance(word,candidate);
        if d<limit {best=i;limit=d;}
        i=i+1;
    }
    return best;
}
record Area {radius:f64,vector:List<f64>,half:List<f64>,ground:Bool,res:f64,}
fn radius(a:Area)->f64 {
    if length(a.vector)==3 {return m.max(at(a.vector,0),m.max(at(a.vector,1),at(a.vector,2)));}
    if length(a.half)==3 {return m.hypot_all(a.half);}
    if a.ground {return a.radius*0.56f64;}
    return a.radius;
}
pub fn estimate(items:List<Area>)->f64 {
    var area:f64=0f64;
    for item in items {
        let r=radius(item);
        area=area+12.6f64*(r*r)/(item.res*item.res);
    }
    return if area>150000f64 {floor(area/1000f64+0.5f64)} else {0f64};
}

pub fn project(point:List<f64>,pivot:List<f64>,translation:List<f64>,axes:List<f64>,scale:f64)->List<f64> {
    let diff=add(point,pivot,-1f64);
    return add(add(pivot,translation,1f64),matrix.app(matrix.tr(axes),diff),scale);
}
pub fn direction(axes:List<f64>,v:List<f64>)->List<f64> {return matrix.app(matrix.tr(axes),v);}
pub fn translated(at:List<f64>,delta:List<f64>)->List<f64> {return add(at,delta,1f64);}
pub fn affineUsable(scale:f64,bound:f64)->Bool {return !(scale<1e-4f64||bound>1024f64);}
