module Studio.MediaGraphPrepared;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "media_graph_records.ink" as v;
import "media_graph_editorial.ink" as edit;
import "media_graph_mix.ink" as mix;
import "media_graph_assets.ink" as bank;
import "js_math.ink" as m;

// A prepared session exposes immutable clip reports and two operations over
// the same placed audio. Fingerprint only edits active in the requested block.
record Prepared {
    clips:List<j.Json>,unresolved:List<String>,placed:List<edit.Clip>,edits:j.Json,
}
pub fn prepare(session:j.Json,assets:List<bank.Asset>,track:Option<String>)->Result<Prepared,String> {
    let plan=edit.compile(session,assets)?;
    let name=track.fold(fn(x)=>x,fn(u)=>"");
    if track!=None && !v.inSet(name,plan.tracks) {return Err(string_concat("Unknown session editorial track ",name));}
    let selected=plan.clips.filter(fn(row)=>track==None || row.track==name);
    let placed=selected.filter(fn(row)=>row.placed && row.from<row.to);
    if foldl(placed,0f64,fn(row)=>fn(cost)=>cost+row.cost)>240e6f64 {return Err("Session editorial exceeds its resampling budget");}
    let missing=selected.filter(fn(row)=>!row.placed).map(fn(row)=>v.key(row.raw));
    return Ok(Prepared{clips:selected.map(fn(row)=>row.report),unresolved:missing,placed:placed,
        edits:v.coalesce(session,"sourceEdits",j.object([]))});
}
fn key(row:edit.Clip,edits:j.Json)->j.Json {
    let names=[row.choice.asset].concat(row.ranges.map(fn(r)=>r.alt.asset));
    let docs=names.map(fn(name)=>d.get(edits,name));
    return j.array([row.raw,v.number(row.pin),d.get(row.report,"range"),j.array(docs)]);
}
pub fn fingerprint(state:Prepared,from:f64,to:f64)->List<j.Json> {
    return state.placed.filter(fn(row)=>mix.overlaps(row,from,to)).map(fn(row)=>key(row,state.edits));
}
pub fn write(state:Prepared,out:List<f64>,from:f64,to:f64)->Result<List<f64>,String> {
    if length(state.unresolved)>0 {
        let names=foldl(state.unresolved,"",fn(x)=>fn(s)=>if s=="" {x} else {string_concat(s,string_concat(", ",x))});
        return Err(string_concat("Resolve session editorial spots: ",names));
    }
    // Preserve any audio already in the destination. Only whole source
    // frames whose stereo pair intersects this block need to be mixed.
    let end=m.min(to,from+ceil(f64_from_u32(length(out))*0.5f64));
    let window=mix.Window{from:from,to:end,tracks:[],width:length(out)};
    var data:Buffer<f64>=Buffer.empty();
    for value in out {data=data.push(value);}
    return mix.write(state.placed,window,data);
}
