// Map overlay: drawn over the terrain and rivers. It adds, in this order:
//   1. a light tint of each country's colour over its land (terrain mode),
//   2. borders between countries,
//   3. the fog of war (terrain mode): bright where you can see right now,
//      dimmed over your own land, dark everywhere else,
//   4. the 100 km grid and the 10 km hex outlines, when switched on.
//
// A shader is a small program that runs on the graphics card once for every
// pixel on screen. Here the graphics card works out, for each pixel, "which
// hex am I in, who owns it, am I near a border, can the player see me?" all
// at once, so it costs almost nothing however much of the map is visible.
//
// The node using this shader covers the whole map and sits at (0, 0), so
// VERTEX positions are map positions in km.
shader_type canvas_item;

#include "res://shaders/hex.gdshaderinc"

// What has been drawn so far (terrain and rivers), to darken it for the fog.
uniform sampler2D screen : hint_screen_texture, filter_linear;
// The height of every map pixel, to tell land from sea.
uniform sampler2D heights : filter_linear;
// One pixel per hex: the owner's country id (0-8).
uniform sampler2D owners : filter_nearest;
// One pixel per country id: the country's colour.
uniform sampler2D palette : filter_nearest;
// What the player's cities and units can see: white where seen, black not.
// Drawn by scripts/map/fog_sensors.gd into a small picture of the whole map.
uniform sampler2D fog_mask : filter_linear;
// One pixel per hex, white where the hex is land (hex outlines show only on land).
uniform sampler2D hex_land : filter_nearest;

uniform int mode = 0;         // the map mode, as in map_base.gdshader
uniform int player = 1;       // the player's country id
uniform bool fog_on = true;
// Camera zoom: screen pixels per km. Used to keep lines 1 pixel wide.
uniform float zoom = 1.0;
// 0 hides the hex outlines, 1 shows them fully (they fade in as you zoom).
uniform float hex_alpha = 0.0;
// How strong the grid and the hex outlines are (0: switched off).
uniform float grid_alpha = 0.0;
// Distance between grid lines in km (100, or 500 when zoomed far out).
uniform float grid_step = 100.0;

varying vec2 world;  // this pixel's position on the map, in km

void vertex() {
	world = VERTEX;
}

void fragment() {
	float pixel_km = 1.0 / zoom;  // how many km one screen pixel covers
	vec3 c = texture(screen, SCREEN_UV).rgb;
	bool land = texture(heights, world / MAP_KM).r >= 0.3;
	ivec2 cell = hex_cell(world);
	int o = hex_owner(owners, cell);
	int painted = land ? land_owner(owners, world) : o;

	// --- 1. territory tint (the political map mode paints its own colours)
	if (mode == 0 && land && painted > 0) {
		c = mix(c, texelFetch(palette, ivec2(painted, 0), 0).rgb, 0.14);
	}

	// --- 2. borders: is the nearest side of this hex shared with another country?
	if (o > 0) {
		int n = hex_owner(owners, hex_neighbour(cell, hex_nearest_side(world, cell)));
		if (n > 0 && n != o) {
			float edge = hex_edge_distance(world, cell);
			vec3 mine = texelFetch(palette, ivec2(o, 0), 0).rgb;
			// A band of the country's own colour inside its border...
			float band = 1.0 - smoothstep(0.0, pixel_km * 6.0, edge);
			c = mix(c, mine, band * 0.5);
			// ...and a thin line on the border itself (each side draws half).
			float line = 1.0 - smoothstep(pixel_km * 0.4, pixel_km * 1.1, edge);
			// White on the dark terrain map, dark on the bright atlas views.
			vec3 line_colour = mode == 0 ? vec3(0.96, 0.96, 0.92) : vec3(0.08, 0.08, 0.1);
			c = mix(c, line_colour, line * 0.85);
		}
	}

	// --- 3. fog of war (only on the terrain map; the other modes are atlas views)
	if (mode == 0 && fog_on) {
		float seen = texture(fog_mask, world / MAP_KM).r;
		float level = max(seen, painted == player ? 0.5 : 0.0);  // 0 dark, 0.5 dim, 1 bright
		vec3 grey = vec3(dot(c, vec3(0.3, 0.55, 0.15)));
		c = mix(c, grey, mix(0.55, 0.0, level));
		c = c * mix(0.36, 1.0, level) + vec3(0.01, 0.02, 0.035) * (1.0 - level);
	}

	// --- 4. grid and hex outlines
	// A whole number of steps must fit around the world, so the lines close up
	// where it wraps (100 km becomes 100.4 km, and 500 km becomes 512 km).
	vec2 spacing = vec2(MAP_KM.x / round(MAP_KM.x / grid_step), grid_step);
	vec2 to_line = abs(fract(world / spacing + 0.5) - 0.5) * spacing;
	float grid = 1.0 - smoothstep(0.0, pixel_km, min(to_line.x, to_line.y));
	float alpha = grid_alpha * grid;
	if (grid_alpha > 0.0 && hex_alpha > 0.0 && hex_on_map(cell) && texelFetch(hex_land, hex_wrap(cell), 0).r > 0.5) {
		float hex_line = 1.0 - smoothstep(0.0, pixel_km, hex_edge_distance(world, cell));
		alpha = max(alpha, grid_alpha * hex_alpha * hex_line);
	}
	c = mix(c, vec3(1.0), alpha);

	COLOR = vec4(c, 1.0);
}
