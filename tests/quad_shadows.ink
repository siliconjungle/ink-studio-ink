module Studio.QuadShadowCheck;
import "../src/render_shadow_volume.ink" as basic;
import "../src/render_shadow_quads.ink" as quad;
import "std:render" as r;
import "std:depth" as d;

// Odd extents exercise the final quad in both dimensions. The complete
// surface is green only when all four packed channels agree at each texel.
fn layer(name:String)->d.SizedTexture {
    return d.fixed(name,67,53,r.TextureFormat.Rgba8Unorm);
}
fn image(slot:u32,name:String)->r.Binding {
    return r.Binding{slot:slot,source:name,resource:r.Resource.FloatTexture,vertex:false,fragment:true};
}
fn draw(entry:String,targets:List<r.Attachment>,reads:List<r.Binding>)->d.Pass {
    return d.layer(r.Pass{vertex:"screen",fragment:entry,topology:r.Topology.Triangles,blend:false,
        bindings:reads,attachments:targets,draw:r.direct(3,1)},d.Depth.Disabled);
}
fn frame()->d.SizedFrame {
    return d.SizedFrame{textures:[layer("a"),layer("b"),layer("wa"),layer("wb"),layer("result")],passes:[
        draw("frontWords",[r.clear("a",0),r.clear("wa",0)],[]),
        draw("backWords",[r.clear("b",0),r.clear("wb",0)],[]),
        draw("compareDepths",[r.clear("result",0xff0000ff)],[image(0,"a"),image(1,"b"),image(3,"wa"),image(4,"wb")]),
        draw("present",[r.clear("surface",0xff0000ff)],[image(2,"result")])]};
}
graphics {
    @group(0) @binding(0) texture firstLayer:Texture2D<f32>;
    @group(0) @binding(1) texture nextLayer:Texture2D<f32>;
    @group(0) @binding(2) texture resultLayer:Texture2D<f32>;
    @group(0) @binding(3) texture firstWord:Texture2D<u32>;
    @group(0) @binding(4) texture nextWord:Texture2D<u32>;
    record Layers {
        @location(0) channels:Vec4<f32>,
        @location(1) word:u32,
    }
    @vertex @builtin(position)
    fn screen(@builtin(vertex_index) i:u32)->Vec4<f32> {
        let xy=Vec2<f32>(f32((i<<1u)&2u),f32(i&2u));
        return Vec4<f32>(2.0*xy-Vec2<f32>(1.0),0.0,1.0);
    }
    fn pattern(p:Vec4<f32>)->u32 {
        let seed=u32(p.x)+67u*u32(p.y);
        return (seed*747796405u+2891336453u)^(seed*7477u);
    }
    @fragment
    fn frontWords(@builtin(position) p:Vec4<f32>)->Layers {
        let word=pattern(p);
        let occupied=word%13u==0u || p.x<1.0 || p.y>=52.0;
        let depth=select(16777215u,word|16777216u,occupied);
        return Layers(basic.shadowChannels(depth),depth);
    }
    @fragment
    fn backWords(@builtin(position) p:Vec4<f32>)->Layers {
        return Layers(basic.shadowChannels(~pattern(p)),~pattern(p));
    }
    @fragment @location(0)
    fn compareDepths(@builtin(position) p:Vec4<f32>)->Vec4<f32> {
        let cell=Vec2<i32>(floor(p.xy));
        let fast=quad.shadowCombineQuad(firstLayer,nextLayer,cell);
        let word=quad.shadowCombineQuadWords(firstWord,nextWord,cell);
        let expect=basic.shadowCombine(firstLayer,nextLayer,cell);
        return select(Vec4<f32>(1.0,0.0,0.0,1.0),Vec4<f32>(0.0,1.0,0.0,1.0),all(fast==expect) && basic.shadowPairBytes(word)==pack4x8unorm(expect));
    }
    @fragment @location(0)
    fn present(@builtin(position) p:Vec4<f32>)->Vec4<f32> {
        return textureLoad(resultLayer,Vec2<i32>(p.xy)%Vec2<i32>(67,53),0);
    }
}
