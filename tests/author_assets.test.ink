module Studio.AuthorAssets;
import "../src/portauthor_assets.ink" as a;
import "../src/portauthor_document.ink" as d;
import "std:json" as j;

// Use the pinned Node loader from author_references.test.ink.
// const texture={images:[{width:1,height:1,rgb:'/wAA',alpha:'/w=='}],uv:[0,0,1,0,0,1],maps:[{image:0,wrap:['repeat','mirror'],filter:'nearest',factor:[1,1,1]}],faces:[0]};
// const mesh={type:'triangle-mesh',positions:[0,0,0,1,0,0,0,1,0],triangles:[0,1,2],colors:[[1,0,0]],faceColors:[0],texture};
// A.assetMeshes.validate(mesh) returns a frozen copy. A.assetTextures.validate(texture,3,1) throws on invalid layers.
fn zero()->j.Json {return j.number("0");}
fn one()->j.Json {return j.number("1");}
fn field(key:String,v:j.Json)->j.Json {return j.object([d.member(key,v)]);}
fn patch(row:j.Json,key:String,v:j.Json)->j.Json {return d.overlay(row,[d.member(key,v)]);}
fn image(rgb:String)->j.Json {
    return j.object([d.member("width",one()),d.member("height",one()),d.member("rgb",j.text(rgb)),d.member("alpha",j.text("/w=="))]);
}
fn texture()->j.Json {
    let map=j.object([d.member("image",zero()),d.member("wrap",j.array([j.text("repeat"),j.text("mirror")])),
        d.member("filter",j.text("nearest")),d.member("factor",j.array([one(),one(),one()]))]);
    return j.object([d.member("images",j.array([image("/wAA")])),d.member("uv",j.array([zero(),zero(),one(),zero(),zero(),one()])),
        d.member("maps",j.array([map])),d.member("faces",j.array([zero()]))]);
}
fn mesh()->j.Json {
    return j.object([d.member("type",j.text("triangle-mesh")),d.member("positions",j.array([zero(),zero(),zero(),one(),zero(),zero(),zero(),one(),zero()])),
        d.member("triangles",j.array([zero(),one(),j.number("2")])),d.member("colors",j.array([j.array([one(),zero(),zero()])])),
        d.member("faceColors",j.array([zero()])),d.member("texture",texture())]);
}
fn test_mesh()->Bool {
    let value=mesh();
    let socket=j.object([d.member("p",j.array([zero(),zero(),zero()])),d.member("dir",j.array([zero(),j.number("2"),zero()]))]);
    let degenerate=patch(value,"triangles",j.array([one(),one(),one()]));
    let broken=patch(value,"texture",patch(texture(),"faces",j.array([one()])));
    return a.validateMesh(value).snapshot==value && a.validateMesh(degenerate).error=="Mesh surface area is outside the asset budget" &&
        a.validateMesh(patch(value,"sockets",field("tip",socket))).error=="Invalid mesh socket" &&
        a.validateMesh(broken).error=="Invalid asset color texture";
}
fn test_texture()->Bool {
    let t=texture();
    let normal=patch(t,"tangents",j.text("AAAAAAAAAAAAAAAA"));
    return a.validateTexture(t,3,1)=="" && a.validateTexture(patch(t,"images",j.array([image("/wA=")])),3,1)=="Invalid asset texture image" &&
        a.validateTexture(patch(t,"layers",field("normal",normal)),3,1)=="Invalid asset normal texture" &&
        a.validateTexture(patch(t,"faces",j.array([one()])),3,1)=="Invalid asset color texture";
}
fn test_embedded_image()->Bool {
    let uri=field("uri",j.text("data:image/png;base64,/wAA"));
    let jpeg=j.object([d.member("mimeType",j.text("image/jpeg")),d.member("bufferView",zero())]);
    let view=j.object([d.member("buffer",zero()),d.member("byteOffset",one()),d.member("byteLength",j.number("2"))]);
    let doc=j.object([d.member("images",j.array([uri,jpeg])),d.member("bufferViews",j.array([view]))]);
    let png=a.embeddedImage(doc,[],0);
    let jpg=a.embeddedImage(doc,[42,3,7,64],1);
    return png.mime=="image/png" && png.pixels==[255,0,0] && jpg.mime=="image/jpeg" && jpg.pixels==[3,7] &&
        a.embeddedImage(doc,[42,3],1).error=="GLB base color needs an embedded PNG or JPEG image";
}
