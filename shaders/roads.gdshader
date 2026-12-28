// Draws roads and railways. RoadLayer makes one thin ribbon for each stretch;
// this shader gives it its width and paints the pattern. They lie on the map: a
// road is ROAD km wide and a railway RAIL km, a little less further out, but
// never thinner on the screen than can be seen well.
// - zoomed out: a pale line for a road, a dark line with light dashes for a
//   railway, as on a printed map
// - zoomed in: a road with edges and wheel tracks or a painted middle line, a
//   railway with its gravel bed, sleepers and two steel rails, and bridges with
//   stone sides.
shader_type canvas_item;

uniform float zoom = 1.0; // screen pixels per km

varying flat vec2 kind; // x: 1 for a railway, y: tier (1, 2, 3...)
varying float side;     // screen pixels from the middle of the line
varying float along;    // screen pixels along the line
varying float bridge;

const float ROAD = 1.5;
const float RAIL = 1.4;

float half_width(float rail) {
	return rail > 0.5 ? max(1.3, RAIL * mix(0.22, 0.5, smoothstep(5.0, 7.0, zoom)) * zoom) : max(1.1, ROAD * mix(0.3, 0.5, smoothstep(4.0, 7.0, zoom)) * zoom);
}

void vertex() {
	// CUSTOM0: the direction to the side (x, y), railway or road, tier.
	kind = CUSTOM0.zw;
	float reach = half_width(kind.x) * 1.15 + 2.0; // a little spare for soft edges
	side = UV.y * reach;
	along = UV.x * zoom;
	bridge = COLOR.r;
	VERTEX += CUSTOM0.xy * side / zoom;
}

// 1 inside a band around `at` of half-width `w` pixels, with a soft edge.
float band(float x, float at, float w) {
	return clamp(w + 0.5 - abs(x - at), 0.0, 1.0);
}

void fragment() {
	float w = half_width(kind.x);
	float a = abs(side);
	float close = kind.x > 0.5 ? smoothstep(5.5, 7.0, zoom) : smoothstep(3.5, 5.0, zoom);
	vec3 colour;
	float alpha;
	if (kind.x > 0.5) {
		// Railway, from afar: dark with light dashes, always as long as they are
		// wide times three.
		float dash = max(9.0, w * 6.0);
		alpha = band(side, 0.0, w) * 0.95;
		colour = mix(vec3(0.13, 0.12, 0.12), vec3(0.88, 0.86, 0.80),
				band(side, 0.0, w - 1.2) * step(mod(along, dash), dash * 0.5) * smoothstep(0.5, 0.8, zoom));
		// Close up: gravel, sleepers, rails.
		vec3 bed = mix(vec3(0.56, 0.52, 0.45), vec3(0.47, 0.47, 0.46), step(1.5, kind.y));
		float every = 0.8 * zoom; // a sleeper every 0.8 km: five pixels or so and more
		float sleeper = band(mod(along, every), every * 0.5, every * 0.17) * band(a, 0.0, w * 0.72);
		vec3 near_colour = mix(bed * 0.72, bed, band(a, 0.0, w * 0.86));
		near_colour = mix(near_colour, vec3(0.36, 0.25, 0.17), sleeper);
		near_colour = mix(near_colour, vec3(0.20, 0.21, 0.23), band(a, w * 0.42, w * 0.09 + 0.2));
		near_colour = mix(near_colour, vec3(0.74, 0.76, 0.79), band(a, w * 0.42 - w * 0.03, w * 0.03));
		colour = mix(colour, near_colour, close);
	} else {
		// Road: a pale line with a dark edge; paved ones are grey.
		bool paved = kind.y > 1.5;
		vec3 top = paved ? vec3(0.40, 0.41, 0.42) : vec3(0.80, 0.71, 0.52);
		vec3 far_top = paved ? vec3(0.72, 0.72, 0.70) : vec3(0.86, 0.78, 0.58);
		float edge = max(0.7, w * 0.16);
		colour = mix(paved ? vec3(0.80, 0.80, 0.76) * mix(0.35, 1.0, close) : vec3(0.42, 0.34, 0.22), mix(far_top, top, close), band(side, 0.0, w - edge));
		alpha = band(side, 0.0, w) * 0.95;
		if (!paved) {
			colour *= 1.0 - 0.16 * band(a, w * 0.36, w * 0.1) * close; // wheel tracks
		} else {
			float dash = w * 4.0;
			colour = mix(colour, vec3(0.93), band(side, 0.0, w * 0.05) * step(mod(along, dash), dash * 0.5) * close);
		}
	}
	// Bridges: light stone sides.
	float parapet = step(0.5, bridge) * band(a, w + 0.6, max(0.9, w * 0.12)) * smoothstep(1.0, 1.6, zoom);
	colour = mix(colour, vec3(0.90, 0.88, 0.82), parapet);
	alpha = max(alpha, parapet);
	COLOR = vec4(colour, alpha);
}
