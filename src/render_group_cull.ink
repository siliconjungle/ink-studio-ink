module Studio.RenderGroupCull;

import "render_budget.ink" as b;
import "render_shadow_volume.ink" as volume;
import "rig.ink" as r;
import "js_number.ink" as js;

// Stateful six-plane variant used by SlateDepthOrder.culler. The caller
// resolves observer and actor bands using its own world partition.
record Timber {revision:u32,down:u32,falling:u32,}
record Batch {group:b.Group,mask:u32,mixed:Bool,grass:Bool,prior:u32,}
record State {groups:List<Batch>,planes:List<b.Plane>,home:List<u32>,revision:u32,band:u32,timber:Timber,staticEnd:u32,}

pub fn clearTimber()->Timber {return Timber{revision:0,down:0,falling:0};}
fn truncate(group:b.Group,count:u32)->b.Group {
    return b.Group{..group,box:volume.Box{..group.box,count:count}};
}
record Crown {mask:u32,mixed:Bool,}
fn mark(c:Crown,tag:f32,trees:u32)->Crown {
    let slot=floor((-f64_from_f32(tag)-1000f64)/64f64);
    if slot>=0f64 && slot<f64_from_u32(trees) {
        return Crown{..c,mask:c.mask | wrapping_shl(1,js.uint32(slot)&31)};
    }
    return Crown{..c,mixed:true};
}
fn batch(group:b.Group,data:List<f32>,trees:u32)->Batch {
    let crown=repeat_until(choose(trees>0,group.box.count,0),Crown{mask:0,mixed:false},
        fn(v)=>false,fn(i)=>fn(v)=>mark(v,data.at_or((group.box.first+i)*16+15,0.0),trees));
    return Batch{group:group,mask:crown.mask,mixed:crown.mixed,grass:false,prior:2};
}
pub fn create(groups:List<b.Group>,staticEnd:u32,data:List<f32>,trees:u32)->State {
    var fixed:Buffer<Batch>=Buffer.empty();
    for item in groups {
        if item.box.first<staticEnd {
            let left=staticEnd-item.box.first;
            fixed=fixed.push(batch(truncate(item,choose(left<item.box.count,left,item.box.count)),data,trees));
        }
    }
    return State{groups:fixed.freeze(),planes:[],home:[],revision:0,band:0,timber:clearTimber(),staticEnd:staticEnd};
}
fn outward(p:b.Plane)->b.Plane {
    let cell=0.32f64*p.normal;
    if cell>0f64 {return b.Plane{..p,offset:ceil(p.offset/cell)*cell};}
    return p;
}
pub fn actorVisible(s:State,pos:r.Point,radius:f64,band:u32)->Bool {
    if band!=s.band {return false;}
    var keep:Bool=true;
    for p in s.planes {
        if r.dot(pos,p.axis)+p.offset < -radius*p.normal {keep=false;}
    }
    return keep;
}
fn status(item:Batch,t:Timber,planes:List<b.Plane>,scale:f64,buried:Bool)->u32 {
    if buried && item.grass {return 0;}
    if (item.mask & t.falling)!=0 {return 1;}
    if item.mask!=0 && !item.mixed && (item.mask & t.down)==item.mask {return 0;}
    let pad=choose(item.prior==1,0.55f64,0.39f64);
    return choose(b.inside(item.group,planes,scale,pad),1,0);
}
fn collect(groups:List<Batch>)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    for item in groups {
        if item.prior==1 {
            let box=item.group.box;
            out=repeat_until(box.count,out,fn(ids)=>false,fn(i)=>fn(ids)=>ids.push(box.first+i));
        }
    }
    return out.freeze();
}
pub fn visible(s:State)->List<u32> {
    return if s.band==0 {s.home} else {[]};
}
pub fn update(s:State,clip:List<f64>,scale:f64,band:u32,timber:Timber,buried:Bool)->Result<State,String> {
    if length(clip)!=16 {return Err("Expected a column-major clip matrix");}
    var sides:Buffer<b.Plane>=Buffer.empty();
    for axis in 0..3 {
        sides=sides.push(outward(b.side(clip,axis,-1f64,1.025f64)));
        sides=sides.push(outward(b.side(clip,axis,1f64,1.025f64)));
    }
    let planes=sides.freeze();
    let t=choose(timber.revision!=s.timber.revision,timber,s.timber);
    let revision=s.revision+choose((band==0)!=(s.band==0),1,0);
    let view=State{..s,planes:planes,timber:t,band:band,revision:revision};
    if band!=0 {return Ok(view);}
    var changed:Bool=false;
    var next:Buffer<Batch>=Buffer.empty();
    for item in s.groups {
        let prior=status(item,t,planes,scale,buried);
        changed=changed || prior!=item.prior;
        next=next.push(Batch{..item,prior:prior});
    }
    if !changed {return Ok(view);}
    let groups=next.freeze();
    return Ok(State{..view,groups:groups,home:collect(groups),revision:revision+1});
}

fn replanted(item:Batch,data:List<f32>,used:u32)->Batch {
    if used==0 {return Batch{..item,group:truncate(item.group,0),grass:false,prior:2};}
    let first=item.group.box.first;
    let group=b.groupFrom(b.Source{wide:[],packed:data},first,used,[],false);
    var grass:Bool=true;
    var i:u32=first;
    while i<first+used limit 128 {
        let tag=data.at_or(i*16+15,0.0);
        grass=grass && data.at_or(i*16+12,0.0)< -0.5 && tag>= -6001.0 && tag<= -6000.0;
        i=i+1;
    }
    return Batch{..item,group:group,grass:grass,prior:2};
}
// Only occupied rows need to be present. Empty groups keep their old
// bounds but can contribute no indices after the next update.
pub fn plant(s:State,data:List<f32>,first:u32,used:u32,capacity:u32)->Result<State,String> {
    if ((first | capacity)&127)!=0 || used>capacity || first>s.staticEnd || capacity>s.staticEnd-first ||
        first+used>wrapping_shr(length(data),4) || wrapping_shr(first+capacity,7)>length(s.groups) {
        return Err("Invalid group page");
    }
    var groups:Buffer<Batch>=Buffer.empty();
    var index:u32=0;
    var valid:Bool=true;
    for item in s.groups {
        if index>=first && index<first+capacity {
            valid=valid && item.group.box.first==index;
            let count=if index>=first+used {0} else {first+used-index};
            groups=groups.push(replanted(item,data,choose(count>128,128,count)));
        } else {groups=groups.push(item);}
        index=index+128;
    }
    if !valid {return Err("Page requires groups of 128");}
    return Ok(State{..s,groups:groups.freeze()});
}
