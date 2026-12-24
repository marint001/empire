// Map base: paints the land and sea in one of four "map modes".
//   0 Terrain:   the normal map picture.
//   1 Political: each country in its own colour, with the hills still showing.
//   2 Elevation: a height map in colour bands (green low, brown high, white
//                peaks), with contour lines every 250 m, like a topographic map.
//   3 Resources: a pale map with the natural resources marked hex by hex.
//
// It is used by the Terrain sprite, whose texture is the terrain picture.
// UV runs from 0 to 1 across that picture, which covers the whole map.
shader_type canvas_item;

#include "res://shaders/hex.gdshaderinc"

uniform int mode = 0;
// The height of every map pixel (the same size as the terrain picture).
uniform sampler2D heights : filter_linear;
// One pixel per hex: the owner's country id (0-8).
uniform sampler2D owners : filter_nearest;
// One pixel per hex: natural resources as bit flags (see WorldMap.Deposit).
uniform sampler2D deposits : filter_nearest;
// One pixel per country id: the country's colour.
uniform sampler2D palette : filter_nearest;
// Camera zoom (screen pixels per km), to keep contour lines thin.
uniform float zoom = 1.0;

const float SEA_LEVEL = 0.3;

// Height in metres; the same curved scale as WorldMap.metres().
float metres(float h) {
	if (h >= SEA_LEVEL) {
		return 5000.0 * pow((h - SEA_LEVEL) / 0.6, 1.8);
	}
	return (h - SEA_LEVEL) * 12000.0;
}

// Light from the top left, like the terrain picture.
float hill_shade(vec2 uv) {
	vec2 px = 1.0 / vec2(textureSize(heights, 0));
	float l = texture(heights, uv - vec2(px.x, 0.0)).r;
	float r = texture(heights, uv + vec2(px.x, 0.0)).r;
	float u = texture(heights, uv - vec2(0.0, px.y)).r;
	float d = texture(heights, uv + vec2(0.0, px.y)).r;
	return clamp(1.0 + ((r - l) + (d - u)) * 12.0, 0.62, 1.35);
}

// Colour bands for land heights in metres, as on printed atlases.
vec3 elevation_colour(float m) {
	if (m < 0.0) {
		// Sea: light near the coast, deep blue far out.
		return mix(vec3(0.66, 0.80, 0.88), vec3(0.16, 0.32, 0.52), clamp(-m / 2500.0, 0.0, 1.0));
	}
	// Keep these stops in step with HEIGHT_STOPS in scripts/ui/map_legend.gd.
	vec3 c = vec3(0.30, 0.55, 0.32);                                          // 0 m: green
	c = mix(c, vec3(0.58, 0.72, 0.42), smoothstep(0.0, 200.0, m));            // low plains
	c = mix(c, vec3(0.90, 0.86, 0.56), smoothstep(200.0, 500.0, m));          // uplands: yellow
	c = mix(c, vec3(0.84, 0.62, 0.38), smoothstep(500.0, 1000.0, m));         // hills: orange
	c = mix(c, vec3(0.60, 0.40, 0.28), smoothstep(1000.0, 2000.0, m));        // mountains: brown
	c = mix(c, vec3(0.62, 0.56, 0.54), smoothstep(2000.0, 3000.0, m));        // high rock: grey
	c = mix(c, vec3(0.97, 0.97, 0.98), smoothstep(3000.0, 3600.0, m));        // snow
	return c;
}

// The colour for each natural resource (most valuable shown first).
vec4 deposit_colour(int bits) {
	if ((bits & 8) != 0) { return vec4(0.55, 0.95, 0.20, 1.0); }   // uranium: bright green
	if ((bits & 1) != 0) { return vec4(0.10, 0.10, 0.12, 1.0); }   // oil: black
	if ((bits & 4) != 0) { return vec4(0.80, 0.36, 0.18, 1.0); }   // metal ore: rust red
	if ((bits & 2) != 0) { return vec4(0.40, 0.40, 0.44, 1.0); }   // coal: dark grey
	if ((bits & 16) != 0) { return vec4(0.10, 0.62, 0.55, 1.0); }  // rubber: teal
	return vec4(0.0);
}

void fragment() {
	vec4 picture = texture(TEXTURE, UV);
	float h = texture(heights, UV).r;
	bool land = h >= SEA_LEVEL;
	vec2 world = UV * MAP_KM;
	vec3 grey = vec3(dot(picture.rgb, vec3(0.3, 0.55, 0.15)));

	if (mode == 1) {
		// Political: country colour, still shaded by the hills.
		if (land) {
			int o = land_owner(owners, world);
			vec3 country = texelFetch(palette, ivec2(o, 0), 0).rgb;
			COLOR.rgb = mix(grey * 1.1, country, 0.72) * mix(1.0, hill_shade(UV), 0.8);
		} else {
			COLOR.rgb = mix(picture.rgb, grey, 0.4) * 0.85;
		}
	} else if (mode == 2) {
		// Elevation: colour bands, shading and contour lines.
		float m = metres(h);
		vec3 c = elevation_colour(m);
		if (land) {
			c *= hill_shade(UV);
			// Contour lines every 250 m; every 1000 m a little darker.
			float level = m / 250.0;
			float width = fwidth(level);
			float line = 1.0 - smoothstep(0.0, 1.0, abs(fract(level + 0.5) - 0.5) / max(width, 1e-4));
			float major = (int(round(level)) % 4 == 0) ? 0.45 : 0.25;
			c = mix(c, vec3(0.25, 0.18, 0.12), line * major * smoothstep(0.25, 0.6, zoom));
		}
		COLOR.rgb = c;
	} else if (mode == 3) {
		// Resources: a pale map with each resource hex filled in its colour.
		// A flat, pale base with only gentle shading, so the colours stand out.
		vec3 base = vec3(0.80, 0.80, 0.76) * mix(1.0, hill_shade(UV), 0.6);
		if (land) {
			ivec2 cell = hex_cell(world);
			int bits = hex_on_map(cell) ? int(round(texelFetch(deposits, hex_wrap(cell), 0).r * 255.0)) : 0;
			vec4 dc = deposit_colour(bits);
			// Fill the hex. Zoomed in, leave a thin gap at its edge so single
			// hexes stand out (zoomed out, the gaps would look like dots).
			float inside = zoom > 0.8 ? smoothstep(0.4, 1.2, hex_edge_distance(world, cell)) : 1.0;
			base = mix(base, dc.rgb, dc.a * 0.85 * inside);
		} else {
			base = mix(picture.rgb, grey, 0.5) * 0.9;
		}
		COLOR.rgb = base;
	} else {
		COLOR.rgb = picture.rgb;
	}
	COLOR.a = 1.0;
}
