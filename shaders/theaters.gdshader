// Theaters and battle zones over the map (see scripts/map/theater_layer.gd):
// each area in its own colour, thick lines around the theaters and thin ones
// around the battle zones. What is not looked at is darkened.
shader_type canvas_item;

#include "res://shaders/hex.gdshaderinc"

uniform sampler2D areas : filter_nearest;    // one pixel per hex: red and green the zone + 1, blue the theater + 1 (from 1 again after 255: it is only compared with the zones beside it)
uniform sampler2D colours : filter_nearest;  // one pixel per zone, 64 in a row
uniform sampler2D marks : filter_nearest;    // the same: red 1: it is picked; green 1: draw the zones here
uniform float zoom = 1.0;                    // screen pixels per km

varying vec2 world;

void vertex() {
	world = VERTEX;
}

ivec2 area_at(ivec2 cell) {
	if (!hex_on_map(cell)) { return ivec2(0); }
	vec3 p = round(texelFetch(areas, hex_wrap(cell), 0).rgb * 255.0);
	return ivec2(int(p.r) + int(p.g) * 256, int(p.b));
}

ivec2 spot(int zone) {
	return ivec2((zone - 1) % 64, (zone - 1) / 64);
}

vec2 marks_of(int zone) {
	return zone > 0 ? texelFetch(marks, spot(zone), 0).rg : vec2(0.0);
}

void fragment() {
	ivec2 cell = hex_cell(world);
	ivec2 here = area_at(cell);
	COLOR = vec4(0.0, 0.0, 0.0, 0.25);  // the sea steps back a little
	if (here.x > 0) {
		COLOR = texelFetch(colours, spot(here.x), 0);
		vec2 own = marks_of(here.x);
		ivec2 there = area_at(hex_neighbour(cell, hex_nearest_side(world, cell)));
		vec2 other = marks_of(there.x);
		float edge = hex_edge_distance(world, cell) * zoom;  // in screen pixels
		if (there.x != here.x) {
			if (own.r > 0.5 && other.r < 0.5) {  // around what is picked
				COLOR = mix(COLOR, vec4(1.0), 1.0 - smoothstep(3.0, 4.2, edge));
			} else if (there.y != here.y && there.x > 0) {
				COLOR = mix(COLOR, vec4(0.03, 0.04, 0.05, 0.95), 1.0 - smoothstep(1.6, 2.8, edge));
			} else if (own.g > 0.5 && there.x > 0) {
				COLOR = mix(COLOR, vec4(0.03, 0.04, 0.05, 0.75), 1.0 - smoothstep(0.7, 1.7, edge));
			}
		}
	}
}
