/**
 * Optima image helpers (OptimaAssets static resource). No Experience-site imports,
 * so internal record pages can use them as well as the portal.
 */
import OPTIMA_ASSETS from '@salesforce/resourceUrl/OptimaAssets';
export const LOGO = `${OPTIMA_ASSETS}/img/optima-sac.png`;

/**
 * Which photo set the portal shows. Both live in the OptimaAssets static resource:
 *   'stock'    - royalty-free Unsplash photos in img/stock/ (credits in img/stock/CREDITS.txt)
 *   'official' - the original photos from optima.com.sv in img/
 * Switching back to Optima's own photos is just setting this to 'official' and redeploying.
 * The logo and the SSF/IGD badges are always the official ones.
 */
export const IMAGE_SET = 'stock';

const STOCK_IMAGES = {
    'img/c_negocios_trabajo.jpg': 'img/stock/working-capital.jpg',
    'img/c_negocios_activos.jpg': 'img/stock/asset-acquisition.jpg',
    'img/c_negocios_temporada.jpg': 'img/stock/seasonal.jpg',
    'img/c_personales_vivienda.jpg': 'img/stock/home-improvement.jpg',
    'img/cuenta-electronica.png': 'img/stock/savings.jpg',
    'img/f_cre_persona.jpg': 'img/stock/resume.jpg',
    'img/f_cre_negocios.jpg': 'img/stock/working-capital.jpg',
    'img/f_cre_empresa.jpg': 'img/stock/asset-acquisition.jpg'
};
const STOCK_HERO = 'img/stock/hero-shop-owner.jpg';
const DEFAULT_HERO = 'img/c_negocios_trabajo.jpg';

export function asset(path) {
    if (!path) {
        return '';
    }
    let clean = path.replace(/^\/+/, '');
    if (IMAGE_SET === 'stock' && STOCK_IMAGES[clean]) {
        clean = STOCK_IMAGES[clean];
    }
    return `${OPTIMA_ASSETS}/${clean}`;
}

/** Home hero gets its own stock photo so it doesn't repeat the working-capital product card. */
export function heroAsset(path) {
    const clean = (path || DEFAULT_HERO).replace(/^\/+/, '');
    if (IMAGE_SET === 'stock' && clean === DEFAULT_HERO) {
        return `${OPTIMA_ASSETS}/${STOCK_HERO}`;
    }
    return asset(clean);
}
