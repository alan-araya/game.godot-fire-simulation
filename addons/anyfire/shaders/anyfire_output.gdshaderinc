// Fire is computed in linear light. The Compatibility renderer expects sRGB in ALBEDO and
// converts it by itself (OUTPUT_IS_SRGB), so what is written there has to go the other way first.
vec3 to_srgb(vec3 c) {
	return max(1.055 * pow(max(c, vec3(0.0)), vec3(1.0 / 2.4)) - 0.055, vec3(0.0));
}

vec3 to_linear(vec3 c) {
	return c * (c * (c * 0.305306011 + 0.682171111) + 0.012522878);
}
