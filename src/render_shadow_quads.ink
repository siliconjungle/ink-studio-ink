module Studio.RenderShadowQuads;
import "render_shadow_volume.ink" as shadow;

// A screen-aligned pass with one invocation per shadow texel. Each
// invocation reads offsets -2, 0 and +2. Its horizontal neighbour supplies
// the smaller of -1 and +1. The vertical pair then shares row minima the
// same way. Fine derivatives recover that neighbour in uniform control
// flow. Every value and difference is an integer in the exact f32 range.
// The portable path uses shadowCombine directly.
graphics {
    fn shadowQuadDirection(cell:Vec2<i32>)->Vec2<bool> {
        // Determine the position in the quad even with an odd origin.
        let even=(cell&Vec2<i32>(1))==Vec2<i32>(0);
        let forward=even.x==(dpdxFine(f32(cell.x&1))>0.0);
        let down=even.y==(dpdyFine(f32(cell.y&1))>0.0);
        return Vec2<bool>(forward,down);
    }
    fn shadowQuadRow(left:f32,mid:f32,right:f32,positive:Bool)->f32 {
        let inner=min(mid,select(left,right,positive));
        let delta=dpdxFine(inner);
        let other=inner+select(-delta,delta,positive);
        return min(min(left,right),min(mid,other));
    }
    fn shadowQuadDepth(north:f32,middle:f32,south:f32,down:Bool)->f32 {
        let inside=min(middle,select(north,south,down));
        let delta=dpdyFine(inside);
        let other=inside+select(-delta,delta,down);
        let nearest=min(min(north,south),min(middle,other));
        return shadow.shadowFirst(u32(nearest));
    }
    fn shadowTriple(primary:Texture2D<f32>,at:Vec2<i32>,top:Vec2<i32>,mid:f32,positive:Bool)->f32 {
        let left=f32(shadow.shadowMinimum(primary,at,top,-2));
        let right=f32(shadow.shadowMinimum(primary,at,top,2));
        return shadowQuadRow(left,mid,right,positive);
    }
    fn shadowCombineQuad(primary:Texture2D<f32>,secondary:Texture2D<f32>,cell:Vec2<i32>)->Vec4<f32> {
        let top=Vec2<i32>(textureDimensions(primary))-Vec2<i32>(1);
        let first=shadow.shadowWord(primary,clamp(cell,Vec2<i32>(0),top));
        let owner=first>>24u;
        let z=shadow.shadowFirst(first);
        let directions=shadowQuadDirection(cell);
        let forward=directions.x;
        let upCell=cell+Vec2<i32>(0,-2);
        let downCell=cell+Vec2<i32>(0,2);
        let north=shadowTriple(primary,upCell,top,f32(shadow.shadowMinimum(primary,upCell,top,0)),forward);
        let middle=shadowTriple(primary,cell,top,f32(first&16777215u),forward);
        let south=shadowTriple(primary,downCell,top,f32(shadow.shadowMinimum(primary,downCell,top,0)),forward);
        var back=shadowQuadDepth(north,middle,south,directions.y);
        if owner!=0u {back=shadow.shadowFirst(shadow.shadowWord(secondary,cell));}
        return shadow.shadowChannels(shadow.shadowPack(z,back,owner,back));
    }
    fn shadowTripleWords(primary:Texture2D<u32>,at:Vec2<i32>,top:Vec2<i32>,mid:f32,positive:Bool)->f32 {
        let left=f32(shadow.shadowMinWord(primary,at,top,-2));
        let right=f32(shadow.shadowMinWord(primary,at,top,2));
        return shadowQuadRow(left,mid,right,positive);
    }
    fn shadowCombineQuadWords(primary:Texture2D<u32>,secondary:Texture2D<u32>,cell:Vec2<i32>)->u32 {
        let top=Vec2<i32>(textureDimensions(primary))-Vec2<i32>(1);
        let first=shadow.shadowRead(primary,clamp(cell,Vec2<i32>(0),top));
        let owner=first>>24u;
        let z=shadow.shadowFirst(first);
        let directions=shadowQuadDirection(cell);
        let forward=directions.x;
        let upCell=cell+Vec2<i32>(0,-2);
        let downCell=cell+Vec2<i32>(0,2);
        let north=shadowTripleWords(primary,upCell,top,f32(shadow.shadowMinWord(primary,upCell,top,0)),forward);
        let middle=shadowTripleWords(primary,cell,top,f32(first&16777215u),forward);
        let south=shadowTripleWords(primary,downCell,top,f32(shadow.shadowMinWord(primary,downCell,top,0)),forward);
        var back=shadowQuadDepth(north,middle,south,directions.y);
        if owner!=0u {back=shadow.shadowFirst(shadow.shadowRead(secondary,cell));}
        return shadow.shadowPair(z,back,owner,back);
    }
}
