module Studio.GlyphRecallTests;
import "../src/glyph_grid.ink" as g;
import "../src/porttype_grid.ink" as k;

// Additional traces from the factory at ee23e527. Each hash covers
// every packed cell, in order, after one complete recall call.
fn digest(states:List<u32>)->u32 {
    var hash:u32=2166136261;
    for value in states {hash=(hash ^ value)*16777619;}
    return hash;
}
fn weighted()->Result<g.Grid,String> {
    let ids:List<u32>=buffer_fill(1024,0).freeze().map_indexed(fn(i)=>fn(v)=>i);
    let first=ids.map(fn(i)=>rem_or(i,5,0));
    let second=ids.map(fn(i)=>rem_or(i ^ wrapping_shr(i,3),5,0));
    let third=ids.map(fn(i)=>rem_or(3*i+1,5,0));
    let initial=ids.map(fn(i)=>if rem_or(i,13,0)==0 {second.at_or(i,0)}
        else {rem_or(i+choose(rem_or(i,7,0)==0,2,0),5,0)});
    let patterns=[g.pattern(first),k.Pattern{cells:second,weight:0.7f64},k.Pattern{cells:third,weight:0.25f64}];
    let q=g.create(g.Options{..g.options(32,32),states:Some(5),seed:-3495f64,
        initial:g.Initial.Cells(initial),patterns:patterns})?;
    return g.edit(q,[g.Edit{..g.change(0,0),locked:Some(true),state:Some(4)},
        g.Edit{..g.change(31,31),blocked:Some(true)},g.Edit{..g.change(13,17),locked:Some(true)},
        g.Edit{..g.change(6,2),blocked:Some(true)}]);
}
fn test_weighted_memory_at_1024_sites()->Bool {
    let start=weighted();
    let a=start.fold(fn(q)=>g.recall(q,1,0.42f64,0.22f64),fn(e)=>Err(e));
    let b=a.fold(fn(q)=>g.recall(q,2,0.33f64,0f64),fn(e)=>Err(e));
    let c=b.fold(fn(q)=>g.recall(q,1,1f64,0.4f64),fn(e)=>Err(e));
    return start.fold(fn(q)=>digest(q.cells)==915557645,fn(e)=>false) &&
        a.fold(fn(q)=>digest(q.cells)==3408892710,fn(e)=>false) &&
        b.fold(fn(q)=>digest(q.cells)==2537920176,fn(e)=>false) &&
        c.fold(fn(q)=>digest(q.cells)==1098369486 && q.tick==4f64 && q.revision==4f64,fn(e)=>false);
}
fn maxAlphabet()->Result<Bool,String> {
    let q=g.create(g.Options{..g.options(3,2),states:Some(256),seed:-1f64,
        initial:g.Initial.Cells([255,0,10,14,200,254]),
        patterns:[g.pattern([255,1,1,1,1,254]),g.pattern([1,0,10,14,200,2])]})?;
    let end=g.restore(q,g.Frame{..g.snapshot(q),tick:4294967295f64})?;
    let a=g.recall(end,1,1f64,1f64)?;
    let b=g.recall(a,1,0.3f64,0.6f64)?;
    let c=g.recall(b,1,1f64,0f64)?;
    return Ok(a.cells==[1,105,213,84,106,165] && b.cells==[1,105,213,24,254,165] &&
        c.cells==[1,0,10,14,200,2] && c.tick==4294967298f64);
}
fn test_noise_across_256_states_past_tick_4294967295()->Bool {
    return maxAlphabet().fold(fn(v)=>v,fn(e)=>false);
}
fn noVotes()->Result<Bool,String> {
    let q=g.create(g.Options{..g.options(3,1),states:Some(3),initial:g.Initial.Cells([0,1,2]),
        patterns:[g.pattern([2,2,2]),g.pattern([1,1,1])]})?;
    let pins=g.edit(q,[g.Edit{..g.change(0,0),locked:Some(true)},g.Edit{..g.change(1,0),blocked:Some(true)},
        g.Edit{..g.change(2,0),locked:Some(true)}])?;
    let idle=g.recall(pins,3,1f64,1f64)?;
    let single=g.create(g.Options{..g.options(1,1),states:Some(4),initial:g.Initial.Fill(3),
        patterns:[g.pattern([2]),g.pattern([0]),g.pattern([1])]})?;
    let tied=g.recall(single,10,1f64,0f64)?;
    return Ok(idle.cells==[0,0,2] && idle.tick==3f64 && idle.revision==2f64 &&
        tied.cells==[3] && tied.tick==10f64 && tied.revision==1f64);
}
fn test_empty_update_order_and_no_self_coupling()->Bool {
    return noVotes().fold(fn(v)=>v,fn(e)=>false);
}
