// Draws roads and railways. RoadLayer makes one thin ribbon for each stretch;
// this shader gives it its width on screen and paints the pattern:
// - zoomed out: a pale line for a road, a dark line with light dashes for a railway
// - zoomed in: a road with edges and wheel tracks, a railway with its gravel
//   bed, sleepers and two steel rails, and bridges with stone sides.
shader_type canvas_item;

uniform float zoom = 1.0; // screen pixels per km

varying flat vec2 kind; // x: 1 for a railway, y: tier (1, 2, 3...)
varying float side;     // screen pixels from the middle of the line
varying float along;    // screen pixels along the line
varying float bridge;

const float SIZE = 1.1; // all roads and railways this much wider

float half_width(float rail) {
	return SIZE * (rail > 0.5 ? mix(1.1, 5.0, smoothstep(0.5, 5.0, zoom)) : mix(0.9, 3.2, smoothstep(0.5, 5.0, zoom)));
}

void vertex() {
	// CUSTOM0: the direction to the side (x, y), railway or road, tier.
	kind = CUSTOM0.zw;
	float reach = half_width(kind.x) + 2.0; // a little spare for soft edges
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
	float close = smoothstep(1.6, 2.8, zoom);
	vec3 colour;
	float alpha;
	if (kind.x > 0.5) {
		// Railway, far away: dark with light dashes.
		alpha = band(side, 0.0, w) * 0.95;
		colour = mix(vec3(0.12, 0.10, 0.09), vec3(0.84, 0.81, 0.75),
				band(side, 0.0, w * 0.4) * step(mod(along, 9.0), 4.0) * smoothstep(0.5, 0.8, zoom));
		// Close up: gravel, sleepers, rails.
		vec3 bed = mix(vec3(0.50, 0.46, 0.40), vec3(0.42, 0.42, 0.42), step(1.5, kind.y));
		float sleeper = step(mod(along, 4.0), 1.5) * band(a, 0.0, w * 0.68);
		vec3 near_colour = mix(bed, vec3(0.27, 0.19, 0.13), sleeper);
		near_colour = mix(near_colour, vec3(0.16, 0.17, 0.19), band(a, w * 0.42, 0.55));
		colour = mix(colour, near_colour, close);
	} else {
		// Road: a pale line with a dark edge; paved ones are grey.
		vec3 top = kind.y < 1.5 ? vec3(0.86, 0.78, 0.58) : vec3(0.62, 0.62, 0.60);
		colour = mix(vec3(0.27, 0.22, 0.14), top, band(side, 0.0, w * 0.66));
		alpha = band(side, 0.0, w) * mix(0.8, 0.95, close);
		if (kind.y < 1.5) {
			colour *= 1.0 - 0.18 * band(a, w * 0.3, 0.3) * close; // wheel tracks
		} else {
			colour = mix(colour, vec3(0.95), band(side, 0.0, 0.4) * step(mod(along, 8.0), 4.0) * close);
		}
	}
	// Bridges: light stone sides.
	float parapet = step(0.5, bridge) * band(a, w + 0.6, 0.9) * smoothstep(1.0, 1.6, zoom);
	colour = mix(colour, vec3(0.90, 0.88, 0.82), parapet);
	alpha = max(alpha, parapet);
	COLOR = vec4(colour, alpha);
}
