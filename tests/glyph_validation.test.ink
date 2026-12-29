module Studio.GlyphValidationTests;
import "../src/glyph_grid.ink" as g;
import "../src/glyph_rules.ink" as rules;
import "../src/porttype_grid.ink" as k;
import "../src/js_number.ink" as n;

fn rejects(v:Result<g.Grid,String>)->Bool {return v.fold(fn(ok)=>false,fn(error)=>true);}
fn accepted(v:Result<Bool,String>)->Bool {return v.fold(fn(ok)=>ok,fn(error)=>false);}
fn test_dimensions_alphabet_seed_and_initial_data()->Bool {
    let q=g.options(2,1);
    let hi=g.Options{..q,states:Some(256),initial:g.Initial.Fill(255),seed:-9007199254740991f64};
    return g.create(hi).fold(fn(a)=>a.cells==[255,255],fn(e)=>false) &&
        rejects(g.create(g.options(1025,1))) && rejects(g.create(g.options(0,2))) &&
        rejects(g.create(g.options(257,256))) && rejects(g.create(g.Options{..q,depth:0})) &&
        rejects(g.create(g.Options{..q,states:Some(1)})) && rejects(g.create(g.Options{..q,states:Some(257)})) &&
        rejects(g.create(g.Options{..q,boundary:"clamp"})) && rejects(g.create(g.Options{..q,seed:0.5f64})) &&
        rejects(g.create(g.Options{..q,seed:9007199254740992f64})) &&
        rejects(g.create(g.Options{..q,initial:g.Initial.Cells([0])})) &&
        rejects(g.create(g.Options{..q,initial:g.Initial.Cells([0,2])})) &&
        rejects(g.create(g.Options{..q,initial:g.Initial.Fill(2)})) && rejects(g.createWith(q,fn(p)=>2));
}
fn rejectOffsets(points:List<List<f64>>)->Bool {
    return rejects(g.create(g.Options{..g.options(2,1),neighborhood:g.Neighborhood.Offsets(points)}));
}
fn test_custom_offset_shape_bounds_and_distinctness()->Bool {
    let q=g.options(2,2);
    return rejectOffsets([]) && rejectOffsets([[0f64,0f64]]) && rejectOffsets([[0f64,-17f64]]) &&
        rejectOffsets([[1.5f64,0f64]]) && rejectOffsets([[1f64,0f64,0f64]]) &&
        rejectOffsets([[0f64,1f64],[0f64,1f64]]) && !rejectOffsets([[-16f64,16f64],[16f64,-16f64]]) &&
        rejects(g.create(g.Options{..q,lattice:Some("tri")})) &&
        rejects(g.create(g.Options{..q,lattice:Some("line")})) &&
        rejects(g.create(g.Options{..q,lattice:Some("hex"),depth:2})) &&
        rejects(g.create(g.Options{..q,depth:2,neighborhood:g.Neighborhood.Offsets([[-1f64,0f64]])})) &&
        rejects(g.create(g.Options{..q,neighborhood:g.Neighborhood.Named("faces")}));
}
fn test_wrong_rules_and_malformed_permutations()->Bool {
    let q=g.options(4,2);
    let valid:List<u32>=[3,8,13,2,7,12,1,6,11,0,5,10,15,4,9,14];
    let shift=rules.margolus(valid);
    let row=g.line(4,30);
    return rules.valid(shift) && !rules.valid(rules.margolus(valid.take(15).concat([3]))) &&
        !rules.valid(rules.margolus(valid.take(15).concat([16]))) &&
        rejects(g.create(g.Options{..q,rule:rules.rotate(4)})) &&
        rejects(g.create(g.Options{..q,rule:rules.brain(2),states:Some(2)})) &&
        rejects(g.create(g.Options{..q,rule:rules.cyclic(4,0)})) &&
        rejects(g.create(g.Options{..q,rule:rules.counts([33],[2])})) &&
        rejects(g.create(g.Options{..q,rule:rules.elementary(30)})) &&
        rejects(g.create(g.Options{..q,lattice:Some("hex"),rule:shift})) &&
        rejects(g.create(g.Options{..q,width:5,rule:shift})) &&
        rejects(g.create(g.line(4,256))) &&
        rejects(g.create(g.Options{..row,neighborhood:g.Neighborhood.Offsets([[1f64,0f64],[-1f64,0f64]])}));
}
fn proveLock(grid:g.Grid)->Result<g.Grid,String> {
    return g.stepWith(grid,1,fn(c)=>if c.x==1 {9} else {0});
}
fn invalidEdits(q:g.Grid,p:g.Edit)->Result<Bool,String> {
    let unchanged=g.edit(q,[])?;
    let noEdit=g.edit(q,[g.Edit{..p,state:Some(2)},g.Edit{..p,state:Some(3)}]);
    return Ok(unchanged==q && rejects(noEdit) && rejects(g.edit(q,[p])) &&
        rejects(g.edit(q,[g.Edit{..p,z:Some(0),locked:Some(true)}])) &&
        g.get(q,3,0,0).fold(fn(t)=>false,fn(e)=>true) && g.position(q,0,1,0).fold(fn(t)=>false,fn(e)=>true) && g.slice(q,1).fold(fn(t)=>false,fn(e)=>true));
}
fn invalidSnapshots(q:g.Grid,saved:g.Frame)->Bool {
    return rejects(g.restore(q,g.Frame{..saved,cells:[1,2,1]})) && rejects(g.restore(q,g.Frame{..saved,locked:[0,2,0]})) &&
        rejects(g.restore(q,g.Frame{..saved,blocked:Some([])})) && rejects(g.restore(q,g.Frame{..saved,tick:0.5f64})) &&
        rejects(g.restore(q,g.Frame{..saved,depth:2})) && rejects(g.restore(q,g.Frame{..saved,width:4}));
}
fn masks(q:g.Grid)->Result<Bool,String> {
    let p=g.change(1,0);
    let first=g.edit(q,[g.Edit{..p,blocked:Some(true),state:Some(2)},g.Edit{..p,state:Some(2),locked:Some(true)}])?;
    let saved=g.snapshot(first);
    let second=g.edit(first,[g.Edit{..p,blocked:Some(false),state:Some(2)}])?;
    let fixed=proveLock(second)?;
    let restored=g.restore(second,saved)?;
    let freed=g.reset(first);
    return Ok(accepted(invalidEdits(q,p)) && invalidSnapshots(q,saved) &&
        q.revision==0f64 && first.revision==1f64 && saved.blocked==Some([0,1,0]) &&
        saved.cells==[1,0,1] && saved.locked==[0,1,0] && fixed.cells==[0,2,0] &&
        g.snapshot(restored)==saved && g.snapshot(freed).blocked==None && g.snapshot(freed)==g.snapshot(q));
}
fn test_edit_order_obstacles_and_incompatible_restore()->Bool {
    let q=g.create(g.Options{..g.options(3,1),states:Some(3),initial:g.Initial.Fill(1)});
    return q.fold(fn(grid)=>accepted(masks(grid)),fn(e)=>false);
}
fn idle(grid:g.Grid,count:u32)->Result<g.Grid,String> {
    return g.stepWith(grid,count,fn(c)=>c.state);
}
fn budgets()->Result<Bool,String> {
    let empty=g.create(g.options(1,1))?;
    let q=g.create(g.Options{..g.options(100,100),rule:rules.life()})?;
    let max=g.create(g.options(256,256))?;
    let example=g.pattern([1]);
    let tooMany=buffer_fill(33,example).freeze();
    let tooBig=buffer_fill(17,example).freeze();
    return Ok(rejects(g.step(empty,1)) && rejects(g.back(q,1)) && rejects(g.step(q,0)) &&
        rejects(g.step(q,356)) && rejects(g.step(q,10001)) && rejects(idle(max,10000)) &&
        rejects(g.learn(empty,tooMany)) && rejects(g.learn(max,tooBig)) && rejects(g.learn(empty,[g.pattern([2])])) &&
        rejects(g.learn(empty,[k.Pattern{..example,weight:1.01f64}])) && rejects(g.learn(empty,[g.pattern([])])) &&
        accepted(memory(empty,example)));
}
fn memory(empty:g.Grid,example:k.Pattern)->Result<Bool,String> {
    let learned=g.learn(empty,[example])?;
    let reset=g.reset(learned);
    let kept=g.restore(reset,g.snapshot(empty))?;
    return Ok(rejects(g.recall(empty,1,1f64,0f64)) && rejects(g.recall(kept,1,0f64,0f64)) &&
        rejects(g.recall(kept,1,1.1f64,0f64)) && rejects(g.recall(kept,1,1f64,-0.1f64)) &&
        rejects(g.recall(kept,1,1f64,1.1f64)) && kept.patterns==[example] &&
        kept.revision==3f64 && !rejects(g.recall(kept,1,1f64,0f64)));
}
fn test_work_limits_and_memory_lifetime()->Bool {return accepted(budgets());}
fn second(draw:g.Roll)->u32 {return n.uint32(floor(g.next(draw).value*256f64));}
fn nextRandom(grid:g.Grid)->Result<g.Grid,String> {
    return g.stepWith(grid,1,fn(c)=>second(c.random));
}
fn longClock()->Result<Bool,String> {
    let q=g.createWith(g.Options{..g.options(3,2),seed:-2323898401f64,states:Some(256)},fn(p)=>second(p.random))?;
    let restored=g.restore(q,g.Frame{..g.snapshot(q),tick:4294967296f64})?;
    let high=nextRandom(restored)?;
    let end=g.restore(q,g.Frame{..g.snapshot(q),tick:9007199254740990f64})?;
    let last=nextRandom(end)?;
    return Ok(q.cells==[210,231,194,192,195,126] && high.cells==[125,119,254,60,183,224] &&
        last.cells==[184,22,190,79,98,137] && last.tick==9007199254740991f64 &&
        rejects(idle(last,1)) && rejects(g.restore(q,g.Frame{..g.snapshot(q),tick:-1f64})));
}
fn test_second_random_draw_and_full_tick_range()->Bool {return accepted(longClock());}

fn invalidFirst(q:g.Grid)->Result<g.Grid,String> {
    return g.stepWith(q,3,fn(c)=>choose(c.x==0,2,0));
}
fn test_invalid_first_state_cannot_be_cleared_by_a_valid_neighbor()->Bool {
    let options=g.options(3,1);
    let q=g.create(options);
    return rejects(g.create(g.Options{..options,initial:g.Initial.Cells([2,0,0])})) &&
        q.fold(fn(grid)=>rejects(invalidFirst(grid)),fn(e)=>false);
}
