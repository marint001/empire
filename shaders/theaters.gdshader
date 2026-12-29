// Theaters and battle zones over the map: a thin line around each battle zone, a
// thick one around each theater, and the zones in the colour of what the
// player set for them (see scripts/map/theater_layer.gd).
shader_type canvas_item;

#include "res://shaders/hex.gdshaderinc"

uniform sampler2D areas : filter_nearest;    // one pixel per hex: red and green the zone + 1, blue the theater + 1 (from 1 again after 255: it is only compared with the zones beside it)
uniform sampler2D colours : filter_nearest;  // one pixel per zone, 64 in a row
uniform float zoom = 1.0;                    // screen pixels per km
uniform int picked = 0;                      // the zone the player looks at, + 1

varying vec2 world;

void vertex() {
	world = VERTEX;
}

ivec2 area_at(ivec2 cell) {
	if (!hex_on_map(cell)) { return ivec2(0); }
	vec3 p = round(texelFetch(areas, hex_wrap(cell), 0).rgb * 255.0);
	return ivec2(int(p.r) + int(p.g) * 256, int(p.b));
}

void fragment() {
	ivec2 cell = hex_cell(world);
	ivec2 here = area_at(cell);
	COLOR = vec4(0.0);
	if (here.x > 0) {
		int zone = here.x - 1;
		COLOR = texelFetch(colours, ivec2(zone % 64, zone / 64), 0);
		if (here.x == picked) {
			COLOR = vec4(mix(COLOR.rgb, vec3(1.0), 0.35), max(COLOR.a, 0.12) + 0.14);
		}
		ivec2 there = area_at(hex_neighbour(cell, hex_nearest_side(world, cell)));
		float edge = hex_edge_distance(world, cell) * zoom;  // in screen pixels
		if (there.x > 0 && there.y != here.y) {
			float line = 1.0 - smoothstep(2.0, 3.2, edge);
			COLOR = mix(COLOR, vec4(1.0, 0.85, 0.45, 0.95), line);
		} else if (there.x > 0 && there.x != here.x) {
			float line = 1.0 - smoothstep(0.5, 1.4, edge);
			COLOR = mix(COLOR, vec4(1.0, 1.0, 1.0, 0.55), line);
		}
		if (here.x == picked && there.x != here.x) {
			COLOR = mix(COLOR, vec4(1.0), 1.0 - smoothstep(1.6, 2.8, edge));
		}
	}
}
