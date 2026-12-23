import {installFields} from './portfield-math.mjs';
import {installRaster} from './portfield-raster.mjs';
import {installDraw} from './portfield-draw.mjs';

export function install(studio){
  installFields(studio);
  installDraw(studio,installRaster(studio));
}
