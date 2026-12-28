module Studio.AnimationExpression;

import "animation_timing.ink" as timing;
import "js_number.ink" as number;
import "js_math.ink" as js;

// KIT.anim.expr/run. Nodes are in dependency order. Each reference to
// an earlier slot shares that result, including named program variables.
// Dotted input paths are supplied as components, never evaluated as text.
record Value {number:f64,boolean:Bool,}
record Input {path:List<String>,value:Value,}
record Node {op:String,args:List<u32>,path:List<String>,literal:Value,}
record Program {nodes:List<Node>,parameters:List<Input>,variables:List<u32>,values:List<u32>,}
record Cell {value:Value,error:String,}
pub fn scalar(v:f64)->Value {return Value{number:v,boolean:false};}
pub fn flag(v:Bool)->Value {return Value{number:if v {1f64} else {0f64},boolean:true};}
pub fn op(name:String,args:List<u32>)->Node {
    return Node{op:name,args:args,path:[],literal:scalar(0f64)};
}
pub fn constant(n:f64)->Node {return Node{..op("literal",[]),literal:scalar(n)};}
pub fn variable(path:List<String>)->Node {return Node{..op("var",[]),path:path};}
pub fn parameter(name:String,n:f64)->Input {return Input{path:["parameters",name],value:scalar(n)};}
fn ok(v:Value)->Cell {return Cell{value:v,error:""};}
fn fail(message:String)->Cell {return Cell{value:scalar(0f64),error:message};}
fn lookup(path:List<String>,inputs:List<Input>)->Cell {
    let safe=foldl(path,true,fn(p)=>fn(valid)=>valid && p!="__proto__" && p!="prototype" && p!="constructor");
    if !safe {return fail("reserved variable path");}
    var out:Cell=fail("unknown variable");
    for input in inputs {if input.path==path {out=ok(input.value);}}
    return out;
}
fn arity(name:String,n:u32)->Bool {
    if name=="literal" || name=="var" {return n==0;}
    if name=="if" || name=="clamp" {return n==3;}
    if name=="min" || name=="max" || name=="and" || name=="or" {return true;}
    if name=="add" || name=="mul" {return n>0;}
    let binary=["sub","div","pow","mod","eq","gt","gte","lt"];
    let unary=["sin","cos","exp","sqrt","abs","smooth","not"];
    return foldl(if n==2 {binary} else {unary},false,fn(v)=>fn(found)=>found || v==name) && (n==1 || n==2);
}
fn compare(name:String,a:Value,b:Value)->Bool {
    if name=="eq" {return a.boolean==b.boolean && a.number==b.number;}
    if name=="gt" {return a.number>b.number;}
    if name=="gte" {return a.number>=b.number;}
    return a.number<b.number;
}
fn reduce(name:String,args:List<Cell>)->Cell {
    let none=fail("missing argument");
    let first=args.at_or(0,none);
    if name=="if" {
        if first.error!="" {return first;}
        return args.at_or(if number.truthy(first.value.number) {1} else {2},none);
    }
    let problem=foldl(args,"",fn(v)=>fn(old)=>if old=="" {v.error} else {old});
    if problem!="" {return fail(problem);}
    if name=="eq" || name=="gt" || name=="gte" || name=="lt" {
        return ok(flag(compare(name,first.value,args.at_or(1,none).value)));
    }
    let a=first.value.number;
    if name=="not" {return ok(flag(!number.truthy(a)));}
    if name=="and" {return ok(flag(foldl(args,true,fn(v)=>fn(t)=>t && number.truthy(v.value.number))));}
    if name=="or" {return ok(flag(foldl(args,false,fn(v)=>fn(t)=>t || number.truthy(v.value.number))));}
    if length(args)==0 {return ok(scalar(if name=="min" {js.infinity()} else {-js.infinity()}));}
    if name=="div" {return ok(scalar(f64_div(a,args.at_or(1,none).value.number)));}
    return ok(scalar(timing.reduce(name,args.map(fn(v)=>v.value.number))));
}
fn evaluate(node:Node,args:List<Cell>,inputs:List<Input>)->Cell {
    if node.op=="literal" {return ok(node.literal);}
    if node.op=="var" {return lookup(node.path,inputs);}
    return reduce(node.op,args);
}
// Errors in an unselected if arm remain local. Declared variables
// execute unconditionally before the outputs, just as in clip.plain.
pub fn run(program:Program,inputs:List<Input>)->Result<List<Value>,String> {
    var cells:Buffer<Cell>=Buffer.empty();
    var valid:Bool=true;
    for node in program.nodes {
        let n=cells.len();
        let ready=arity(node.op,length(node.args)) && foldl(node.args,true,fn(i)=>fn(v)=>v && i<n);
        var args:Buffer<Cell>=Buffer.empty();
        for i in node.args {args=args.push(cells.at_or(i,fail("invalid reference")));}
        let value=if ready {evaluate(node,args.freeze(),inputs)} else {fail("invalid node")};
        cells=cells.push(value);
        valid=valid && ready;
    }
    if !valid {return Err("Unknown operator, invalid arity or forward reference");}
    let table=cells.freeze();
    var error:String="";
    for i in program.variables {if error=="" {error=table.at_or(i,fail("invalid variable")).error;}}
    var out:Buffer<Value>=Buffer.empty();
    for i in program.values {
        let v=table.at_or(i,fail("invalid output"));
        if error=="" {error=v.error;}
        out=out.push(v.value);
    }
    if error!="" {return Err(error);}
    return Ok(out.freeze());
}
pub fn sample(program:Program,time:f64,duration:f64)->Result<List<f64>,String> {
    let inputs=buffer(program.parameters).push(Input{path:["time"],value:scalar(time)})
        .push(Input{path:["duration"],value:scalar(duration)});
    let values=run(program,inputs.freeze())?;
    return Ok(values.map(fn(v)=>v.number));
}
