module Studio.RenderSplatOrderTests;
import "../src/render_splat_order.ink" as order;

fn test_projection_bins()->Bool {
    return order.depthBin(0f64)==65536 && order.depthBin(0.001f64)==65536 &&
        order.depthBin(-0.001f64)==65535 && order.depthBin(1.25f64)==66496 &&
        order.depthBin(90f64)==131071 && order.depthBin(-99f64)==0;
}
fn test_stable_painter_order()->Bool {
    let o=order.stableOrder([65536,131071,65535,65536,0,65536,131071]);
    return length(o)==7 && o.at_or(0,8)==4 && o.at_or(1,8)==2 && o.at_or(2,8)==0 &&
        o.at_or(3,8)==3 && o.at_or(4,8)==5 && o.at_or(5,8)==1 && o.at_or(6,8)==6;
}
fn test_radix_boundaries()->Bool {
    let o=order.stableOrder([4096,63,64,4095,0,127,4096]);
    return length(o)==7 && o.at_or(0,8)==4 && o.at_or(1,8)==1 && o.at_or(2,8)==2 &&
        o.at_or(3,8)==5 && o.at_or(4,8)==3 && o.at_or(5,8)==0 && o.at_or(6,8)==6;
}
fn test_existing_order_and_invalid()->Bool {
    let o=order.stableOrder([3,3,3,8]);
    return length(o)==4 && o.at_or(1,9)==1 && o.at_or(2,9)==2 &&
        length(order.stableOrder([]))==0 && length(order.stableOrder([9,131072]))==0;
}
