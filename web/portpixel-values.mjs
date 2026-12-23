// Studio graph ports validate storage separately from effect-specific bounds.
export {validRaster} from './portfield-raster.mjs';
export const record=v=>v!==null&&typeof v==='object'&&!Array.isArray(v);
const list=v=>Array.isArray(v)||ArrayBuffer.isView(v)&&typeof v.length==='number';
export const swatch=v=>Array.isArray(v)&&(v.length===3||v.length===4)&&
  Array.from(v).every(x=>Number.isFinite(x)&&x>=0&&x<=255);
export function validPalette(value){
  const colors=list(value)?value:value?.palette;
  if(!list(colors)||colors.length<1||colors.length>256)return false;
  for(const color of colors){
    if(typeof color==='string'&&/^#[\da-f]{6}$/i.test(color))continue;
    if(Number.isSafeInteger(color)&&color>=0&&color<=0xffffff)continue;
    if(!Array.isArray(color)||color.length!==3||!Array.from(color).every(x=>Number.isFinite(x)&&x>=0&&x<=1))return false;
  }
  return true;
}
