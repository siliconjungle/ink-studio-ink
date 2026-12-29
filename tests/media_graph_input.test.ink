module Studio.MediaGraphInputTests;
import "std:json" as j;
import "../src/media_graph_records.ink" as v;
import "../src/media_graph_input.ink" as input;
import "../src/media_graph_replay.ink" as replay;
import "../src/media_graph_clock.ink" as c;
import "../src/media_graph_actions.ink" as actions;
import "../src/media_graph_time.ink" as time;
import "../src/animation_timecode.ink" as tc;
import "../src/portauthor_document.ink" as d;

fn set(name:String,at:f64,value:f64)->j.Json {
    return j.object([v.num("time",at),v.str("channel",name),v.num("value",value)]);
}
fn pulse(name:String,at:f64)->j.Json {
    return j.object([v.num("time",at),v.str("channel",name),v.str("kind","pulse")]);
}
fn exact(n:u32,q:u32)->j.Json {return j.object([v.whole("numerator",n),v.whole("denominator",q)]);}
fn initial()->j.Json {return j.object([v.whole("gamepad:stick",0)]);}
fn events()->List<j.Json> {
    let accent=d.overlay(pulse("keyboard:tap",0.3f64),[d.member("value",j.object([v.flag("accent",true)]))]);
    return [set("gamepad:stick",0.2f64,0.21f64),set("gamepad:stick",0.2f64,0.8f64),accent,set("gamepad:stick",0.4f64,-0.5f64)];
}
fn recording()->j.Json {return input.document(initial(),events());}
fn blankState()->input.Recorder {return input.Recorder{initial:j.null(),events:[],channels:[]};}
fn test_recorder_appends_atomically_and_sorts_only_on_snapshot()->Bool {
    let values=events();
    let state=input.recorder(initial()).fold(fn(x)=>x,fn(e)=>blankState());
    let first=input.append(state,values.at_or(3,j.null())).fold(fn(x)=>x.state,fn(e)=>blankState());
    let batch=input.appendBatch(first,values.take(3));
    let next=batch.fold(fn(x)=>x.state,fn(e)=>blankState());
    let rows=batch.fold(fn(x)=>x.rows,fn(e)=>[]);
    let result=input.snapshot(next);
    let port=input.inputRecording(initial(),values);
    let bad=input.appendBatch(first,[set("added",0f64,0f64),set("__proto__",1f64,1f64)]);
    return length(first.events)==1 && length(rows)==3 && length(next.events)==4 && next.channels==["gamepad:stick","keyboard:tap"] &&
        rows.map(fn(x)=>v.value(x,"time"))==[0.2f64,0.2f64,0.3f64] &&
        input.recording(recording())==Ok(result) && port==Ok(input.Output{value:result}) &&
        bad.fold(fn(x)=>false,fn(e)=>true) && length(v.rows(input.snapshot(first),"events"))==1;
}
fn invalid(event:j.Json)->Bool {return input.recording(input.document(j.object([]),[event])).fold(fn(x)=>false,fn(e)=>true);}
fn test_reject_malformed_channels_payloads_and_version()->Bool {
    let empty=j.object([v.whole("time",0),v.str("channel","x")]);
    let bad=d.overlay(empty,[d.member("value",j.object([v.flag("prototype",true)]))]);
    let mismatch=d.overlay(set("x",1f64,1f64),[d.member("timecode",exact(3,2))]);
    let pulseRow=input.event(pulse("tap",1f64)).fold(fn(x)=>x.row,fn(e)=>j.null());
    return invalid(empty) && invalid(bad) && invalid(mismatch) && invalid(set("__proto__",1f64,7f64)) &&
        invalid(set("a b",1f64,0f64)) && d.get(pulseRow,"value")==j.boolean(true) &&
        input.recording(d.overlay(recording(),[v.whole("version",2)]))==Err("Invalid version 1 input recording") &&
        input.recorder(j.object([v.whole("constructor",0)]))==Err("A recording needs bounded named input channels");
}
fn test_control_depth_utf16_and_container_bounds()->Bool {
    let nested=repeat_until(8,j.null(),fn(x)=>false,fn(i)=>fn(x)=>j.array([x]));
    let wide=repeat_until(11,"😀",fn(s)=>false,fn(i)=>fn(s)=>string_concat(s,s));
    return input.control(nested) && !input.control(j.array([nested])) &&
        input.control(j.array(buffer_fill(64,j.null()).freeze())) && !input.control(j.array(buffer_fill(65,j.null()).freeze())) &&
        input.control(j.text(wide)) && !input.control(j.text(string_concat(wide,"x")));
}
fn test_reject_union_over_channel_limit()->Bool {
    let names=buffer_fill(1024,0).freeze().map_indexed(fn(i)=>fn(z)=>v.whole(string_concat("x",v.token(f64_from_u32(i))),0));
    let start=input.recorder(j.object(names));
    let state=start.fold(fn(x)=>x,fn(e)=>blankState());
    return length(state.channels)==1024 &&
        input.append(state,set("x0",0f64,1f64)).fold(fn(x)=>length(x.state.channels)==1024,fn(e)=>false) &&
        input.append(state,set("new",0f64,1f64))==Err("Input recording exceeds its channel budget");
}
fn raw()->j.Json {
    let stamp=d.member("timecode",exact(1,100));
    return input.document(j.object([]),[d.overlay(set("one",0.01f64,0.3f64),[stamp]),
        d.overlay(pulse("cue",0.01f64),[stamp,v.flag("value",true)])]);
}
fn edits()->List<j.Json> {
    return [j.object([v.str("op","move"),v.whole("index",1),d.member("timecode",exact(1001,30000))]),
        j.object([v.str("op","set"),v.whole("index",0),v.num("value",0.8f64)]),
        j.object([v.str("op","add"),d.member("event",set("new",0.017f64,1f64))])];
}
fn test_recording_edit_stable_indices_and_deleted_rows()->Bool {
    let take=raw();
    let original=input.recording(take).fold(fn(x)=>x,fn(e)=>j.null());
    let edited=input.editRecording(original,edits());
    let dropped=input.editRecording(original,[j.object([v.str("op","delete"),v.whole("index",1)])]);
    let retained=dropped.fold(fn(x)=>v.rows(x,"events").map(fn(y)=>d.text(y,"channel")),fn(e)=>[]);
    let failed=input.editRecording(original,[j.object([v.str("op","delete"),v.whole("index",0)]),edits().at_or(1,j.null())]);
    return retained==["one"] && failed==Err("Invalid input recording edit or row index") &&
        v.value(v.rows(original,"events").at_or(0,j.null()),"value")==0.3f64 &&
        edited.fold(fn(x)=>v.rows(x,"events").map(fn(y)=>d.text(y,"channel"))==["one","new","cue"],fn(e)=>false) &&
        input.editRecording(original,[j.object([v.str("op","add"),v.whole("index",9),d.member("event",pulse("x",0f64))])])
            ==Err("Invalid input recording edit or row index");
}
fn ctx(n:u32)->c.Context {
    let rate=tc.div(time.number(30000f64),time.number(1001f64));
    return c.Context{time:2f64,take:Some(c.Take{frame:n,picture:rate})};
}
fn test_replay_graph_exact_take_boundary_rewind_and_replacement()->Bool {
    let result=input.inputEditRecording(raw(),edits());
    let source=result.fold(fn(x)=>x.value,fn(e)=>j.null());
    let rows=result.fold(fn(x)=>x.events,fn(e)=>[]);
    let first=replay.evaluate(replay.instantiate(),source,replay.defaults(),ctx(0));
    let instance=first.fold(fn(x)=>x.state,fn(e)=>replay.instantiate());
    let second=replay.evaluate(instance,source,replay.defaults(),ctx(1));
    let third=replay.evaluate(instance,source,replay.defaults(),ctx(2));
    let previous=replay.evaluate(third.fold(fn(x)=>x.state,fn(e)=>replay.instantiate()),source,replay.defaults(),ctx(1));
    let count=previous.fold(fn(x)=>length(x.outputs.pulses),fn(e)=>0);
    let changed=replay.evaluate(instance,input.document(j.object([]),[]),replay.defaults(),ctx(1));
    return count==1 && length(rows)==3 && d.get(rows.at_or(2,j.null()),"timecode")==exact(1001,30000) &&
        first.fold(fn(x)=>length(x.outputs.pulses)==0,fn(e)=>false) && third.fold(fn(x)=>length(x.outputs.pulses)==0,fn(e)=>false) &&
        second==previous && second.fold(fn(x)=>x.outputs.value==j.object([v.num("one",0.8f64),v.whole("new",1)]) &&
            d.get(x.outputs.pulses.at_or(0,j.null()),"timecode")==exact(1001,30000),fn(e)=>false) &&
        changed.fold(fn(x)=>x.outputs.value==j.object([]),fn(e)=>false);
}
fn fallback()->replay.Replay {return replay.Replay{source:j.null(),take:input.Recording{initial:j.null(),events:[]},tracks:[]};}
fn at(n:f64)->replay.Options {
    return replay.Options{..replay.defaults(),timing:c.Options{..c.at(n,c.rate(10f64)),origin:Some(0.2f64)}};
}
fn instant(x:f64)->replay.Options {return replay.Options{..replay.defaults(),timing:c.Options{..c.defaults(),time:Some(x)}};}
fn test_same_time_event_order_pulses_seek_and_interval()->Bool {
    let player=replay.inputReplay(recording()).fold(fn(x)=>x,fn(e)=>fallback());
    let later=replay.sample(player,instant(0.6f64));
    let previous=replay.sample(player,at(0f64));
    let count=previous.fold(fn(x)=>length(x.events),fn(e)=>0);
    let state=previous.fold(fn(x)=>x.value,fn(e)=>j.null());
    let tap=replay.sample(player,at(1f64));
    let range=replay.sample(player,replay.Options{..instant(0.3f64),from:Some(c.seconds(0.2f64))});
    let binding=j.object([v.str("input","gamepad:stick"),v.num("deadZone",0.2f64)]);
    let contexts=j.object([d.member("desk",j.object([v.entries("orbit",[binding])]))]);
    let orbit=actions.actions(state,contexts,"desk").fold(fn(x)=>v.value(x,"orbit"),fn(e)=>0f64);
    return count==2 && v.value(state,"gamepad:stick")==0.8f64 && orbit==(0.8f64-0.2f64)/0.8f64 &&
        later.fold(fn(x)=>v.value(x.value,"gamepad:stick")== -0.5f64,fn(e)=>false) &&
        tap.fold(fn(x)=>x.pulses.map(fn(y)=>d.get(y,"value"))==[j.object([v.flag("accent",true)])],fn(e)=>false) &&
        range.fold(fn(x)=>length(x.events)==1,fn(e)=>false) &&
        replay.sample(player,replay.Options{..instant(0.3f64),from:Some(c.seconds(0.4f64))})==Err("Invalid input replay offset or interval");
}
fn test_replay_numeric_collision_and_exact_instant()->Bool {
    let coordinate=j.object([v.str("numerator","9007199254740993"),v.str("denominator","9007199254740992")]);
    let row=d.overlay(set("key",1f64,2f64),[d.member("timecode",coordinate)]);
    let rawTake=input.document(j.object([]),[row,set("key",1f64,1f64)]);
    let player=replay.inputReplay(rawTake).fold(fn(x)=>x,fn(e)=>fallback());
    let take=c.Take{frame:1,picture:time.number(1f64)};
    let timing=c.Options{..c.defaults(),take:Some(take)};
    let precise=replay.sample(player,replay.Options{..replay.defaults(),timing:timing});
    let ordinary=replay.sample(player,instant(1f64));
    return precise.fold(fn(x)=>v.value(x.value,"key")==1f64,fn(e)=>false) &&
        ordinary.fold(fn(x)=>v.value(x.value,"key")==2f64,fn(e)=>false);
}
