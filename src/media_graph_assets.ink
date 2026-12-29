module Studio.MediaGraphAssets;
import "media_graph_audio.ink" as audio;
import "media_graph_records.ink" as v;

// Record ports carrying PCM keep their names and source order separate
// from JSON settings. Unreferenced assets need no decoding or copying.
record Asset {name:String,source:audio.Audio,}
pub fn distinct(values:List<Asset>)->Bool {return v.distinct(values.map(fn(row)=>row.name));}
pub fn find(values:List<Asset>,name:String)->Option<audio.Audio> {
    var result:Option<audio.Audio>=None;
    for item in values {
        if item.name==name {result=Some(item.source);}
    }
    return result;
}
pub fn get(values:List<Asset>,name:String)->Result<audio.Audio,String> {
    return find(values,name).fold(fn(source)=>audio.audio(source),fn(u)=>Err(string_concat("Missing audio source ",name)));
}
