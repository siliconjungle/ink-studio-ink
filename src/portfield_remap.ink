module StudioPortfieldRemap;
import "geometry_profile.ink" as g;
import "portfield_attributes.ink" as a;

// JSON labels and literal vectors are interned by the host. Zero marks a
// missing value. Channel modes are linear (0), dominant (1), constant (2).
record Channel {mode:u32,size:u32,keys:List<u32>,numbers:List<List<f64>>,}
record Contribution {id:u32,weight:f64,}
record Mapping {id:u32,from:List<Contribution>,reason:String,}
record Mixed {error:u32,source:u32,numbers:List<f64>,}
record Row {status:u32,reason:String,missing:List<u32>,from:List<Contribution>,values:List<Mixed>,}
record Report {rows:List<Row>,unused:List<u32>,}
fn slots(keys:List<u32>,count:u32)->List<u32> {
    var out:Buffer<u32>=buffer_fill(count,length(keys));
    var i:u32=0;
    for id in keys {
        out=out.set(id,i);
        i=i+1;
    }
    return out.freeze();
}
fn blend(c:Channel,indices:List<u32>,weights:List<f64>)->Mixed {
    let ids=indices.map(fn(i)=>c.keys.at_or(i,0));
    let q=a.selectRows(weights,ids);
    let failed=!q.valid || q.count==0 || (c.mode==2 && !q.constant);
    if failed {
        let missing=foldl(ids,false,fn(id)=>fn(v)=>v || id==0);
        return Mixed{error:if missing {1} else {2},source:0,numbers:[]};
    }
    if q.count==1 || c.mode!=0 {
        return Mixed{error:0,source:indices.at_or(if c.mode==1 {q.strong} else {q.first},0),numbers:[]};
    }
    let rows=indices.map(fn(i)=>c.numbers.at_or(i,[]));
    return Mixed{error:0,source:0,numbers:a.linear(rows,weights,c.size,q.total)};
}
record Plan {source:List<u32>,authored:List<u32>,maps:List<Mapping>,retain:Bool,n:u32,}
fn resolve(p:Plan,id:u32,channels:List<Channel>)->Row {
    let index=p.authored.at_or(id,length(p.maps));
    let assigned=index<length(p.maps);
    let copy=p.retain && p.source.at_or(id,p.n)<p.n;
    let fallback=Mapping{id:id,from:if copy {[Contribution{id:id,weight:1f64}]} else {[]},reason:""};
    let mapping=p.maps.at_or(index,fallback);
    let from=mapping.from;
    var absent:Buffer<u32>=Buffer.empty();
    for r in from {
        if p.source.at_or(r.id,p.n)==p.n {absent=absent.push(r.id);}
    }
    let missing=absent.freeze();
    let reason=if mapping.reason!="" {mapping.reason} else {if length(from)==0 {"unmapped-element"} else {if length(missing)>0 {"missing-source-element"} else {""}}};
    if reason!="" {return Row{status:0,reason:reason,from:from,missing:missing,values:[]};}
    let indices=from.map(fn(r)=>p.source.at_or(r.id,p.n));
    let weights=from.map(fn(r)=>r.weight);
    let values=channels.map(fn(c)=>blend(c,indices,weights));
    let partial=foldl(values,false,fn(v)=>fn(b)=>b || v.error!=0);
    let status:u32=if partial {1} else {if assigned {2} else {3}};
    return Row{status:status,reason:"",from:from,missing:missing,values:values};
}
pub fn remap(source:List<u32>,target:List<u32>,maps:List<Mapping>,channels:List<Channel>,count:u32,retain:Bool)->Report {
    let assigned=slots(maps.map(fn(row)=>row.id),count);
    let plan=Plan{source:slots(source,count),authored:assigned,maps:maps,n:length(source),retain:retain};
    let destinations=slots(target,count);
    var unused:Buffer<u32>=Buffer.empty();
    for row in maps {
        if destinations.at_or(row.id,length(target))==length(target) {unused=unused.push(row.id);}
    }
    return Report{rows:target.map(fn(id)=>resolve(plan,id,channels)),unused:unused.freeze()};
}
