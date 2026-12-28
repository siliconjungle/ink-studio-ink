module Studio.RenderSplatFixture;
import "std:json" as j;
import "../src/render_splat_settings.ink" as s;

fn item(k:String,value:j.Json)->j.Member {return j.Member{key:k,value:value};}
fn number(k:String,n:String)->j.Member {return item(k,j.number(n));}
fn label(k:String,v:String)->j.Member {return item(k,j.text(v));}
fn xyz(x:String,y:String,z:String)->j.Json {return j.array([j.number(x),j.number(y),j.number(z)]);}
fn point(x:String)->j.Json {return xyz(x,"0","0");}
fn raw(fields:List<j.Json>)->j.Json {return j.object([item("fields",j.array(fields))]);}
fn preset(name:String)->j.Json {return j.object([label("id",name),label("preset",name)]);}
fn plan(name:String)->Result<s.Plan,String> {return s.compile(raw([preset(name)]));}
fn life(rate:String,duration:String)->List<j.Member> {
    return [number("rate",rate),item("lifetime",j.array([j.number(duration),j.number(duration)]))];
}
fn noFade(rate:String)->List<j.Member> {
    return life(rate,"1").concat([number("fadeIn","0"),number("fadeOut","0")]);
}
fn testAsset(shape:List<j.Member>,clock:List<j.Member>,motion:List<j.Member>)->j.Json {
    let style=j.object([number("color","16719872"),number("size","0.2"),number("opacity","0.8"),item("emissive",j.boolean(true))]);
    return j.object([label("id","test"),item("shape",j.object(shape)),item("life",j.object(clock)),
        item("style",style),item("motion",j.object(motion))]);
}
fn box()->List<j.Member> {return [label("type","box"),item("size",point("0"))];}
fn timed()->j.Json {
    let clock=life("4","1").concat([number("start","2"),number("end","2.5")]);
    return testAsset(box(),clock,[]);
}
fn path()->j.Json {
    let points=j.array([point("0"),point("6")]);
    let shape=[label("type","path"),item("points",points),number("duration","3"),number("height","0"),number("depth","0")];
    let wind=[number("wind","0.5"),item("velocity",xyz("0","1","0"))];
    return testAsset(shape,noFade("2"),wind);
}
fn ribbon(depth:String)->j.Json {
    let points=j.array([point("-1"),point("1")]);
    let shape=[label("type","ribbon"),item("points",points),number("height","2"),number("depth",depth)];
    return testAsset(shape,life("25","1"),[]);
}
