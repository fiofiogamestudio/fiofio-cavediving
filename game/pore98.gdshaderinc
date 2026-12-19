// Two unresolved interfaces with diffuse exchange between grains.
// The scan's blue channel estimates escape into the hemisphere.
// For mean escape p and wall reflectance r, a ray enters with p,
// then exits on reflection k with p*r*((1-p)*r)^(k-1). Sum all
// orders BEFORE comparing with the coarser albedo already on the
// wall. This factor belongs to the matrix, never to a separate
// specular lobe, lamp shadow, open water or a resolved pit.
vec3 pore_flux98(vec3 albedo98,float aperture98,float deficit98,float cover98){
 float basePort98=clamp(aperture98,.37,1.);
 float finePort98=clamp(basePort98*(1.-deficit98),0.,1.);
 vec3 rho98=clamp(albedo98,vec3(0.),vec3(.94));
 float escapeRatio98=finePort98/basePort98;
 vec3 escapeDenom98=1.-(1.-finePort98)*rho98;
 vec3 poreGain98=escapeRatio98*escapeRatio98*(1.-(1.-basePort98)*rho98)/escapeDenom98;
 return mix(vec3(1.),poreGain98,clamp(cover98,0.,1.));
}