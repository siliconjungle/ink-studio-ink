module Studio.EdgeAntialiasTests;
import "../src/edge_antialias.ink" as edge;
import "std:render" as gpu;

fn test_framebuffer_and_full_screen_triangle()->Bool {
    let frame=edge.create("resolved",8,"screen","smoothEdges",[],[]);
    let image=gpu.Texture{name:"resolved",scale:1,format:gpu.TextureFormat.Rgba8Unorm};
    let source=gpu.Binding{slot:8,source:"resolved",resource:gpu.Resource.FloatTexture,vertex:false,fragment:true};
    return frame.target==image && frame.present==gpu.Pass{vertex:"screen",fragment:"smoothEdges",
        topology:gpu.Topology.Triangles,blend:false,attachments:[gpu.clear("surface",0x000000ff)],
        bindings:[source],draw:gpu.direct(3,1)};
}

fn test_shared_display_bindings_stay_in_order()->Bool {
    let camera=gpu.Binding{slot:0,source:"camera",resource:gpu.Resource.Uniform,vertex:true,fragment:true};
    let paint=gpu.Binding{slot:99,source:"deeds",resource:gpu.Resource.ReadOnlyStorage,vertex:false,fragment:true};
    let plan=edge.create("shaded",33,"screenTriangle","edgeResolve",[camera],[paint]);
    let image=gpu.Binding{slot:33,source:plan.target.name,resource:gpu.Resource.FloatTexture,vertex:false,fragment:true};
    return plan.present.bindings==[camera,image,paint];
}
