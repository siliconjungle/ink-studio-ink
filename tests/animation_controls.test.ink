module StudioAnimationControlsTests;
import "../src/animation_controls.ink" as a;
import "../src/animation_timing.ink" as t;
import "../src/animation_clip.ink" as c;
import "../src/geometry_math.ink" as m;
fn close(x:f64,y:f64)->Bool {return m.abs(x-y)<1e-10f64;}
fn test_path()->Bool {
    let p=a.path([[0f64,0f64],[2f64,1f64],[4f64,0f64]],false,4,0.8f64);
    let v=a.at(p,1.5f64);
    let loop=a.path([[0f64,0f64],[2f64,0f64],[2f64,1f64]],true,8,0f64);
    return close(p.total,4.498255364011184f64)&&close(v.p.at_or(0,0f64),1.2946340842580724f64)&&
        close(v.tan.at_or(1,0f64),0.46290256591123935f64)&&a.at(loop,-0.5f64)==a.at(loop,loop.total-0.5f64);
}
fn test_dynamics()->Bool {
    let keys=[t.key(0f64,[2f64]),t.key(1f64,[6f64])];
    let d=a.Dynamic{..a.dynamicDefaults(),timed:true,delay:0.25f64,duration:0.5f64,pingpong:true,amounts:[keys,[],[],[t.key(0f64,[-3f64])]]};
    return a.param(keys,0.5f64,1f64)==4f64&&a.param([],0.5f64,1f64)==1f64&&a.dynamic(d,0.5f64)==[2f64,0f64,0f64,0.01f64,1f64,0f64,0f64]&&
        a.poseAt(0.25f64,[[0f64,0f64,1f64],[0.5f64,2f64,3f64],[1f64,8f64,9f64]])==[1f64,2f64];
}
fn axis(from:f64,to:f64,invert:Bool)->a.Axis {
    let start=t.Key{..t.key(0f64,[0f64,0f64,from]),curve:"linear"};
    let tr=c.Track{part:0,channel:"rot",keys:[start,t.key(1f64,[0f64,0f64,to])]};
    return a.Axis{source:c.clip("arm",1f64,false,[tr]),invert:invert};
}
fn test_joint_copy()->Bool {
    let v=a.joystick(Some(axis(0f64,100f64,true)),Some(axis(10f64,10f64,false)),[0.5f64,1f64],[]);
    let u=a.unrestricted();
    let axes=[a.Limit{..u,offset:1f64},a.Limit{..u,enabled:false},a.Limit{..u,offset:2f64,max:Some(30f64)}];
    let w=a.copy(v,a.Copy{part:1,source:Some(0),channel:"rot",owner:false,axes:axes},0.5f64);
    return c.get(w,0,"rot",[])==[0f64,0f64,35f64]&&c.get(w,1,"rot",[])==[0.5f64,0f64,15f64];
}
fn test_swaps()->Bool {
    let group=a.Group{parts:[0,1],active:None,keys:[a.Swap{time:0.5f64,part:1}]};
    let pose=a.soloPose(group,0.5f64,[]);
    return a.solo(group,0.49f64)==0&&a.solo(group,0.5f64)==1&&c.get(pose,0,"show",[])==[0f64]&&c.get(pose,1,"show",[])==[1f64];
}
