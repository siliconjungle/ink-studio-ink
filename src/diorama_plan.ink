module Studio.DioramaPlan;
import "std:json" as j;
import "geometry_spatial.ink" as boxes;
import "portauthor_document.ink" as d;
import "portauthor_references.ink" as refs;
import "portauthor_assets.ink" as values;
import "props_library.ink" as keys;
import "diorama_data.ink" as data;
import "diorama_values.ink" as val;
import "diorama_geometry.ink" as geo;
import "diorama_space.ink" as space;
import "diorama_shapes.ink" as shape;
import "diorama_style.ink" as style;
import "diorama_lighting.ink" as light;
import "diorama_check.ink" as validation;
import "js_number.ink" as number;

record Stage {id:String,before:u32,after:u32,operand:Option<u32>,}
record Solid {source:j.Json,root:u32,stages:List<Stage>,phases:List<Option<f64>>,}
record Scene {
    spec:j.Json,seed:u32,lighting:style.Style,warnings:List<data.Problem>,
    lines:List<geo.Line>,roots:List<Solid>,members:List<Solid>,
}
record Context {groups:List<j.Member>,res:f64,}
record Work {row:j.Json,operation:String,outer:Bool,}
record State {
    pending:List<Work>,stack:List<Solid>,lines:List<geo.Line>,nextGroup:u32,
    roots:List<Solid>,members:List<Solid>,error:String,
}
record Allocation {options:geo.Options,next:u32,}

fn context(spec:j.Json,lighting:style.Style)->Context {
    let groups=d.fields(d.get(spec,"groups"));
    let order=keys.order(groups.map(fn(row)=>row.key));
    return Context{groups:order.map(fn(i)=>groups.at_or(i,d.member("",j.null()))),
        res:shape.number(lighting.finish,"res",0.09f64)};
}
fn allocate(ctx:Context,row:j.Json,next:u32)->Allocation {
    let name=d.text(row,"group");
    let index=if name=="" {length(ctx.groups)} else {d.index(ctx.groups,name)};
    let named=index<length(ctx.groups);
    let blend=if named {values.num(ctx.groups.at_or(index,d.member("",j.null())).value,"blend",0f64)} else {0f64};
    let o=geo.Options{group:if named {index+1} else {next},blend:blend,res:shape.number(row,"res",ctx.res),whole:d.text(row,"part")!=""};
    return Allocation{options:o,next:if named {next} else {next+1}};
}
fn work(row:j.Json,operation:String,outer:Bool)->Work {return Work{row:row,operation:operation,outer:outer};}
fn enter(row:j.Json,outer:Bool)->Work {return work(row,"enter",outer);}
fn expand(state:State,job:Work)->State {
    let row=job.row;
    let children=data.operandFields(row).map(fn(key)=>enter(d.get(row,key),false));
    var pending:List<Work>=children.concat([work(row,"base",job.outer)]);
    for mod in refs.items(d.get(row,"modifiers")) {
        if d.get(mod,"enabled")==j.boolean(false) {
            if d.has(mod,"shape") {pending=pending.concat([work(d.get(mod,"shape"),"disabled",false)]);}
        } else {
            if d.has(mod,"shape") {pending=pending.concat([enter(d.get(mod,"shape"),false)]);}
            pending=pending.concat([work(mod,"modifier",false)]);
        }
    }
    return State{..state,pending:pending.concat([work(row,"finish",job.outer)]).concat(state.pending)};
}
fn blank()->Solid {return Solid{source:j.null(),root:0,stages:[],phases:[]};}
fn top(state:State,depth:u32)->Solid {return state.stack.at_or(depth,blank());}
fn pop(state:State,n:u32,solid:Solid)->State {return State{..state,stack:[solid].concat(state.stack.drop(n))};}
fn disabled(state:State,row:j.Json)->State {
    let spec=j.object([d.member("solids",j.array([row]))]);
    let absent:Option<f64>=None;
    let skipped:List<Option<f64>>=buffer_fill(length(data.solids(spec,false)),absent).freeze();
    let s=top(state,0);
    return pop(state,1,Solid{..s,phases:s.phases.concat(skipped)});
}
fn line(state:State,ref:Solid)->geo.Line {return state.lines.at_or(ref.root,geo.empty());}
fn baseLine(state:State,row:j.Json,o:geo.Options,n:u32)->Result<geo.Line,String> {
    if n==2 {
        let left=top(state,1);
        return Ok(geo.join(line(state,left),left.root,line(state,top(state,0)),row,o,false));
    }
    if n==1 {
        let left=top(state,0);
        return geo.deform(line(state,left),left.root,row,o,false);
    }
    let primitive=shape.make(row,o.res)?;
    return Ok(geo.draw(length(state.lines),primitive,row,o));
}
fn base(state:State,row:j.Json,ctx:Context)->Result<State,String> {
    let o=allocate(ctx,row,state.nextGroup);
    let n=length(data.operandFields(row));
    let made=baseLine(state,row,o.options,n)?;
    let phase:Option<f64>=made.local.bump.fold(fn(b)=>Some(b.phase),fn(u)=>None);
    var phases:List<Option<f64>>=[phase];
    if n==2 {phases=phases.concat(top(state,1).phases);}
    if n>0 {phases=phases.concat(top(state,0).phases);}
    let member=Solid{source:row,root:length(state.lines),stages:[],phases:phases};
    let next=pop(state,n,member);
    return Ok(State{..next,lines:state.lines.concat([made]),nextGroup:o.next});
}
fn stage(state:State,row:j.Json,target:Solid,after:geo.Line,n:u32,nextGroup:u32)->State {
    let i=length(state.lines);
    let tool=top(state,0);
    let step=Stage{id:d.text(row,"id"),before:target.root,after:i,operand:if n==2 {Some(tool.root)} else {None}};
    let phases=if n==2 {target.phases.concat(tool.phases)} else {target.phases};
    let item=Solid{..target,root:i,stages:target.stages.concat([step]),phases:phases};
    return State{..pop(state,n,item),lines:state.lines.concat([after]),nextGroup:nextGroup};
}
fn clip(state:State,row:j.Json,ctx:Context)->Result<State,String> {
    let a=top(state,0);
    let before=line(state,a);
    let box=allocate(ctx,j.null(),state.nextGroup);
    // Guide reach uses the target's original spacing through the stack.
    let res=shape.number(a.source,"res",ctx.res);
    let mask=geo.clip(length(state.lines),before,row,box.options,res)?;
    let o=allocate(ctx,j.null(),box.next);
    let result=geo.join(before,a.root,mask,row,o.options,true);
    // The guide box is an implementation detail. Clip stages in the
    // authoring trace expose before and after, with no named operand.
    return Ok(stage(State{..state,lines:state.lines.concat([mask])},row,a,result,1,o.next));
}
fn modify(state:State,row:j.Json,ctx:Context)->Result<State,String> {
    let kind=d.text(row,"kind");
    if kind=="clip-plane" {return clip(state,row,ctx);}
    let o=allocate(ctx,j.null(),state.nextGroup);
    if kind=="mask"||kind=="join" {
        if d.has(row,"snap") {return Err("A snapped tool requires surface contact resolution");}
        let a=top(state,1);
        let result=geo.join(line(state,a),a.root,line(state,top(state,0)),row,o.options,true);
        return Ok(stage(state,row,a,result,2,o.next));
    }
    let a=top(state,0);
    let result=geo.deform(line(state,a),a.root,row,o.options,true)?;
    return Ok(stage(state,row,a,result,1,o.next));
}
fn register(state:State,ctx:Context,active:Solid)->State {
    if length(active.stages)==0 {return state;}
    let o=allocate(ctx,active.source,state.nextGroup);
    let final=geo.register(line(state,active),active.root,active.source,o.options);
    let item=Solid{..active,root:length(state.lines)};
    return State{..pop(state,1,item),lines:state.lines.concat([final]),nextGroup:o.next};
}
fn finish(state:State,job:Work,ctx:Context)->Result<State,String> {
    let t=space.resolve(job.row)?;
    let next=register(state,ctx,top(state,0));
    let item=top(next,0);
    let lines=if t==space.identity() {next.lines} else {next.lines.take(item.root).concat([geo.push(line(next,item),t)])};
    let roots=if job.outer {next.roots.concat([item])} else {next.roots};
    let stack=if job.outer {next.stack.drop(1)} else {next.stack};
    return Ok(State{..next,lines:lines,stack:stack,roots:roots,members:next.members.concat([item])});
}
fn process(state:State,job:Work,ctx:Context)->Result<State,String> {
    if job.operation=="enter" {return Ok(expand(state,job));}
    if job.operation=="disabled" {return Ok(disabled(state,job.row));}
    if job.operation=="base" {return base(state,job.row,ctx);}
    if job.operation=="modifier" {return modify(state,job.row,ctx);}
    return finish(state,job,ctx);
}
fn step(state:State,ctx:Context)->State {
    let job=state.pending.at_or(0,enter(j.null(),false));
    let rest=State{..state,pending:state.pending.drop(1)};
    return process(rest,job,ctx).fold(fn(out)=>out,fn(e)=>State{..rest,error:e});
}
fn compile(spec:j.Json,lighting:style.Style,issues:List<data.Problem>)->Result<Scene,String> {
    let jobs=refs.items(d.get(spec,"solids")).map(fn(row)=>enter(row,true));
    let ctx=context(spec,lighting);
    let start=State{pending:jobs,stack:[],lines:[],roots:[],members:[],nextGroup:length(ctx.groups)+1,error:""};
    let end=repeat_until(4294967295,start,fn(s)=>length(s.pending)==0||s.error!="",fn(i)=>fn(s)=>step(s,ctx));
    if end.error!="" {return Err(end.error);}
    let seed=number.uint32(values.num(spec,"seed",1f64));
    return Ok(Scene{spec:spec,seed:seed,lighting:lighting,warnings:issues,lines:end.lines,roots:end.roots,members:end.members});
}
pub fn prepare(spec:j.Json)->Result<Scene,String> {
    let issues=validation.check(spec);
    let error=validation.buildError(spec,issues);
    if error!="" {return Err(error);}
    let lighting=light.assemblyLighting(spec)?;
    return compile(spec,lighting,issues);
}
pub fn find(scene:Scene,id:String)->Option<Solid> {
    let rows=scene.members.filter(fn(s)=>d.has(s.source,"id")&&d.text(s.source,"id")==id);
    return if length(rows)==0 {None} else {Some(rows.at_or(0,blank()))};
}
pub fn command(scene:Scene,root:u32)->geo.Line {return scene.lines.at_or(root,geo.empty());}
record Measurement {id:String,bounds:Option<boxes.Box>,method:String,}
pub fn bounds(scene:Scene,ids:List<String>)->List<Measurement> {
    var out:Buffer<Measurement>=Buffer.empty();
    for item in scene.roots {
        let row=item.source;
        let id=d.text(row,"id");
        if d.has(row,"id")&&length(ids.filter(fn(key)=>key==id))>0&&d.get(row,"hold")!=j.boolean(true)&&d.get(row,"carve")!=j.boolean(true) {
            let node=command(scene,item.root);
            let box=geo.measure(node);
            let method=if box==None {"unbounded"} else {if node.body.tight==None {"radius-envelope"} else {"shape-envelope"}};
            out=out.push(Measurement{id:id,bounds:box,method:method});
        }
    }
    return out.freeze();
}
pub fn solidBounds(spec:j.Json,ids:List<String>)->Result<List<Measurement>,String> {
    let scene=prepare(spec)?;
    return Ok(bounds(scene,ids));
}
