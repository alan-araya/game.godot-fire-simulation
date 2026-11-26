// Utilitários dos materiais (porte dos nós TSL usados no original).

// smoothstep que aceita borda invertida (o nativo é indefinido se e0 >= e1)
float sstep(float e0, float e1, float x) {
	float t = clamp((x - e0) / (e1 - e0), 0.0, 1.0);
	return t * t * (3.0 - 2.0 * t);
}

// luminância de uma cor como altura (para o relevo)
float height_of(vec3 c) {
	return dot(c, vec3(0.299, 0.587, 0.114));
}

// mesmo texel que o three.js leria (lá a imagem é invertida em Y ao carregar)
vec4 tex3(sampler2D t, vec2 uv) {
	return texture(t, vec2(uv.x, 1.0 - uv.y));
}

vec4 triplanar(sampler2D t, vec3 p, vec3 n, float scale) {
	vec3 w = pow(abs(n), vec3(4.0));
	w /= (w.x + w.y + w.z);
	return tex3(t, p.yz * scale) * w.x + tex3(t, p.xz * scale) * w.y + tex3(t, p.xy * scale) * w.z;
}

// Relevo a partir de uma altura qualquer (Mikkelsen), como o bumpMap do three.js.
//   view_pos, n   posição e normal em espaço de vista
//   h0, hx, hy    a altura aqui e um pixel para a direita / para baixo. Calcule hx e hy
//                 reavaliando a função de altura em p + dFdx(p) e p + dFdy(p): usar
//                 dFdx(altura) direto dá blocos de 2×2 pixels em textura fina.
// Só no fragment().
vec3 bump_normal(vec3 view_pos, vec3 n, float h0, float hx, float hy, float scale, bool front) {
	vec2 dh = vec2(hx - h0, hy - h0) * scale;
	vec3 sx = dFdx(view_pos);
	vec3 sy = dFdy(view_pos);
	vec3 r1 = cross(sy, n);
	vec3 r2 = cross(n, sx);
	float det = dot(sx, r1) * (front ? 1.0 : -1.0);
	vec3 grad = sign(det) * (dh.x * r1 + dh.y * r2);
	return normalize(abs(det) * n - grad);
}
