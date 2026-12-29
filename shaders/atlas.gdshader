// The map on the start screen: flat colours, one for each country, with their
// borders, and the one that is picked standing out (see scripts/ui/atlas_view.gd).
shader_type canvas_item;

#include "res://shaders/hex.gdshaderinc"

uniform sampler2D owners : filter_nearest;   // one pixel per hex: the country
uniform sampler2D palette : filter_nearest;  // the colour of each country
uniform vec2 size = vec2(800.0, 600.0);      // of the picture on the screen, in pixels
uniform vec2 middle = vec2(2560.0, 1300.0);  // the place in its middle, in km
uniform float zoom = 0.2;                    // pixels per km
uniform int picked = 0;
uniform int hovered = 0;

void fragment() {
	vec2 at = middle + (UV - 0.5) * size / zoom;
	vec3 sea = vec3(0.075, 0.125, 0.165);
	vec3 c = sea;
	if (at.y < 0.0 || at.y > MAP_KM.y) {
		c = vec3(0.05, 0.065, 0.075);
	} else {
		float px = max(1.0 / zoom, HEX_WIDTH * 0.12);
		int here = hex_owner(owners, hex_cell(at));
		int right = hex_owner(owners, hex_cell(at + vec2(px, 0.0)));
		int below = hex_owner(owners, hex_cell(at + vec2(0.0, px)));
		if (here > 0) {
			vec3 own = texelFetch(palette, ivec2(here, 0), 0).rgb;
			c = mix(own, vec3(0.16, 0.18, 0.19), here == picked ? 0.0 : here == hovered ? 0.3 : 0.5);
			if (here == picked) { c = min(c * 1.12 + 0.04, vec3(1.0)); }
		}
		if (here != right || here != below) {
			bool mine = here == picked || right == picked || below == picked;
			c = mine && picked > 0 ? vec3(1.0, 0.87, 0.5) : here > 0 && right > 0 && below > 0 ? vec3(0.04, 0.05, 0.06) : mix(c, vec3(0.45, 0.55, 0.6), 0.45);
		}
	}
	COLOR = vec4(c, 1.0);
}
