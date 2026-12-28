module Studio.PlayFxTests;
import "../src/play_fx.ink" as f;
import "../src/splat_builder.ink" as b;
import "../src/rig.ink" as r;

// Studio ee23e527 kg-play.js, with a leading unrelated row and a
// four-swatch test palette padded through the white core slot.
fn start(n:u32)->f.Reservation {
    let a=b.makeBuilder(8187,[2701120,1848870,3500854,8566098,0,0,0,0,0,0,0,0,0,0,16777215]);
    let paint=b.swatch(a.settings,0,0f64);
    return f.fx(b.iso(a,r.point(0f64,-50f64,0f64),0.001f64,paint),n);
}
fn digest(data:Buffer<f32>)->u32 {
    var h:u32=2166136261;
    var i:u32=16;
    while i<data.len() limit 2048 {
        h=(h ^ f32_bits(data.at_or(i,0.0)))*16777619;
        i=i+1;
    }
    return h;
}
// scene.js footDust, first four B.R() draws at seed 8187.
fn foot()->f.Frame {
    let a=start(72);
    let p=r.point(2f64,1.045f64,-1f64);
    let v=r.point(-1.1272652657828846f64,0.44007928524166345f64,0.8881307401937935f64);
    return f.update(f.mote(a.pool,p,v,3,0.16170382049866022f64),a.scene.data,1f64/60f64);
}
fn test_foot_dust()->Bool {
    let a=foot();
    return a.valid && a.data.at_or(7,0.0)==4208425.0 && a.data.at_or(27,0.0)==48.0 && digest(a.data)==780882153;
}
fn test_expiry()->Bool {
    let a=foot();
    let z=f.update(a.pool,a.data,0.3f64);
    return digest(z.data)==3791047302;
}
fn test_hide_on_following_tick()->Bool {
    let a=foot();
    let z=f.update(a.pool,a.data,0.3f64);
    let h=f.update(z.pool,z.data,0f64);
    return digest(h.data)==2291328507;
}

// Math.random repeating [1,2,3,4,5,6,7,0]/8 in kg-play.js.
fn mixed()->f.Frame {
    let a=start(16);
    let rain=f.rain(a.pool,r.point(1f64,2f64,3f64),1);
    let flake=f.flake(rain,r.point(2f64,3f64,4f64),r.point(0.125f64,0.25f64,0.375f64));
    let flash=f.flash(flake,r.point(0f64,1f64,2f64),3,0.12f64,0f64);
    let ring=f.ring(flash,r.point(1f64,1f64,1f64),2,0.1f64,1f64,0.5f64,4,0f64,0.5f64);
    let d=f.Spray{angle:0.625f64,speed:0.75f64,life:0.875f64,rise:0f64,width:0.125f64};
    let drops=f.drops(ring,r.point(0f64,1f64,1f64),1,2f64,0f64,[d]);
    let s=f.Spray{angle:0.25f64,speed:0.375f64,life:0.5f64,rise:0.625f64,width:0.75f64};
    let sparks=f.sparks(drops,r.point(2f64,1f64,1f64),2,3f64,Some(r.point(1f64,0f64,0f64)),
        [f.Spark{spray:s,extent:0.875f64}]);
    return f.update(sparks,a.scene.data,0.06f64);
}
fn test_spray_and_rings()->Bool {return digest(mixed().data)==3028340121;}
fn test_clear()->Bool {
    let a=mixed();
    let b0=f.update(f.clear(a.pool),a.data,0f64);
    return b0.pool.cursor==9 && digest(b0.data)==1397165501;
}
fn style()->f.Bolt {return f.Bolt{color:2,core:None,life:0f64,width:0f64,forks:1};}
fn test_reuse_after_clear()->Bool {
    let a=mixed();
    let q=f.update(f.clear(a.pool),a.data,0f64);
    let arc=f.arc(q.pool,r.point(1f64,2f64,3f64),r.point(2f64,3f64,3f64),style(),
        [0.125f64,0.25f64,0.375f64,0.5f64,0.625f64,0.75f64,0.875f64,0f64,0.125f64]);
    let z=f.update(arc.pool,q.data,0.05f64);
    return arc.valid && arc.consumed==9 && digest(z.data)==2413783632;
}
fn test_vertical_arc_fork()->Bool {
    let a=start(8);
    let arc=f.arc(a.pool,r.point(1f64,2f64,3f64),r.point(1f64,3f64,3f64),style(),
        [0.25f64,0.75f64,0.1f64,0.1f64,0.75f64,0.5f64,0.25f64,0.25f64,0.5f64,0.5f64,0.8f64,0.2f64,0.4f64]);
    let z=f.update(arc.pool,a.scene.data,0.05f64);
    return arc.valid && arc.consumed==13 && digest(z.data)==2360930251;
}
fn test_short_tape_and_out_of_bounds_binding()->Bool {
    let a=start(8);
    let arc=f.arc(a.pool,r.zero(),r.zero(),style(),[0.5f64]);
    let z=f.update(f.bind(arc.pool,2),a.scene.data,0f64);
    return !arc.valid && arc.consumed==0 && !z.valid && z.data.at_or(19,0.0)==3.0;
}
fn full()->f.Frame {
    let a=start(3);
    let first=f.flash(a.pool,r.point(1f64,1f64,1f64),2,0.5f64,1f64);
    let second=f.mote(first,r.point(2f64,1f64,1f64),r.zero(),3,0.1f64);
    let third=f.flash(second,r.point(3f64,1f64,1f64),3,0.2f64,1f64);
    return f.update(third,a.scene.data,0.2f64);
}
fn test_stationary_streak()->Bool {return digest(full().data)==1080497747;}
fn test_skip_live_then_replace_at_cursor()->Bool {
    let z=full();
    let gap=f.rain(z.pool,r.point(4f64,1f64,1f64),1);
    let busy=f.rain(gap,r.point(5f64,1f64,1f64),2);
    let q=f.update(busy,z.data,0.01f64);
    return q.pool.cursor==0 && digest(q.data)==2243621340;
}

// First spore from scene.js's springcap callback, isolated seed 5412.
// Compare the retained primitive to kg-play.js after fifteen 60 Hz updates.
fn test_retained_spore_matches_pool_covariance()->Bool {
    let p=r.point(-15.52631404970119f64,0.92f64,-22.748725302359905f64);
    let v=r.point(0.8774621727525986f64,3.053500894200988f64,0.06678424506040842f64);
    let m=f.moteAt(p,v,0.4476912037981674f64,0.25f64);
    return f32_from_f64(m.center.x)== -15.3069486618042 && f32_from_f64(m.center.y)==1.6833752393722534 &&
        f32_from_f64(m.center.z)== -22.73202896118164 &&
        f32_from_f64(m.covariance.first.x)==0.00048297009197995067 &&
        f32_from_f64(m.covariance.first.y)==0.0010699962731450796 &&
        f32_from_f64(m.covariance.rest.x)==0.0038989977911114693;
}

fn test_mote_frame_preserves_velocity_and_final_crossing()->Bool {
    let p=r.point(-13.733819419224746f64,1.06f64,-23.2f64);
    let v=r.point(3.7f64,0.9987295913044363f64,0f64);
    let life=0.5266897785104812f64;
    let a=f.moteFrame(p,v,life,0.25f64);
    let card=f.moteAt(p,v,life,0.25f64);
    let end=f.moteFrame(p,v,life,0.54f64);
    return a.velocity==v && a.center==card.center && a.phase==1f64-(life-0.25f64)/life &&
        card.width==0.03f64*(1f64-a.phase) && end.phase==1f64 && end.center.x==p.x+0.54f64*v.x;
}
