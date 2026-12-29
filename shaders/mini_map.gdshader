// The mini map: the land and sea of the whole world, small, with each country in its
// colour, its borders, and (when switched on) the borders of the theaters.
shader_type canvas_item;

#include "res://shaders/hex.gdshaderinc"

uniform sampler2D ground : filter_linear_mipmap;   // the picture of the land and sea
uniform sampler2D owners : filter_nearest;         // one pixel per hex: the country id
uniform sampler2D palette : filter_nearest;        // the colour of each country
uniform sampler2D areas : filter_nearest;          // see TheaterLayer: blue is the theater
uniform bool show_theaters = false;
uniform vec2 pixel = vec2(17.0, 17.0);             // the size of one of its pixels, in km

int theater_at(vec2 at) {
	ivec2 cell = hex_cell(at);
	return hex_on_map(cell) ? int(round(texelFetch(areas, hex_wrap(cell), 0).b * 255.0)) : 0;
}

void fragment() {
	vec2 at = UV * MAP_KM;
	vec3 c = texture(ground, UV).rgb;
	int o = hex_owner(owners, hex_cell(at));
	if (o > 0) {
		vec3 colour = texelFetch(palette, ivec2(o, 0), 0).rgb;
		c = mix(c, colour, 0.62);
		int right = hex_owner(owners, hex_cell(at + vec2(pixel.x, 0.0)));
		int below = hex_owner(owners, hex_cell(at + vec2(0.0, pixel.y)));
		if ((right > 0 && right != o) || (below > 0 && below != o)) {
			c = vec3(0.03, 0.04, 0.05);
		}
		if (show_theaters) {
			int t = theater_at(at);
			int tr = theater_at(at + vec2(pixel.x, 0.0));
			int tb = theater_at(at + vec2(0.0, pixel.y));
			if ((tr > 0 && tr != t) || (tb > 0 && tb != t)) {
				c = vec3(1.0, 0.85, 0.45);
			}
		}
	} else {
		c *= 0.6;
	}
	COLOR = vec4(c, 1.0);
}
