module Studio.DioramaSchema;

// The order of these declarations determines both the missing-field
// diagnostic and which suggestion wins a spelling-distance tie.
record Field {key:String,kind:String,}
record Definition {need:List<Field>,may:List<Field>,}
fn field(key:String,kind:String)->Field {return Field{key:key,kind:kind};}
fn def(need:List<Field>,may:List<Field>)->Definition {return Definition{need:need,may:may};}
fn contains(xs:List<String>,v:String)->Bool {return foldl(xs,false,fn(x)=>fn(ok)=>ok||x==v);}
fn top()->List<String> {
    return ["id","name","blurb","seed","style","palette","assetPacks","assetParts","topologyMeshes","prefabArrays",
        "sceneLayers","customProperties","guidedOperations","paintings3d","paintingWaves","paintEvaporations",
        "paintThrobs","paintEffects","constructionPlane","constructionLights","tilesets","tilesetSources","tilesetDefaults",
        "hybridOwnership","environmentPreset","roles","camera","cameraRig","dataInputs","dataMarks","light","finish",
        "groups","parts","solids","surfaceDecals","brushRegion","breakables","motion","timeline","effects","tap","spare"];
}
fn common()->List<Field> {
    return [field("id","str"),field("label","str"),field("surfaceId","str"),field("surfaceState",""),
        field("bodySurface",""),field("sdfPaint",""),field("sdfSpray",""),field("sdfProtection",""),
        field("sockets","obj"),field("deliveryHelper","obj"),field("prefabs","list"),field("tags","list"),
        field("mat","mat"),field("res","pos"),field("part","str"),field("group","str"),field("carve","bool"),
        field("ghost","bool"),field("separate","bool"),field("turn","vec3"),field("transform","obj"),
        field("restAffine","obj"),field("modifiers","list"),field("bump","vec2"),field("bumpPhase","num"),field("hold","bool")];
}
fn modifierFields()->List<Field> {return [field("id","str"),field("label","str"),field("enabled","bool")];}
fn kinds()->List<String> {
    return ["ground","ball","rock","box","body-shape","lathe","torus","sweep","tube","stroke","fill","regular",
        "extrude","revolve","puff","mesh","join","fold","warp","shell","swell","rough","bubbles","pillar","arch","stairs","fence","pipe"];
}
fn modifiers()->List<String> {return ["fold","warp","shell","swell","rough","bubbles","join","mask","clip-plane","grid-brush"];}
fn joins()->List<String> {
    return ["union","cut","common","round","cutRound","commonRound","chamfer","cutChamfer","commonChamfer",
        "stairs","cutStairs","commonStairs","columns","cutColumns","pipe","engrave","groove","tongue"];
}
fn choices(kind:String)->List<String> {
    if kind=="axis" {return ["x","y","z"];}
    if kind=="up" {return ["y","z"];}
    if kind=="regular" {return ["d4","d6","d8","d12","d20"];}
    if kind=="mask" {return ["keep","cut"];}
    if kind=="grid" {return ["add","cut","carve","through-cut","raise","fill","smooth","grab","flatten","scrape","crease","pinch"];}
    return [];
}
fn operation(kind:String,modifier:Bool)->Definition {
    let base:List<Field>=if modifier {[]} else {[field("of","solid")]};
    let centre=field("centre","vec3");
    let snap=[field("snap","obj"),field("snapGroup","str")];
    if kind=="join" {
        let need=if modifier {[field("shape","solid")]} else {[field("a","solid"),field("b","solid")]};
        let may=[field("size","num"),field("steps","pos")];
        return def([field("how","join")].concat(need),if modifier {may.concat(snap).concat([field("preserveRamps","bool")])} else {may});
    }
    if kind=="mask" {return def([field("mode","mask"),field("shape","solid")],[field("cutSurface","obj")].concat(snap));}
    if kind=="clip-plane" {return def([field("at","vec3"),field("normal","vec3")],[]);}
    if kind=="grid-brush" {return def([field("mode","grid"),field("brush","")],[]);}
    if kind=="fold" {
        return def(base,[field("polar","pos"),field("mirror","axis"),field("repeat","vec3"),field("count","vec3"),
            centre,field("axis",if modifier {"axis"} else {"vec3"})]);
    }
    if kind=="warp" {
        return def(base,[field("twist","num"),field("bend","num"),field("taper",if modifier {"vec2"} else {"num"}),
            field("stretch","vec3"),centre,field("wide","pos")]);
    }
    if kind=="shell" {return def(base.concat([field("t","pos")]),[]);}
    if kind=="swell" {return def(base.concat([field("by","num")]),[]);}
    if kind=="rough" {return def(base.concat([field("by","pos")]),[field("scale","pos")]);}
    return def(base,[field("cell","pos"),field("h","pos")]);
}
fn solid(kind:String)->Definition {
    let at=field("at","vec3");
    let radius=field("r","pos");
    let round=field("round","num");
    let h=field("h","pos");
    let depth=field("depth","pos");
    let width=field("width","pos");
    let bay=field("bay","pos");
    let outline=field("outline","outline");
    if kind=="ground" {return def([],[field("rad","pos"),field("stretch","pos")]);}
    if kind=="ball"||kind=="rock" {return def([at,field("r","num|vec3")],[]);}
    if kind=="box" {return def([at,field("half","vec3")],[round]);}
    if kind=="body-shape" {return def([at,field("half","vec3")],[field("collider","obj"),field("bend","obj")]);}
    if kind=="lathe" {return def([at,h,field("r","num|vec2|profile")],[]);}
    if kind=="torus" {return def([at,field("R","pos"),radius],[]);}
    if kind=="sweep" {return def([field("brush","obj"),field("poses","list")],
        [field("step","pos"),field("blendRadius","num"),field("path","str"),field("pressureResponse","obj")]);}
    if kind=="tube" {return def([field("pts","pts"),field("r","num|vec2")],[]);}
    if kind=="stroke" {return def([field("points","list")],[field("surface","obj"),field("axis","vec3"),width,
        depth,field("taper","vec2"),field("pressure","list"),field("offset","num")]);}
    if kind=="fill" {return def([field("rings","list")],[field("surface","obj"),field("frame","obj"),depth,field("offset","num")]);}
    if kind=="regular" {return def([field("shape","regular"),at,radius],[round]);}
    if kind=="extrude" {return def([outline,at,depth],[round]);}
    if kind=="revolve" {return def([outline,at],[]);}
    if kind=="puff" {return def([outline,at,field("height","pos")],[]);}
    if kind=="mesh" {return def([field("asset","str")],[field("size","pos"),at,field("spin","num"),field("cells","pos"),
        field("thick","num"),field("up","up"),field("hues","pos")]);}
    if kind=="pillar" {return def([at,h],[radius,bay,field("flutes","num")]);}
    if kind=="arch" {return def([at],[field("span","pos"),field("height","pos"),depth,field("thick","pos"),
        field("block","pos"),field("face","vec2")]);}
    if kind=="stairs" {return def([at,field("dir","vec3"),field("rise","pos")],[width,field("riser","pos"),field("tread","pos")]);}
    if kind=="fence" {return def([field("a","vec3"),field("b","vec3")],[h,bay,field("pickets","num")]);}
    if kind=="pipe" {return def([field("pts","pts")],[radius,field("wall","pos"),field("collar","pos")]);}
    return operation(kind,false);
}
fn actions(motion:Bool)->List<String> {
    return if motion {["turn","spin","bob","squash"]} else {["lamp","reveal","dust","embers","smoke","sparks","rain","wind"]};
}
fn action(kind:String,motion:Bool)->Definition {
    let axis=field("axis","vec3");
    if motion {
        let fields=if kind=="spin" {[axis,field("speed","num")]} else {
            [axis,field("amount","num"),field("period","pos"),field("phase","num"),field("keys","list"),field("loop","pos")]};
        return def([field("part","str")],fields);
    }
    let at=field("at","vec3");
    let colors=field("colours","mat");
    if kind=="lamp" {return def([at],[field("r","pos"),field("strength","num"),field("flicker","num"),field("follow","str")]);}
    if kind=="reveal" {return def([],[field("dur","pos"),field("block","pos")]);}
    if kind=="rain" {return def([field("box","box")],[field("rate","num"),colors]);}
    if kind=="wind" {return def([field("v","vec3")],[field("swirl","num")]);}
    let may=[field("every","pos"),field("n","num"),colors];
    if kind=="dust" {return def([at],may.concat([field("spread","pos")]));}
    if kind=="sparks" {return def([at],may.concat([field("dir","vec3"),field("speed","pos")]));}
    return def([at],may);
}
