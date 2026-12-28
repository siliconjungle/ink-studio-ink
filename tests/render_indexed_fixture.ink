module Studio.RenderIndexedFixture;
import "std:json" as j;
import "../src/surface_look.ink" as look;

// tests/projected-effects.test.js, indexed rasters. The fixed red slot 7 is
// distinct from the cycling red slot 1 even though both contain 0xff0000.
fn item(k:String,value:j.Json)->j.Member {return j.Member{key:k,value:value};}
fn numeric(k:String,s:String)->j.Member {return item(k,j.number(s));}
fn text(k:String,s:String)->j.Member {return item(k,j.text(s));}
fn trio(a:String,b:String,c:String)->j.Json {return j.array([j.number(a),j.number(b),j.number(c)]);}
fn palette()->look.Palette {
    return look.Palette{colors:[0,0xff0000,0x00ff00,0x0000ff,0xffff00,0x00ffff,0xff00ff,0xff0000],
        roles:[item("primary",trio("1","2","3"))]};
}
fn raster(fixed:String)->j.Json {
    let row=j.array([j.number("1"),j.number("4"),j.number("7"),j.number(fixed),j.null()]);
    let size=j.array([j.number("5"),j.number("1")]);
    return j.object([numeric("width","5"),numeric("height","1"),item("slots",row),item("size",size),item("wrap",j.boolean(true))]);
}
fn primary(role:String,period:String)->j.Member {
    return item("forward",j.object([text("role",role),numeric("period",period)]));
}
fn reverse()->j.Member {
    return item("reverse",j.object([item("slots",trio("4","5","6")),numeric("period","6"),
        text("direction","reverse"),numeric("phase","0.5")]));
}
