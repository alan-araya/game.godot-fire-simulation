// Brasas: partículas na GPU carregadas pelo próprio campo de velocidade da
// simulação (arrasto + turbulência + gravidade), então seguem os redemoinhos do
// fogo de verdade. Nascem no impacto, dentro do jato e no corpo incandescente (ou em
// chamas), e batem no corpo: quicam forte no escudo de ferro, morrem na madeira.
//
// O sistema emite tudo de uma vez e nunca reinicia: a vida de cada brasa é
// controlada aqui (CUSTOM.x vida restante · CUSTOM.y vida total · CUSTOM.z tamanho).
shader_type particles;
render_mode disable_velocity, disable_force, keep_data;

uniform sampler3D vel_tex : filter_linear, repeat_disable;     // velocidade da simulação (m/s)
uniform sampler3D noise_tex : filter_linear, repeat_enable;
uniform vec3 box_min = vec3(-6.0, 0.0, -4.0);
uniform vec3 box_size = vec3(16.0, 8.0, 8.0);

// tempo simulado neste frame (0 quando a simulação não deu passo)
uniform float sim_dt = 0.0;
uniform uint frame_seed = 0u;
uniform float fire = 0.0;
uniform float impact = 0.0;
uniform float glow = 0.0;
uniform vec3 mouth = vec3(-4.7, 3.15, 0.0);
uniform vec3 jet_dir = vec3(1.0, 0.0, 0.0);
uniform vec3 rock_center = vec3(2.4, 1.2, 0.0);
uniform float rock_radius = 1.35;
// metade do tamanho do corpo (as brasas da superfície quente nascem em volta dele)
uniform vec3 body_extent = vec3(1.35, 1.2, 1.35);
// colisão com o corpo: volume de distância da simulação (r = distância com sinal, m)
uniform sampler3D body_tex : filter_linear, repeat_disable;
uniform bool body_active = false;
uniform vec3 body_min = vec3(0.0);
uniform vec3 body_size = vec3(1.0);
uniform float body_margin = 0.0;
uniform float ember_bounce = 0.25;
uniform float ember_friction = 0.5;
uniform float jet_speed = 34.0;
// Volume dos emissores: 1.05 = regiões de nascimento 5% maiores e 5% mais brasas
// por segundo (a quantidade de partículas sobe junto, em embers.gd).
uniform float emitter_volume = 1.05;

uint pcg(uint v) {
	uint state = v * 747796405u + 2891336453u;
	uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
	return (word >> 22u) ^ word;
}

float rnd(uint index, uint k) {
	return float(pcg(index + k + frame_seed)) / 4294967295.0;
}

vec3 rnd_dir(uint index, uint k) {
	return (vec3(rnd(index, k), rnd(index, k + 1u), rnd(index, k + 2u)) - 0.5) * 2.0;
}

void start() {
	// todas começam mortas, fora de cena; o process() decide quando renascem
	TRANSFORM = mat4(1.0);
	TRANSFORM[3].xyz = vec3(0.0, -100.0, 0.0);
	VELOCITY = vec3(0.0);
	float size_rnd = float(pcg(INDEX + 7u)) / 4294967295.0;
	CUSTOM = vec4(0.0, 1.0, size_rnd, 0.0);
	COLOR = vec4(1.0);
}

void process() {
	float dt = sim_dt;
	vec3 pos = TRANSFORM[3].xyz;
	vec3 vel = VELOCITY;
	float life = CUSTOM.x - dt;
	float total = CUSTOM.y;

	if (life <= 0.0) {
		// morta: renasce no impacto, no jato ou na pedra incandescente
		float w_impact = impact * 0.55;
		float w_jet = fire * 0.3;
		float w_glow = glow * 0.12;
		float chance = (w_impact + w_jet + w_glow) * dt * 1.1 * emitter_volume;

		if (rnd(INDEX, 12u) < chance) {
			float sel = rnd(INDEX, 11u) * (w_impact + w_jet + w_glow);
			if (sel < w_impact) {
				// faíscas arrancadas da pedra no ponto de impacto
				vec3 d = normalize(rnd_dir(INDEX, 20u) - jet_dir * 1.2);
				pos = rock_center + d * (rock_radius * 0.95 * emitter_volume);
				vel = d * (rnd(INDEX, 24u) * 9.0 + 2.0) + vec3(0.0, rnd(INDEX, 25u) * 5.0, 0.0) + jet_dir * 4.0;
				total = rnd(INDEX, 26u) * 1.6 + 0.5;
			} else if (sel < w_impact + w_jet) {
				// fagulhas dentro do jato
				float along = rnd(INDEX, 30u) * 5.0;
				pos = mouth + jet_dir * along + rnd_dir(INDEX, 31u) * ((along * 0.12 + 0.15) * emitter_volume);
				vel = jet_dir * (jet_speed * (rnd(INDEX, 34u) * 0.5 + 0.35)) + rnd_dir(INDEX, 35u) * 3.0;
				total = rnd(INDEX, 38u) * 0.9 + 0.35;
			} else {
				// brasas subindo do corpo quente / em chamas / da lava
				vec3 d = normalize(rnd_dir(INDEX, 40u));
				pos = rock_center + d * body_extent * (0.85 * emitter_volume) * vec3(1.0, 0.8, 1.0);
				vel = vec3(d.x, rnd(INDEX, 43u) * 2.0 + 0.6, d.z);
				total = rnd(INDEX, 44u) * 2.4 + 1.0;
			}
			life = total;
		} else {
			pos = vec3(0.0, -100.0, 0.0);
			life = 0.0;
		}
	} else {
		// viva: arrastada pelo gás da simulação
		vec3 uvw = (pos - box_min) / box_size;
		float inside = (all(greaterThan(uvw, vec3(0.0))) && all(lessThan(uvw, vec3(1.0)))) ? 1.0 : 0.0;
		vec3 gas = textureLod(vel_tex, clamp(uvw, vec3(0.0), vec3(1.0)), 0.0).xyz * inside;

		vec3 flutter = (textureLod(noise_tex, pos * 0.7 + rnd(INDEX, 50u), 0.0).xyz - 0.5) * 9.0;
		vel += (gas - vel) * min(1.0, dt * 3.2);
		vel += (flutter + vec3(0.0, -2.6, 0.0)) * dt;
		pos += vel * dt;

		// bate no corpo: sai pela normal (gradiente do volume) e quica conforme o material
		vec3 buvw = (pos - body_min) / body_size;
		if (body_active && all(greaterThan(buvw, vec3(0.0))) && all(lessThan(buvw, vec3(1.0)))) {
			float sd = textureLod(body_tex, buvw, 0.0).r - body_margin * 0.5;
			if (sd < 0.03) {
				vec3 e = 1.0 / vec3(64.0);
				vec3 g = vec3(
					textureLod(body_tex, buvw + vec3(e.x, 0.0, 0.0), 0.0).r - textureLod(body_tex, buvw - vec3(e.x, 0.0, 0.0), 0.0).r,
					textureLod(body_tex, buvw + vec3(0.0, e.y, 0.0), 0.0).r - textureLod(body_tex, buvw - vec3(0.0, e.y, 0.0), 0.0).r,
					textureLod(body_tex, buvw + vec3(0.0, 0.0, e.z), 0.0).r - textureLod(body_tex, buvw - vec3(0.0, 0.0, e.z), 0.0).r);
				vec3 n = length(g) > 1e-6 ? normalize(g) : normalize(pos - rock_center);
				pos += n * (0.03 - sd);
				float vn = dot(vel, n);
				if (vn < 0.0) {
					vec3 vt = vel - n * vn;
					vel = vt * (1.0 - ember_friction) - n * vn * ember_bounce;
				}
			}
		}

		// quica no chão e perde energia
		if (pos.y < 0.03) {
			pos.y = 0.03;
			vel = vec3(vel.x * 0.5, abs(vel.y) * 0.3, vel.z * 0.5);
		}
	}

	TRANSFORM[3].xyz = pos;
	VELOCITY = vel;
	CUSTOM.x = life;
	CUSTOM.y = total;
}
