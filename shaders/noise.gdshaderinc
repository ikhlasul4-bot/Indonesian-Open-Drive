// Shared noise helpers.
// tn / tfbm / tbig / thash read the baked tileable noise texture
// (tools/generate_noise_texture.py): one texture fetch instead of 4-12 hash
// evaluations per pixel, which matters a lot on mobile GPUs. Mipmaps also
// stop distant surfaces from shimmering.
global uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;

float tn(vec2 p)   { return texture(noise_tex, p * 0.03125).r; }  // ~ value noise, 1 cell per unit
float tfbm(vec2 p) { return texture(noise_tex, p * 0.0625).g; }   // ~ 3-octave fbm, 1 cell per unit
float tbig(vec2 p) { return texture(noise_tex, p * 0.125).b; }    // ~ value noise, 1 cell per unit
float thash(vec2 cell) { return texelFetch(noise_tex, ivec2(mod(cell, 256.0)), 0).a; }  // white noise per integer cell

// Arithmetic hash, still used where a texture fetch is not worth it (stars, rain).
float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}
