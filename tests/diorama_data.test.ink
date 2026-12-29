module Studio.DioramaDataTest;
import "../src/diorama_data.ink" as a;
import "../src/portauthor_data_text.ink" as parse;
import "../src/portauthor_document.ink" as d;
import "std:json" as j;

fn input(s:String)->j.Json {return parse.parse(s).fold(fn(v)=>v,fn(e)=>j.null());}
fn nested()->j.Json {
    let leaf=input("{\"kind\":\"join\",\"id\":\"j\",\"b\":{\"id\":\"right\"},\"a\":{\"id\":\"left\",\"modifiers\":[{\"shape\":{\"id\":\"inner\"}}]}}");
    let mods=input("[{\"enabled\":false,\"shape\":{\"id\":\"hidden\",\"kind\":\"shell\",\"of\":{\"id\":\"nested\"}}},{\"shape\":{\"id\":\"tool\"}},{\"enabled\":0,\"shape\":{\"id\":\"zero\"}},{\"shape\":[]},null]");
    let root=j.object([d.member("kind",j.text("warp")),d.member("id",j.text("root")),d.member("of",leaf),d.member("modifiers",mods)]);
    let fence=input("{\"id\":\"end\",\"kind\":\"fence\",\"a\":{\"id\":\"unrelated\"}}");
    return j.object([d.member("solids",j.array([j.null(),root,j.array([]),j.number("1"),fence]))]);
}
fn ids(rows:List<j.Json>)->List<String> {return rows.map(fn(row)=>d.text(row,"id"));}
fn test_operand_order_comes_from_the_kind_not_property_order()->Bool {
    let kinds=["fold","warp","shell","swell","rough","bubbles"];
    return a.operandFields(input("{\"kind\":\"join\",\"b\":1,\"a\":2}"))==["a","b"] &&
        foldl(kinds,true,fn(k)=>fn(ok)=>ok && a.operandFields(j.object([d.member("kind",j.text(k))]))==["of"]) &&
        a.operandFields(input("{\"kind\":\"fence\",\"a\":{},\"b\":{}}"))==[] && a.operandFields(j.null())==[];
}
fn test_solids_visit_operands_before_modifiers_and_drop_whole_disabled_subtrees()->Bool {
    let all=a.solids(nested(),false);
    let active=a.solids(nested(),true);
    return ids(all)==["root","j","left","inner","right","hidden","nested","tool","zero","end"] &&
        ids(active)==["root","j","left","inner","right","tool","zero","end"] &&
        active.at_or(3,j.null())==input("{\"id\":\"inner\"}");
}
fn test_solids_skip_invalid_nodes_and_repeat_shared_shapes()->Bool {
    let body=input("{\"solids\":[false,{\"kind\":\"join\",\"a\":false,\"b\":{\"id\":\"part\"}},{\"id\":\"part\"}]}");
    return ids(a.solids(body,true))==["","part","part"] && a.solids(j.null(),false)==[] &&
        a.solids(input("{\"solids\":{\"wrong\":1}}"),false)==[];
}
fn test_report_keeps_diagnostic_order_indent_and_empty_path()->Bool {
    let issues=[a.error("","a diorama is an object","start with a record"),a.warning("solids[1].mat","unused","")];
    return a.report(issues)=="error    (the whole thing): a diorama is an object\n           start with a record\nwarning  solids[1].mat: unused" &&
        a.report([])=="";
}
