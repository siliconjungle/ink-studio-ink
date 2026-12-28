module StudioAuthorPrefabs;
import "portauthor_space.ink" as g;
import "portauthor_records.ink" as records;
import "js_math.ink" as math;

record Frame {basis:List<f64>,scale:f64,position:List<f64>,matrix:List<f64>,}
fn frame(basis:List<f64>,scale:f64,position:List<f64>)->Frame {
    return Frame{basis:basis,scale:scale,position:position,matrix:g.stretch(basis,scale)};
}

// Intern by identity, select valid uses, then order the retained sheet IDs.
// Multiple bindings can name the same sheet and carry distinct review flags.
pub fn sheetOrder(keys:List<List<u32>>)->List<u32> {return records.orderedKeys(keys);}
record SheetUse {slot:u32,explicit:Bool,review:Bool,face:Bool,format:String,version:Bool,}
pub fn requirements(count:u32,uses:List<SheetUse>)->List<u32> {
    var present:Buffer<Bool>=buffer_fill(count,false);
    for item in uses {
        if item.explicit || (!item.review && item.face && item.format=="ink-studio/tileset-face-source" && item.version) {
            present=present.set(item.slot,true);
        }
    }
    var selected:Buffer<u32>=Buffer.empty();
    var index:u32=0;
    for used in present.freeze() {
        if used {selected=selected.push(index);}
        index=index+1;
    }
    return selected.freeze();
}

record Address {table:String,key:String,}
fn decimal(key:String)->Bool {
    let n=string_byte_len(key);
    if n==0 {return false;}
    return repeat_until(n,true,fn(ok)=>!ok,fn(i)=>fn(ok)=>
        string_byte_at(key,i).fold(fn(c)=>c>=48 && c<=57 && (i!=0 || n==1 || c!=48),fn(unit)=>false));
}
fn tableCode(name:String)->u32 {
    if name=="solids" {return 0;}
    if name=="motion" {return 1;}
    return if name=="effects" {2} else {3};
}
record IndexGroup {table:String,rows:List<u32>,}
pub fn indexed(rows:List<Address>)->List<IndexGroup> {
    var names:Buffer<String>=Buffer.empty();
    var used:Buffer<Bool>=buffer_fill(3,false);
    for row in rows {
        let index=tableCode(row.table);
        if index<3 && !used.at_or(index,true) && decimal(row.key) {
            names=names.push(row.table);
            used=used.set(index,true);
        }
    }
    var out:Buffer<IndexGroup>=Buffer.empty();
    for name in names.freeze() {
        var selected:Buffer<u32>=Buffer.empty();
        var i:u32=0;
        for row in rows {
            if row.table==name && decimal(row.key) {selected=selected.push(i);}
            i=i+1;
        }
        out=out.push(IndexGroup{table:name,rows:selected.freeze()});
    }
    return out.freeze();
}
pub fn moved(matches:List<Bool>)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for sameAddress in matches {
        if !sameAddress {out=out.push(i);}
        i=i+1;
    }
    return out.freeze();
}
record Override {status:String,exists:Bool,}
record Review {ok:Bool,statuses:List<String>,}
pub fn review(ok:Bool,overrides:List<Override>)->Review {
    var valid:Bool=ok;
    var statuses:Buffer<String>=Buffer.empty();
    for row in overrides {
        let status=if row.status=="" {if row.exists {"retained"} else {"removed"}} else {row.status};
        let outcome=if status=="retained" {"preserved"} else {status};
        statuses=statuses.push(outcome);
        valid=valid && outcome=="preserved";
    }
    return Review{ok:valid,statuses:statuses.freeze()};
}
fn xyz(v:List<f64>,i:u32)->f64 {return v.at_or(i,f64_from_bits(9221120237041090560));}
pub fn direction(basis:List<f64>,vector:List<f64>)->List<f64> {return g.app(basis,vector);}
pub fn point(basis:List<f64>,scale:f64,offset:List<f64>,value:List<f64>)->List<f64> {
    return g.mad(offset,g.app(basis,value),scale);
}
pub fn authored(translation:List<f64>,rotation:List<f64>,scale:f64,pivot:List<f64>)->Frame {
    let yaw=g.mul(g.id(),g.rot([0f64,1f64,0f64],xyz(rotation,0)));
    let pitch=g.mul(yaw,g.rot([1f64,0f64,0f64],xyz(rotation,1)));
    let basis=g.mul(pitch,g.rot([0f64,0f64,1f64],xyz(rotation,2)));
    let position=g.sub(g.add(pivot,translation),g.scale(g.app(basis,pivot),scale));
    return frame(basis,scale,position);
}
pub fn origin(translation:List<f64>,rotation:List<f64>,scale:f64,pivot:List<f64>)->List<f64> {
    if !validScale(scale) || length(translation)!=3 || length(rotation)!=3 || length(pivot)!=3 ||
        length(translation.concat(rotation).concat(pivot).filter(fn(n)=>!is_finite(n)))!=0 {return [];}
    let f=authored(translation,rotation,scale,pivot);
    return point(f.basis,f.scale,f.position,[0f64,0f64,0f64]);
}
pub fn inverse(f:Frame)->Frame {
    let basis=g.tr(f.basis);
    let s=1f64/f.scale;
    return frame(basis,s,g.scale(g.app(basis,f.position),-s));
}
pub fn compose(outer:Frame,inner:Frame)->Frame {
    return frame(g.mul(outer.basis,inner.basis),outer.scale*inner.scale,
        point(outer.basis,outer.scale,outer.position,inner.position));
}
pub fn reflection(p:List<f64>,normal:List<f64>)->Frame {
    return frame(g.reflect(normal),1f64,g.scale(normal,2f64*g.dot(p,normal)));
}
pub fn mirrorNormal(v:List<f64>)->List<f64> {
    let size=g.len(v);
    if size==0f64 || !is_finite(size) {return [];}
    return g.normalize(v,size);
}
pub fn reflected(basis:List<f64>)->Bool {return g.det(basis)<0f64;}
pub fn angles(basis:List<f64>)->List<f64> {return g.angles(basis);}
pub fn shift(p:List<f64>,pivot:List<f64>)->List<f64> {return g.sub(p,pivot);}
pub fn same(a:List<f64>,b:List<f64>)->Bool {
    var ok:Bool=true;
    var i:u32=0;
    for v in a {ok=ok && g.close(v,xyz(b,i));i=i+1;}
    return ok;
}
pub fn dependencies(edges:List<List<u32>>)->List<List<u32>> {
    let result=records.dependencies(edges);
    return [result.order,result.cycle];
}
pub fn worldName(key:String)->Bool {return records.worldName(key);}
pub fn validScale(s:f64)->Bool {return s>=0.02f64 && s<=20f64;}
pub fn validWorld(s:f64,position:List<f64>)->Bool {
    var valid:Bool=is_finite(s) && s>0f64;
    for v in position {valid=valid && is_finite(v);}
    return valid;
}
pub fn validRule(mode:String,facing:String,snap:Bool,angle:f64)->Bool {
    return (mode=="full" || mode=="upright") && (facing=="direction" || facing=="position") &&
        (!snap || (angle>=0.001f64 && angle<=180f64));
}
fn usable(v:List<f64>)->Bool {return g.len(v)>1e-8f64;}
fn norm(v:List<f64>)->List<f64> {
    let size=g.len(v);
    return if size>1e-9f64 {g.normalize(v,size)} else {[0f64,1f64,0f64]};
}
fn horizontal(v:List<f64>)->List<f64> {return [xyz(v,0),0f64,xyz(v,2)];}
fn guide(aim:List<f64>,forward:List<f64>,right:List<f64>)->List<f64> {
    let line=horizontal(aim);
    if usable(line) {return line;}
    let prior=horizontal(forward);
    if usable(prior) {return prior;}
    let fallback=g.cross(right,[0f64,1f64,0f64]);
    return if usable(fallback) {fallback} else {[0f64,0f64,1f64]};
}
record Axes {right:List<f64>,back:List<f64>,}
record Camera {eye:List<f64>,back:List<f64>,right:List<f64>,up:List<f64>,}
fn axes(aim:List<f64>,forward:List<f64>,camera:Camera,upright:Bool,step:f64)->Axes {
    if !upright && step==0f64 {
        let candidate=g.cross(camera.up,aim);
        let perpendicular=g.mad(camera.right,aim,-g.dot(camera.right,aim));
        return Axes{right:norm(if usable(candidate) {candidate} else {perpendicular}),back:aim};
    }
    let level=guide(aim,forward,camera.right);
    let azimuth=math.atan2(xyz(level,0),xyz(level,2));
    let elevation=if upright {0f64} else {math.asin(math.max(-1f64,math.min(1f64,xyz(aim,1))))};
    let yaw=if step==0f64 {azimuth} else {g.snap(azimuth,180f64,step)};
    let pitch=if step==0f64 {elevation} else {g.snap(elevation,90f64,step)};
    let c=math.cos(pitch);
    return Axes{right:[math.cos(yaw),0f64,-math.sin(yaw)],back:[math.sin(yaw)*c,math.sin(pitch),math.cos(yaw)*c]};
}
pub fn orient(basis:List<f64>,scale:f64,local:List<f64>,world:List<f64>,forward:List<f64>,
    camera:Camera,byPosition:Bool,upright:Bool,step:f64)->Frame {
    let sight=if byPosition {g.sub(camera.eye,world)} else {camera.back};
    let aim=if usable(sight) {norm(sight)} else {camera.back};
    let view=axes(aim,forward,camera,upright,step);
    let vertical=g.cross(view.back,view.right);
    let right=if reflected(basis) {g.scale(view.right,-1f64)} else {view.right};
    let out=g.tr(right.concat(vertical).concat(view.back));
    return frame(out,scale,g.sub(world,g.scale(g.app(out,local),scale)));
}

pub fn validCamera(c:Camera)->Bool {
    return math.abs(g.dot(c.right,c.right)-1f64)<1e-4f64 && math.abs(g.dot(c.up,c.up)-1f64)<1e-4f64 &&
        math.abs(g.dot(c.back,c.back)-1f64)<1e-4f64 && math.abs(g.dot(c.right,c.up))<1e-4f64 &&
        math.abs(g.dot(c.right,c.back))<1e-4f64 && math.abs(g.dot(c.up,c.back))<1e-4f64 &&
        g.dot(g.cross(c.right,c.up),c.back)>0.9999f64;
}

record Node {
    parent:u32,mirror:Bool,local:Frame,placed:Bool,face:Bool,
    origin:List<f64>,byPosition:Bool,upright:Bool,step:f64,
}
record Placement {value:Frame,source:u32,valid:Bool,}
fn resolveNode(i:u32,node:Node,parent:Placement,camera:Camera,missing:u32)->Placement {
    let local=node.local;
    let inherited=parent.source!=missing;
    let base=if !node.placed {parent.value} else {
        if !inherited {local} else {if node.mirror {compose(local,parent.value)} else {compose(parent.value,local)}}
    };
    if !node.face && !node.placed {return parent;}
    let world=if node.face {
        orient(base.basis,base.scale,node.origin,point(base.basis,base.scale,base.position,node.origin),
            g.app(base.basis,[0f64,0f64,1f64]),camera,node.byPosition,node.upright,node.step)
    } else {base};
    return Placement{value:world,source:i,valid:validWorld(world.scale,world.position)};
}
pub fn solve(nodes:List<Node>,order:List<u32>,camera:Camera)->List<Placement> {
    let n=length(nodes);
    let zero=[0f64,0f64,0f64];
    let identity=frame(g.id(),1f64,zero);
    let blank=Placement{value:identity,source:n,valid:true};
    let stub=Node{parent:n,mirror:false,local:identity,placed:false,face:false,origin:zero,byPosition:false,upright:false,step:0f64};
    var frames:Buffer<Placement>=buffer_fill(n,blank);
    for i in order {
        let node=nodes.at_or(i,stub);
        let parent=frames.at_or(node.parent,blank);
        let result=resolveNode(i,node,parent,camera,n);
        frames=frames.set(i,result);
    }
    return frames.freeze();
}
record Candidate {prefab:Bool,asset:Bool,visible:Bool,}
pub fn selection(rows:List<Candidate>,kind:String,scoped:Bool,explicit:Bool)->List<u32> {
    var result:Buffer<u32>=Buffer.empty();
    for row in rows {
        let prefab=row.prefab && (scoped || kind!="asset-part");
        let asset=row.asset && !scoped && kind!="prefab";
        let code:u32=if prefab && asset {4} else {if asset {2} else {
            if prefab {if row.visible {1} else {0}} else {if explicit {3} else {0}}
        }};
        result=result.push(code);
    }
    return result.freeze();
}
pub fn socket(owned:Bool,kind:String,status:String)->Bool {return owned && kind=="socket" && status=="bound";}
pub fn choice(count:u32,distinct:u32,valid:Bool)->Bool {return count>=1 && count<=512 && count==distinct && valid;}
pub fn provenance(prefab:String,instance:String,revision:f64,library:Bool,model:Bool,mesh:Bool,member:String,version:Bool)->Bool {
    return worldName(prefab) && worldName(instance) && revision>=1f64 && revision<=9007199254740991f64 &&
        floor(revision)==revision && library && model && (!mesh || (worldName(member) && version));
}

// Breadth first traversal preserves the order in which sibling instances
// appear in the scene, independent of the order of their parents.
pub fn subtree(root:u32,children:List<List<u32>>)->List<u32> {
    var queue:Buffer<u32>=Buffer.empty();
    queue=queue.push(root);
    var count:u32=1;
    var i:u32=0;
    for unused in children {
        if i<count {
            let node=queue.at_or(i,0);
            for child in children.at_or(node,[]) {queue=queue.push(child);count=count+1;}
            i=i+1;
        }
    }
    return queue.freeze();
}
pub fn billboardSources(parents:List<u32>,targets:List<Bool>,order:List<u32>)->List<u32> {
    let missing=length(parents);
    var source:Buffer<u32>=buffer_fill(missing,missing);
    for i in order {
        let parent=parents.at_or(i,missing);
        let inherited=if targets.at_or(i,false) {i} else {source.at_or(parent,missing)};
        source=source.set(i,inherited);
    }
    return source.freeze();
}
