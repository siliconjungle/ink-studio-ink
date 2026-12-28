module Studio.AnimationSkinTests;
import "../src/animation_skin.ink" as skin;
import "../src/animation_skin_groups.ink" as group;
import "../src/animation_puppet.ink" as puppet;
import "../src/animation_deform.ink" as deform;
import "../src/animation_skeleton.ink" as skeleton;
import "../src/animation_skin_pose.ink" as live;
import "../src/animation_spine_pose.ink" as packed;
import "../src/rig.ink" as r;
import "../src/deform_splats.ink" as d;

// ee23e527 ki-deform.js. One plain row, wind, independent motion,
// a plain row with upper flag bits and an unselected neighbour.
fn world()->d.World {
    return d.World{data:[
        0.0,0.0,0.0,90.0,1.0,0.2,0.3,91.0,2.0,0.4,3.0,0.0,0.0,0.0,0.0,0.0,
        1.0,0.75,0.0,90.0,1.0,0.2,0.3,91.0,2.0,0.4,3.0,11.0,1.0,1.9,0.022,0.0,
        2.0,1.0,0.0,90.0,1.0,0.2,0.3,91.0,2.0,0.4,3.0,4.0,0.0,0.0,0.0,0.0,
        3.0,2.0,0.0,90.0,1.0,0.2,0.3,91.0,2.0,0.4,3.0,16.0,0.0,0.0,0.0,0.0,
        4.0,2.0,0.0,90.0,1.0,0.2,0.3,91.0,2.0,0.4,3.0,0.0,0.0,0.0,0.0,0.0
    ],frames:[],rows:[]};
}
fn curve(p:r.Point)->r.Point {return r.point(p.x+p.y*p.y,p.y*2f64,p.z+0.5f64);}
fn sliced()->Result<skin.Skin,String> {return skin.skin(world(),[0,1,2,3],skin.slices(2));}
fn test_grid()->Bool {
    let o=skin.Options{..skin.slices(7),grid:Some(skin.Grid{x:2,y:2,z:1})};
    return skin.skin(world(),[0,1,2,3],o).fold(fn(v)=>v.selection.weights.map(fn(w)=>w.first)==[0,0,3,3] &&
        v.selection.weights.map(fn(w)=>w.second)==[0,2,1,0] && v.selection.weights.map(fn(w)=>w.w)==[0.0,0.25,0.5,0.0] &&
        v.layout.cells.at_or(3,r.zero())==r.point(2.25f64,1.5f64,0f64),fn(e)=>false);
}
fn paint(layout:skin.Layout)->Result<packed.Rig,String> {
    let post=r.Transform{axes:r.identity(),offset:r.point(1f64,0f64,0f64)};
    return skin.fill(layout,skin.palette(3),1,fn(p)=>curve(p),post);
}
fn checkFill(v:skin.Skin)->Bool {
    return v.selection.weights.map(fn(w)=>w.first)==[0,0,1,1] &&
        v.selection.weights.map(fn(w)=>w.second)==[0,1,0,1] &&
        paint(v.layout).fold(fn(a)=>a.dirty==[0,1,1] &&
            a.matrices.at_or(21,0.0)==0.75 && a.matrices.at_or(33,0.0)==-1.25,fn(e)=>false);
}
fn test_fill()->Bool {return sliced().fold(fn(v)=>checkFill(v),fn(e)=>false);}

fn bind()->Result<live.Live,String> {
    let v=sliced()?;
    let post=r.Transform{axes:r.identity(),offset:r.point(1f64,0f64,0f64)};
    let a=skin.fill(v.layout,skin.palette(2),0,fn(p)=>curve(p),post)?;
    return live.bind(world(),v.selection,a,true);
}
fn first()->Result<live.Live,String> {
    let s=bind()?;
    return live.update(s,1f64,0.01f64,fn(c)=>s.bones,[]);
}
fn results(a:live.Live)->Bool {
    let v=live.posed(a);
    return a.binding.boned==[0,1,3] && a.binding.cpu==[2] && a.rows==[1] &&
        a.world.data.at_or(27,0.0)==13.0 && a.world.data.at_or(59,0.0)==28.0 &&
        v.at_or(16,0.0)==2.375 && v.at_or(27,0.0)==11.0 && v.at_or(29,0.0)==1.9 &&
        v.at_or(32,0.0)==3.75 && v.at_or(36,0.0)==20.2 && v.at_or(43,0.0)==4.0 &&
        v.at_or(48,0.0)==7.75 && v.at_or(59,0.0)==16.0 && v.at_or(64,0.0)==4.0;
}
fn test_live_pose()->Bool {return first().fold(fn(s)=>results(s),fn(e)=>false);}
fn repeatPose()->Result<Bool,String> {
    let s=bind()?;
    let a=live.update(s,1f64,0.01f64,fn(c)=>s.bones,[false,false,true])?;
    let v=live.update(a,2f64,0.01f64,fn(c)=>s.bones,[])?;
    let w=live.update(v,3f64,0.01f64,fn(c)=>s.bones,[])?;
    return Ok(a.rows==[0] && a.world.data.at_or(32,0.0)==2.0 && v==w && results(w));
}
fn test_cpu_rest()->Bool {return repeatPose().fold(fn(ok)=>ok,fn(e)=>false);}
fn drift(p:r.Point)->r.Point {return r.point(p.x+1f64,p.y,p.z+p.y*p.y);}
fn warped(s:live.Live,rig:packed.Rig,time:f64,dt:f64)->Result<live.Live,String> {
    return live.warp(s,live.clock(s,time,dt),dt,rig,[],fn(p)=>drift(p));
}
fn contact()->Result<Bool,String> {
    let s=first()?;
    let eye=r.point(0.75f64,0f64,3f64);
    let dir=r.point(0f64,0f64,-1f64);
    let a=live.poke(s,eye,dir);
    let v=live.update(a,1.02f64,0.02f64,fn(c)=>s.bones,[])?;
    let u=warped(v,s.bones,1.05f64,0.03f64)?;
    let w=warped(u,s.bones,1.56f64,0.51f64)?;
    return Ok(a.blow.point==r.point(0.75f64,0f64,0.5f64) && live.clock(a,1.02f64,0.02f64).dt==0f64 &&
        v.kick.x< -0.00649211455f64 && v.kick.x> -0.00649211456f64 && live.posed(v).at_or(0,0.0)==0.705 &&
        u.world.data.at_or(32,0.0)==4.9305377 && u.world.data.at_or(34,0.0)==3.3975518 &&
        w.world.data.at_or(34,0.0)==3.21875 && w.held==0.05f64 && !w.blow.active && w.kick==r.zero());
}
fn test_poke_warp_and_resume()->Bool {return contact().fold(fn(ok)=>ok,fn(e)=>false);}

// A detached pair declared before the weighted body. Global IDs are
// sorted for KIT.bones.bind while the two palette ranges stay put.
fn frame(a:skin.Layout,b:skin.Layout,t:f64)->Result<packed.Rig,String> {
    let post=r.Transform{axes:r.identity(),offset:r.point(0f64,t,0f64)};
    let base=skin.fillRigid(a,skin.palette(4),0,post)?;
    let up=r.point(0f64,1f64,0f64);
    return skin.fill(b,base,2,fn(p)=>deform.squash(p,r.zero(),up,1f64+t,true),skin.identity());
}
fn progression(a:skin.Skin,b:skin.Skin,g:skin.Groups)->Result<Bool,String> {
    let initial=live.bind(world(),g.selection,skin.palette(g.count),true)?;
    let firstPose=frame(a.layout,b.layout,0.25f64)?;
    let second=frame(a.layout,b.layout,0.5f64)?;
    let s=live.update(initial,0.25f64,0.25f64,fn(c)=>firstPose,[])?;
    let t=live.update(s,0.5f64,0.25f64,fn(c)=>second,[])?;
    let u=live.posed(s);
    let v=live.posed(t);
    return Ok(u.at_or(16,0.0)==0.89442718 && u.at_or(17,0.0)==0.9375 && u.at_or(33,0.0)==1.25 &&
        v.at_or(16,0.0)==0.81649661 && v.at_or(17,0.0)==1.125 && v.at_or(20,0.0)==0.66666669 &&
        v.at_or(33,0.0)==1.5 && v.at_or(49,0.0)==2.5);
}
fn grouped()->Result<Bool,String> {
    let pieces=[r.point(2f64,1f64,0f64),r.point(3f64,2f64,0f64)];
    let a=skin.skin(world(),[2,3],skin.Options{..skin.slices(1),pieces:pieces})?;
    let b=skin.skin(world(),[0,1],skin.Options{..skin.slices(2),from:Some(0f64),to:Some(1.2f64)})?;
    let g=skin.groups([a,b],5)?;
    let ok=progression(a,b,g)?;
    return Ok(ok && g.first==[0,2] && g.selection.ids==[0,1,2,3] &&
        g.selection.weights.map(fn(w)=>w.first)==[2,3,0,1] && g.selection.weights.map(fn(w)=>w.second)==[2,2,0,1] &&
        skin.groups([a,a],5).fold(fn(x)=>false,fn(e)=>true));
}
fn test_grouped()->Bool {return grouped().fold(fn(ok)=>ok,fn(e)=>false);}
fn rigid()->Result<Bool,String> {
    let rig=skeleton.bind(3,[skeleton.range("heel",1,1)])?;
    let selection=skin.rigid(rig.binding,2);
    let s=live.bind(world(),selection,rig.palette,false)?;
    let foot=skeleton.joint(1,r.identity(),r.zero(),r.point(0f64,1f64,0f64));
    let moved=skeleton.set(rig,foot);
    let v=live.update(s,1f64,1f64,fn(c)=>moved.palette,[])?;
    let eye=r.point(3f64,3f64,1f64);
    return Ok(selection.ids==[3] && live.posed(v).at_or(49,0.0)==3.0 &&
        !live.poke(v,eye,r.point(0f64,0f64,-1f64)).blow.active);
}
fn test_named_group()->Bool {return rigid().fold(fn(ok)=>ok,fn(e)=>false);}

// KIT.puppet, with kj-pose-correctives and kj-view-poses installed.
// The child follows the polar rotation at its pivot, not the full shear.
fn articulated(a:skin.Layout,b:skin.Layout,t:f64)->Result<group.Pose,String> {
    let hand=group.part(a,1,r.point(2f64,1f64,0f64));
    let body=group.part(b,2,r.zero());
    let reach=puppet.Joint{..hand.joint,moved:true,pos:r.point(0f64,t,0f64)};
    let shift=puppet.Joint{..body.joint,moved:true,pos:r.point(1f64,0f64,0f64)};
    let parts=[group.Part{..hand,joint:reach,visible:t<0.4f64},group.Part{..body,joint:shift,shape:true}];
    return group.pose(parts,fn(q)=>curve(q.point));
}
fn puppetRun()->Result<Bool,String> {
    let pieces=[r.point(2f64,1f64,0f64),r.point(3f64,2f64,0f64)];
    let a=skin.skin(world(),[2,3],skin.Options{..skin.slices(1),pieces:pieces})?;
    let b=skin.skin(world(),[0,1],skin.Options{..skin.slices(2),from:Some(0f64),to:Some(1.2f64)})?;
    let g=skin.groups([a,b],5)?;
    let start=live.bind(world(),g.selection,skin.palette(g.count),true)?;
    let raised=articulated(a.layout,b.layout,0.25f64)?;
    let hidden=articulated(a.layout,b.layout,0.5f64)?;
    return checkHand(start,raised,hidden);
}
fn checkHand(start:live.Live,raised:group.Pose,hidden:group.Pose)->Result<Bool,String> {
    let s=live.update(start,0.25f64,0.25f64,fn(c)=>raised.palette,[])?;
    let t=live.update(s,0.5f64,0.25f64,fn(c)=>hidden.palette,[])?;
    let u=live.posed(s);
    let v=live.posed(t);
    return Ok(u.at_or(16,0.0)==2.495 && u.at_or(32,0.0)==4.1386752 && u.at_or(33,0.0)==2.2080126 &&
        u.at_or(48,0.0)==5.525426 && v.at_or(16,0.0)==2.495 && v.at_or(33,0.0)==-98.9999);
}
fn test_child_rides_parent()->Bool {return puppetRun().fold(fn(ok)=>ok,fn(e)=>false);}

fn released(s:live.Live)->Bool {
    let data=buffer(s.world.data).set(27,4.0).set(28,12345.0).freeze();
    let worldNow=d.World{..s.world,data:data};
    let values=live.posed(live.Live{..s,world:worldNow});
    return values.at_or(16,0.0)==1.0 && values.at_or(27,0.0)==4.0 && values.at_or(28,0.0)==12345.0;
}
fn test_live_motion_takes_back_tag()->Bool {return first().fold(fn(s)=>released(s),fn(e)=>false);}
fn invalid(v:skin.Skin)->Bool {
    let a=group.part(v.layout,1,r.zero());
    let b=group.part(v.layout,0,r.zero());
    return group.pose([a,b],fn(q)=>q.point).fold(fn(p)=>false,fn(e)=>true) &&
        live.bind(world(),v.selection,skin.palette(1),false).fold(fn(p)=>false,fn(e)=>true) &&
        skin.fillRigid(v.layout,skin.palette(2),1,skin.identity()).fold(fn(p)=>false,fn(e)=>true);
}
fn test_invalid_bindings()->Bool {return sliced().fold(fn(v)=>invalid(v),fn(e)=>false);}
