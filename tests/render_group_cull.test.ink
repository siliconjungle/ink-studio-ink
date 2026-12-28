module Test.RenderGroupCull;

import "../src/render_budget.ink" as b;
import "../src/render_group_cull.ink" as c;
import "../src/rig.ink" as r;

// SlateDepthOrder JS fallback e1d8ce650ac93bf3b952ac1a9534eec9da2aa4fc,
// FrameBudget ee23e527e767bd90a47edc8a817c6774dbfd7a83.
fn clip(x:f64)->List<f64> {
    return [1f64,0f64,0f64,0f64,0f64,1f64,0f64,0f64,0f64,0f64,1f64,0f64,x,0f64,0f64,1f64];
}
fn scene()->c.State {
    var rows:Buffer<f32>=buffer_fill(192,0.0);
    for i in 0..12 {
        let k=wrapping_shr(i,1);
        rows=rows.set(i*16,[1.75,0.0,0.0,9.0,0.0,0.0].at_or(k,0.0));
        if k==1 {rows=rows.set(i*16+2,6.0);}
        if i!=9 {rows=rows.set(i*16+15,[-1000.0,0.0,-1064.0,-1128.0,-1064.0,0.0].at_or(k,0.0));}
    }
    let data=rows.freeze();
    let groups=b.staticGroupsPacked(data,12,[b.Span{start:10,end:12}],2).fold(fn(v)=>v,fn(e)=>[]);
    return c.create(groups,11,data,3);
}
fn move(s:c.State,x:f64,band:u32,t:c.Timber)->c.State {
    return c.update(s,clip(x),1f64,band,t,false).fold(fn(v)=>v,fn(e)=>s);
}
fn test_depth_margin_and_reentry()->Bool {
    let t=c.clearTimber();
    let a=move(scene(),0f64,0,t);
    let d=move(a,-0.3f64,0,t);
    let e=move(d,0f64,0,t);
    let f=move(e,0.1f64,0,t);
    return a.revision==1 && c.visible(a)==[4,5,8,9,10] && d.revision==2 &&
        c.visible(d)==[0,1,4,5,8,9,10] && e.revision==2 && c.visible(e)==c.visible(d) &&
        f.revision==3 && c.visible(f)==c.visible(a) && !c.actorVisible(a,r.point(0f64,0f64,6f64),0.1f64,0);
}
fn test_crown_mask_and_two_eyes()->Bool {
    let t=c.Timber{revision:1,down:2,falling:4};
    let a=move(scene(),0f64,0,c.clearTimber());
    let d=move(a,0f64,0,t);
    let away=move(d,0f64,1,t);
    let other=move(away,0f64,2,t);
    let home=move(other,0f64,0,t);
    return d.revision==2 && c.visible(d)==[6,7,8,9,10] && away.revision==3 && c.visible(away)==[] &&
        !c.actorVisible(away,r.zero(),0.1f64,0) && c.actorVisible(away,r.point(0f64,0f64,11f64),20f64,1) &&
        other.revision==3 && home.revision==4 && c.visible(home)==c.visible(d) && c.actorVisible(home,r.zero(),0.1f64,0);
}
fn page(s:c.State,data:List<f32>,n:u32,buried:Bool)->c.State {
    let p=c.plant(s,data,0,n,128).fold(fn(v)=>v,fn(e)=>s);
    return c.update(p,clip(0f64),1f64,0,c.clearTimber(),buried).fold(fn(v)=>v,fn(e)=>s);
}
fn test_grass_empty_and_mixed_page()->Bool {
    let rows:Buffer<f32>=buffer_fill(2048,0.0);
    let data=rows.set(12,-1.0).set(15,-6000.0).set(28,-1.0).set(31,-6001.0).freeze();
    let groups=b.staticGroupsPacked(data,128,[b.Span{start:0,end:128}],128).fold(fn(v)=>v,fn(e)=>[]);
    let a=page(c.create(groups,128,data,0),data,2,false);
    let d=page(a,data,2,true);
    let e=page(d,data,3,true);
    let f=page(e,data,0,false);
    let g=page(f,data,2,false);
    return c.visible(a)==[0,1] && c.visible(d)==[] && c.visible(e)==[0,1,2] && c.visible(f)==[] &&
        c.visible(g)==[0,1] && g.revision==5 && c.plant(g,data,1,3,128)==Err("Invalid group page");
}
