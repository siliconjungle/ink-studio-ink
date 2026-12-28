module Studio.SkyScheduleTests;
import "../src/sky_schedule.ink" as s;
import "../src/sky_environment.ink" as sky;
import "../src/rig.ink" as r;
import "../src/js_math.ink" as m;

// ee23e527 sky-environment.js compile/sample/interrupt on Meadow colours.
fn close(a:f64,b:f64)->Bool {return m.abs(a-b)<1e-9f64;}
fn rgb(q:r.Point,x:f64,y:f64,z:f64)->Bool {return close(q.x,x)&&close(q.y,y)&&close(q.z,z);}
fn profiles()->List<s.Profile> {
    let a=s.Profile{id:"morning",values:[s.paint("zenith",0x7eacbc),s.number("sunAzimuth",6.2f64),s.number("overcast",0f64)]};
    let b=s.Profile{id:"evening",values:[s.number("overcast",0.5f64),s.paint("zenith",0xf16833),s.number("sunAzimuth",0.2f64)]};
    return [a,b,s.Profile{id:"wind",values:[s.number("overcast",0.2f64)]},s.Profile{id:"squall",values:[s.number("overcast",1f64)]},
        s.Profile{id:"sunset",values:[s.paint("zenith",0x224488),s.number("sunAzimuth",5.7f64)]},
        s.Profile{id:"bright",values:[s.paint("zenith",0xffdc8f)]}];
}
fn source()->s.Source {
    let cycle=s.Sequence{id:"sky",duration:8f64,loop:true,keys:[s.Key{at:0f64,profile:"morning",ease:"linear"},
        s.Key{at:4f64,profile:"evening",ease:"smooth"}]};
    let storm=s.Sequence{id:"front",duration:5f64,loop:false,keys:[s.Key{at:0f64,profile:"wind",ease:"hold"},
        s.Key{at:3f64,profile:"squall",ease:"smooth"}]};
    let first=s.Track{id:"cycle",sequence:"sky",speed:2f64,offset:1f64};
    let last=s.Track{id:"storm",sequence:"front",speed:1f64,offset:0f64};
    return s.Source{profiles:profiles(),defaults:[s.number("sunStrength",0.7f64)],sequences:[cycle,storm],tracks:[first,last],
        events:[s.Event{at:2f64,duration:3f64,profile:"bright",ease:"smooth"},s.Event{at:1f64,duration:4f64,profile:"sunset",ease:"linear"}]};
}
fn seek(p:s.Program)->Bool {
    let a=s.resolved(s.sample(p,-0.5f64));
    let b=s.resolved(s.sample(p,2.75f64));
    let c=s.resolved(s.sample(p,3f64));
    let d=s.frame(p,2.75f64,sky.backdrop());
    return close(a.sunAzimuth,0.05840734641020698f64) && rgb(a.zenith,0.7637069000523439f64,0.5615401026380157f64,0.5544980603098255f64) &&
        close(b.sunAzimuth,6.021072933822129f64) && rgb(b.zenith,0.6635351997907483f64,0.6194458000364366f64,0.6170103400117531f64) &&
        b.overcast==0.2f64 && c.overcast==1f64 && close(c.sunAzimuth,5.9853981633974485f64) &&
        rgb(sky.shade(d,d.sun),0.8700758645921248f64,0.8169973867417438f64,0.7206480323400052f64);
}
fn test_overlapping_tracks_sparse_interrupt_and_hold()->Bool {
    return match s.compile(source(),[]) {Ok(p)=>seek(p),Err(reason)=>false,};
}
fn pin(p:s.Program)->Bool {
    let b=s.resolved(s.sample(p,2.75f64));
    return close(b.sunAzimuth,-0.14264357189106885f64) && b.overcast==0.2f64 &&
        rgb(b.zenith,0.8630478500272695f64,0.4973773659726373f64,0.37466686004511257f64);
}
fn test_track_override_changes_capture()->Bool {
    return match s.compile(source(),[s.Pin{track:"cycle",profile:"evening"}]) {Ok(p)=>pin(p),Err(reason)=>false,};
}
fn change(p:s.Program)->Bool {
    let a=match s.withTransitions(p,[]) {Ok(q)=>s.resolved(s.sample(q,4.5f64)),Err(reason)=>sky.defaults(),};
    let e=s.Event{at:2f64,duration:2f64,ease:"smooth",profile:"wind"};
    let b=match s.interrupt(p,e) {Ok(q)=>s.resolved(s.sample(q,3f64)),Err(reason)=>sky.defaults(),};
    return a.sunAzimuth==6.2f64 && a.overcast==1f64 && b.overcast==0.2f64 &&
        s.resolved(s.sample(p,3f64)).overcast==1f64 && close(b.sunAzimuth,5.9853981633974485f64);
}
fn test_transition_replacement_preserves_old_timeline()->Bool {
    return match s.compile(source(),[]) {Ok(p)=>change(p),Err(reason)=>false,};
}
fn test_incompatible_pin_rejected()->Bool {
    return match s.compile(source(),[s.Pin{track:"cycle",profile:"wind"}]) {Ok(p)=>false,Err(reason)=>true,};
}
fn checkStyles(p:s.Program)->Bool {
    let cloud=sky.splat(0f64,0.2f64,0.1f64,0.2f64,sky.rgb(0xff8033),0.8f64,1f64,r.point(1f64,1f64,1f64));
    let layer=s.Style{id:"cloud",gain:Some("light"),tint:Some("shade")};
    let b=sky.Backdrop{..sky.backdrop(),splats:[cloud]};
    return s.named(p,"dim")==Ok([s.number("light",0f64)])&&s.bind(p,b,[layer],None,None).fold(fn(scene)=>
        close(s.boundFrame(scene,3f64).splats.at_or(0,cloud).opacity,0.3f64)&&
        rgb(s.boundFrame(scene,3f64).splats.at_or(0,cloud).tint,0.4941176470588236f64,0.3385774702037678f64,0.14745098039215687f64)&&
        length(s.boundFrame(scene,4f64).splats)==0,fn(err)=>false);
}
fn test_scheduled_splat_tint_gain_and_removal()->Bool {
    let src=s.Source{defaults:[s.number("light",0.75f64),s.paint("shade",0x7eacbc)],sequences:[],tracks:[],
        profiles:[s.Profile{id:"dim",values:[s.number("light",0f64)]}],events:[s.Event{profile:"dim",at:2f64,duration:2f64,ease:"linear"}]};
    return s.compile(src,[]).fold(fn(p)=>checkStyles(p),fn(err)=>false);
}
