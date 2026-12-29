## Icons: the small drawings on buttons and notifications, as lines of SVG. They
## are drawn white, so that a button can give them any colour, and larger than they
## are shown, so that they stay sharp on a big screen.
class_name Icons

const HEAD := "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"24\" height=\"24\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"white\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\">"
## Times as large as 24 pixels.
const SHARP := 3.0
const LINES := {
	"alert": '<path d="M12 3.5 22 20.5H2zM12 9.5v5M12 17.2v.6"/>',
	"back": '<path d="M20 18c0-6-4-9-9-9H4M9 4 4 9l5 5"/>',
	"bell": '<path d="M6 16V11a6 6 0 0112 0v5l1.5 2h-15zM10 20.5h4"/>',
	"book": '<path d="M4 5c3-1.5 6-1 8 1 2-2 5-2.5 8-1v14c-3-1.5-6-1-8 1-2-2-5-2.5-8-1zM12 6v14"/>',
	"chart": '<path d="M4 20V4M4 20h16M8 16v-4M12.5 16V8M17 16v-6"/>',
	"check": '<path d="M4.5 12.5 10 18 20 6.5"/>',
	"coin": '<circle cx="12" cy="12" r="9"/><path d="M15 8.6c-.8-1-1.8-1.4-3-1.4-1.8 0-3 .9-3 2.3 0 3.2 6.2 1.6 6.2 4.9 0 1.5-1.4 2.4-3.2 2.4-1.4 0-2.5-.5-3.3-1.5M12 5.5v13"/>',
	"crate": '<path d="M3.5 7.5 12 3l8.5 4.5v9L12 21l-8.5-4.5zM3.5 7.5 12 12l8.5-4.5M12 12v9"/>',
	"down": '<path d="M5 9l7 7 7-7"/>',
	"eye": '<path d="M2 12c3-5 6.5-7 10-7s7 2 10 7c-3 5-6.5 7-10 7s-7-2-10-7z"/><circle cx="12" cy="12" r="3"/>',
	"factory": '<path d="M3 21V10l5.5 3.5V10l5.5 3.5V4h4.5L21 21zM7 17.5h2M12 17.5h2"/>',
	"flask": '<path d="M9.5 3h5M10.5 3v6L4.8 18.6C4 20 4.9 21 6.3 21h11.4c1.4 0 2.3-1 1.5-2.4L13.5 9V3M7.5 15h9"/>',
	"fog": '<path d="M6.5 14a4 4 0 010-8 5.5 5.5 0 0110.5 1.5 3.3 3.3 0 010 6.5zM5 18h11M8 21.5h11"/>',
	"gear": '<circle cx="12" cy="12" r="3.5"/><path d="M12 2.5v3M12 18.5v3M2.5 12h3M18.5 12h3M5.3 5.3l2.1 2.1M16.6 16.6l2.1 2.1M18.7 5.3l-2.1 2.1M7.4 16.6l-2.1 2.1"/>',
	"globe": '<circle cx="12" cy="12" r="9"/><path d="M3 12h18M12 3c3 3 3.6 6 3.6 9S15 18 12 21c-3-3-3.6-6-3.6-9S9 6 12 3z"/>',
	"go": '<path d="M9 5l7 7-7 7"/>',
	"grid": '<path d="M7 3.5 3.5 9.5 7 15.5h6l3.5-6-3.5-6zM13 15.5l3.5-6h4M13 15.5l3 5M7 15.5l-3 5"/>',
	"group": '<path d="M4 4h6v6H4zM14 4h6v6h-6zM4 14h6v6H4zM14 14h6v6h-6z"/>',
	"hammer": '<path d="M4 20l9-9M11 5l7 7M14 4l6 6-3 2-5-5z"/>',
	"help": '<circle cx="12" cy="12" r="9"/><path d="M9.3 9.3c.2-1.6 1.3-2.5 2.8-2.5 1.6 0 2.8 1 2.8 2.5 0 2-2.9 2.3-2.9 4.5M12 17v.4"/>',
	"home": '<path d="M3 11.5 12 4l9 7.5M5.5 10v10h13V10M10 20v-6h4v6"/>',
	"layers": '<path d="M12 3l9 5-9 5-9-5zM3 12.5l9 5 9-5M3 17l9 5 9-5"/>',
	"man": '<circle cx="12" cy="6" r="3"/><path d="M6 21v-5c0-3 2.5-5 6-5s6 2 6 5v5"/>',
	"menu": '<path d="M4 6.5h16M4 12h16M4 17.5h16"/>',
	"move": '<path d="M4 12h15M13 6l6 6-6 6"/>',
	"pact": '<circle cx="8.5" cy="12" r="5.5"/><circle cx="15.5" cy="12" r="5.5"/>',
	"pause": '<path d="M7.5 5v14M16.5 5v14" stroke-width="3.5"/>',
	"people": '<circle cx="8.5" cy="8" r="3"/><circle cx="16.5" cy="9" r="2.5"/><path d="M2.5 19c0-4 2.5-6 6-6s6 2 6 6M15 13.5c3.5-.5 6 1.5 6 5.5"/>',
	"plane": '<path d="M12 2.5c1 0 1.5 1.2 1.5 2.7V9l7.5 4.5v2L13.5 13v4.5l2.5 2v1.5l-4-1-4 1v-1.5l2.5-2V13L3 15.5v-2L10.5 9V5.2c0-1.5.5-2.7 1.5-2.7z"/>',
	"play": '<path d="M7 4.5v15l12-7.5z" fill="white"/>',
	"radar": '<circle cx="12" cy="12" r="9"/><circle cx="12" cy="12" r="4.5"/><path d="M12 12 18 5.5"/>',
	"rocket": '<path d="M12 2.5c3 2.5 4 6 4 9v5H8v-5c0-3 1-6.5 4-9zM8 13l-3 4v3l3-2M16 13l3 4v3l-3-2M12 19v3"/>',
	"ruler": '<path d="M3 16 16 3l5 5L8 21zM7 12l2 2M10 9l3 3M13 6l2 2"/>',
	"shield": '<path d="M12 3l8 2.8v5.7c0 4.7-3.3 8-8 9.5-4.7-1.5-8-4.8-8-9.5V5.8z"/><path d="M12 8l1.2 2.5 2.8.4-2 1.9.5 2.7-2.5-1.3-2.5 1.3.5-2.7-2-1.9 2.8-.4z" fill="white" stroke="none"/>',
	"ship": '<path d="M2.5 15h19l-2.5 5H5zM6 15v-4h10v4M9 11V6h4v5M11 6V3"/>',
	"star": '<path d="M12 2.5l2.9 6.2 6.6.8-4.9 4.6 1.3 6.7L12 17.5l-5.9 3.3 1.3-6.7L2.5 9.5l6.6-.8z" fill="white"/>',
	"state": '<path d="M3 21h18M5 21V10M9.7 21V10M14.3 21V10M19 21V10M3 10l9-6 9 6z"/>',
	"stop": '<path d="M8 3h8l5 5v8l-5 5H8l-5-5V8z"/><path d="M8.5 12h7"/>',
	"supply": '<path d="M2.5 7h11v9h-11zM13.5 10h4l3.5 3.5V16h-7.5z"/><circle cx="7" cy="17.5" r="2"/><circle cx="17" cy="17.5" r="2"/>',
	"tank": '<path d="M3 14h18l-2 5H5zM6 14v-3h8v3M14 9.5 21.5 8M8 11V8h5v3"/>',
	"target": '<circle cx="12" cy="12" r="7.5"/><path d="M12 1.5v6M12 16.5v6M1.5 12h6M16.5 12h6"/>',
	"up": '<path d="M5 15l7-7 7 7"/>',
	"wand": '<path d="M4 20 15 9M17 3v4M15 5h4M20 11v3M18.5 12.5h3M8 3.5v3M6.5 5h3"/>',
	"waves": '<path d="M2.5 8c2-2 4-2 6 0s4 2 6 0 4-2 6 0M2.5 13c2-2 4-2 6 0s4 2 6 0 4-2 6 0M2.5 18c2-2 4-2 6 0s4 2 6 0 4-2 6 0"/>',
	"wheat": '<path d="M12 21V8M12 8c-2-1-2-4 0-6 2 2 2 5 0 6zM12 13c-3 0-4.5-2-4.5-4.5C10 8.5 12 10 12 13zM12 13c3 0 4.5-2 4.5-4.5C14 8.5 12 10 12 13zM12 18.5c-3 0-4.5-2-4.5-4.5 2.5 0 4.5 1.5 4.5 4.5zM12 18.5c3 0 4.5-2 4.5-4.5-2.5 0-4.5 1.5-4.5 4.5z"/>',
	"x": '<path d="M5.5 5.5l13 13M18.5 5.5l-13 13"/>',
	"zones": '<path d="M3 5l6-2 6 2 6-2v16l-6 2-6-2-6 2zM9 3v16M15 5v16"/>',
}

static var _made := {}


static func of(title: String) -> Texture2D:
	if not _made.has(title):
		var image := Image.new()
		var failed := image.load_svg_from_string(HEAD + String(LINES[title]) + "</svg>", SHARP)
		assert(failed == OK, "The icon %s cannot be drawn" % title)
		image.generate_mipmaps()
		_made[title] = ImageTexture.create_from_image(image)
	return _made[title]


## A picture of an icon, so many pixels wide.
static func picture(title: String, wide := 20.0, colour := Color.WHITE) -> TextureRect:
	var out := TextureRect.new()
	out.texture = of(title)
	out.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	out.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	out.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	out.custom_minimum_size = Vector2(wide, wide)
	out.modulate = colour
	out.mouse_filter = Control.MOUSE_FILTER_IGNORE
	out.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return out


## Put an icon on a button.
static func put_on(button: Button, title: String, wide := 18) -> void:
	button.icon = of(title)
	button.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	button.add_theme_constant_override("icon_max_width", wide)
