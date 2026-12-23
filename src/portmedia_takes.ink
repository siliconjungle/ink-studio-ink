module StudioMediaTakes;
// Handles refer to values in the call's object table. Keeping audio out of
// the structural kernel also preserves shared PCM and stem references.
record Take {id:u32,production:u32,report:u32,audio:u32,stems:u32,focus:u32,available:Bool,}
record Pair {key:u32,value:u32,}
record Summary {id:u32,production:u32,report:u32,}
record Collection {rows:List<Summary>,audio:List<Pair>,stems:List<Pair>,focus:List<Pair>,}
pub fn collect(takes:List<Take>,production:Bool,review:Bool)->Collection {
    var rows:Buffer<Summary>=Buffer.empty();
    var audio:Buffer<Pair>=Buffer.empty();
    var stems:Buffer<Pair>=Buffer.empty();
    var focus:Buffer<Pair>=Buffer.empty();
    for x in takes {
        if production {
            rows=rows.push(Summary{id:x.id,production:x.production,report:x.report});
            stems=stems.push(Pair{key:x.id,value:x.stems});
        }
        if review {focus=focus.push(Pair{key:x.id,value:x.focus});}
        if production || review || x.available {audio=audio.push(Pair{key:x.id,value:x.audio});}
    }
    return Collection{rows:rows.freeze(),audio:audio.freeze(),stems:stems.freeze(),focus:focus.freeze()};
}
