module Studio.SandMaterialsTests;
import "../src/sand_materials.ink" as sand;

// Sampled from KIT.sandbox in kq-sandbox.js at ee23e527, with the
// runtime arrays read immediately after the reaction table is built.
fn names()->List<String> {return sand.gridNames(["wood","oil","sand","powder","metal","wood"]);}
fn test_dynamic_name_order_and_material_count()->Bool {
    return length(sand.materials())==29 && length(sand.reactions())==12 &&
        sand.gridNames([])==["air","wall","fire","smoke","steam","water","ice","snow","acid","gravel","dust","fumes","lava","basalt"] &&
        names()==["air","wall","wood","oil","sand","powder","metal","fire","smoke","steam","water","ice","snow","acid","gravel",
            "dust","ember","ash","blaze","glass","molten","fumes","lava","shards","basalt"] &&
        length(sand.gridNames(["missing"]))==0;
}
fn test_seeded_life_follows_all_tone_draws()->Bool {
    let resolved=sand.resolve(names(),20f64,[],[]);
    var state:u32=sand.gridSeed(42f64);
    var tones:List<u32>=[];
    var lives:List<u32>=[];
    for i in 0..6 {
        state=sand.next(state);
        tones=tones.concat([sand.tone(state)]);
    }
    let fallback=sand.resolveRow([],0f64,sand.base("",0,0f64,0f64,0f64,[]));
    let ids:List<u32>=[7,9,15,16];
    for i in ids {
        state=sand.next(state);
        lives=lives.concat([sand.life(resolved.rows.at_or(i,fallback),state)]);
    }
    return resolved.valid && tones==[239,136,7,126,112,104] && lives==[15,685,66,157] &&
        sand.seed(0f64)==1 && sand.seed(-1f64)==4294967295 && sand.gridSeed(0f64)==7932 &&
        sand.specSeed(0f64)==13 && sand.next(1)==270369;
}

// Each sum weights Float32 bit patterns and packed palette words by
// their one-based column. Even the largest sum is an exact JS integer.
fn signature(r:sand.Row)->f64 {
    let fields=[f64_from_u32(r.state),r.density,f64_from_u32(r.flow),r.slow,r.slide,r.cond,r.temp,choose(r.hold,1f64,0f64),
        f64_from_i32(r.melt),r.meltAt,f64_from_i32(r.freeze),r.freezeBelow,f64_from_i32(r.boil),r.boilAt,
        f64_from_i32(r.condense),r.condenseBelow,r.chance,f64_from_i32(r.ignite),r.igniteAt,r.radius,r.power,
        f64_from_u32(r.life0),f64_from_u32(r.life1),f64_from_i32(r.leaves),r.smoke,r.flames,f64_from_i32(r.breaks),
        r.hard,choose(r.brittle,1f64,0f64),r.acid,r.eats,r.fumes,r.glow0,r.glow1,r.alpha,f64_from_u32(r.airy)];
    var sum:f64=0f64;
    var weight:f64=1f64;
    for word in fields.map(fn(v)=>f32_bits(f32_from_f64(v))).concat(r.cols) {
        sum=sum+weight*f64_from_u32(word);
        weight=weight+1f64;
    }
    return sum;
}
fn test_all_materials_in_authored_order()->Bool {
    let t=sand.resolve(sand.materials().map(fn(m)=>m.name),20f64,[],[]);
    let expected=[
        427731347045f64,392696033635f64,359647390611f64,359072512628f64,359079228713f64,
        386368333739f64,485766516302f64,416724368138f64,417040248907f64,423940062373f64,
        359330591862f64,401664183379f64,405942785365f64,431973300859f64,491353565698f64,
        463605811448f64,409907719433f64,585426635911f64,623943325046f64,486343899369f64,
        350463394725f64,582425053205f64,424598163089f64,450924866455f64,481911566792f64,
        482695172041f64,490092391525f64,417117967767f64,464961991236f64
    ];
    return t.valid && t.rows.map(fn(r)=>signature(r))==expected &&
        t.fire==18 && t.smoke==19 && t.fumes==24 && t.dust==6 && t.snow==13 && t.ice==12;
}
fn test_conversions_density_and_blast()->Bool {
    let t=sand.resolve(names(),0f64,[],[]);
    let fallback=sand.resolveRow([],0f64,sand.base("",0,0f64,0f64,0f64,[]));
    let water=t.rows.at_or(10,fallback);
    let powder=t.rows.at_or(5,fallback);
    let dust=t.rows.at_or(15,fallback);
    let blaze=t.rows.at_or(18,fallback);
    return water.temp==0f64 && water.freezeBelow== -1f64 && water.freeze==11 && water.boil==9 && water.boilAt==100f64 &&
        water.cond==0.3115384578704834f64 && water.cols.at_or(0,0)==0x683a12 &&
        dust.density== -0.07999999821186066f64 && dust.airy==1 && dust.leaves==0 && dust.life0==50 && dust.life1==140 &&
        powder.ignite== -2 && powder.igniteAt==170f64 && powder.radius==3.200000047683716f64 && powder.power==7f64 &&
        powder.breaks== -1 && blaze.hold && blaze.airy==0 && blaze.leaves==8 && blaze.temp==780f64;
}
fn test_pair_orientation_unresolved_and_replacement()->Bool {
    let t=sand.resolve(names(),20f64,[],[]);
    let custom=sand.resolve(["air","wall","water","fire"],20f64,[],[
        sand.rule("mud","water","","",1f64),sand.rule("fire","water","air","missing",0.33f64)]);
    return length(t.pairs)==12 && t.rx.at_or(10*25+22,-1)==0 && t.rx.at_or(22*25+10,-1)==1 &&
        sand.reaction(t,10,22)==Some(sand.Reaction{a:9,b:24,chance:0.45f64}) &&
        sand.reaction(t,22,10)==Some(sand.Reaction{a:24,b:9,chance:0.45f64}) &&
        sand.reaction(t,7,10)==Some(sand.Reaction{a:9,b: -1,chance:0.7f64}) &&
        sand.reaction(t,7,7)==None && sand.reaction(t,26,7)==None &&
        length(custom.pairs)==2 && sand.reaction(custom,2,3)==Some(sand.Reaction{a: -1,b:0,chance:0.33f64});
}
fn test_replacement_defaults_and_palette_indices()->Bool {
    let m=sand.Material{..sand.base("water",5,0f64,0f64,0f64,[0x123456]),flow:258.7f64,slow:0f64,slide:0f64,
        life0:65538f64,life1: -1f64,hard:0f64,alpha:0f64,condense:sand.change(18f64,"wall"),temp:Some(0f64)};
    let t=sand.resolve(["air","wall","water"],sand.ambient(None),[m],[]);
    let r=t.rows.at_or(2,sand.resolveRow([],1f64,sand.base("",0,0f64,0f64,0f64,[])));
    return t.valid && t.fire== -1 && sand.ambient(None)==20f64 && sand.ambient(Some(0f64))==0f64 &&
        r.life0==2 && r.life1==65535 && r.temp==0f64 && r.slow==0f64 && r.slide==0f64 && r.flow==2 &&
        r.alpha==1f64 && r.hard==1f64 && r.chance==0.05000000074505806f64 && r.condense==1 &&
        r.cond==0.09000000357627869f64 && r.boil== -1 && r.cols==[0x563412] &&
        sand.colors(m,Some([1,0]),None)==[1,0] &&
        sand.colors(m,Some([1,0]),Some([0xabccdd,0x012345]))==[0x452301,0xddccab];
}

fn test_all_builtin_reactions_in_both_orders()->Bool {
    let t=sand.resolve(names(),20f64,[],[]);
    let left:List<u32>=[10,10,10,10,12,11,13,3,18,18,18,18];
    let right:List<u32>=[22,20,7,16,22,22,10,22,3,2,11,12];
    let ra:List<i32>=[9,9,-1,9,10,10,10,18,-1,-1,-1,-1];
    let rb:List<i32>=[24,6,9,17,24,24,-1,-1,18,16,10,10];
    let rc=[0.45f64,0.45f64,0.7f64,0.35f64,0.3f64,0.12f64,0.01f64,0.3f64,0.5f64,0.04f64,0.03f64,0.1f64];
    var ok:Bool=length(t.rx.filter(fn(i)=>i>=0))==24;
    for i in 0..12 {
        let a=left.at_or(i,0);
        let b=right.at_or(i,0);
        let x=ra.at_or(i,-1);
        let y=rb.at_or(i,-1);
        let p=rc.at_or(i,0f64);
        ok=ok && sand.reaction(t,a,b)==Some(sand.Reaction{a:x,b:y,chance:p}) &&
            sand.reaction(t,b,a)==Some(sand.Reaction{a:y,b:x,chance:p});
    }
    return ok;
}
fn test_no_lifetime_consumes_no_draw()->Bool {
    let state=sand.specSeed(42f64);
    let plain=sand.resolveRow([],20f64,sand.base("rock",2,1f64,0f64,0f64,[]));
    let skip=sand.drawLife(plain,state);
    let life=sand.drawLife(sand.Row{..plain,life0:10,life1:26},skip.state);
    let tone=sand.drawTone(state);
    return skip.state==state && skip.value==0 && life.state==4022955221 && life.value==24 &&
        tone.state==life.state && tone.value==239 && sand.unit(tone.state)==0.9366672534961253f64;
}
