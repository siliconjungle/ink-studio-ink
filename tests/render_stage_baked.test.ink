module Studio.RenderStageBakedTests;

import "std:json" as json;
import "render_look_fixture.ink" as f;
import "render_table_fixture.ink" as t;
import "render_baked_fixture.ink" as b;
import "../src/render_stage_settings.ink" as settings;
import "../src/pixel_look.ink" as pixel;
import "../src/render_color_stages.ink" as c;

// ee23e527e767bd90a47edc8a817c6774dbfd7a83 color-stack.prepare and
// render-stages.prepare. The latter applies the top-level stack amount
// outside the transfer, after combining the stage and mask weights.
fn points()->List<c.RGB> {return [
        c.rgb(0.5f64,0.45f64,0.6f64),
        c.rgb(0.25f64,0.75f64,0.5f64),
        c.rgb(0.24999999999999997f64,0.75f64,0.5f64),
        c.rgb(0.2f64,0.45f64,0.6f64),
        c.rgb(0.125f64,0.875f64,0.5f64),
        c.rgb(0.124f64,0.4f64,0.6f64),
        c.rgb(0.1f64,0.15f64,0.9f64),
        c.rgb(0f64,0f64,0f64),
        c.rgb(1f64,1f64,1f64)];}
fn standalone()->List<c.RGB> {return [
        c.rgb(0.4944f64,0.49440000000000006f64,0.6232f64),
        c.rgb(0.21000000000000002f64,0.942f64,0.504f64),
        c.rgb(0.2639444444444444f64,0.78575f64,0.5013333333333333f64),
        c.rgb(0.1879488888888889f64,0.5158224444444445f64,0.599952f64),
        c.rgb(0.15500000000000003f64,0.921f64,0.502f64),
        c.rgb(0.13820310824513077f64,0.44581647821009923f64,0.6687247173151488f64),
        c.rgb(0.11145411955252481f64,0.1671811793287872f64,1.0030870759727233f64),
        c.rgb(0f64,0f64,0f64),
        c.rgb(1.114541195525248f64,1.114541195525248f64,1.114541195525248f64)];}
fn renderer()->List<c.RGB> {return [
        c.rgb(0.493f64,0.5055000000000001f64,0.629f64),
        c.rgb(0.2f64,0.99f64,0.505f64),
        c.rgb(0.26743055555555556f64,0.7946875f64,0.5016666666666667f64),
        c.rgb(0.18493611111111113f64,0.5322780555555555f64,0.59994f64),
        c.rgb(0.1625f64,0.9325f64,0.5025f64),
        c.rgb(0.14175388530641345f64,0.4572705977626241f64,0.685905896643936f64),
        c.rgb(0.11431764944065602f64,0.171476474160984f64,1.0288588449659042f64),
        c.rgb(0f64,0f64,0f64),
        c.rgb(1.14317649440656f64,1.14317649440656f64,1.14317649440656f64)];}
fn same(s:settings.Stack,want:List<c.RGB>,amount:f64)->Bool {
    var ok:Bool=true;
    var i:u32=0;
    for value in points() {
        let result=pixel.checkedStack(s.steps,value,0,amount);
        ok=ok && result.fold(fn(rgb)=>t.near(rgb,want.at_or(i,t.extended())),fn(e)=>false);
        i=i+1;
    }
    return ok;
}
fn test_outer_tetrahedral_and_inner_trilinear_domains_are_closed_at_their_edges()->Bool {
    let decoded=settings.stack(b.nested());
    return decoded.fold(fn(s)=>length(s.steps)==3 && same(s,standalone(),s.amount),fn(e)=>false);
}
fn test_only_source_strengths_are_combined_before_the_stage_weight()->Bool {
    let decoded=settings.stack(b.nested());
    return decoded.fold(fn(s)=>s.amount==0.8f64 && same(s,renderer(),1f64),fn(e)=>false);
}
fn valid(doc:json.Json)->Bool {return settings.stack(doc).fold(fn(s)=>true,fn(e)=>false);}
fn chain(n:u32)->json.Json {
    return repeat_until(n,b.source(),fn(doc)=>false,fn(i)=>fn(doc)=>b.bake(doc,false));
}
fn test_eight_tables_may_wrap_the_source_but_the_ninth_is_rejected()->Bool {
    let limit=chain(8);
    return valid(limit) && !valid(b.bake(limit,false));
}
fn hidden(s:settings.Stack)->Bool {
    let a=pixel.checkedStack(s.steps,c.rgb(0.5f64,0.45f64,0.6f64),0,1f64);
    let outside=pixel.checkedStack(s.steps,c.rgb(1f64,1f64,1f64),0,1f64);
    return a.fold(fn(value)=>t.near(value,c.rgb(0.493f64,0.5055f64,0.629f64)),fn(e)=>false) &&
        outside.fold(fn(value)=>false,fn(e)=>true);
}
fn deferred(step:json.Json)->Bool {
    let doc=b.bake(json.object(b.shape([step],"1")),false);
    return settings.stack(doc).fold(fn(s)=>hidden(s),fn(e)=>false);
}
fn test_source_transfer_errors_are_deferred_until_leaving_the_covered_domain()->Bool {
    let remap=json.object([t.key("type","paletteRemap"),f.pair("remap",json.object([]))]);
    let gain=json.object([t.key("type","exposure"),f.pair("stops",f.number("99999"))]);
    return deferred(remap) && deferred(gain);
}
fn test_the_editable_source_shape_is_validated_even_when_a_table_covers_the_input()->Bool {
    let unknown=json.object(b.shape([f.obj("type",json.text("missing"))],"1"));
    let broken=json.object(b.shape([],"0.7").concat([f.pair("baked",json.object([]))]));
    return !valid(b.bake(unknown,false)) && !valid(b.bake(broken,false)) && !valid(b.bake(json.null(),false));
}
fn legal(items:List<json.Json>,error:json.Json)->Bool {return valid(b.mark(items,"1",b.source(),error));}
fn test_a_compiled_stack_needs_one_fully_enabled_lookup_and_nonnegative_metrics()->Bool {
    let full=b.op(false,[]);
    let exact=b.metrics("exact","0");
    let mute=b.op(false,[f.pair("enabled",json.boolean(false))]);
    let half=b.op(false,[f.pair("amount",f.number("0.5"))]);
    return legal([full],exact) && !legal([full,full],exact) && !legal([half],exact) && !legal([mute],exact) &&
        !legal([full],b.metrics("exact","-0.01")) && !legal([full],b.metrics("estimate","0"));
}
