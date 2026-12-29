module Studio.MediaGraphConditionsTests;
import "std:json" as j;
import "../src/media_graph_records.ink" as v;
import "../src/media_graph_conditions.ink" as filters;
import "../src/portauthor_document.ink" as d;
fn event()->j.Json {
    let contact=j.object([v.flag("ok",true),v.num("value",0.75f64),d.member("unset",j.null())]);
    let context=j.object([v.entries("a/b",[contact]),v.str("~label","Aé🔔")]);
    return j.object([v.str("action","step"),d.member("context",context)]);
}
fn rule(path:String,op:String,value:j.Json)->j.Json {
    return j.object([v.str("path",path),v.str("op",op),d.member("value",value)]);
}
fn check(rule:j.Json)->Result<Bool,String> {
    return filters.condition(j.object([d.member("where",rule)]),event());
}
fn test_logical_tree_uses_escaped_and_array_paths_without_short_circuiting_validation()->Bool {
    let ok=j.object([v.str("path","/context/a~1b/0/ok"),v.flag("value",true)]);
    let grade=j.object([v.entries("path",[j.text("context"),j.text("a/b"),j.number("0"),j.text("value")]),v.str("op","gte"),v.num("value",0.75f64)]);
    let absent=j.object([d.member("not",rule("/missing","exists",j.null()))]);
    let nested=j.object([v.entries("all",[ok,grade,absent])]);
    let bad=j.object([v.entries("any",[ok,j.object([v.str("op","bad")])])]);
    return filters.condition(j.object([]),event())==Ok(true) && check(nested)==Ok(true) && check(bad)==Err("Unknown condition operator bad") &&
        check(j.object([v.entries("all",[])]))==Ok(true) && check(j.object([v.entries("any",[])]))==Ok(false) &&
        check(j.object([v.entries("all",buffer_fill(129,ok).freeze())]))==Err("Invalid logical condition");
}
fn test_null_absence_numeric_and_structural_conditions()->Bool {
    let expected=j.object([d.member("unset",j.null()),v.num("value",0.75f64),v.flag("ok",true)]);
    let key="/context/a~1b/0/value";
    return check(rule("/context/a~1b/0","eq",expected))==Ok(true) && check(rule("/context/a~1b/0/unset","exists",j.null()))==Ok(true) &&
        check(rule("/missing","eq",j.null()))==Ok(false) && check(j.object([v.str("path","/missing")]))==Ok(true) &&
        check(rule("/missing","ne",j.null()))==Ok(true) && check(rule(key,"gt",j.number("0.5")))==Ok(true) &&
        check(rule(key,"lt",j.number("0.75")))==Ok(false) && check(rule(key,"lte",j.number("0.75")))==Ok(true) &&
        check(rule("/action","in",j.array([j.text("step"),j.text("slide")])))==Ok(true) &&
        check(rule("/action","gte",j.number("0")))==Ok(false);
}
fn test_invalid_pointer_array_length_and_string_units()->Bool {
    return check(rule("/context/a~1b/length","eq",j.number("1")))==Ok(true) &&
        check(rule("/context/a~1b/00","exists",j.null()))==Ok(false) &&
        check(rule("/context/~0label/length","eq",j.number("4")))==Ok(true) &&
        check(rule("/context/~0label/1","eq",j.text("é")))==Ok(true) &&
        check(rule("/context/~0label/3","exists",j.null()))==Ok(true) &&
        check(rule("/context/~0label/2","eq",j.null()))==Ok(false) &&
        check(rule("/context/~0label/4","exists",j.null()))==Ok(false) &&
        check(rule("/constructor","exists",j.null()))==Err("Invalid edit path") &&
        check(rule("/~2","exists",j.null()))==Err("Expected a JSON Pointer or path array") &&
        check(rule("","eq",j.null()))==Err("Expected a JSON Pointer or path array");
}
