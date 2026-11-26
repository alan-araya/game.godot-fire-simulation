class_name Blackbody
extends RefCounted
## LUT de corpo negro.
## Cor: lei de Planck integrada com as curvas CIE 1931 (ajuste analítico de
## Wyman et al. 2013), convertida para sRGB linear.
## Intensidade: curva comprimida (a real cresce ~T^4 no total e muito mais no
## visível, o que não cabe em HDR de tempo real).


static func _g(x: float, mu: float, s1: float, s2: float) -> float:
	var t := (x - mu) / (s1 if x < mu else s2)
	return exp(-0.5 * t * t)


static func _cie_xyz(lambda: float) -> Vector3:
	return Vector3(
		1.056 * _g(lambda, 599.8, 37.9, 31.0) + 0.362 * _g(lambda, 442.0, 16.0, 26.7) - 0.065 * _g(lambda, 501.1, 20.4, 26.2),
		0.821 * _g(lambda, 568.8, 46.9, 40.5) + 0.286 * _g(lambda, 530.9, 16.3, 31.1),
		1.217 * _g(lambda, 437.0, 11.8, 36.0) + 0.681 * _g(lambda, 459.0, 26.0, 13.8))


## Cor de um corpo negro a `kelvin`, normalizada pelo maior canal.
static func rgb(kelvin: float) -> Vector3:
	var xyz := Vector3.ZERO
	var c2 := 1.4388e7  # nm*K
	var l := 380.0
	while l <= 780.0:
		var planck := 1.0 / (pow(l, 5.0) * (exp(c2 / (l * kelvin)) - 1.0))
		xyz += _cie_xyz(l) * planck
		l += 5.0
	var r := maxf(3.2406 * xyz.x - 1.5372 * xyz.y - 0.4986 * xyz.z, 0.0)
	var g := maxf(-0.9689 * xyz.x + 1.8758 * xyz.y + 0.0415 * xyz.z, 0.0)
	var b := maxf(0.0557 * xyz.x - 0.2040 * xyz.y + 1.0570 * xyz.z, 0.0)
	var m := maxf(maxf(r, g), maxf(b, 1e-30))
	return Vector3(r, g, b) / m


## temperatura normalizada -> kelvin: 1 = 1900 K (chama de fuligem), 2 = 3000 K
static func to_kelvin(t: float) -> float:
	return 800.0 + t * 1100.0


static func fire_color(t: float) -> Vector3:
	var c := rgb(to_kelvin(t))
	# brilho: nada abaixo do "ponto de Draper" (~0.15), depois sobe rápido
	var on := smoothstep(0.1, 0.4, t)
	var intensity := on * pow(t, 2.2) * (1.0 + 0.9 * t * t)
	# brasa: vermelho mais profundo e saturado nas bordas frias
	var sat := smoothstep(0.2, 0.9, t)
	return Vector3(c.x, c.y * (0.72 + 0.28 * sat), c.z * (0.5 + 0.5 * sat)) * intensity


## Textura size×1 em meio-float linear cobrindo 0..FireConfig.LUT_TMAX.
static func create_lut(size: int = 256) -> ImageTexture:
	var image := Image.create_empty(size, 1, false, Image.FORMAT_RGBAH)
	for i in size:
		var c := fire_color(float(i) / float(size - 1) * FireConfig.LUT_TMAX)
		image.set_pixel(i, 0, Color(c.x, c.y, c.z, 1.0))
	return ImageTexture.create_from_image(image)
