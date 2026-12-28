module Studio.RenderLookTemplates;

import "std:json" as json;
import "render_field_query.ink" as fields;
import "render_look_inputs.ink" as inputs;
import "pixel_values.ink" as data;
import "portlook_core.ink" as core;

// look-inputs.js substitute and resolve. Expand only the authored
// document. A parameter may itself be a record containing "$param".
// Its value is an opaque leaf, never another template to expand.
record Node {value:json.Json,key:String,shape:core.Node,first:u32,count:u32,}
record Work {nodes:Buffer<Node>,next:u32,size:u32,changed:Bool,invalid:Bool,}
record Children {items:List<json.Member>,array:Bool,}
fn node(parent:u32,key:String,raw:json.Json)->Node {
    let shape=core.Node{parent:parent,changed:false,array:false};
    return Node{value:raw,key:key,shape:shape,first:0,count:0};
}
fn children(raw:json.Json)->Children {
    return json.elements(raw).fold(fn(items)=>Children{array:true,
        items:items.map(fn(v)=>json.Member{key:"",value:v})},
        fn(issue)=>Children{array:false,items:data.fields(raw)});
}
fn leaf(work:Work,n:Node,params:List<json.Member>,key:json.Json,count:u32)->Work {
    if core.invalidParameter(f64_from_u32(count),inputs.kind(key)) {return Work{..work,invalid:true};}
    let found=json.lookup(params,data.text(key));
    if found==None {return Work{..work,invalid:true};}
    let value=found.fold(fn(v)=>v,fn(unit)=>json.null());
    let updated=Node{..n,value:value,shape:core.Node{..n.shape,changed:true}};
    let next=work.next;
    return Work{..work,changed:true,next:next+1,nodes:work.nodes.set(next,updated)};
}
fn branch(work:Work,n:Node,c:Children)->Work {
    let count=length(c.items);
    let size=work.size;
    if count>4294967295-size {return Work{..work,invalid:true};}
    let next=work.next;
    let parent=Node{..n,first:size,count:count,shape:core.Node{..n.shape,array:c.array}};
    var nodes:Buffer<Node>=work.nodes.set(next,parent);
    for item in c.items {nodes=nodes.push(node(next,item.key,item.value));}
    return Work{size:size+count,next:next+1,nodes:nodes,changed:work.changed,invalid:false};
}
fn visit(work:Work,params:List<json.Member>)->Work {
    let n=work.nodes.at_or(work.next,node(0,"",json.null()));
    let c=children(n.value);
    return match json.lookup(c.items,"$param") {
        Some(key)=>leaf(work,n,params,key,length(c.items)),
        None=>branch(work,n,c),
    };
}
fn walk(root:json.Json,params:List<json.Member>)->Work {
    let empty:Buffer<Node>=Buffer.empty();
    let start=Work{nodes:empty.push(node(0,"",root)),next:0,size:1,invalid:false,changed:false};
    return repeat_until(4294967295,start,fn(w)=>w.invalid || w.next==w.size,
        fn(iteration)=>fn(w)=>visit(w,params));
}
fn changed(nodes:List<Node>)->List<Bool> {
    let plan=core.copyPlan(nodes.map(fn(n)=>n.shape));
    var flags:Buffer<Bool>=buffer_fill(length(nodes),false);
    for i in plan.arrays {flags=flags.set(i,true);}
    for i in plan.objects {flags=flags.set(i,true);}
    return flags.freeze();
}
fn container(items:List<json.Member>,array:Bool)->json.Json {
    if array {return json.array(items.map(fn(row)=>row.value));}
    return json.object(items);
}
record Copy {values:Buffer<json.Json>,items:Buffer<json.Member>,}
fn childAt(c:Copy,n:Node,nodes:List<Node>,j:u32)->Copy {
    let index=n.first+j;
    let child=nodes.at_or(index,n);
    let value=c.values.at_or(index,child.value);
    let member=json.Member{key:child.key,value:value};
    return Copy{values:c.values,items:c.items.push(member)};
}
fn rebuild(out:Buffer<json.Json>,nodes:List<Node>,i:u32,n:Node)->Buffer<json.Json> {
    let start=Copy{values:out,items:Buffer.empty()};
    let built=repeat_until(n.count,start,fn(c)=>false,fn(j)=>fn(c)=>childAt(c,n,nodes,j));
    let updated=container(built.items.freeze(),n.shape.array);
    return built.values.set(i,updated);
}
fn copy(nodes:List<Node>)->json.Json {
    let dirty=changed(nodes);
    var out:Buffer<json.Json>=buffer_fill(length(nodes),json.null());
    var i:u32=length(nodes);
    for raw in nodes {
        i=i-1;
        let n=nodes.at_or(i,raw);
        if dirty.at_or(i,false) {out=rebuild(out,nodes,i,n);} else {out=out.set(i,n.value);}
    }
    return out.at_or(0,json.null());
}
pub fn substitute(value:json.Json,params:List<json.Member>)->Result<json.Json,String> {
    let w=walk(value,params);
    if w.invalid || w.next!=w.size {return Err("Unknown or invalid look parameter");}
    if !w.changed {return Ok(value);}
    return Ok(copy(w.nodes.freeze()));
}

record Layout {
    stack:Option<json.Json>,palette:Option<json.Json>,swatches:Option<json.Json>,
    mask:Option<json.Json>,maskOverride:Option<json.Json>,
}
record Resolved {inputs:inputs.ResultRow,stack:Option<json.Json>,palette:Option<json.Json>,mask:Option<json.Json>,}
pub fn empty()->Layout {
    return Layout{stack:None,palette:None,swatches:None,mask:None,maskOverride:None};
}
fn apply(v:Option<json.Json>,params:List<json.Member>)->Result<Option<json.Json>,String> {
    return match v {
        None=>Ok(None),
        Some(raw)=>substitute(raw,params).fold(fn(dataValue)=>Ok(Some(dataValue)),fn(e)=>Err(e)),
    };
}
fn replace(obj:json.Json,key:String,v:json.Json)->Result<Option<json.Json>,String> {
    return json.set(obj,key,v).fold(fn(updated)=>Ok(Some(updated)),fn(issue)=>Err("Expected a look settings record"));
}
fn stack(doc:Layout,s:inputs.ResultRow)->Result<Option<json.Json>,String> {
    if doc.stack==None {return Ok(None);}
    let raw=substitute(doc.stack.fold(fn(v)=>v,fn(unit)=>json.null()),s.params)?;
    let amount=data.property(raw,"amount").fold(fn(x)=>if x==json.null() {1f64} else {data.number(x)},fn(unit)=>1f64);
    if !is_finite(amount) {return Err("Expected numeric stack amount");}
    return replace(raw,"amount",fields.scalar(core.stackAmount(s.strength,amount)));
}
fn palette(doc:Layout,s:inputs.ResultRow)->Result<Option<json.Json>,String> {
    let disabled=doc.palette==Some(json.boolean(false));
    let options=core.Shape_resolveLayout_0{stack:doc.stack!=None,palette:doc.palette!=None,
        disabled:disabled,swatches:doc.swatches!=None,override:doc.maskOverride!=None};
    let flags=core.resolveLayout(options);
    if !flags.palette {return Ok(None);}
    let raw=doc.palette.fold(fn(v)=>v,fn(unit)=>json.object([]));
    let value=substitute(raw,s.params)?;
    return match doc.swatches {
        None=>Ok(Some(value)),Some(colors)=>replace(value,"palette",colors),
    };
}
fn mask(doc:Layout,s:inputs.ResultRow)->Result<Option<json.Json>,String> {
    if doc.maskOverride!=None {return Ok(doc.maskOverride);}
    return apply(doc.mask,s.params);
}
pub fn resolve(doc:Layout,s:inputs.ResultRow)->Result<Resolved,String> {
    let colors=stack(doc,s)?;
    let policy=palette(doc,s)?;
    let region=mask(doc,s)?;
    return Ok(Resolved{inputs:s,stack:colors,palette:policy,mask:region});
}
