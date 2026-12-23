import {installNoise} from './portfield-noise.mjs';
import {installMosaic} from './portfield-mosaic.mjs';
import {installTiles} from './portfield-tiles.mjs';
import {installConversions} from './portfield-conversions.mjs';
import {installGenerator} from './portfield-generator.mjs';
import {installSample} from './portfield-sample.mjs';
import {installAttributes} from './portfield-attributes.mjs';
import {installVector} from './portfield-vector.mjs';
import {installSurface} from './portfield-surface.mjs';
import {installShape} from './portfield-shape.mjs';
import {installFields} from './portfield-math.mjs';
import {installRaster} from './portfield-raster.mjs';
import {installDraw} from './portfield-draw.mjs';

export function install(studio){
  installFields(studio);
  installTiles(studio);
  installMosaic(studio);
  installConversions(studio);
  installGenerator(studio);
  installNoise(studio);
  installSurface(studio);
  installVector(studio);
  installAttributes(studio);
  installSample(studio);
  installShape(studio);
  installDraw(studio,installRaster(studio));
}
