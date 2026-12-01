extends SceneTree

## The star map's star sprite is sharp at every size it is drawn.
##
## ── What was wrong ──
##
## Every star on the map is one pre-baked sprite, tinted. It was 64 px with no mipmaps. A star drawn
## close — near the eye, a giant, the selection — is a quad up to about 450 px wide, so its disc was
## the 64 px sprite stretched seven times: a soft disc with a stepped rim. And a distant star drawn
## a dozen pixels wide skipped most of the texels it was shrunk from, so its rim stepped too.
##
## ── What is asserted ──
##
## The sprite is at least as wide as the widest star the map draws, so the largest is drawn about
## 1:1; it carries mipmaps and is sampled through them, by its own filter, so a small star gets a
## pre-filtered copy at its own size without the map's text and lines changing filter. And the
## faster bake — one quadrant mirrored into the other three — gives the profile it is meant to: an
## opaque, bright centre, a limb-darkened disc ending at STAR_TEX_DISC with a rim a texel or two
## wide, a fainter corona outside it, nothing at the sprite's edge, and the same in all four
## quadrants.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	var SM = load("res://StarMapPanel.gd")
	var tex: Texture2D = SM._star_texture()
	check(tex is CanvasTexture, "the sprite is sampled through a texture of its own: %s" % tex.get_class())
	var ct := tex as CanvasTexture
	check(ct != null and ct.texture_filter == CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS,
		"through its mipmaps")
	var img: Image = ct.diffuse_texture.get_image() if ct != null else null
	check(img != null and img.has_mipmaps(), "which it has")
	var n: int = img.get_width() if img != null else 0
	# The widest star the map draws: _star_screen_radius's base of 7.5 px at the nearest, times the
	# zoom clamp, the perspective clamp (2.6) and a supergiant's swelling (2.1); the quad is that
	# radius over STAR_TEX_DISC, twice.
	var widest: float = 7.5 * float(SM.STAR_ZOOM_MAX) * 2.6 * 2.1 / float(SM.STAR_TEX_DISC) * 2.0
	check(float(n) >= widest, "it is as wide as the widest star drawn: %d px for %d" % [n, int(widest)])
	if img == null or n == 0:
		print("FAILS: %d" % fails)
		quit()
		return
	img = img.duplicate()
	img.clear_mipmaps()

	var c: float = float(n) * 0.5
	var at := func(u: float) -> Color:
		return img.get_pixel(clampi(int(c + u * c), 0, n - 1), int(c))
	var disc: float = float(SM.STAR_TEX_DISC)
	var mid: Color = at.call(0.0)
	check(mid.a > 0.99 and mid.r > 0.99, "the centre is opaque and bright: %s" % mid)
	var limb: Color = at.call(disc - 2.0 / c)
	check(limb.a > 0.99 and absf(limb.r - float(SM.LIMB_DARKENING)) < 0.03,
		"the disc runs to its limb, darkened: %s" % limb)
	var outside: Color = at.call(disc + 4.0 / c)
	check(outside.a > 0.05 and outside.a < float(SM.STAR_TEX_CORONA) + 0.02,
		"outside it is the corona: %s" % outside)
	check(img.get_pixel(n - 1, int(c)).a == 0.0 and img.get_pixel(0, 0).a == 0.0,
		"and nothing at the sprite's edge")
	# The rim: texels between solid and the corona along the centre line.
	var rim: int = 0
	for x in range(int(c), n):
		var a: float = img.get_pixel(x, int(c)).a
		if a < 0.98 and a > outside.a + 0.05:
			rim += 1
	check(rim <= 3, "a rim a texel or two wide: %d" % rim)
	# The mirroring.
	var asym: int = 0
	for y in range(0, n, 37):
		for x in range(0, n, 29):
			var p: Color = img.get_pixel(x, y)
			if p != img.get_pixel(n - 1 - x, y) or p != img.get_pixel(x, n - 1 - y):
				asym += 1
	check(asym == 0, "the same in all four quadrants: %d texels differ" % asym)
	var core: Texture2D = SM._core_texture()
	check(core is CanvasTexture and (core as CanvasTexture).diffuse_texture.get_image().has_mipmaps(),
		"and the white core is baked the same way")
	print("FAILS: %d" % fails)
	quit()
