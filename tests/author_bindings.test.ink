module Studio.AuthorBindings;
import "../src/portauthor_bindings.ink" as b;
import "../src/portauthor_document.ink" as d;
import "std:json" as j;

// Pinned probe from author_references.test.ink.
// const T=A.assetTextures,part={material:0,attributes:{TEXCOORD_1:2,COLOR_0:0}},info={index:0,extensions:{KHR_texture_transform:{texCoord:1,scale:[2,3],offset:[.5,0],rotation:.25}}};
// const gltf={materials:[{pbrMetallicRoughness:{baseColorTexture:info,baseColorFactor:[1,0,.5,.75]},alphaMode:"MASK"}],textures:[{source:0,sampler:0}],images:[{}],samplers:[{wrapS:33071,wrapT:33648,magFilter:9728}],accessors:[{componentType:5121,normalized:true},{},{componentType:5126}]};
// console.log(T.baseColor(gltf,part)); T.checkPrimitive(gltf,part,3,(idx,[width])=>idx===2&&width===2?3:0);
// for(const run of [()=>T.checkPrimitive(gltf,part,4,()=>3),()=>T.baseColor({...gltf,samplers:[{wrapS:1234}]},part)])try{run()}catch(e){console.log(e.message)}
fn num(token:String)->j.Json {return j.number(token);}
fn field(name:String,v:j.Json)->j.Json {return j.object([d.member(name,v)]);}
fn part()->j.Json {
    let attrs=j.object([d.member("TEXCOORD_1",num("2")),d.member("COLOR_0",num("0"))]);
    return j.object([d.member("material",num("0")),d.member("attributes",attrs)]);
}
fn material()->j.Json {
    let uv=j.object([d.member("texCoord",num("1")),d.member("scale",j.array([num("2"),num("3")])),
        d.member("offset",j.array([num("0.5"),num("0")])),d.member("rotation",num("0.25"))]);
    let info=j.object([d.member("index",num("0")),d.member("extensions",field("KHR_texture_transform",uv))]);
    let pbr=j.object([d.member("baseColorTexture",info),d.member("baseColorFactor",j.array([num("1"),num("0"),num("0.5"),num("0.75")]))]);
    return j.object([d.member("alphaMode",j.text("MASK")),d.member("pbrMetallicRoughness",pbr)]);
}
fn doc()->j.Json {
    let texture=j.object([d.member("source",num("0")),d.member("sampler",num("0"))]);
    let sampler=j.object([d.member("wrapS",num("33071")),d.member("wrapT",num("33648")),d.member("magFilter",num("9728"))]);
    let color=j.object([d.member("componentType",num("5121")),d.member("normalized",j.boolean(true))]);
    let accessors=j.array([color,j.object([]),field("componentType",num("5126"))]);
    return j.object([d.member("materials",j.array([material()])),d.member("textures",j.array([texture])),d.member("images",j.array([j.object([])])),
        d.member("samplers",j.array([sampler])),d.member("accessors",accessors)]);
}
fn test_base_color()->Bool {
    let spec=b.baseColor(doc(),part());
    let bad=d.overlay(doc(),[d.member("samplers",j.array([field("wrapS",num("1234"))]))]);
    return spec.error=="" && spec.index==num("2") && spec.source.fold(fn(n)=>n==0,fn(unit)=>false) &&
        spec.scale==[2f64,3f64] && spec.offset==[0.5f64,0f64] && spec.rotation==0.25f64 &&
        spec.factor==[1f64,0f64,0.5f64] && spec.opacity==0.75f64 && spec.alphaMode=="MASK" && spec.alphaCutoff==0.5f64 &&
        spec.wrap==["clamp","mirror"] && spec.filter=="nearest" && b.baseColor(bad,part()).error=="Unsupported GLB texture sampler";
}
fn test_primitive()->Bool {
    return b.checkPrimitive(doc(),part(),3,[b.Access{index:2,width:2,count:3}])=="";
}
fn test_wrong_count()->Bool {
    return b.checkPrimitive(doc(),part(),4,[b.Access{index:2,width:2,count:3}])=="Textured GLB primitives need valid texture coordinates";
}
