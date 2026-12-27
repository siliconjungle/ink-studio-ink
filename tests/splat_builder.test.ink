module Studio.SplatBuilderTests;
import "../src/splat_builder.ink" as b;
import "../src/noise.ink" as n;
import "../src/rig.ink" as r;

// Studio ee23e527 builder.js, Slate e1d8ce65 scene.js grass and stone,
// world/dressing.js and world/mushrooms.js random streams.
fn start()->b.Builder { return b.makeBuilder(8187,[2701120,1848870,3500854,8566098]); }
fn words(seed:u32)->List<f64> {
    var stream:n.Stream=n.mulberry32(seed);
    var values:Buffer<f64>=Buffer.empty();
    for i in 0..5 {
        let d=n.range(stream,0f64,4294967296f64);
        values=values.push(d.value);
        stream=d.next;
    }
    return values.freeze();
}
fn test_scatter_streams()->Bool {
    return words(8187 ^ 2513498659)==[2238341316f64,1014279456f64,2073483927f64,3548092903f64,284603990f64] &&
        words(8187 ^ 816083421)==[302204089f64,1678827783f64,798050077f64,1041440003f64,1363840936f64];
}
fn stone()->b.Builder {
    let q=start();
    let ink=b.swatch(q.settings,0,0f64);
    let a=b.iso(q,r.point(0f64,-50f64,0f64),0.001f64,ink);
    let p=b.Paint{..b.swatch(a.settings,1,1.06f64),flags:16,extra:-18545f64};
    return b.disc(a,r.point(2f64,1f64,-1f64),r.point(0f64,4f64,3f64),0.25f64,0.09f64,p);
}
fn grass()->b.Builder {
    let q=stone();
    let t=0.57f64;
    let h=0.44f64;
    let k=t*0.043f64;
    let axis=r.unit(r.point(0.8f64,0.18f64+0.2f64*t,-0.6f64));
    let l=r.unit(r.point(1.2f64*k,h,1.6f64*k));
    let p=b.Paint{..b.pigment(r.point(65.99f64,91.51f64,18.8f64),1.27f64),flags:8208,extent:h,extra:-6000f64-t};
    let v=r.point(1f64+0.6f64*t*k,0.991f64+h*t,-1f64+0.8f64*t*k);
    return b.dab(q,v,axis,l,h*0.23f64,0.023f64*(1.25f64-0.68f64*t),0.005f64,p);
}
fn test_retained_rows()->Bool {
    let w=b.finish(grass());
    let expected:List<f32>=[
        0.0,-50.0,0.0,0.0,1e-6,0.0,0.0,4208425.0,1e-6,0.0,1e-6,0.0,0.0,0.0,0.0,0.0,
        2.0,1.0,-1.0,1.06,0.0625,0.0,0.0,2504220.0,0.027684,-0.026112,0.042916,16.0,0.0,0.0,0.0,-18545.0,
        1.0083824396133423,1.2417999505996704,-0.988823413848877,1.27,0.00020019082876387984,0.0006566584925167263,
        0.0002240120666101575,1203009.0,0.010122310370206833,0.0008664446650072932,0.00030645617516711354,8208.0,0.0,0.0,0.44,-6000.57];
    var ok:Bool=true;
    for i in 0..48 { if w.data.at_or(i,-999.0)!=expected.at_or(i,0.0) {ok=false;} }
    return length(w.data)==48 && ok && b.dabAt(w,0)==None && b.dabAt(w,3)==None &&
        b.dabAt(w,1).fold(fn(d)=>d.face.index==1f64 && d.face.normal.y>0.799999999999999f64 && d.face.normal.y<0.800000000000001f64,fn(unit)=>false) &&
        b.dabAt(w,2).fold(fn(d)=>d.face.index== -1f64 && d.flags==8208.0,fn(unit)=>false);
}

fn animated()->b.Builder {
    let q=grass();
    let s=b.Settings{..q.settings,born:Some(1.25f64),wet:Some(0.25f64)};
    let p=b.Paint{..b.swatch(s,3,3f64),flags:66,phase:0.1f64,speed:2f64,extent:1f64,extra:3f64};
    let a=b.iso(b.Builder{..q,settings:s},r.point(1f64,2f64,3f64),0.15f64,p);
    return b.stick(a,r.zero(),r.point(0f64,1f64,0f64),0.5f64,0.125f64,b.Paint{..b.swatch(s,2,3f64),flags:37});
}
fn test_owned_extra_and_birth()->Bool {
    let w=b.finish(animated());
    return w.moving==[3,4] && w.back==[3] && w.data.at_or(59,0.0)==66.0 && w.data.at_or(63,0.0)==3.0 &&
        w.data.at_or(75,0.0)==549.0 && w.data.at_or(79,0.0)==1.25 && b.dabAt(w,4)==None;
}
fn test_take_keeps_random_and_resets_indexes()->Bool {
    let q=b.reseed(animated(),8187);
    let first=n.range(q.settings.random,0f64,1f64);
    let settings=b.Settings{..q.settings,random:first.next};
    let chunk=b.take(b.Builder{..q,settings:settings});
    let s=chunk.next.settings;
    let draw=n.range(s.random,0.030f64,0.052f64);
    let w=b.finish(chunk.next);
    return length(chunk.data)==80 && w.moving==[] && w.back==[] && w.faces==[] && w.data==[] &&
        first.value==0.39379646768793464f64 && draw.value==0.0488453325247392f64 &&
        n.noise3(b.field(s),0.23f64,0.15f64,-0.52f64)==0.7892511272451188f64;
}
fn test_key_wet_and_background()->Bool {
    let a=b.setLight(start(),r.point(-0.45f64,0.7f64,0.55f64));
    let settings=b.Settings{..a.settings,wet:Some(0.25f64)};
    let value=b.lit(settings,r.point(0f64,1f64,0f64));
    let q=b.Builder{..a,settings:settings};
    let w=b.finish(b.iso(q,r.point(0f64,1f64,2f64),0.5f64,b.swatch(settings,1,1f64)));
    return w.count==1 && w.issue==None && w.bg==r.point(41f64,55f64,64f64) &&
        value>0.850878294981959f64 && value<0.850878294981961f64 &&
        w.data.at_or(11,0.0)==1024.0 && w.data.at_or(15,0.0)==0.25;
}
fn test_invalid_axis_never_commits()->Bool {
    let q=stone();
    let p=b.swatch(q.settings,0,1f64);
    let w=b.finish(b.disc(q,r.zero(),r.zero(),0.2f64,0.1f64,p));
    return w.issue!=None && w.count==2 && length(w.data)==32;
}
