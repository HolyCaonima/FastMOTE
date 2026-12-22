// A pinned family of eight siblings tiles one periodic field. Keep
// the same signed page address through the tail (one texel per child
// at mip 6). The sampler wraps every axis across the outer seam.
const NOISE_EXTENT = vec3u(128u,128u,128u);
const NOISE_LEVELS = 7u;
