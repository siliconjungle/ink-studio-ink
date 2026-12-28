module Studio.GeometryVoxelText;
import "geometry_voxels.ink" as v;
import "geometry_profile.ink" as p;

// kl-vox uses JS string indexing, including two separate cells for a
// supplementary code point. Keep keys in Object.keys order at the boundary.
pub fn units(s:String)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    var value:u32=0;
    var more:u32=0;
    for i in p.indices(string_byte_len(s)) {
        let b=string_byte_at(s,i).fold(fn(n)=>n,fn(u)=>0);
        if b<128 {value=b;}
        else {if b<192 {value=value*64+(b&63);more=more-1;}
        else {if b<224 {value=b&31;more=1;}
        else {if b<240 {value=b&15;more=2;}
        else {value=b&7;more=3;}}}}
        if more==0 {
            if value<=65535 {out=out.push(value);}
            else {
                let n=value-65536;
                out=out.push(55296+quot_or(n,1024,0)).push(56320+(n&1023));
            }
        }
    }
    return out.freeze();
}
pub fn layer(text:String,copies:u32)->v.Layer {
    var rows:Buffer<List<u32>>=Buffer.empty();
    var row:Buffer<u32>=Buffer.empty();
    for ch in units(text) {
        if ch==47||ch==10 {rows=rows.push(row.freeze());row=Buffer.empty();}
        else {row=row.push(ch);}
    }
    return v.Layer{rows:rows.push(row.freeze()).freeze(),copies:copies};
}
pub fn rows(text:List<String>,copies:u32)->v.Layer {
    return v.Layer{rows:text.map(fn(line)=>units(line)),copies:copies};
}
record Parsed {keys:List<String>,grid:v.Grid,}
pub fn parse(layers:List<v.Layer>,keys:List<String>,front:Bool,mirror:String)->Parsed {
    let ids=keys.map(fn(text)=>units(text));
    let letters=ids.map(fn(a)=>if length(a)==1 {a.at_or(0,65536)} else {65536});
    let grid=v.parse(layers,letters,front,if mirror=="x" {1} else {if mirror=="xo" {2} else {0}});
    return Parsed{keys:keys,grid:grid};
}
