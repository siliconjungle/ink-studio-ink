module Studio.PaletteLightingTests;
import "../src/portcolor_palette_lighting.ink" as p;
import "../src/portcolor_palette_colors.ink" as c;
import "../src/portcolor_palette_roles.ink" as r;
import "../src/portcolor_palette_review.ink" as review;

// The pinned lighting-ramp-palette example has independent candidate sets
// and bounce hues. These are the actual six slots chosen for each material.
fn source()->p.Definition {
    let palette=c.palette([0x15202c,0x273646,0x3c515d,0x566f7b,0x829595,0xafb8b2,0xd4cbb6,
        0x231b3b,0x382850,0x503b69,0x66528a,0x8169a4,0xaa90c7,0xdcc7e8,
        0x19232c,0x273541,0x405560,0x5d727e,0x7e939b,0xa5b5bb,0xe1eae5,
        0x382a2f,0x58423b,0x775a46,0x9b7656,0xb99368,0xd9af7a,0xf1d4a2,
        0x452c35,0x673f46,0x89514f,0xa96a59,0xc78367,0xe0a986,0xf5cba5,
        0x45332d,0x665040,0x926e52,0xba8b60,0xe1b783]);
    let roles=[r.role("studio",[0,1,2,3,4,5,6]),r.role("wood",[35,36,37,38,39])];
    let cloth=p.Material{..p.material("cloth",p.index(11)),bounce:Some(p.color(c.rgb(0x5a627f))),candidates:Some([7,8,9,10,11,12,13,2,3,4])};
    let iron=p.Material{..p.material("iron",p.index(17)),bounce:Some(p.color(c.rgb(0x586961))),candidates:Some([14,15,16,17,18,19,20,2,3,4,5])};
    let stone=p.Material{..p.material("stone",p.index(24)),bounce:Some(p.color(c.rgb(0x71624a))),candidates:Some([21,22,23,24,25,26,27,3,4,5])};
    let skin=p.Material{..p.material("skin",p.index(32)),bounce:Some(p.color(c.rgb(0x986876))),candidates:Some([28,29,30,31,32,33,34,4,5,10])};
    return p.Definition{palette:palette,roles:roles,materials:[cloth,iron,stone,skin]};
}
fn test_ordered_candidates_preserve_fixed_base()->Bool {
    let input=source();
    let draft=p.suggest(input);
    let expected:List<List<u32>>=[[8,9,10,11,12,3],[14,15,16,17,20,17],[21,22,23,24,5,4],[29,30,31,32,33,4]];
    let names=input.palette.map(fn(rgb)=>c.text(rgb));
    return draft.map(fn(d)=>d.palette)==Ok(names) && draft.map(fn(d)=>d.ramps.map(fn(row)=>p.slots(row.swatches)))==Ok(expected) &&
        draft.map(fn(d)=>d.ramps.map(fn(row)=>row.swatches.base))==Ok([11,17,24,32]) &&
        p.tones()==["shadow","bounce","half-shade","base","highlight","neutralizer"] && draft==p.suggest(input);
}
fn empty()->p.Draft {return p.Draft{format:"",version:0,palette:[],roles:[],ramps:[]};}
fn change(row:p.DraftRamp)->p.DraftRamp {
    if row.name!="stone" {return row;}
    return p.DraftRamp{..row,swatches:p.Swatches{..row.swatches,highlight:26},
        positions:[0f64,0.24f64,0.49f64,0.73f64,1f64]};
}
fn test_authored_override_exports_roles_and_reviewable_ramp()->Bool {
    let draft=p.suggest(source()).fold(fn(v)=>v,fn(e)=>empty());
    let approved=p.approve(p.Draft{..draft,ramps:draft.ramps.map(fn(row)=>change(row))});
    let roles=approved.map(fn(a)=>a.roles).fold(fn(v)=>v,fn(e)=>[]);
    let palette=approved.map(fn(a)=>a.palette).fold(fn(v)=>v,fn(e)=>[]);
    let selected=r.indices(roles,"stone").map(fn(i)=>palette.at_or(i,0));
    let positions=approved.map(fn(a)=>a.ramps.filter(fn(x)=>x.role=="stone").map(fn(x)=>x.positions));
    let at=positions.fold(fn(v)=>v.at_or(0,[]),fn(e)=>[]);
    let check=review.reviewRamp(review.Definition{..review.settings(c.palette(selected)),positions:Some(at)});
    return r.indices(roles,"stone.highlight")==[26] && r.indices(roles,"stone")==[21,22,23,24,26] &&
        r.indices(roles,"stone.bounce")==[22] && r.indices(roles,"stone.neutralizer")==[4] &&
        r.indices(roles,"studio")==[0,1,2,3,4,5,6] && length(roles)==30 &&
        selected==[0x382a2f,0x58423b,0x775a46,0x9b7656,0xd9af7a] &&
        at==[0f64,0.24f64,0.49f64,0.73f64,1f64] && check.map(fn(x)=>x.direction)==Ok("ascending") &&
        draft.ramps.map(fn(row)=>row.swatches.highlight)==[12,20,5,33];
}
fn tiny()->p.Definition {
    return p.Definition{palette:c.palette([0x222222]),roles:[],materials:[p.material("cloth",p.index(0))]};
}
fn test_singleton_and_color_hint_with_repeated_candidates()->Bool {
    let one=p.suggest(tiny());
    let m=p.Material{..p.material("metal",p.color(c.rgb(0x777777))),preset:Some("iron"),
        bounce:Some(p.index(3)),candidates:Some([3,1,0,1,2,3])};
    let d=p.Definition{palette:c.palette([0,0x777777,0x777777,0xffffff]),roles:[],materials:[m]};
    let draft=p.suggest(d);
    let deduped=p.Material{..m,candidates:None};
    return one.map(fn(draft)=>draft.ramps.map(fn(row)=>p.slots(row.swatches)))==Ok([[0,0,0,0,0,0]]) &&
        draft.map(fn(v)=>v.ramps.map(fn(row)=>row.swatches.base))==Ok([1]) &&
        draft==p.suggest(p.Definition{..d,materials:[deduped]});
}
fn test_reject_invalid_names_slots_and_presets()->Bool {
    let base=p.material("iron",p.index(0));
    let d=p.Definition{..tiny(),palette:c.palette([0,0x111111,0x222222,0x333333])};
    let invalid=p.Material{..base,candidates:Some([2,3])};
    let missing=p.Material{..base,bounce:Some(p.index(4))};
    let preset=p.Material{..base,preset:Some("wood")};
    return p.suggest(p.Definition{..d,materials:[invalid]})==Err("iron base must be in its candidates") &&
        p.suggest(p.Definition{..d,materials:[missing]})==Err("Lighting ramp hint is outside the palette") &&
        p.suggest(p.Definition{..d,materials:[preset]})==Err("Lighting preset must be cloth, iron, stone or skin") &&
        p.suggest(p.Definition{..d,materials:[p.material("　",p.index(0))]})==Err("Lighting material needs a valid name") &&
        p.suggest(p.Definition{..d,roles:[r.role("__proto__",[0])]})==Err("Existing palette roles need names and valid palette indices") &&
        p.suggest(p.Definition{..d,materials:[base,base]})==Err("Lighting ramps need a palette and 1–32 named materials") &&
        p.suggest(p.Definition{..d,palette:buffer_fill(49,c.rgb(0)).freeze()})==Err("Lighting ramps need 1–48 source swatches");
}
fn placeholder()->p.DraftRamp {
    let s=p.Swatches{shadow:0,bounce:0,halfShade:0,base:0,highlight:0,neutralizer:0};
    return p.DraftRamp{name:"",swatches:s,positions:[],interpolation:""};
}
fn test_approval_validates_edits_collisions_and_existing_role_override()->Bool {
    let draft=p.suggest(tiny()).fold(fn(v)=>v,fn(e)=>empty());
    let row=draft.ramps.at_or(0,placeholder());
    let missing=p.DraftRamp{..row,swatches:p.Swatches{..row.swatches,highlight:1}};
    let bad=p.DraftRamp{..row,positions:[0f64,1f64,0.49f64,0.75f64,1f64]};
    let collision=p.DraftRamp{..row,name:"cloth.bounce"};
    let edited=p.Draft{..draft,roles:[r.role("cloth",[0])],ramps:[p.DraftRamp{..row,interpolation:"step"}]};
    let issue="Lighting draft cloth needs five increasing positions and a valid interpolation";
    return p.approve(p.Draft{..draft,version:2})==Err("Approval needs a version 1 lighting ramp draft") &&
        p.approve(p.Draft{..draft,ramps:[missing]})==Err("Lighting draft cloth needs all six named swatch indices") &&
        p.approve(p.Draft{..draft,ramps:[bad]})==Err(issue) &&
        p.approve(p.Draft{..draft,ramps:[p.DraftRamp{..row,interpolation:"bezier"}]})==Err(issue) &&
        p.approve(p.Draft{..draft,ramps:[row,collision]})==Err("Lighting ramp role names overlap at cloth.bounce") &&
        p.approve(edited).map(fn(a)=>r.indices(a.roles,"cloth"))==Ok([0,0,0,0,0]) &&
        p.approve(edited).map(fn(a)=>length(a.roles))==Ok(7);
}
