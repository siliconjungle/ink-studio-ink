module Studio.AnimationExpressionTests;
import "../src/animation_expression.ink" as e;
fn test_lazy()->Bool {
    let p=e.Program{nodes:[e.constant(1f64),e.variable(["parameters","missing"]),e.op("if",[0,0,1])],
        parameters:[],variables:[],values:[2]};
    return e.sample(p,0f64,1f64)==Ok([1f64]) && e.sample(e.Program{..p,variables:[1]},0f64,1f64)==Err("unknown variable");
}
// kh-animate.js A.run: strict equality, signed remainder, JS truthiness
// including NaN, empty reductions, and an unselected reserved path.
fn test_numeric_graph()->Bool {
    let nodes=[e.constant(2f64),e.constant(1f64),e.op("gt",[0,1]),e.op("eq",[2,1]),
        e.constant(-7f64),e.constant(3f64),e.op("mod",[4,5]),e.constant(0f64),e.op("div",[7,7]),
        e.op("not",[8]),e.op("or",[]),e.op("and",[]),e.constant(5f64),e.variable(["prototype"]),
        e.op("if",[2,12,13]),e.constant(9f64),e.constant(0.5f64),e.op("pow",[15,16])];
    let p=e.Program{nodes:nodes,parameters:[],variables:[],values:[3,6,9,10,11,14,17]};
    return e.run(p,[])==Ok([e.flag(false),e.scalar(-1f64),e.flag(true),e.flag(false),e.flag(true),e.scalar(5f64),e.scalar(3f64)]) &&
        e.run(e.Program{..p,values:[13]},[])==Err("reserved variable path");
}
fn test_invalid_graph()->Bool {
    let p=e.Program{nodes:[e.op("mul",[1,1]),e.constant(4f64)],parameters:[],variables:[],values:[0]};
    return e.run(p,[]).fold(fn(v)=>false,fn(err)=>true) &&
        e.run(e.Program{..p,nodes:[e.op("script",[])]},[]).fold(fn(v)=>false,fn(err)=>true);
}
