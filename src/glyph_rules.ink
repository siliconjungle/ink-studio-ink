module Studio.GlyphRules;
import "porttype_grid.ink" as k;

// Built-in rule data retained by glyphGrid.create. User functions are
// nonescaping Ink parameters of createWith and stepWith.
enum Rule {NoneSet,Local(k.Local),Block(List<f64>),}
fn rule(kind:u32,states:u32,parameter:u32)->k.Local {
    let charge=k.Charge{threshold:1f64,gain:1f64,leak:1f64,refractory:8f64,recovery:0f64};
    return k.Local{kind:kind,parameter:f64_from_u32(parameter),states:f64_from_u32(states),
        charge:charge,birth:[],survive:[]};
}
pub fn elementary(code:u32)->Rule {return Rule.Local(rule(0,2,code));}
pub fn cyclic(states:u32,threshold:u32)->Rule {return Rule.Local(rule(1,states,threshold));}
pub fn brain(birth:u32)->Rule {return Rule.Local(rule(2,3,birth));}
pub fn excitable(charge:k.Charge)->Rule {
    return Rule.Local(k.Local{..rule(3,0,0),charge:charge,states:k.alphabet(charge)});
}
pub fn counts(birth:List<u32>,survive:List<u32>)->Rule {
    return Rule.Local(k.Local{..rule(4,0,0),birth:birth.map(fn(v)=>f64_from_u32(v)),
        survive:survive.map(fn(v)=>f64_from_u32(v))});
}
pub fn life()->Rule {return counts([3],[2,3]);}
pub fn margolus(table:List<u32>)->Rule {
    return Rule.Block(table.map(fn(v)=>f64_from_u32(v)));
}
fn inputs()->List<f64> {
    return [0f64,1f64,2f64,3f64,4f64,5f64,6f64,7f64,8f64,9f64,10f64,11f64,12f64,13f64,14f64,15f64];
}
pub fn rotate(turns:u32)->Rule {
    if turns==0 || turns>3 {return Rule.Block([]);}
    return Rule.Block(inputs().map(fn(i)=>k.rotate(i,f64_from_u32(turns))));
}
pub fn gas()->Rule {
    return Rule.Block(inputs().map(fn(i)=>k.gas(i)));
}
pub fn line(q:Rule)->Bool {
    return match q {Rule.NoneSet=>false,Rule.Local(local)=>local.kind==0,Rule.Block(table)=>false,};
}
pub fn states(q:Rule)->u32 {
    let number=match q {Rule.NoneSet=>2f64,Rule.Block(table)=>2f64,
        Rule.Local(local)=>if local.kind==4 {2f64} else {local.states},};
    return u32_from_f64(number).fold(fn(x)=>x,fn(u)=>0);
}
fn bounded(n:f64,lo:f64,hi:f64)->Bool {return n>=lo && n<=hi && floor(n)==n;}
fn validLocal(p:k.Local)->Bool {
    if p.kind==0 {return p.states==2f64 && bounded(p.parameter,0f64,255f64);}
    if p.kind==1 {return bounded(p.states,2f64,256f64) && bounded(p.parameter,1f64,32f64);}
    if p.kind==2 {return p.states==3f64 && bounded(p.parameter,1f64,32f64);}
    if p.kind==3 {
        let q=p.charge;
        return bounded(q.threshold,1f64,254f64) && bounded(q.gain,1f64,254f64) &&
            bounded(q.leak,0f64,254f64) && bounded(q.refractory,0f64,254f64) &&
            bounded(q.recovery,0f64,254f64) && p.states==k.alphabet(q) && p.states<=256f64;
    }
    var valid:Bool=p.kind==4;
    for v in p.birth {valid=valid && bounded(v,0f64,32f64);}
    for v in p.survive {valid=valid && bounded(v,0f64,32f64);}
    return valid;
}
fn permutation(table:List<f64>)->Bool {
    if length(table)!=16 {return false;}
    var mask:u32=0;
    for number in table {
        if bounded(number,0f64,15f64) {
            let index=u32_from_f64(number).fold(fn(i)=>i,fn(u)=>0);
            mask=mask | wrapping_shl(1,index);
        }
    }
    return mask==65535;
}
pub fn valid(q:Rule)->Bool {
    return match q {Rule.NoneSet=>true,Rule.Local(local)=>validLocal(local),Rule.Block(table)=>permutation(table),};
}
// The original life callback has no alphabet annotation. It accepts any
// nonzero state as live, unlike the binary elementary and block rules.
pub fn accepts(q:Rule,count:u32)->Bool {
    return match q {Rule.NoneSet=>true,Rule.Local(local)=>local.kind==4 || local.states==f64_from_u32(count),
        Rule.Block(table)=>count==2,};
}
pub fn block(q:Rule)->Bool {
    return match q {Rule.NoneSet=>false,Rule.Local(local)=>false,Rule.Block(table)=>true,};
}
