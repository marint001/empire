// Map overlay: drawn over the terrain and rivers. It adds, in this order:
//   1. a light tint of each country's colour over its land (terrain mode),
//   2. the fog of war (terrain mode): bright where you can see right now,
//      dimmed over your own land, darker everywhere else,
//   3. borders between countries, in their colours, so that they are clear in
//      the fog too,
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

// One pixel per hex: who controls the sea there (red), and in green 1 for
// territorial waters, 2 for the economic zone. See scripts/countries/waters.gd.
uniform sampler2D waters : filter_nearest;
uniform bool waters_on = true;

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

	// --- 2. fog of war (only on the terrain map; the other modes are atlas views)
	if (mode == 0 && fog_on) {
		float seen = texture(fog_mask, world / MAP_KM).r;
		float level = max(seen, painted == player ? 0.5 : 0.0);  // 0 dark, 0.5 dim, 1 bright
		vec3 grey = vec3(dot(c, vec3(0.3, 0.55, 0.15)));
		c = mix(c, grey, mix(0.55, 0.0, level));
		c = c * mix(0.46, 1.0, level) + vec3(0.01, 0.02, 0.035) * (1.0 - level);
	}

	// --- 3. borders: is the nearest side of this hex shared with another country?
	if (o > 0) {
		int n = hex_owner(owners, hex_neighbour(cell, hex_nearest_side(world, cell)));
		if (n > 0 && n != o) {
			float edge = hex_edge_distance(world, cell);
			vec3 mine = texelFetch(palette, ivec2(o, 0), 0).rgb;
			mine = mix(mine, vec3(1.0), 0.15);
			// Each country draws its own side: a line in its colour, wider when
			// zoomed in, that fades out into its land...
			float wide = pixel_km * clamp(1.2 + zoom, 1.8, 4.0);
			float glow = 1.0 - smoothstep(0.0, wide * 3.5, edge);
			c = mix(c, mine, glow * glow * 0.45);
			c = mix(c, mine, (1.0 - smoothstep(wide, wide + pixel_km, edge)) * 0.95);
			// ...and half of a thin dark line on the border itself (not from afar).
			c = mix(c, vec3(0.04, 0.04, 0.05), (1.0 - smoothstep(pixel_km * 0.3, pixel_km, edge)) * 0.8 * smoothstep(0.6, 1.1, zoom));
		}
	}

	// --- the sea: a light tint over territorial waters with a line around them,
	// and thin dashed lines around the economic zones
	if (waters_on && !land && hex_on_map(cell)) {
		ivec2 here = o > 0 ? ivec2(o, 1) : ivec2(round(texelFetch(waters, hex_wrap(cell), 0).rg * 255.0));
		if (here.x > 0) {
			vec3 mine = mix(texelFetch(palette, ivec2(here.x, 0), 0).rgb, vec3(1.0), 0.2);
			if (here.y == 1) {
				c = mix(c, mine, 0.13);
			}
			ivec2 other = hex_neighbour(cell, hex_nearest_side(world, cell));
			int on_land = hex_owner(owners, other);
			ivec2 there = on_land > 0 || !hex_on_map(other) ? ivec2(here.x, here.y)
					: ivec2(round(texelFetch(waters, hex_wrap(other), 0).rg * 255.0));
			float edge = hex_edge_distance(world, cell);
			if (here.y == 1 && (there.x != here.x || there.y != 1)) {
				c = mix(c, mine, (1.0 - smoothstep(pixel_km * 1.2, pixel_km * 2.0, edge)) * 0.75);
			} else if (there.x != here.x && there.y != 1) {
				float dash = step(fract((world.x + world.y * 0.6) / (pixel_km * 14.0)), 0.6);
				c = mix(c, mine, (1.0 - smoothstep(pixel_km * 0.8, pixel_km * 1.5, edge)) * 0.55 * dash);
			}
		}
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
