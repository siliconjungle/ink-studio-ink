module StudioPortfieldWater;
import "geometry_profile.ink" as g;
import "js_math.ink" as m;

record Medium {tint:List<f64>,extinction:List<f64>,deep:List<f64>,}
pub fn color(bytes:List<f64>)->List<f64> {return bytes.map(fn(x)=>x/255f64);}
pub fn roughness(blur:f64)->f64 {return m.min(1f64,blur/8f64);}
pub fn medium(absorption:f64,scattering:f64,scale:f64,color:List<f64>,deep:List<f64>)->Medium {
    let extinction=absorption+scattering;
    let scatter=if extinction==0f64 {0f64} else {scattering/extinction};
    let tint=color.map(fn(c)=>if extinction==0f64 {0f64} else {c*scattering/extinction});
    let e=extinction*scale;
    return Medium{tint:tint,extinction:[e,e,e],deep:deep.map(fn(x)=>x*scatter)};
}
record Tile {active:Bool,prior:u32,label:u32,}
record Transition {active:List<u32>,rebuilt:List<u32>,reused:List<u32>,removed:List<u32>,same:Bool,}
pub fn transition(tiles:List<Tile>,before:List<u32>,cached:Bool)->Transition {
    var active:Buffer<u32>=Buffer.empty();
    var rebuilt:Buffer<u32>=Buffer.empty();
    var reused:Buffer<u32>=Buffer.empty();
    var removed:Buffer<u32>=Buffer.empty();
    var present:Buffer<Bool>=buffer_fill(length(before)+length(tiles),false);
    var count:u32=0;
    var kept:u32=0;
    for i in g.indices(length(tiles)) {
        let tile=tiles.at_or(i,Tile{active:false,prior:0,label:0});
        if tile.active {
            active=active.push(i);
            count=count+1;
            present=present.set(tile.label,true);
            if cached && tile.prior<length(before) {
                reused=reused.push(i);
                kept=kept+1;
            } else {rebuilt=rebuilt.push(i);}
        }
    }
    for i in g.indices(length(before)) {
        if !present.at_or(before.at_or(i,0),false) {removed=removed.push(i);}
    }
    return Transition{active:active.freeze(),rebuilt:rebuilt.freeze(),reused:reused.freeze(),removed:removed.freeze(),same:cached && count==length(before) && kept==count};
}
