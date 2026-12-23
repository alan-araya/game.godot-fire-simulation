@tool
class_name AnyFireProfile
extends Resource
## What kind of fire this is: size, emitter, combustion, motion, look, light and sparks.
##
## Ready-made ones live in addons/anyfire/profiles/ (torch, campfire, fireball, explosion...).
## To make your own, duplicate a .tres and tweak it: changes show up live, in the editor too.
## Units are metres and seconds. Temperature 1 is the yellow-orange of a soot flame (~1900 K),
## 0.15 is where it stops glowing, 2 is white.

## JET: a stream of burning fuel thrown along the node's -Z (flamethrower). PORTS: a ring of small
## holes (gas burner). BLAST: a ball that swells up to its size during `duration` and is let go
## (explosions).
enum Shape { NONE, ELLIPSOID, BOX, CYLINDER, RING, JET, PORTS, BLAST }
enum Palette { BLACKBODY, TINTED, GRADIENT }

const LUT_SIZE := 256
const T_MAX := 2.2

@export_group("Volume")
## Size of the simulated box (m). Leave room above the flame for the smoke.
@export var volume_size := Vector3(1.0, 2.0, 1.0):
	set(v):
		volume_size = v.max(Vector3.ONE * 0.01)
		emit_changed()
## Cells along the longest side at High quality. The cost grows with the cube of it.
@export_range(24, 256, 8) var detail := 96:
	set(v):
		detail = v
		emit_changed()
## Where the node sits inside the box (0..1 on each axis).
@export var volume_anchor := Vector3(0.5, 0.12, 0.5):
	set(v):
		volume_anchor = v
		emit_changed()
## The box turns with the node (jets, flamethrowers, engines). Off: it stays upright.
@export var turns_with_node := false:
	set(v):
		turns_with_node = v
		emit_changed()
## Share of the box there is at the start. Below 1 it opens up to its full size while the gas
## spreads, always with the same cells: an explosion is born with fine detail and its smoke still
## has room to climb. 1: a box that never changes.
@export_range(0.1, 1.0, 0.01) var start_size := 1.0
## Seconds before the box starts to open.
@export_range(0.0, 20.0, 0.01) var growth_delay := 0.3
## Seconds it takes to open.
@export_range(0.1, 60.0, 0.05) var growth_time := 3.0

@export_group("Emitter")
## Where the burning gas comes out.
@export var shape: Shape = Shape.ELLIPSOID
## Radii (ellipsoid), half extents (box), radius + half height (cylinder), radius + tube (ring),
## radius at the nozzle (jet), radius of the ring + radius of a hole (ports), radii of the ball once
## it is full (blast).
@export var emitter_size := Vector3(0.1, 0.05, 0.1)
## Fuel in the gas that comes out: more fuel, taller flame.
@export_range(0.0, 2.0, 0.01) var fuel := 0.8
## Temperature of the gas that comes out.
@export_range(0.0, 2.2, 0.01) var temperature := 0.8
## Smoke already present in the gas that comes out.
@export_range(0.0, 4.0, 0.01) var soot := 0.0
## Velocity of the gas that comes out, in the axes of the node (m/s).
@export var velocity := Vector3(0.0, 0.6, 0.0)
## Extra velocity away from the centre of the emitter (fireballs). A BLAST has its own.
@export_range(-20.0, 80.0, 0.1) var radial_velocity := 0.0
## How firmly the emitter imposes its velocity on the gas.
@export_range(0.0, 1.0, 0.01) var push := 0.3
## How much of the node's own velocity the gas keeps. 0: the flame is left behind.
@export_range(0.0, 1.0, 0.01) var inherit_velocity := 0.15
## Irregularity of the source: 0 is a clean burner, 1 a messy pile of wood.
@export_range(0.0, 2.0, 0.01) var noise_amount := 0.6
## Size of those irregularities (m). BLAST: the biggest lumps; smaller ones ride on them.
@export_range(0.005, 5.0, 0.005) var noise_scale := 0.08
## How fast they change.
@export_range(0.0, 20.0, 0.05) var noise_speed := 0.5
## Width of the soft edge (m).
@export_range(0.002, 2.0, 0.002) var softness := 0.04
## JET: how far the stream reaches (m).
@export_range(0.0, 60.0, 0.1) var jet_length := 6.0
## JET: how much the stream opens (metres per metre).
@export_range(0.0, 1.0, 0.005) var jet_opening := 0.05
## JET: how fast the stream falls (m/s²).
@export_range(0.0, 20.0, 0.1) var jet_fall := 9.8
## PORTS: number of holes.
@export_range(3, 96) var ports := 24
## Seconds of emission. 0 burns until told to stop.
@export_range(0.0, 60.0, 0.01) var duration := 0.0
## Seconds to reach full strength.
@export_range(0.0, 10.0, 0.01) var attack := 0.4
## Seconds to die out.
@export_range(0.0, 10.0, 0.01) var release := 0.3

@export_group("Combustion")
## Fuel burnt per second: low values give long flames.
@export_range(0.1, 40.0, 0.05) var burn_rate := 3.0
## Heat released by the fuel.
@export_range(0.0, 6.0, 0.05) var heat := 1.0
## Heat lost per second.
@export_range(0.0, 20.0, 0.05) var cooling := 1.6
## Extra loss of the hottest gas (T⁴): keeps the core from saturating.
@export_range(0.0, 4.0, 0.01) var radiation := 0.4
## Heat the core of a thick, sooty fire keeps (3D only): a dark crust with glowing cracks.
@export_range(0.0, 1.0, 0.01) var core_heat := 0.0
## Smoke made by the gas that cools down (the flame tips).
@export_range(0.0, 8.0, 0.01) var smoke_yield := 0.5
## Smoke made by the combustion itself (dirty fuels: oil, rubber).
@export_range(0.0, 8.0, 0.01) var dirty_smoke := 0.0
## Smoke that thins out per second.
@export_range(0.0, 8.0, 0.01) var smoke_fade := 0.4

@export_group("Motion")
## How hard the heat pulls the gas up (m/s²).
@export_range(0.0, 60.0, 0.1) var buoyancy := 10.0
## Weight of the smoke (m/s²): above 0 it sinks, below 0 it rises.
@export_range(-4.0, 8.0, 0.01) var smoke_weight := 0.1
## Random stirring of the hot gas (m/s²).
@export_range(0.0, 200.0, 0.1) var turbulence := 6.0
## Size of the eddies (m).
@export_range(0.01, 10.0, 0.01) var eddy_size := 0.25
## How fast the eddies change.
@export_range(0.0, 10.0, 0.01) var eddy_speed := 1.0
## Keeps the curls rolling (vorticity confinement).
@export_range(0.0, 40.0, 0.1) var vorticity := 6.0
## Slow sideways push that climbs the flame and bends it into S-shaped tongues (m/s²).
@export_range(0.0, 60.0, 0.1) var sway := 4.0
## How fast that push climbs.
@export_range(0.0, 10.0, 0.01) var sway_speed := 1.0
## Eddies smaller than the velocity grid: thin, torn sheets.
@export_range(0.0, 6.0, 0.01) var fine_swirl := 1.0
## How quickly the gas takes on the speed of the air around it (1/s).
@export_range(0.0, 10.0, 0.01) var drag := 0.4
## Gas expands while it burns.
@export_range(0.0, 10.0, 0.01) var expansion := 0.6
## How much of the wind it feels.
@export_range(0.0, 2.0, 0.01) var wind_influence := 1.0
## Thickness of the fade at the open faces of the box (fraction of the box).
@export_range(0.01, 0.4, 0.005) var border := 0.08

@export_group("Look")
## BLACKBODY: the real colours of glowing soot. TINTED: a single hue. GRADIENT: your own ramp.
@export var palette: Palette = Palette.BLACKBODY:
	set(v):
		palette = v
		_lut = null
		emit_changed()
## TINTED: hue of the flame (magic fire, copper green, gas blue).
@export var tint := Color(1.0, 0.45, 0.1):
	set(v):
		tint = v
		_lut = null
		emit_changed()
## GRADIENT: colour from cold (left) to the hottest gas (right).
@export var gradient: Gradient:
	set(v):
		gradient = v
		_lut = null
		emit_changed()
## Brightness of the flame (HDR).
@export_range(0.0, 20.0, 0.05) var brightness := 2.2
## Light of the reaction itself, on top of the hot soot: the blue of a gas flame, of the foot of
## a candle. It is transparent and marks the edge of the flame (1/m).
@export_range(0.0, 200.0, 0.1) var reaction_light := 0.0
## Colour of that light.
@export var reaction_color := Color(0.16, 0.42, 1.0)
## Opacity of the flame (1/m): higher gives a solid body with a sharp edge.
@export_range(0.0, 400.0, 0.1) var flame_density := 16.0
## Opacity of the smoke (1/m).
@export_range(0.0, 200.0, 0.1) var smoke_density := 6.0
## Colour of the smoke.
@export var smoke_color := Color(0.16, 0.15, 0.14)
## Glow of the fire on its own smoke.
@export_range(0.0, 10.0, 0.01) var smoke_glow := 1.0
## Compresses the brightest areas along their own hue: orange instead of cream.
@export_range(0.0, 2.0, 0.01) var hold_hue := 0.18

@export_group("Light")
## Energy of the light for one unit of emission; 0 turns it off.
@export_range(0.0, 400.0, 0.01) var light_energy := 1.0
## Energy it never goes beyond, however big the fire gets.
@export_range(0.1, 400.0, 0.1) var light_max := 30.0
## Colour of the light.
@export var light_color := Color(1.0, 0.56, 0.24)
## Range of the light (m at size 1).
@export_range(0.1, 100.0, 0.1) var light_range := 8.0
## The light casts shadows. AnyFireServer.max_shadows limits how many fires do.
@export var light_shadow := true
## How fast the light fades with the distance (OmniLight3D.omni_attenuation). Lower it for tiny
## flames: their light sits a few centimetres from the wax and would burn it out.
@export_range(0.2, 3.0, 0.05) var light_falloff := 1.3
## Radius of the light source (m at size 1). A flame is a wide source: what stands right next to
## it (a torch's cage) throws a blurred shadow, not a giant one. 0: sharp shadows, a bit cheaper.
@export_range(0.0, 0.5, 0.005) var light_radius := 0.08
## Lights spread along the box (large fires).
@export_range(1, 4) var light_count := 1

@export_group("Sparks")
## Sparks per second (0: none).
@export_range(0.0, 4000.0, 1.0) var sparks := 12.0
## Seconds a spark lasts.
@export_range(0.1, 10.0, 0.05) var spark_life := 1.6
## Size of a spark (m).
@export_range(0.0005, 0.1, 0.0005) var spark_size := 0.006
## Speed of the sparks when they leave (m/s).
@export_range(0.0, 40.0, 0.05) var spark_speed := 1.2
## Brightness of the sparks (HDR).
@export_range(0.0, 40.0, 0.1) var spark_glow := 8.0
## Gravity on the sparks (m/s²). Embers float (0), metal sparks fall (9.8).
@export_range(-5.0, 20.0, 0.1) var spark_gravity := 0.0

@export_group("Card")
## Height of the 2D card (m); its width is two thirds of it. 0: this fire has no 2D version.
@export_range(0.0, 60.0, 0.01) var card_height := 1.6
## Where the node sits on the card (0 = bottom, 1 = top).
@export_range(0.0, 1.0, 0.01) var card_anchor := 0.14
## Assumed thickness of the flame seen by the 2D version (m).
@export_range(0.001, 20.0, 0.001) var card_depth := 0.12

var _lut: ImageTexture
## The ramps are expensive to integrate (~20 ms) and most fires use the same one: palette → texture.
static var _ramps := {}


## Colour ramp of this fire: temperature 0..T_MAX → HDR colour.
func lut() -> ImageTexture:
	if _lut == null:
		if palette == Palette.GRADIENT and gradient != null:
			_lut = _build_lut()
		else:
			var key := tint.to_html() if palette == Palette.TINTED else "blackbody"
			if not _ramps.has(key):
				_ramps[key] = _build_lut()
			_lut = _ramps[key]
	return _lut


## A copy to be changed freely, without paying for the ramp again.
func variant() -> AnyFireProfile:
	var p := duplicate() as AnyFireProfile
	p._lut = lut()
	return p


## Share of the box that is open `age` seconds after the fire was lit (at size 1).
func box_share(age: float) -> float:
	if start_size >= 1.0:
		return 1.0
	return lerpf(start_size, 1.0, smoothstep(0.0, 1.0, clampf((age - growth_delay) / maxf(growth_time, 0.01), 0.0, 1.0)))


## BLAST: how big the ball is (0..1) `age` seconds after it was lit, and how fast its volume grows (1/s).
func swell(age: float) -> Vector2:
	const SEED_BALL := 0.18
	const EASE := 1.7
	var d := maxf(duration, 0.001)
	var left := clampf(1.0 - age / d, 0.0, 1.0)
	var r := 1.0 - (1.0 - SEED_BALL) * pow(left, EASE)
	return Vector2(r, 3.0 * (1.0 - SEED_BALL) * EASE * pow(left, EASE - 1.0) / d / r)


func _build_lut() -> ImageTexture:
	var img := Image.create_empty(LUT_SIZE, 1, false, Image.FORMAT_RGBAH)
	for i in LUT_SIZE:
		var t := float(i) / (LUT_SIZE - 1) * T_MAX
		var c := ramp(t)
		img.set_pixel(i, 0, Color(c.x, c.y, c.z, 1.0))
	return ImageTexture.create_from_image(img)


## HDR colour of gas at temperature `t`.
func ramp(t: float) -> Vector3:
	# nothing below the Draper point (~0.15), then a compressed version of the real T⁴ and up
	var power := smoothstep(0.1, 0.4, t) * pow(t, 2.2) * (1.0 + 0.9 * t * t)
	match palette:
		Palette.TINTED:
			# deep, saturated edges and a core that washes out to white
			var hue := Vector3(tint.r, tint.g, tint.b)
			hue /= maxf(maxf(hue.x, hue.y), maxf(hue.z, 1e-3))
			var deep := hue * hue
			var c := deep.lerp(hue, smoothstep(0.2, 0.8, t)).lerp(Vector3.ONE, smoothstep(0.9, 1.9, t) * 0.75)
			return c * power
		Palette.GRADIENT:
			if gradient != null:
				var g := gradient.sample(t / T_MAX)
				return Vector3(g.r, g.g, g.b) * power * g.a
	var rgb := blackbody(800.0 + t * 1100.0)
	# embers: a deeper red on the cold edges
	var warm := smoothstep(0.2, 0.9, t)
	return Vector3(rgb.x, rgb.y * (0.72 + 0.42 * warm), rgb.z * (0.3 + 0.35 * warm)) * power


static func _lobe(x: float, mu: float, s1: float, s2: float) -> float:
	var v := (x - mu) / (s1 if x < mu else s2)
	return exp(-0.5 * v * v)


## Linear sRGB colour of a black body, brightest channel = 1. Planck's law integrated with the
## CIE 1931 curves (analytic fit by Wyman et al. 2013).
static func blackbody(kelvin: float) -> Vector3:
	var x := 0.0
	var y := 0.0
	var z := 0.0
	var l := 380.0
	while l <= 780.0:
		var planck := 1.0 / (pow(l, 5.0) * (exp(1.4388e7 / (l * kelvin)) - 1.0))
		x += planck * (1.056 * _lobe(l, 599.8, 37.9, 31.0) + 0.362 * _lobe(l, 442.0, 16.0, 26.7) - 0.065 * _lobe(l, 501.1, 20.4, 26.2))
		y += planck * (0.821 * _lobe(l, 568.8, 46.9, 40.5) + 0.286 * _lobe(l, 530.9, 16.3, 31.1))
		z += planck * (1.217 * _lobe(l, 437.0, 11.8, 36.0) + 0.681 * _lobe(l, 459.0, 26.0, 13.8))
		l += 10.0
	var r := maxf(3.2406 * x - 1.5372 * y - 0.4986 * z, 0.0)
	var g := maxf(-0.9689 * x + 1.8758 * y + 0.0415 * z, 0.0)
	var b := maxf(0.0557 * x - 0.2040 * y + 1.0570 * z, 0.0)
	return Vector3(r, g, b) / maxf(maxf(r, g), maxf(b, 1e-30))
