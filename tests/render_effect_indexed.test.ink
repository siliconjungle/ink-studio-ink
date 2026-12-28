module Studio.RenderEffectIndexedTests;

import "std:json" as j;
import "../src/render_effect_indexed.ink" as ink;
import "../src/rig.ink" as r;

import "render_indexed_fixture.ink" as art;
fn compile()->Result<ink.Raster,String> {
    return ink.prepare(art.raster("0"),j.object([art.primary("primary","3"),art.reverse()]),art.palette());
}
fn color(p:ink.Raster,x:f64,t:f64)->r.Point {
    let sample=ink.read(p,x,0.5f64,t);
    return if sample.amount==0f64 {r.point(0.25f64,0.25f64,0.25f64)} else {sample.rgb};
}
fn members(p:ink.Raster)->Bool {
    let red=r.point(1f64,0f64,0f64);
    return color(p,0.5f64,0.99f64)==red && color(p,0.5f64,-1f64)==r.point(0f64,0f64,1f64) &&
        color(p,1.5f64,0f64)==r.point(1f64,0f64,1f64) && color(p,1.5f64,1f64)==r.point(0f64,1f64,1f64) &&
        color(p,2.5f64,1f64)==red && color(p,3.5f64,1f64)==r.zero() &&
        length(p.palette)==8 && p.palette.at_or(0,r.zero())==red && p.palette.at_or(2,r.zero())==red;
}
fn test_forward_reverse_fixed_and_black_indices_keep_their_own_identity()->Bool {
    let compiled=compile();
    let forward=compiled.fold(fn(p)=>color(p,0.5f64,1f64),fn(e)=>r.zero());
    return forward==r.point(0f64,1f64,0f64) && compiled.fold(fn(p)=>members(p),fn(e)=>false);
}
fn wrapped(p:ink.Raster)->Bool {
    let base=r.point(0.25f64,0.25f64,0.25f64);
    return color(p,4.5f64,1f64)==base && color(p,-2.220446049250313e-16f64,1f64)==base &&
        color(p,5.5f64,7f64)==color(p,0.5f64,1f64) && color(p,1.5f64,7f64)==color(p,1.5f64,1f64);
}
fn test_empty_slots_wrap_at_negative_epsilon_and_looped_time_matches_the_earlier_seek()->Bool {
    return compile().fold(fn(p)=>wrapped(p),fn(e)=>false);
}
fn test_decimal_period_and_inclusive_ranges_keep_the_exact_step_boundary()->Bool {
    let q=j.object([art.item("range",j.array([j.number("1"),j.number("3")])),art.numeric("period","0.1")]);
    let fast=ink.prepare(art.raster("0"),j.object([art.item("fast",q)]),art.palette());
    return fast.fold(fn(p)=>color(p,0.5f64,0.3f64)==r.point(1f64,0f64,0f64),fn(e)=>false);
}
fn bad(slot:String,rules:List<j.Member>)->Bool {
    return ink.prepare(art.raster(slot),j.object(rules),art.palette()).fold(fn(p)=>false,fn(reason)=>true);
}
fn test_out_of_bounds_unknown_role_nonpositive_period_and_overlapping_groups_fail()->Bool {
    let first=art.primary("primary","3");
    let conflict=art.item("bad",j.object([art.item("slots",j.array([j.number("2"),j.number("7")])),art.numeric("period","3")]));
    return bad("99",[first]) && bad("0",[art.primary("missing","2")]) &&
        bad("0",[art.primary("primary","0")]) && bad("0",[first,art.reverse(),conflict]);
}
